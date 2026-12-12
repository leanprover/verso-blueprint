#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

if __package__ in {None, ""}:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from scripts.blueprint_harness_branches import active_release_branch
from scripts.blueprint_harness_paths import detect_harness_layout
from scripts.blueprint_harness_projects import (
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
        "--controller-policy",
        default=None,
        help="Release policy fetched with a controller catalog, rather than the checkout's policy.",
    )
    parser.add_argument(
        "--release",
        default=None,
        help="Release target id. Defaults to the current checkout release line.",
    )
    parser.add_argument(
        "--skip-on-newer-checkout-release",
        action="store_true",
        help=(
            "Skip external reference builds when the checked-out `lean-toolchain` targets a "
            "strictly newer release line than `--release` (for release-line bootstrap PRs opened "
            "before the new release branch exists)."
        ),
    )
    parser.add_argument(
        "--skip-unbootstrapped-release",
        action="store_true",
        help=(
            "Emit an empty reference matrix when `--release` is strictly newer than every release "
            "target in the controller catalog (for newly seeded release branches pushed before "
            "their bootstrap PR merges)."
        ),
    )
    parser.add_argument(
        "--github-output",
        action="store_true",
        help="Print GitHub Actions step outputs instead of plain JSON.",
    )
    return parser.parse_args()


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


def payload(args: argparse.Namespace) -> dict[str, object]:
    layout = detect_harness_layout(Path(__file__))
    manifest_path = resolve_manifest_path(args.manifest, layout.package_root)
    policy = Path(args.controller_policy).resolve() if args.controller_policy else None
    catalog = load_catalog(manifest_path, policy)
    if getattr(args, "skip_unbootstrapped_release", False):
        skipped = maybe_skip_unbootstrapped_release(
            manifest_path,
            catalog,
            args.release,
            layout.package_root,
        )
        if skipped is not None:
            return skipped
    data = reference_release_payload(manifest_path, catalog, args.release, layout.package_root)
    if args.skip_on_newer_checkout_release:
        data = maybe_skip_for_newer_checkout_release(data, layout.package_root)
    return data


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
