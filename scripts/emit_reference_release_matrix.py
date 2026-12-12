#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys

if __package__ in {None, ""}:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from scripts.blueprint_harness_branches import active_release_branch, branch_policy_path, ref_exists
from scripts.blueprint_harness_paths import HarnessLayout, detect_harness_layout
from scripts.blueprint_harness_projects import (
    default_project_manifest,
    load_project_catalog,
    load_project_catalog_data,
    reference_release_payload,
    resolve_manifest_path,
)
from scripts.blueprint_harness_releases import (
    LEAN_RELEASE_CANDIDATE_PATTERN,
    NUMERIC_LEAN_RELEASE_PATTERN,
    release_branch_from_lean_ref,
    release_branch_version,
)
from scripts.reference_artifact_identity import resolve_branch_revision


def pull_request_release(base_ref: str, package_root: Path) -> str:
    """Keep release bases explicit, including retired and newly seeded lines."""
    if NUMERIC_LEAN_RELEASE_PATTERN.fullmatch(base_ref) or LEAN_RELEASE_CANDIDATE_PATTERN.fullmatch(base_ref):
        return release_branch_from_lean_ref(base_ref)
    return active_release_branch(package_root)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Emit release-aware reference blueprint metadata for CI workflows."
    )
    parser.add_argument(
        "--manifest",
        default=None,
        help="Project manifest path. Defaults to tests/harness/projects.json in the current checkout.",
    )
    parser.add_argument(
        "--release",
        default=None,
        help="Release target id. Defaults to the current checkout release line.",
    )
    parser.add_argument(
        "--github-event",
        nargs=2,
        metavar=("NAME", "PATH"),
        help="Resolve the release and catalog from a pull_request, push or workflow_dispatch event.",
    )
    parser.add_argument(
        "--github-output",
        action="store_true",
        help="Print GitHub Actions step outputs instead of plain JSON.",
    )
    args = parser.parse_args()
    if args.github_event and (args.manifest or args.release):
        parser.error("--github-event selects its own manifest and release")
    return args


def load_catalog(manifest_path: Path, controller_policy: Path | None = None):
    if controller_policy is None:
        return load_project_catalog(manifest_path)
    raw = json.loads(manifest_path.read_text(encoding="utf-8"))
    policy = json.loads(controller_policy.read_text(encoding="utf-8"))
    # A fetched catalog must be interpreted with its own release definitions.
    # Keep the local package root for in-repo fixtures and build paths.
    raw["release_targets"] = policy["release_targets"]
    return load_project_catalog_data(raw, manifest_path)


def maybe_skip_unbootstrapped_release(
    manifest_path: Path,
    catalog,
    requested_release: str | None,
    package_root: Path,
) -> dict[str, object] | None:
    if not requested_release or not catalog.release_targets:
        return None
    try:
        target_release = release_branch_from_lean_ref(requested_release)
        target_version = release_branch_version(target_release)
    except SystemExit:
        return None
    if any(target.release_id == target_release for target in catalog.release_targets):
        return None
    max_catalog_version = max(
        release_branch_version(target.release_id) for target in catalog.release_targets
    )
    if target_version <= max_catalog_version:
        return None
    checkout_release = active_release_branch(package_root)
    print(
        f"[reference-release-matrix] target release `{target_release}` is newer than every release "
        f"in the controller catalog (checkout toolchain resolves to `{checkout_release}`); "
        "skipping external reference builds until the release-line bootstrap PR merges.",
        file=sys.stderr,
    )
    return {
        "manifest_path": str(manifest_path),
        "release_id": target_release,
        "rc": "",
        "toolchain": target_release,
        "verso_ref": target_release,
        "branch": target_release,
        "deploy_pages": False,
        "reference_project_count": 0,
        "reference_matrix": {"include": []},
    }


def maybe_skip_for_newer_checkout_release(
    data: dict[str, object],
    package_root: Path,
) -> dict[str, object]:
    checkout_release = active_release_branch(package_root)
    target_release = str(data["release_id"])
    if release_branch_version(checkout_release) <= release_branch_version(target_release):
        return data
    print(
        f"[reference-release-matrix] checkout toolchain resolves to `{checkout_release}`, "
        f"which is newer than target release `{target_release}`; skipping incompatible "
        f"external reference builds (retarget this PR once branch `{checkout_release}` exists).",
        file=sys.stderr,
    )
    return {
        **data,
        "deploy_pages": False,
        "reference_project_count": 0,
        "reference_matrix": {"include": []},
    }


def catalog_changed(root: Path, comparison: str) -> bool:
    manifest = default_project_manifest(root).relative_to(root)
    result = subprocess.run(
        ["git", "diff", "--name-only", comparison, "--", str(manifest)],
        cwd=root,
        capture_output=True,
        text=True,
    )
    if result.returncode:
        raise ValueError(f"cannot compare {manifest} at {comparison}: {result.stderr.strip()}")
    return bool(result.stdout)


def controller_files(layout: HarnessLayout, branch: str) -> tuple[Path, Path]:
    """Read both files at the same revision from the workflow's full checkout."""
    root = layout.package_root
    revision = resolve_branch_revision(root, branch)
    output = layout.artifact_root
    output.mkdir(parents=True, exist_ok=True)
    manifest = output / "controller-projects.json"
    policy = output / "controller-branch-policy.json"
    for source, target in ((default_project_manifest(root), manifest), (branch_policy_path(root), policy)):
        source_ref = f"{revision}:{source.relative_to(root).as_posix()}"
        target.write_bytes(subprocess.check_output(["git", "show", source_ref], cwd=root))
    return manifest, policy


def github_payload(layout: HarnessLayout, event_name: str, event: dict) -> dict[str, object]:
    """Select the checkout or controller catalog and apply event-specific release rules."""
    root = layout.package_root
    controller = event["repository"]["default_branch"]
    if event_name == "pull_request":
        base = event["pull_request"]["base"]
        release = pull_request_release(base["ref"], root)
        use_checkout = release == controller or catalog_changed(root, f"{base['sha']}...HEAD")
    elif event_name in ("push", "workflow_dispatch"):
        release = event["ref"].removeprefix("refs/heads/").removeprefix("refs/tags/")
        use_checkout = release == controller
        if not use_checkout and event_name == "push":
            before = event["before"]
            # The first push of a release branch has no previous commit.
            if ref_exists(root, f"{before}^{{commit}}"):
                use_checkout = catalog_changed(root, f"{before}..HEAD")
    else:
        raise ValueError(f"unsupported reference build event: {event_name}")

    manifest, policy = (
        (default_project_manifest(root), None) if use_checkout else controller_files(layout, controller)
    )
    catalog = load_catalog(manifest, policy)
    if event_name in ("pull_request", "push"):
        skipped = maybe_skip_unbootstrapped_release(manifest, catalog, release, root)
        if skipped is not None:
            return skipped
    data = reference_release_payload(manifest, catalog, release, root)
    if event_name == "pull_request":
        return maybe_skip_for_newer_checkout_release(data, root)
    return data


def payload(args: argparse.Namespace) -> dict[str, object]:
    layout = detect_harness_layout(Path(__file__))
    if args.github_event:
        name, path = args.github_event
        return github_payload(layout, name, json.loads(Path(path).read_text(encoding="utf-8")))
    manifest = resolve_manifest_path(args.manifest, layout.package_root)
    return reference_release_payload(manifest, load_project_catalog(manifest), args.release, layout.package_root)


def emit_github_output(data: dict[str, object]) -> None:
    print(f"manifest_path={data['manifest_path']}")
    print(f"release_id={data['release_id']}")
    print(f"rc={data['rc'] or ''}")
    print(f"toolchain={data['toolchain']}")
    print(f"verso_ref={data['verso_ref']}")
    print(f"branch={data['branch']}")
    print(f"deploy_pages={str(data['deploy_pages']).lower()}")
    print(f"reference_project_count={data['reference_project_count']}")
    print("reference_matrix<<__CODEX__")
    print(json.dumps(data["reference_matrix"], separators=(",", ":")))
    print("__CODEX__")


def main() -> int:
    args = parse_args()
    data = payload(args)
    if args.github_output:
        emit_github_output(data)
    else:
        print(json.dumps(data, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
