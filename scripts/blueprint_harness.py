from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path

from scripts.blueprint_harness_backports import (
    RELEASE_LINE_BOOTSTRAP_STATUS,
    RELEASE_LINE_RETIREMENT_ALLOWED_FILES,
    RELEASE_LINE_RETIREMENT_STATUS,
    backport_exemption_violations,
)
from scripts.blueprint_harness_branches import (
    BRANCH_POLICY_FILENAME,
    BranchPolicy,
    BranchPolicyReleaseTarget,
    CHECKOUT_ROLE_CHOICES,
    RefSyncStatus,
    active_release_branch,
    branch_policy_path,
    checkout_branch_role,
    default_dev_branch,
    checkout_is_backport_only,
    current_branch_name,
    dedupe_release_branches,
    is_ancestor,
    load_branch_policy,
    load_branch_policy_text,
    local_release_ref,
    release_sync_status,
    preferred_release_ref,
    ref_exists,
    remote_head_ref,
    require_checkout_role,
    ref_oid,
    ref_sync_status,
    resolve_git_ref,
    root_checkout_namespace,
    write_branch_policy,
)
from scripts.blueprint_harness_releases import (
    clean_lean_ref,
    normalize_lean_release_ref,
    release_branch_from_lean_ref,
    release_candidate_name_or_none,
)
from scripts.check_mathlib_pin_alignment import (
    MathlibManifestNotFoundError,
    check_pin_alignment,
    format_report as format_mathlib_alignment_report,
)
from scripts.blueprint_harness_changelog import (
    assemble_changelog,
    validate_all_changelog_fragments,
)
from scripts.blueprint_harness_cli import add_optional_worktree_name_argument
from scripts.blueprint_harness_manifest import load_json_object
from scripts.blueprint_harness_paths import (
    canonical_reference_project_site_dir,
    canonical_test_blueprint_site_dir,
    detect_harness_layout,
)
from scripts.blueprint_harness_projects import (
    load_project_catalog as load_project_catalog_manifest,
    resolve_manifest_path,
    resolve_projects_for_release,
    resolve_release_projects,
    resolve_release_target,
)
from scripts.blueprint_harness_references import (
    reference_prune_plan,
    reference_source_identities,
    sync_reference_blueprints,
)
from scripts.blueprint_harness_toolchains import bump_toolchain_checkout
from scripts.blueprint_harness_utils import run
from scripts.blueprint_harness_worktrees import (
    GitWorktree,
    git_worktree_map,
    git_worktrees,
    load_record,
    metadata_path,
    normalize_priority,
    ref_merged_into_base,
    resolve_worktree_name,
    sync_worktree_registry,
    update_worktree_record,
    worktree_is_clean,
    worktree_record_map,
)

PUBLIC_REPOSITORY = "leanprover/verso-blueprint"
RELEASE_TAG_RE = re.compile(r"^v\d+\.\d+\.\d+(?:-rc\d+)?(?:-bp\.\d+)?$")
PUBLIC_PR_TITLE_TYPES = ("feat", "fix", "doc", "style", "refactor", "test", "chore", "perf")
PUBLIC_PR_TITLE_RE = re.compile(
    r"^(" + "|".join(re.escape(title_type) for title_type in PUBLIC_PR_TITLE_TYPES) + r"): \S.*$"
)
PUBLIC_PR_SCOPED_TITLE_RE = re.compile(
    r"^(" + "|".join(re.escape(title_type) for title_type in PUBLIC_PR_TITLE_TYPES) + r")\([^)]*\):"
)
PULL_REQUEST_TEMPLATE_BACKPORT_LINE_RE = re.compile(r"^Backport\s+[^\s:]+\s*:\s*.+$")
PULL_REQUEST_TEMPLATE_BACKPORT_MARKER = "<!-- Backport lines are managed by the release harness. -->"
GENERATED_DATA_FILES = frozenset({
    "src/VersoBlueprint/DeclSnippet.lean",
    "src/VersoBlueprint/DeclSnippet/Data.lean",
    "src/VersoBlueprint/ExternalRefSnapshot.lean",
    "src/VersoBlueprint/ExternalRefSnapshot/Data.lean",
    "src/VersoBlueprint/Frontier.lean",
    "src/VersoBlueprint/Graph.lean",
    "src/VersoBlueprint/PreviewBody.lean",
    "src/VersoBlueprint/PreviewManifest.lean",
    "src/VersoBlueprint/RealizationDisplay.lean",
    "src/VersoBlueprint/RealizationStatus.lean",
    "src/VersoBlueprint/SourcePayload.lean",
    "src/VersoBlueprint/blueprint-api-types.mjs",
    "src/VersoBlueprintVir/Program.lean",
})
GENERATED_DATA_PREFIXES = (
    "src/VersoBlueprint/PreviewManifest/",
    "src/VersoBlueprint/Realizations/",
    "src/VersoBlueprintRuntime/",
)
VIR_SIZE_CAP_TEST_PATH = "tests/browser/test_vir_client.py"
VIR_SIZE_CAP_LINE_RE = re.compile(
    r"""assert\s+info\[(?:"|')(memberCount|totalIrBytes|totalGzipBytes|packBytes|packGzipBytes)(?:"|')\]\s*<=\s*([0-9_]+)"""
)


def sync_root_worktree_lake(layout) -> None:
    if not layout.in_linked_worktree:
        return

    source_lake = layout.repo_root / ".lake"
    source_bin_dir = source_lake / "build" / "bin"
    if not source_bin_dir.exists():
        raise SystemExit(
            "[blueprint-harness] root worktree has no prepared `.lake/build/bin` to sync. "
            "Build from the root checkout first; linked worktrees should not bootstrap the dependency graph locally."
        )

    if shutil.which("rsync") is None:
        raise SystemExit("[blueprint-harness] `rsync` is required for root-worktree sync.")

    destination_lake = layout.package_root / ".lake"
    destination_lake.mkdir(parents=True, exist_ok=True)
    run(
        [
            "rsync",
            "-a",
            "--delete",
            f"{source_lake}/",
            f"{destination_lake}/",
        ],
        cwd=layout.package_root,
    )


def worktree_path(repo_root: Path, worktree_name: str) -> Path:
    return repo_root / ".worktrees" / worktree_name


def normalize_worktree_name(raw_name: str) -> str:
    name = raw_name.strip()
    if not name:
        raise SystemExit("[blueprint-harness] worktree name must not be empty")
    if Path(name).name != name or name in {".", ".."}:
        raise SystemExit(
            "[blueprint-harness] worktree name must be a single path segment; "
            "the helper always creates linked worktrees under `.worktrees/<name>`."
        )
    return name


def default_branch_name(worktree_name: str) -> str:
    return f"feat/{worktree_name}"


def create_worktree_sync_policy(args: argparse.Namespace) -> tuple[bool, bool]:
    return (args.skip_sync or args.lightweight, args.skip_reference_sync or args.lightweight)


def branch_exists(repo_root: Path, branch: str) -> bool:
    return (
        subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", f"refs/heads/{branch}"],
            cwd=repo_root,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        ).returncode
        == 0
    )


def current_commit_subject(repo_root: Path) -> str:
    subject = subprocess.run(
        ["git", "log", "-1", "--format=%s"],
        cwd=repo_root,
        check=True,
        text=True,
        capture_output=True,
    ).stdout.strip()
    if not subject:
        raise SystemExit("[blueprint-harness] unable to derive a PR title from the current commit subject")
    return subject


def github_pr_view_json(repo_root: Path, pr_number: int, fields: tuple[str, ...]) -> dict[str, object] | None:
    result = subprocess.run(
        ["gh", "pr", "view", str(pr_number), "--repo", PUBLIC_REPOSITORY, "--json", ",".join(fields)],
        cwd=repo_root,
        check=False,
        text=True,
        capture_output=True,
    )
    if result.returncode != 0:
        return None
    try:
        payload = json.loads(result.stdout)
    except json.JSONDecodeError:
        return None
    return payload if isinstance(payload, dict) else None


def github_pr_title(repo_root: Path, pr_number: int) -> str | None:
    payload = github_pr_view_json(repo_root, pr_number, ("title",))
    if payload is None:
        return None
    title = payload.get("title") if isinstance(payload, dict) else None
    return title if isinstance(title, str) and title.strip() else None


def github_pr_backport_source(repo_root: Path, pr_number: int) -> tuple[str, list[str]] | None:
    payload = github_pr_view_json(repo_root, pr_number, ("headRefName", "commits"))
    if payload is None:
        return None
    head_ref = payload.get("headRefName")
    commits = payload.get("commits")
    if not isinstance(head_ref, str) or not head_ref.strip() or not isinstance(commits, list):
        return None
    commit_oids: list[str] = []
    for commit in commits:
        oid = commit.get("oid") if isinstance(commit, dict) else None
        if not isinstance(oid, str) or not oid.strip():
            return None
        commit_oids.append(oid)
    return head_ref, commit_oids


def branch_name_from_ref(ref: str) -> str:
    for prefix in ("refs/remotes/origin/", "refs/heads/", "origin/"):
        if ref.startswith(prefix):
            return ref.removeprefix(prefix)
    return ref


def worktree_merged_pr_validation_error(
    repo_root: Path,
    pr_number: int,
    worktree: GitWorktree,
    base_ref: str,
) -> str | None:
    actual_base_ref, error = worktree_merged_pr_base_ref(repo_root, pr_number, worktree)
    if error is not None:
        return error
    assert actual_base_ref is not None
    if branch_name_from_ref(actual_base_ref) != branch_name_from_ref(base_ref):
        return (
            f"GitHub PR #{pr_number} base `{branch_name_from_ref(actual_base_ref)}` "
            f"does not match `{base_ref}`"
        )
    return None


def worktree_merged_pr_base_ref(
    repo_root: Path,
    pr_number: int,
    worktree: GitWorktree,
) -> tuple[str | None, str | None]:
    payload = github_pr_view_json(
        repo_root,
        pr_number,
        ("state", "baseRefName", "headRefName", "headRefOid"),
    )
    if payload is None:
        return None, f"unable to read GitHub PR #{pr_number}"
    state = payload.get("state")
    if state != "MERGED":
        return None, f"GitHub PR #{pr_number} is not merged"
    base_ref_name = payload.get("baseRefName")
    if not isinstance(base_ref_name, str) or not base_ref_name:
        return None, f"GitHub PR #{pr_number} has no base branch"
    head_ref_oid = payload.get("headRefOid")
    if head_ref_oid != worktree.head:
        return None, (
            f"GitHub PR #{pr_number} head `{head_ref_oid}` "
            f"does not match worktree head `{worktree.head}`"
        )
    head_ref_name = payload.get("headRefName")
    if worktree.branch is not None and head_ref_name != worktree.branch:
        return None, (
            f"GitHub PR #{pr_number} head branch `{head_ref_name}` "
            f"does not match `{worktree.branch}`"
        )
    return f"origin/{base_ref_name}", None


def resolve_main_pr_title(repo_root: Path, args: argparse.Namespace) -> str:
    if args.main_title is not None:
        return validate_public_pr_title(args.main_title)
    title = github_pr_title(repo_root, args.main_pr)
    if title is None:
        raise SystemExit(
            "[blueprint-harness] unable to read the default-development PR title from GitHub; "
            "pass `--main-title '<type>: <subject>'` explicitly."
        )
    return validate_public_pr_title(title)


def validate_public_pr_title(title: str) -> str:
    normalized = title.strip()
    if normalized != title or not normalized:
        raise SystemExit("[blueprint-harness] public PR title must not be empty or padded with whitespace")
    if PUBLIC_PR_SCOPED_TITLE_RE.match(normalized):
        raise SystemExit(
            "[blueprint-harness] invalid public PR title: follow Lean upstream style "
            "`<type>: <subject>` without type scopes such as `feat(entry): ...`; "
            "put the affected area in the subject instead."
        )
    if not PUBLIC_PR_TITLE_RE.match(normalized):
        allowed = ", ".join(PUBLIC_PR_TITLE_TYPES)
        raise SystemExit(
            "[blueprint-harness] invalid public PR title: expected Lean upstream style "
            f"`<type>: <subject>` with one of: {allowed}."
        )
    return normalized


def source_commit_series(repo_root: Path, source_branch: str) -> list[str]:
    result = subprocess.run(
        ["git", "rev-list", "--reverse", f"{preferred_release_ref(repo_root)}..{source_branch}"],
        cwd=repo_root,
        check=True,
        text=True,
        capture_output=True,
    )
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def source_changed_files(repo_root: Path, source_branch: str, *, base_ref: str | None = None) -> list[str]:
    diff_base = base_ref or preferred_release_ref(repo_root)
    result = subprocess.run(
        ["git", "diff", "--name-only", f"{diff_base}...{source_branch}"],
        cwd=repo_root,
        check=True,
        text=True,
        capture_output=True,
    )
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def is_generated_data_path(path: str) -> bool:
    normalized = path.removeprefix("./")
    return normalized in GENERATED_DATA_FILES or any(
        normalized.startswith(prefix) for prefix in GENERATED_DATA_PREFIXES
    )


def raised_vir_size_caps_from_diff(diff_text: str) -> list[str]:
    removed: dict[str, int] = {}
    added: dict[str, int] = {}
    for line in diff_text.splitlines():
        if line.startswith(("---", "+++")):
            continue
        if line.startswith("-"):
            match = VIR_SIZE_CAP_LINE_RE.search(line[1:])
            if match is not None:
                removed[match.group(1)] = int(match.group(2).replace("_", ""))
        elif line.startswith("+"):
            match = VIR_SIZE_CAP_LINE_RE.search(line[1:])
            if match is not None:
                added[match.group(1)] = int(match.group(2).replace("_", ""))
    return sorted(
        metric
        for metric, new_value in added.items()
        if metric in removed and new_value > removed[metric]
    )


def detect_raised_vir_size_caps(
    repo_root: Path, source_branch: str, *, base_ref: str | None = None
) -> list[str]:
    if not repo_root.exists():
        return []
    diff_base = base_ref or preferred_release_ref(repo_root)
    result = subprocess.run(
        ["git", "diff", "-U0", f"{diff_base}...{source_branch}", "--", VIR_SIZE_CAP_TEST_PATH],
        cwd=repo_root,
        check=False,
        text=True,
        capture_output=True,
    )
    if result.returncode != 0:
        return []
    return raised_vir_size_caps_from_diff(result.stdout)


def single_source_prompt_reasons(
    changed_files: list[str], raised_caps: list[str]
) -> list[str]:
    reasons: list[str] = []
    if any(is_generated_data_path(path) for path in changed_files):
        reasons.append("generated-data")
    if raised_caps:
        reasons.append("size-cap")
    return reasons


def load_branch_policy_at_ref(repo_root: Path, git_ref: str) -> BranchPolicy | None:
    if not repo_root.exists():
        return None
    result = subprocess.run(
        ["git", "show", f"{git_ref}:{BRANCH_POLICY_FILENAME}"],
        cwd=repo_root,
        check=False,
        text=True,
        capture_output=True,
    )
    if result.returncode != 0:
        return None
    try:
        return load_branch_policy_text(result.stdout, source_path=branch_policy_path(repo_root))
    except SystemExit:
        return None


def load_bootstrap_base_policy(
    repo_root: Path,
    head_policy: BranchPolicy,
    source_branch: str,
) -> BranchPolicy | None:
    if not repo_root.exists():
        return None
    rev_list = subprocess.run(
        ["git", "rev-list", "--max-count=32", source_branch, "--", BRANCH_POLICY_FILENAME],
        cwd=repo_root,
        check=False,
        text=True,
        capture_output=True,
    )
    if rev_list.returncode == 0:
        for commit in (line.strip() for line in rev_list.stdout.splitlines() if line.strip()):
            candidate = load_branch_policy_at_ref(repo_root, commit)
            if candidate is not None and candidate.default_dev_branch != head_policy.default_dev_branch:
                return candidate
    remote_head = remote_head_ref(repo_root)
    if remote_head is not None:
        candidate = load_branch_policy_at_ref(repo_root, remote_head)
        if candidate is not None and candidate.default_dev_branch != head_policy.default_dev_branch:
            return candidate
    return None


def bootstrap_diff_base_ref(repo_root: Path, base_branch: str) -> str | None:
    if not repo_root.exists():
        return None
    if ref_exists(repo_root, f"refs/remotes/origin/{base_branch}"):
        return f"origin/{base_branch}"
    if ref_exists(repo_root, f"refs/heads/{base_branch}"):
        return base_branch
    return None


def resolve_backport_source(repo_root: Path, args: argparse.Namespace) -> tuple[str, list[str]]:
    if args.source_branch is not None:
        return args.source_branch, source_commit_series(repo_root, args.source_branch)
    source = github_pr_backport_source(repo_root, args.main_pr)
    if source is None:
        raise SystemExit(
            "[blueprint-harness] unable to read the default-development PR head and commits from GitHub; "
            "pass `--source-branch <branch>` explicitly."
        )
    return source


def resolve_create_worktree_base(layout, requested_base: str | None) -> str:
    release_branch = active_release_branch(layout.repo_root)
    preferred_base = preferred_release_ref(layout.repo_root)
    if requested_base is None:
        default_branch = default_dev_branch(layout.repo_root)
        remote_default_branch = f"origin/{default_branch}"
        if ref_oid(layout.repo_root, remote_default_branch) is not None:
            requested_base = remote_default_branch
        elif ref_oid(layout.repo_root, default_branch) is not None:
            requested_base = default_branch
        else:
            requested_base = remote_default_branch

    if requested_base == release_branch and preferred_base != release_branch:
        status = release_sync_status(layout.repo_root)
        if status.relationship != "in_sync":
            raise SystemExit(
                f"[blueprint-harness] local `{release_branch}` is {status.relationship} relative to `{status.upstream_ref}`; "
                f"refusing to use local `{release_branch}` as the worktree base. Rebase local `{release_branch}` first or pass "
                f"`--base {status.upstream_ref}` explicitly."
            )
    return requested_base


def preferred_worktree_base_ref(path: Path) -> str:
    return preferred_release_ref(path)


def resolve_worktree_base_ref(repo_root: Path, path: Path) -> str:
    try:
        return preferred_worktree_base_ref(path)
    except SystemExit as err:
        if "expected a numeric Lean release branch" not in str(err):
            raise
        # Experimental worktrees may use a nightly toolchain. Compare them to
        # the root release line instead of aborting worktree lifecycle commands.
        return preferred_release_ref(repo_root)


def worktree_path_exists(path: Path) -> bool:
    return path.exists()


def worktree_attached_release_branch(branch: str | None, base_ref: str) -> str | None:
    if not branch:
        return None
    base_branch = base_ref.removeprefix("origin/")
    if branch == base_ref or branch == base_branch:
        return branch
    return None


def ref_merged_into_worktree_base(repo_root: Path, ref: str, worktree_path: Path) -> bool:
    base_ref = resolve_worktree_base_ref(repo_root, worktree_path)
    if ref_oid(repo_root, ref) is None or ref_oid(repo_root, base_ref) is None:
        return False
    return is_ancestor(repo_root, ref, base_ref)


def merged_clean_worktree_candidates(repo_root: Path, current_path: Path) -> list[tuple[str, Path, str]]:
    candidates: list[tuple[str, Path, str]] = []
    records, _registry = worktree_record_map(repo_root)
    release_branch = local_release_ref(repo_root)
    for record in records.values():
        path = Path(record.path)
        if record.root_checkout or path.resolve() == current_path.resolve():
            continue
        if record.locked:
            continue
        if record.branch is None or record.branch == release_branch:
            continue
        if worktree_path_exists(path) and worktree_attached_release_branch(
            record.branch, resolve_worktree_base_ref(repo_root, path)
        ):
            continue
        if not record.merged_into_main or record.dirty:
            continue
        candidates.append((record.name, path, record.branch))
    return candidates


LAKE_ARTIFACT_NAME_RE = re.compile(r"[0-9a-f]{16}(?:\.[A-Za-z0-9._-]+)?")


@dataclass(frozen=True)
class LakeCacheGcStats:
    toolchains_scanned: int
    kept_outputs: int
    removed_outputs: int
    kept_artifacts: int
    kept_bytes: int
    removed_artifacts: int
    removed_bytes: int
    dry_run: bool


def gc_lake_artifact_cache(
    cache_root: Path,
    *,
    max_age_hours: float = 24.0,
    artifact_grace_hours: float = 6.0,
    dry_run: bool = False,
    now: float | None = None,
) -> LakeCacheGcStats:
    if max_age_hours < 0:
        raise SystemExit("[blueprint-harness] `--max-age-hours` must be non-negative")
    if artifact_grace_hours < 0:
        raise SystemExit("[blueprint-harness] `--artifact-grace-hours` must be non-negative")

    current_time = time.time() if now is None else now
    output_cutoff = current_time - max_age_hours * 3600.0
    artifact_cutoff = current_time - artifact_grace_hours * 3600.0

    toolchains_scanned = 0
    kept_outputs = 0
    removed_outputs = 0
    kept_artifacts = 0
    kept_bytes = 0
    removed_artifacts = 0
    removed_bytes = 0

    if not cache_root.is_dir():
        return LakeCacheGcStats(0, 0, 0, 0, 0, 0, 0, dry_run)

    for toolchain_dir in sorted(cache_root.iterdir()):
        if not toolchain_dir.is_dir() or toolchain_dir.is_symlink():
            continue
        outputs_dir = toolchain_dir / "outputs"
        artifacts_dir = toolchain_dir / "artifacts"
        if not outputs_dir.is_dir() and not artifacts_dir.is_dir():
            continue
        toolchains_scanned += 1
        referenced_artifacts: set[str] = set()

        if outputs_dir.is_dir():
            for walk_root, _dirs, files in os.walk(outputs_dir):
                for filename in files:
                    file_path = Path(walk_root) / filename
                    try:
                        stat_info = file_path.lstat()
                    except OSError:
                        continue
                    if file_path.is_symlink():
                        continue
                    last_touch = max(stat_info.st_mtime, stat_info.st_atime)
                    if last_touch >= output_cutoff:
                        kept_outputs += 1
                        try:
                            text = file_path.read_text(encoding="utf-8", errors="replace")
                        except OSError:
                            continue
                        referenced_artifacts.update(LAKE_ARTIFACT_NAME_RE.findall(text))
                    else:
                        if not dry_run:
                            try:
                                file_path.unlink()
                            except OSError:
                                continue
                        removed_outputs += 1

        if artifacts_dir.is_dir():
            for entry in os.scandir(artifacts_dir):
                try:
                    stat_info = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                if entry.is_symlink() or not entry.is_file(follow_symlinks=False):
                    continue
                last_touch = max(stat_info.st_mtime, stat_info.st_atime)
                if entry.name in referenced_artifacts or last_touch >= artifact_cutoff:
                    kept_artifacts += 1
                    kept_bytes += stat_info.st_size
                else:
                    if not dry_run:
                        try:
                            os.unlink(entry.path)
                        except OSError:
                            continue
                    removed_artifacts += 1
                    removed_bytes += stat_info.st_size

    return LakeCacheGcStats(
        toolchains_scanned=toolchains_scanned,
        kept_outputs=kept_outputs,
        removed_outputs=removed_outputs,
        kept_artifacts=kept_artifacts,
        kept_bytes=kept_bytes,
        removed_artifacts=removed_artifacts,
        removed_bytes=removed_bytes,
        dry_run=dry_run,
    )


def format_mib_or_gib(num_bytes: int) -> str:
    gib = num_bytes / (1024**3)
    if gib >= 1.0:
        return f"{gib:.2f} GiB"
    mib = num_bytes / (1024**2)
    return f"{mib:.2f} MiB"


def local_branch_ref(repo_root: Path, branch: str) -> str | None:
    ref = f"refs/heads/{branch}"
    if ref_oid(repo_root, ref) is None:
        return None
    return branch


def origin_branch_exists(repo_root: Path, branch: str) -> bool:
    return (
        subprocess.run(
            ["git", "ls-remote", "--exit-code", "--heads", "origin", branch],
            cwd=repo_root,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        ).returncode
        == 0
    )


def branch_worktrees(repo_root: Path, branch: str) -> list[GitWorktree]:
    return [worktree for worktree in git_worktrees(repo_root) if worktree.branch == branch]


def text_or_blank(value: object | None) -> str:
    return "" if value is None else str(value)


def bool_or_blank(value: bool | None) -> str:
    return "" if value is None else str(value).lower()


def lock_or_blank(locked: bool) -> str:
    return "locked" if locked else ""


def print_worktree_dashboard(records, registry: Path) -> None:
    print(f"worktree_registry={registry}")
    for record in records:
        scope = ",".join(record.write_scope) if record.write_scope else ""
        print(
            f"{record.name}\tlock={lock_or_blank(record.locked)}\tpriority={record.priority or ''}\tstatus={record.status}\t"
            f"owner={record.owner or ''}\tbranch={record.branch or ''}\tdirty={bool_or_blank(record.dirty)}\t"
            f"base_ahead={text_or_blank(record.main_ahead)}\tbase_behind={text_or_blank(record.main_behind)}\t"
            f"scope={scope}\tsummary={record.summary or ''}"
        )


def command_sync_root_lake(_: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    if not layout.in_linked_worktree:
        print("[blueprint-harness] root checkout detected; no worktree sync needed")
        return 0

    sync_root_worktree_lake(layout)
    print("[blueprint-harness] synced `.lake/` from root worktree")
    return 0


def command_bump_toolchain(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    require_checkout_role(layout.package_root, required_role="default_dev", operation="bump-toolchain")
    requested_release_id = release_branch_from_lean_ref(args.toolchain)
    checkout_release_id = active_release_branch(layout.package_root)
    if requested_release_id != checkout_release_id:
        raise SystemExit(
            f"[blueprint-harness] refusing to bump `{checkout_release_id}` with toolchain `{args.toolchain}`; "
            f"expected a toolchain on release line `{checkout_release_id}`"
        )

    result = bump_toolchain_checkout(
        layout.package_root,
        args.toolchain,
        verso_ref=args.verso_ref,
        verso_slides_ref=args.verso_slides_ref,
        subverso_ref=getattr(args, "subverso_ref", None),
        proofwidgets_ref=getattr(args, "proofwidgets_ref", None),
        lean_vir_ref=getattr(args, "lean_vir_ref", None),
        verso_cast_ref=getattr(args, "verso_cast_ref", None),
        rosetta_ref=getattr(args, "rosetta_ref", None),
        validate=not args.skip_validation,
    )
    rc = release_candidate_name_or_none(result.lean_ref)
    manifest_path = resolve_manifest_path(None, layout.package_root)
    update_release_line_project_manifest(
        manifest_path,
        release_id=requested_release_id,
        rc=rc,
    )
    print(f"package_root={layout.package_root}")
    print(f"toolchain_ref={result.lean_ref}")
    print(f"toolchain_spec={result.toolchain_spec}")
    print(f"verso_ref={result.verso_ref}")
    print(f"verso_tag_oid={result.verso_tag_oid}")
    print(f"verso_slides_ref={result.verso_slides_ref}")
    print(f"verso_slides_tag_oid={result.verso_slides_tag_oid}")
    if getattr(result, "subverso_ref", None) is not None:
        print(f"subverso_ref={result.subverso_ref}")
    if getattr(result, "proofwidgets_ref", None) is not None:
        print(f"proofwidgets_ref={result.proofwidgets_ref}")
    if getattr(result, "lean_vir_ref", None) is not None:
        print(f"lean_vir_ref={result.lean_vir_ref}")
    if getattr(result, "verso_cast_ref", None) is not None:
        print(f"verso_cast_ref={result.verso_cast_ref}")
    if getattr(result, "rosetta_ref", None) is not None:
        print(f"rosetta_ref={result.rosetta_ref}")
    print(f"rc={rc or ''}")
    print(f"project_manifest={manifest_path}")
    print(f"validated={str(not args.skip_validation).lower()}")
    return 0


def write_json(path: Path, data: object) -> None:
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def update_release_line_project_manifest(
    manifest_path: Path,
    *,
    release_id: str,
    rc: str | None,
    retired_releases: tuple[str, ...] = (),
) -> None:
    try:
        raw = load_json_object(manifest_path)
    except ValueError as err:
        raise SystemExit(f"[blueprint-harness] invalid project manifest: {err}") from err

    projects = raw.get("projects")
    if not isinstance(projects, list):
        raise SystemExit(f"[blueprint-harness] invalid project manifest `{manifest_path}`: expected `projects` list")

    retired_release_ids = {
        release_branch_from_lean_ref(release) for release in retired_releases
    }
    changed = False
    updated_projects: list[object] = []
    for project in projects:
        if not isinstance(project, dict):
            updated_projects.append(project)
            continue
        source = project.get("source")
        in_repo_project = isinstance(source, dict) and source.get("kind") == "in_repo_project"
        targets = project.get("targets")
        if not isinstance(targets, list):
            if in_repo_project or retired_release_ids:
                raise SystemExit(
                    f"[blueprint-harness] invalid project manifest `{manifest_path}`: "
                    f"project `{project.get('id', '<unknown>')}` has no `targets` list"
                )
            updated_projects.append(project)
            continue

        if retired_release_ids:
            retained_targets = [
                target
                for target in targets
                if not (
                    isinstance(target, dict)
                    and isinstance(target.get("release"), str)
                    and release_branch_from_lean_ref(target["release"]) in retired_release_ids
                )
            ]
            if len(retained_targets) != len(targets):
                targets[:] = retained_targets
                changed = True

        if not in_repo_project:
            if retired_release_ids and not targets:
                changed = True
                continue
            updated_projects.append(project)
            continue

        matching_target = next(
            (
                target
                for target in targets
                if isinstance(target, dict)
                and release_branch_from_lean_ref(str(target.get("release", ""))) == release_id
            ),
            None,
        )
        if matching_target is None:
            matching_target = {"release": release_id}
            targets.append(matching_target)
            changed = True
        if rc is None:
            if "rc" in matching_target:
                matching_target.pop("rc")
                changed = True
        elif matching_target.get("rc") != rc:
            matching_target["rc"] = rc
            changed = True
        updated_projects.append(project)

    if changed:
        raw["projects"] = updated_projects
        write_json(manifest_path, raw)


def pull_request_template_with_backports(original: str, required_backports: tuple[str, ...]) -> str:
    lines = original.splitlines()
    backport_indices = [
        index for index, line in enumerate(lines) if PULL_REQUEST_TEMPLATE_BACKPORT_LINE_RE.fullmatch(line)
    ]
    marker_indices = [index for index, line in enumerate(lines) if line == PULL_REQUEST_TEMPLATE_BACKPORT_MARKER]
    if len(marker_indices) > 1 or (not marker_indices and not backport_indices):
        raise SystemExit(
            "[blueprint-harness] pull request template needs one managed backport marker "
            "or existing `Backport ...` lines"
        )
    insertion_index = marker_indices[0] + 1 if marker_indices else backport_indices[0]
    backport_index_set = set(backport_indices)
    retained = [line for index, line in enumerate(lines) if index not in backport_index_set]
    insertion_index -= sum(index < insertion_index for index in backport_indices)
    retained[insertion_index:insertion_index] = [f"Backport {branch}: pending" for branch in required_backports]
    return "\n".join(retained) + ("\n" if original.endswith("\n") else "")


def update_pull_request_template_backports(package_root: Path, required_backports: tuple[str, ...]) -> Path:
    template_path = package_root / ".github" / "PULL_REQUEST_TEMPLATE.md"
    if not template_path.exists():
        raise SystemExit(f"[blueprint-harness] missing pull request template: {template_path}")
    original = template_path.read_text(encoding="utf-8")
    updated = pull_request_template_with_backports(original, required_backports)
    if updated != original:
        template_path.write_text(updated, encoding="utf-8")
    return template_path


def command_retire_release_line(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    require_checkout_role(layout.package_root, required_role="default_dev", operation="retire-release-line")
    old_policy = load_branch_policy(layout.package_root)
    release_id = release_branch_from_lean_ref(args.release)
    if old_policy.version < 2:
        raise SystemExit("[blueprint-harness] retire-release-line requires version 2 branch policy")
    if release_id == old_policy.default_dev_branch:
        raise SystemExit(
            f"[blueprint-harness] cannot retire the active default development line `{release_id}`"
        )
    keep_release_target = bool(getattr(args, "keep_release_target", False))
    matching_targets = [target for target in old_policy.release_targets if target.release_id == release_id]

    retiring_required_backport = release_id in old_policy.required_backport_branches
    if retiring_required_backport:
        if release_id != old_policy.required_backport_branches[-1]:
            raise SystemExit(
                f"[blueprint-harness] `{release_id}` is not the oldest required maintenance line"
            )
        if len(matching_targets) != 1:
            raise SystemExit(f"[blueprint-harness] expected one release target for `{release_id}`")
        remaining_backports = old_policy.required_backport_branches[:-1]
    else:
        if not matching_targets:
            raise SystemExit(
                f"[blueprint-harness] `{release_id}` is not the oldest required maintenance line "
                "or a retained non-default release target"
            )
        if len(matching_targets) != 1:
            raise SystemExit(f"[blueprint-harness] expected one release target for `{release_id}`")
        if keep_release_target:
            raise SystemExit(
                f"[blueprint-harness] `{release_id}` is already outside required backports; "
                "omit `--keep-release-target` to remove its release target"
            )
        remaining_backports = old_policy.required_backport_branches

    manifest_path = resolve_manifest_path(None, layout.package_root)
    manifest_changed = False
    manifest: dict[str, object] | None = None
    if not keep_release_target:
        catalog = load_project_catalog_manifest(manifest_path)
        unmigrated = sorted(
            project.project_id
            for project in catalog.projects
            if project.git_checkout and project.target_for_release(release_id) is not None
        )
        if unmigrated:
            hint = (
                " (or pass `--keep-release-target` to stop requiring backports while keeping Pages targets)"
                if retiring_required_backport
                else ""
            )
            raise SystemExit(
                f"[blueprint-harness] migrate reference projects off `{release_id}` first{hint}: "
                + ", ".join(unmigrated)
            )
        try:
            manifest = load_json_object(manifest_path)
        except ValueError as err:
            raise SystemExit(f"[blueprint-harness] invalid project manifest: {err}") from err
        for project in manifest["projects"]:
            if project["source"]["kind"] == "in_repo_project":
                retained_targets = [
                    target for target in project["targets"] if target["release"] != release_id
                ]
                if not retained_targets:
                    raise SystemExit(
                        f"[blueprint-harness] project `{project['id']}` has no target after retiring `{release_id}`"
                    )
                if retained_targets != project["targets"]:
                    project["targets"] = retained_targets
                    manifest_changed = True

    template_path = layout.package_root / ".github" / "PULL_REQUEST_TEMPLATE.md"
    original_template: str | None = None
    updated_template: str | None = None
    if retiring_required_backport:
        if not template_path.exists():
            raise SystemExit(f"[blueprint-harness] missing pull request template: {template_path}")
        original_template = template_path.read_text(encoding="utf-8")
        updated_template = pull_request_template_with_backports(original_template, remaining_backports)

    release_targets = (
        old_policy.release_targets
        if keep_release_target
        else tuple(target for target in old_policy.release_targets if target.release_id != release_id)
    )
    new_policy = write_branch_policy(
        layout.package_root,
        default_dev_branch=old_policy.default_dev_branch,
        required_backport_branches=remaining_backports,
        release_targets=release_targets,
        version=old_policy.version,
    )
    if updated_template is not None and updated_template != original_template:
        template_path.write_text(updated_template, encoding="utf-8")
    if manifest_changed and manifest is not None:
        write_json(manifest_path, manifest)

    print(f"branch_policy={new_policy.source_path}")
    print(f"project_manifest={manifest_path}")
    print(f"pull_request_template={template_path}")
    print(f"retired_release={release_id}")
    print(f"default_dev_branch={new_policy.default_dev_branch}")
    print(f"required_backports={','.join(new_policy.required_backport_branches)}")
    if retiring_required_backport:
        print(
            "[blueprint-harness] next: python3 -m scripts.blueprint_harness prepare-pr "
            f"--release-line-retirement {release_id}"
        )
    elif new_policy.required_backport_branches:
        exempt_flags = " ".join(
            f"--exempt {branch}='release-target metadata cleanup'"
            for branch in new_policy.required_backport_branches
        )
        print(f"[blueprint-harness] next: python3 -m scripts.blueprint_harness prepare-pr {exempt_flags}")
    else:
        print("[blueprint-harness] next: python3 -m scripts.blueprint_harness prepare-pr")
    return 0


def upsert_release_target(
    targets: tuple[BranchPolicyReleaseTarget, ...],
    target: BranchPolicyReleaseTarget,
) -> tuple[BranchPolicyReleaseTarget, ...]:
    updated = list(targets)
    for index, candidate in enumerate(updated):
        if candidate.release_id == target.release_id:
            updated[index] = target
            return tuple(updated)
    updated.append(target)
    return tuple(updated)


def command_start_release_line(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    requested_lean_ref = normalize_lean_release_ref(args.toolchain)
    release_id = release_branch_from_lean_ref(requested_lean_ref)
    current_branch = current_branch_name(layout.package_root)
    if current_branch != release_id:
        raise SystemExit(
            f"[blueprint-harness] start-release-line must run from local branch `{release_id}`; "
            f"current branch is `{current_branch or '<detached>'}`"
        )

    requested_rc = release_candidate_name_or_none(requested_lean_ref)
    requested_verso_ref = (
        normalize_lean_release_ref(args.verso_ref)
        if args.verso_ref is not None
        else requested_lean_ref
    )
    requested_verso_slides_ref = (
        normalize_lean_release_ref(args.verso_slides_ref)
        if args.verso_slides_ref is not None
        else requested_lean_ref
    )
    if requested_rc is not None:
        for dependency_name, dependency_ref in (
            ("verso", requested_verso_ref),
            ("verso-slides", requested_verso_slides_ref),
        ):
            if release_branch_from_lean_ref(dependency_ref) != release_id:
                raise SystemExit(
                    f"[blueprint-harness] release candidate `{requested_lean_ref}` expects a matching "
                    f"`{dependency_name}` release line; got `{dependency_ref}`"
                )

    old_policy = load_branch_policy(layout.package_root)
    inherited_backports = tuple(
        branch
        for branch in dedupe_release_branches(
            [old_policy.default_dev_branch, *old_policy.required_backport_branches]
        )
        if branch != release_id
    )
    keep_maintenance = args.keep_maintenance
    if keep_maintenance is None:
        keep_maintenance = len(inherited_backports)
    if keep_maintenance < 0 or keep_maintenance > len(inherited_backports):
        raise SystemExit(
            "[blueprint-harness] `--keep-maintenance` must be between 0 and the inherited maintenance count"
        )
    required_backports = inherited_backports[:keep_maintenance]
    retired_releases = inherited_backports[keep_maintenance:]
    keep_release_targets = bool(getattr(args, "keep_release_targets", False))
    removed_target_releases = () if keep_release_targets else retired_releases

    result = bump_toolchain_checkout(
        layout.package_root,
        args.toolchain,
        verso_ref=args.verso_ref,
        verso_slides_ref=args.verso_slides_ref,
        subverso_ref=getattr(args, "subverso_ref", None),
        proofwidgets_ref=getattr(args, "proofwidgets_ref", None),
        lean_vir_ref=getattr(args, "lean_vir_ref", None),
        verso_cast_ref=getattr(args, "verso_cast_ref", None),
        rosetta_ref=getattr(args, "rosetta_ref", None),
        validate=not args.skip_validation,
    )
    release_toolchain = release_branch_from_lean_ref(result.lean_ref)
    release_verso_ref = release_branch_from_lean_ref(result.verso_ref)
    rc = release_candidate_name_or_none(result.lean_ref)

    retired_release_set = set(removed_target_releases)
    retained_release_targets = tuple(
        target
        for target in old_policy.release_targets
        if target.release_id not in retired_release_set
    )
    release_targets = upsert_release_target(
        retained_release_targets,
        BranchPolicyReleaseTarget(
            release_id=release_id,
            release_toolchain=release_toolchain,
            release_verso_ref=release_verso_ref,
            branch=release_id,
            deploy_pages=args.deploy_pages,
        ),
    )
    new_policy = write_branch_policy(
        layout.package_root,
        default_dev_branch=release_id,
        required_backport_branches=required_backports,
        release_targets=release_targets,
        version=max(old_policy.version, 2),
    )
    pull_request_template_path = update_pull_request_template_backports(
        layout.package_root,
        new_policy.required_backport_branches,
    )
    manifest_path = resolve_manifest_path(None, layout.package_root)
    update_release_line_project_manifest(
        manifest_path,
        release_id=release_id,
        rc=rc,
        retired_releases=removed_target_releases,
    )

    print(f"package_root={layout.package_root}")
    print(f"release_branch={release_id}")
    print(f"toolchain_ref={result.lean_ref}")
    print(f"verso_ref={result.verso_ref}")
    print(f"verso_slides_ref={result.verso_slides_ref}")
    if getattr(result, "subverso_ref", None) is not None:
        print(f"subverso_ref={result.subverso_ref}")
    if getattr(result, "proofwidgets_ref", None) is not None:
        print(f"proofwidgets_ref={result.proofwidgets_ref}")
    if getattr(result, "lean_vir_ref", None) is not None:
        print(f"lean_vir_ref={result.lean_vir_ref}")
    if getattr(result, "verso_cast_ref", None) is not None:
        print(f"verso_cast_ref={result.verso_cast_ref}")
    if getattr(result, "rosetta_ref", None) is not None:
        print(f"rosetta_ref={result.rosetta_ref}")
    print(f"rc={rc or ''}")
    print(f"branch_policy={new_policy.source_path}")
    print(f"pull_request_template={pull_request_template_path}")
    print(f"default_dev_branch={new_policy.default_dev_branch}")
    print(f"required_backports={','.join(new_policy.required_backport_branches)}")
    print(f"retired_releases={','.join(retired_releases)}")
    print(f"project_manifest={manifest_path}")
    print(f"deploy_pages={str(args.deploy_pages).lower()}")
    if new_policy.required_backport_branches:
        prev_default = new_policy.required_backport_branches[0]
        print("[blueprint-harness] next: commit this branch-start change, ensure the GitHub backport label exists:")
        print(
            f'gh label create backport-{prev_default} --description "Required backport to the {prev_default} release line" --color 0366D6'
        )
    else:
        print("[blueprint-harness] next: commit this branch-start change.")
    print("[blueprint-harness] then update retained maintenance branches with:")
    print(f"python3 -m scripts.blueprint_harness set-default-dev-branch {result.lean_ref}")
    return 0


def command_set_default_dev_branch(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    old_policy = load_branch_policy(layout.package_root)
    requested_lean_ref = normalize_lean_release_ref(args.lean_ref)
    new_default_branch = release_branch_from_lean_ref(requested_lean_ref)
    rc = release_candidate_name_or_none(requested_lean_ref)
    release_targets = old_policy.release_targets
    release_target_added = False
    if old_policy.version >= 2 and all(
        target.release_id != new_default_branch for target in release_targets
    ):
        release_targets = upsert_release_target(
            release_targets,
            BranchPolicyReleaseTarget(
                release_id=new_default_branch,
                release_toolchain=new_default_branch,
                release_verso_ref=new_default_branch,
                branch=new_default_branch,
                deploy_pages=False,
            ),
        )
        release_target_added = True
    new_policy = write_branch_policy(
        layout.package_root,
        default_dev_branch=new_default_branch,
        required_backport_branches=old_policy.required_backport_branches,
        release_targets=release_targets,
        version=old_policy.version,
    )
    manifest_path = resolve_manifest_path(None, layout.package_root)
    if manifest_path.exists():
        update_release_line_project_manifest(
            manifest_path,
            release_id=new_default_branch,
            rc=rc,
        )
    print(f"branch_policy={new_policy.source_path}")
    print(f"default_dev_branch={new_policy.default_dev_branch}")
    print(f"rc={rc or ''}")
    print(f"release_target_added={str(release_target_added).lower()}")
    print(f"required_backports={','.join(new_policy.required_backport_branches)}")
    print(f"project_manifest={manifest_path}")
    print(f"active_release_branch={active_release_branch(layout.package_root)}")
    print(f"checkout_role={checkout_branch_role(layout.package_root)}")
    return 0


def existing_git_tags(repo_root: Path) -> tuple[str, ...]:
    proc = subprocess.run(
        ["git", "tag", "--list"],
        cwd=repo_root,
        check=True,
        text=True,
        capture_output=True,
    )
    return tuple(sorted(line.strip() for line in proc.stdout.splitlines() if line.strip()))


def suggest_release_tag(toolchain_ref: str, existing_tags: tuple[str, ...] | list[str]) -> str:
    base_tag = clean_lean_ref(toolchain_ref)
    if not RELEASE_TAG_RE.fullmatch(base_tag):
        raise SystemExit(
            f"[blueprint-harness] toolchain ref `{base_tag}` does not match release tag syntax (`vX.Y.Z` or `vX.Y.Z-rcN`)"
        )
    existing = set(existing_tags)
    if base_tag not in existing:
        return base_tag
    prefix = f"{base_tag}-bp."
    highest = 0
    for tag in existing:
        if tag.startswith(prefix):
            suffix = tag[len(prefix) :]
            if suffix.isdigit():
                highest = max(highest, int(suffix))
    return f"{prefix}{highest + 1}"


def validate_release_tag(tag: str, *, toolchain_ref: str) -> str:
    cleaned = tag.strip()
    base_tag = clean_lean_ref(toolchain_ref)
    if not RELEASE_TAG_RE.fullmatch(cleaned):
        raise SystemExit(
            f"[blueprint-harness] invalid release tag `{cleaned}`; expected `{base_tag}` or `{base_tag}-bp.<N>`"
        )
    if cleaned != base_tag and not cleaned.startswith(f"{base_tag}-bp."):
        raise SystemExit(
            f"[blueprint-harness] release tag `{cleaned}` does not match lean-toolchain `{base_tag}` "
            f"(expected `{base_tag}` or `{base_tag}-bp.<N>`)"
        )
    return cleaned


def command_release_tag(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    toolchain_ref = clean_lean_ref((layout.package_root / "lean-toolchain").read_text(encoding="utf-8"))
    release_branch = active_release_branch(layout.package_root)
    tags = existing_git_tags(layout.package_root)
    matching_tags = tuple(
        tag for tag in tags if tag == toolchain_ref or tag.startswith(f"{toolchain_ref}-bp.")
    )
    tag = (
        validate_release_tag(args.tag, toolchain_ref=toolchain_ref)
        if args.tag is not None
        else suggest_release_tag(toolchain_ref, tags)
    )
    if tag in set(tags):
        raise SystemExit(f"[blueprint-harness] release tag `{tag}` already exists")

    target_ref = args.ref or "HEAD"
    target_oid = ref_oid(layout.package_root, target_ref)
    if target_oid is None:
        raise SystemExit(f"[blueprint-harness] could not resolve target ref `{target_ref}`")

    if args.check_mathlib_pins:
        try:
            report = check_pin_alignment(
                package_root=layout.package_root,
                mathlib_manifest_path=args.mathlib_manifest,
            )
        except MathlibManifestNotFoundError as exc:
            if not args.allow_missing_mathlib_ref:
                raise SystemExit(f"[blueprint-harness] {exc}") from exc
            print(f"[blueprint-harness] mathlib pin check skipped: {exc}")
        except (OSError, RuntimeError, ValueError, json.JSONDecodeError) as exc:
            raise SystemExit(f"[blueprint-harness] mathlib pin check failed: {exc}") from exc
        else:
            print(format_mathlib_alignment_report(report, strict_inherited=args.strict_inherited))
            if not report.ok(strict_inherited=args.strict_inherited):
                raise SystemExit("[blueprint-harness] refusing to tag while direct Mathlib pins are skewed")

    message = args.message or f"Verso Blueprint release {tag} (Lean {toolchain_ref})"
    created = False
    if args.create:
        if not args.allow_dirty and not worktree_is_clean(layout.package_root):
            raise SystemExit(
                "[blueprint-harness] refusing to create a release tag from a dirty checkout; "
                "commit or stash changes first (or pass `--allow-dirty`)"
            )
        run(["git", "tag", "-a", tag, "-m", message, target_oid], cwd=layout.package_root)
        created = True

    print(f"toolchain_ref={toolchain_ref}")
    print(f"release_branch={release_branch}")
    print(f"target_ref={target_ref}")
    print(f"target_oid={target_oid}")
    print(f"existing_toolchain_tags={','.join(matching_tags)}")
    print(f"tag={tag}")
    print(f"message={message}")
    print(f"created={str(created).lower()}")
    if not created:
        print(f'create_command=git tag -a {tag} -m "{message}" {target_oid}')
    print(f"push_command=git push origin {tag}")
    return 0


def print_branch_policy_status(layout) -> RefSyncStatus:
    release_branch = active_release_branch(layout.package_root)
    status = release_sync_status(layout.package_root)
    print(f"current_branch={current_branch_name(layout.package_root) or ''}")
    print(f"branch_policy={branch_policy_path(layout.package_root)}")
    print(f"default_dev_branch={default_dev_branch(layout.package_root)}")
    print(f"active_release_branch={release_branch}")
    print(f"checkout_role={checkout_branch_role(layout.package_root)}")
    print(f"backport_only={bool_or_blank(checkout_is_backport_only(layout.package_root))}")
    print(f"release_tracking_ref={status.local_ref}")
    print(f"preferred_release_ref={status.upstream_ref}")
    print(f"release_oid={status.local_oid or ''}")
    print(f"{status.upstream_ref}_oid={status.upstream_oid or ''}")
    print(f"relationship={status.relationship}")
    return status


def command_create_worktree(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    worktree_name = normalize_worktree_name(args.name)
    destination = worktree_path(layout.repo_root, worktree_name)
    branch = args.branch or default_branch_name(worktree_name)
    base_ref = resolve_create_worktree_base(layout, args.base)
    skip_sync, skip_reference_sync = create_worktree_sync_policy(args)

    if destination.exists():
        raise SystemExit(f"[blueprint-harness] worktree path already exists: {destination}")

    destination.parent.mkdir(parents=True, exist_ok=True)
    if branch_exists(layout.repo_root, branch):
        command = ["git", "worktree", "add", str(destination), branch]
    else:
        command = ["git", "worktree", "add", "-b", branch, str(destination), base_ref]
    run(command, cwd=layout.repo_root)

    new_layout = detect_harness_layout(destination)
    if not skip_sync:
        sync_root_worktree_lake(new_layout)
    if not skip_reference_sync:
        manifest_path = resolve_manifest_path(None, new_layout.package_root)
        try:
            catalog = load_project_catalog_manifest(manifest_path)
            _release_target, projects = resolve_release_projects(catalog, None, new_layout.package_root, None)
        except (FileNotFoundError, ValueError) as err:
            raise SystemExit(f"[blueprint-harness] {err}") from err
        sync_reference_blueprints(new_layout, projects, warm_build=False, prepare_local_checkout=True)
    if any(value is not None for value in (args.owner, args.priority, args.summary, args.status, args.scope)) or args.lock:
        update_worktree_record(
            layout.repo_root,
            worktree_name,
            owner=args.owner,
            locked=True if args.lock else None,
            priority=normalize_priority(args.priority),
            summary=args.summary,
            status=args.status,
            write_scope=args.scope,
        )

    print(f"[blueprint-harness] worktree path: {destination}")
    print(f"[blueprint-harness] branch: {branch}")
    print(f"[blueprint-harness] base ref: {base_ref}")
    print(f"[blueprint-harness] artifact root: {new_layout.artifact_root}")
    return 0


def command_release_status(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    release_branch = active_release_branch(layout.package_root)
    status = print_branch_policy_status(layout)
    if args.require_sync and status.relationship != "in_sync":
        print(
            f"[blueprint-harness] local `{release_branch}` is {status.relationship} relative to `{status.upstream_ref}`",
            file=sys.stderr,
        )
        return 1
    return 0


def parse_prepare_backports_exemptions(values: list[str] | None) -> dict[str, str]:
    exemptions: dict[str, str] = {}
    for value in values or []:
        branch, separator, reason = value.partition("=")
        branch = branch.strip()
        reason = reason.strip()
        if not separator or not branch or not reason:
            raise SystemExit(
                "[blueprint-harness] expected `--exempt <branch>=<reason>` with both a branch and a reason"
            )
        exemptions[branch] = reason
    return exemptions


def backport_plan_lines(
    required_backports: tuple[str, ...],
    exemptions: dict[str, str],
    *,
    release_line_bootstrap: bool = False,
) -> list[str]:
    lines: list[str] = []
    for branch in required_backports:
        if release_line_bootstrap:
            lines.append(f"Backport {branch}: {RELEASE_LINE_BOOTSTRAP_STATUS}")
        elif branch in exemptions:
            lines.append(f"Backport {branch}: exempt: {exemptions[branch]}")
        else:
            lines.append(f"Backport {branch}: pending")
    return lines


def print_public_pr_message_scaffold(
    *,
    base_branch: str,
    source_branch: str,
    title: str,
    backport_lines: list[str],
    summary: str | None,
    changes: list[str] | None,
    single_source_reasons: list[str] | None = None,
    raised_caps: list[str] | None = None,
    single_source: str | None = None,
) -> None:
    reasons = single_source_reasons or []
    paired_backports_required = any(
        ": exempt:" not in line
        and not line.endswith(f": {RELEASE_LINE_BOOTSTRAP_STATUS}")
        and not line.endswith(f": {RELEASE_LINE_RETIREMENT_STATUS}")
        for line in backport_lines
    )
    print(f"repository={PUBLIC_REPOSITORY}")
    print(f"base={base_branch}")
    print(f"head={source_branch}")
    print("draft=true")
    if paired_backports_required:
        print("recommended_merge_method=merge")
    else:
        print("recommended_merge_method=squash")
    print(f"pr_title={title}")
    print()
    print("## Submission")
    print(f"- Push `{source_branch}` to a branch visible to `{PUBLIC_REPOSITORY}`.")
    print(f"- Open a draft PR against `{PUBLIC_REPOSITORY}:{base_branch}` using the title and body below.")
    if paired_backports_required:
        print("- Use a merge commit when landing so paired backports can cherry-pick commits that remain in default-dev history.")
    print("- Keep local worktree and write-scope notes out of the public body unless they materially help review.")
    print()
    print("## PR Submission Guardrails")
    print("- Use the PR title and body below as the public PR metadata; do not hand-roll a replacement from local notes.")
    print("- Follow Lean upstream title style: `<type>: <subject>`, without type scopes such as `feat(entry): ...`.")
    print("- Do not add generator or tool prefixes such as `[codex]` to the public PR title.")
    print("- Do not add routine validation transcripts to the PR body; CI is the default validation record.")
    if "generated-data" in reasons:
        print(
            "- This PR changes generated data; confirm one stored form per fact and update "
            "Workflow Sources Of Truth in doc/DESIGN_RATIONALE.md if an owning phase, "
            "record family, or deliberate projection changed."
        )
    if "size-cap" in reasons:
        cap_list = ", ".join(raised_caps or ())
        cap_suffix = f" ({cap_list})" if cap_list else ""
        print(
            f"- This PR raises VIR size cap(s){cap_suffix}; state what was checked and why "
            "the growth is not a second copy."
        )
    if any(": exempt:" in line for line in backport_lines):
        print("- Use backport exemptions only for documentation and repository metadata changes; CI checks the PR file list.")
    if any(line.endswith(f": {RELEASE_LINE_BOOTSTRAP_STATUS}") for line in backport_lines):
        print("- CI verifies this is a real release-line bootstrap by comparing the base and head release policy.")
    if any(line.endswith(f": {RELEASE_LINE_RETIREMENT_STATUS}") for line in backport_lines):
        print("- CI verifies the retired line and unchanged default release against the base policy.")
    print()
    print("## PR Title")
    print(title)
    print()
    print("## PR Body")
    print(
        summary
        or "This PR <short summary of the problem solved and useful outcome>."
    )
    if changes:
        print()
        for item in changes:
            print(f"- {item}")
    if single_source is not None or reasons:
        print()
        print(
            "Single source: "
            + (
                single_source.strip()
                if single_source is not None and single_source.strip()
                else "<one-line check confirming one stored form per fact and why any cap growth is not a second copy>."
            )
        )
    if backport_lines:
        print()
        for line in backport_lines:
            print(line)


def release_marker(release_ref: str) -> str:
    normalized = normalize_lean_release_ref(release_ref)
    match = re.match(r"^v(\d+)\.(\d+)", normalized)
    if match is not None:
        return f"v{match.group(1)}{match.group(2)}"
    return "v" + re.sub(r"[^A-Za-z0-9]+", "", normalized.removeprefix("v"))


def backport_label_for_release(release_ref: str) -> str:
    normalized = normalize_lean_release_ref(release_ref)
    label_fragment = re.sub(r"[^A-Za-z0-9._-]+", "-", normalized).strip("-").lower()
    return f"backport-{label_fragment or 'release'}"


def slugify_backport_fragment(text: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]+", "-", text.strip())
    cleaned = re.sub(r"-{2,}", "-", cleaned).strip("-")
    return cleaned or "change"


def default_backport_branch_name(source_branch: str, release_ref: str) -> str:
    marker = release_marker(release_ref)
    if "/" in source_branch:
        prefix, slug = source_branch.split("/", 1)
        return f"{prefix}/backport-{marker}-{slugify_backport_fragment(slug)}"
    return f"backport-{marker}-{slugify_backport_fragment(source_branch)}"


def default_backport_worktree_name(source_branch: str, release_ref: str) -> str:
    branch_name = default_backport_branch_name(source_branch, release_ref)
    return branch_name.split("/", 1)[1] if "/" in branch_name else branch_name


def prepare_backport_targets(layout, args: argparse.Namespace) -> tuple[str, ...]:
    policy = load_branch_policy(layout.package_root)
    if args.all_required:
        if args.release is not None:
            raise SystemExit("[blueprint-harness] pass either one <release> or `--all-required`, not both")
        return policy.required_backport_branches
    if args.release is None:
        raise SystemExit("[blueprint-harness] expected one <release> or `--all-required`")
    return (normalize_lean_release_ref(args.release),)


def print_prepare_backport_pr_scaffold(
    *,
    default_dev: str,
    backport_release: str,
    source_branch: str,
    main_pr: int,
    main_title: str,
    source_commits: list[str],
) -> None:
    paired_branch = default_backport_branch_name(source_branch, backport_release)
    paired_worktree = default_backport_worktree_name(source_branch, backport_release)
    paired_title = f"[backport {backport_release}] {main_title}"
    paired_label = backport_label_for_release(backport_release)

    print("## Local Backport Plan")
    print()
    print(f"repository={PUBLIC_REPOSITORY}")
    print(f"default_dev_branch={default_dev}")
    print(f"backport_release={backport_release}")
    print(f"source_branch={source_branch}")
    print(f"paired_worktree={paired_worktree}")
    print(f"paired_branch={paired_branch}")
    print(f"paired_title={paired_title}")
    print(f"paired_label={paired_label}")
    print(f"source_commits={','.join(source_commits)}")
    print(f"base_ref=origin/{backport_release}")
    print()
    print("### Batch Apply")
    print(
        f"- Create the linked worktree on `origin/{backport_release}` and attach it to `{paired_branch}`."
    )
    if source_commits:
        print(f"- Cherry-pick the default-development series with `git cherry-pick -x {' '.join(source_commits)}`.")
    else:
        print("- No source commits were detected beyond the default-development base.")
    print("- Let the agent resolve any cherry-pick conflicts in the backport worktree.")
    print("- Run validation on the backport branch before opening the paired PR.")
    print()
    print("## PR Submission Guardrails")
    print("- Use the PR title and body below as the public backport PR metadata.")
    print("- Keep the title after the backport prefix in Lean upstream style: `<type>: <subject>`, without type scopes.")
    print(f"- Apply the release label `{paired_label}` to the paired backport PR.")
    print("- Keep review-facing discussion on the default-development PR unless this backport diverges.")
    print("- Do not add routine validation transcripts to the backport PR body; CI is the default validation record.")
    print()
    print("## PR Title")
    print(paired_title)
    print()
    print("## PR Body")
    print("## Summary")
    print(f"Backport #{main_pr} to `{backport_release}`.")
    print()
    print("## Primary Review")
    print(f"- Primary review: #{main_pr}")
    print(f"- Keep review comments on #{main_pr} unless this backport diverges materially.")
    print()
    print("## Scope")
    print(f"- Backport the already-reviewed default-development change onto `{backport_release}`.")
    print("- Keep this PR limited to release-line-specific conflict resolution.")
    print("- Preserve one-to-one commit provenance with `cherry-pick -x`.")
    print()
    print("## Backport Delta")
    print("- No intentional release-specific changes.")
    print("- If conflict resolution requires deviations from the default-development PR, describe them here.")


def command_prepare_backports(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    policy = load_branch_policy(layout.package_root)
    exemptions = parse_prepare_backports_exemptions(args.exempt)
    unknown = sorted(branch for branch in exemptions if branch not in policy.required_backport_branches)
    if unknown:
        raise SystemExit(
            "[blueprint-harness] unknown required backport branch(es): "
            + ", ".join(unknown)
            + ". Update `branch-policy.json` or remove the extra `--exempt` entries."
        )

    print(f"default_dev_branch={policy.default_dev_branch}")
    print(f"required_backports={','.join(policy.required_backport_branches)}")
    if not policy.required_backport_branches:
        print("[blueprint-harness] no required backports are configured for this checkout")
        return 0

    print()
    for line in backport_plan_lines(policy.required_backport_branches, exemptions):
        print(line)
    print()
    print("[blueprint-harness] paste these lines into the default-dev PR body while it is draft")
    print("[blueprint-harness] replace each `pending` entry with `#<pr>` or `exempt: <reason>` before ready for review")
    return 0


def command_prepare_pr(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    require_checkout_role(layout.package_root, required_role="default_dev", operation="prepare-pr")
    policy = load_branch_policy(layout.package_root)
    exemptions = parse_prepare_backports_exemptions(args.exempt)
    release_line_bootstrap = bool(getattr(args, "release_line_bootstrap", False))
    retired_release = getattr(args, "release_line_retirement", None)
    if release_line_bootstrap and exemptions:
        raise SystemExit("[blueprint-harness] `--release-line-bootstrap` cannot be combined with `--exempt`")
    if retired_release is not None:
        retired_release = release_branch_from_lean_ref(retired_release)
        if release_line_bootstrap or exemptions:
            raise SystemExit(
                "[blueprint-harness] `--release-line-retirement` cannot be combined with "
                "`--release-line-bootstrap` or `--exempt`"
            )
        if retired_release in policy.required_backport_branches:
            raise SystemExit(
                f"[blueprint-harness] `{retired_release}` is still a required backport; "
                "run `retire-release-line` first"
            )
    unknown = sorted(branch for branch in exemptions if branch not in policy.required_backport_branches)
    if unknown:
        raise SystemExit(
            "[blueprint-harness] unknown required backport branch(es): "
            + ", ".join(unknown)
            + ". Update `branch-policy.json` or remove the extra `--exempt` entries."
        )

    source_branch = args.source_branch or current_branch_name(layout.package_root)
    if not source_branch:
        raise SystemExit("[blueprint-harness] unable to determine a source branch; pass `--source-branch` explicitly")
    changed_files_list: list[str] | None = None
    diff_base: str | None = None
    if exemptions:
        changed_files_list = source_changed_files(layout.package_root, source_branch)
        violations = backport_exemption_violations(changed_files_list)
        if violations:
            raise SystemExit(
                "[blueprint-harness] backport exemptions are limited to documentation and repository metadata; "
                "paired backports are required for: " + ", ".join(violations)
            )
    if release_line_bootstrap:
        if policy.required_backport_branches:
            bootstrap_branches = policy.required_backport_branches
        else:
            base_policy = load_bootstrap_base_policy(layout.package_root, policy, source_branch)
            if base_policy is None:
                raise SystemExit(
                    "[blueprint-harness] release-line bootstrap PRs require the previous default branch "
                    "from the base branch policy"
                )
            bootstrap_branches = (base_policy.default_dev_branch,)
        diff_base = bootstrap_diff_base_ref(layout.package_root, bootstrap_branches[0])
        changed_files_list = (
            source_changed_files(layout.package_root, source_branch, base_ref=diff_base)
            if diff_base is not None
            else source_changed_files(layout.package_root, source_branch)
        )
        changed_files = set(changed_files_list)
        missing = sorted({"branch-policy.json", "lean-toolchain"} - changed_files)
        if missing:
            raise SystemExit(
                "[blueprint-harness] release-line bootstrap PRs must change both release identity files; missing: "
                + ", ".join(missing)
            )
    else:
        bootstrap_branches = policy.required_backport_branches
    if retired_release is not None:
        changed_files_list = source_changed_files(layout.package_root, source_branch)
        changed_files = {path.removeprefix("./") for path in changed_files_list}
        if "branch-policy.json" not in changed_files:
            raise SystemExit("[blueprint-harness] release-line retirement PRs must change branch-policy.json")
        unexpected_files = sorted(changed_files - RELEASE_LINE_RETIREMENT_ALLOWED_FILES)
        if unexpected_files:
            raise SystemExit(
                "[blueprint-harness] release-line retirement PRs may only change "
                "branch-policy.json, .github/PULL_REQUEST_TEMPLATE.md, and tests/harness/projects.json; "
                "unexpected: " + ", ".join(unexpected_files)
            )

    if changed_files_list is None and layout.package_root.exists():
        try:
            changed_files_list = source_changed_files(layout.package_root, source_branch)
        except (subprocess.CalledProcessError, SystemExit):
            changed_files_list = []
    effective_changed_files = changed_files_list or []
    raised_caps = (
        detect_raised_vir_size_caps(layout.package_root, source_branch, base_ref=diff_base)
        if VIR_SIZE_CAP_TEST_PATH in {p.removeprefix("./") for p in effective_changed_files}
        else []
    )
    single_source_reasons = single_source_prompt_reasons(effective_changed_files, raised_caps)

    title = validate_public_pr_title(args.title or current_commit_subject(layout.package_root))
    pull_request_base = (
        bootstrap_branches[0]
        if release_line_bootstrap
        else policy.default_dev_branch
    )
    print_public_pr_message_scaffold(
        base_branch=pull_request_base,
        source_branch=source_branch,
        title=title,
        backport_lines=(
            [f"Backport {retired_release}: {RELEASE_LINE_RETIREMENT_STATUS}"]
            if retired_release is not None
            else backport_plan_lines(
                bootstrap_branches,
                exemptions,
                release_line_bootstrap=release_line_bootstrap,
            )
        ),
        summary=args.summary,
        changes=args.change,
        single_source_reasons=single_source_reasons,
        raised_caps=raised_caps,
        single_source=getattr(args, "single_source", None),
    )
    return 0


def command_prepare_backport_pr(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    require_checkout_role(layout.package_root, required_role="default_dev", operation="prepare-backport-pr")
    targets = prepare_backport_targets(layout, args)
    main_title = resolve_main_pr_title(layout.package_root, args)
    source_branch, source_commits = resolve_backport_source(layout.package_root, args)
    default_dev = default_dev_branch(layout.package_root)

    for index, backport_release in enumerate(targets):
        if index:
            print("\n---\n")
        print_prepare_backport_pr_scaffold(
            default_dev=default_dev,
            backport_release=backport_release,
            source_branch=source_branch,
            main_pr=args.main_pr,
            main_title=main_title,
            source_commits=source_commits,
        )
    return 0


def command_require_branch_role(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    print_branch_policy_status(layout)
    actual_role = checkout_branch_role(layout.package_root)
    if actual_role == args.role:
        return 0

    active_branch = active_release_branch(layout.package_root)
    default_branch = default_dev_branch(layout.package_root)
    if args.role == "default_dev":
        print(
            f"[blueprint-harness] checkout `{active_branch}` is backport-only; "
            f"default development branch is `{default_branch}`",
            file=sys.stderr,
        )
    else:
        print(
            f"[blueprint-harness] checkout `{active_branch}` is the default development branch; "
            "a backport-only branch is required for this operation",
            file=sys.stderr,
        )
    return 1


def cleanup_source_branch(layout, branch: str, *, delete_remote: bool) -> None:
    worktrees = [worktree for worktree in branch_worktrees(layout.repo_root, branch) if not worktree.root_checkout]
    if len(worktrees) > 1:
        names = ", ".join(sorted(worktree.name for worktree in worktrees))
        raise SystemExit(
            f"[blueprint-harness] branch `{branch}` is checked out in multiple linked worktrees: {names}; "
            "clean them up manually."
        )
    if worktrees:
        worktree = worktrees[0]
        if not worktree_is_clean(worktree.path):
            raise SystemExit(
                f"[blueprint-harness] linked worktree `{worktree.name}` for branch `{branch}` has local modifications"
            )
        run(["git", "worktree", "remove", str(worktree.path)], cwd=layout.repo_root)
        print(f"[blueprint-harness] removed worktree `{worktree.name}`")

    if local_branch_ref(layout.repo_root, branch) is not None:
        run(["git", "branch", "-d", branch], cwd=layout.repo_root)
        print(f"[blueprint-harness] deleted local branch `{branch}`")

    if delete_remote and origin_branch_exists(layout.repo_root, branch):
        run(["git", "push", "origin", "--delete", branch], cwd=layout.repo_root)
        print(f"[blueprint-harness] deleted remote branch `{branch}`")


def command_land_release(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    release_branch = active_release_branch(layout.package_root)
    if layout.in_linked_worktree:
        raise SystemExit("[blueprint-harness] run `land-release` from the root checkout, not from a linked worktree")
    status = release_sync_status(layout.repo_root)
    tracking_ref = status.local_ref
    if current_branch_name(layout.repo_root) != tracking_ref:
        raise SystemExit(f"[blueprint-harness] root checkout must be on `{tracking_ref}` before landing changes")
    if not worktree_is_clean(layout.package_root):
        raise SystemExit("[blueprint-harness] root checkout has local modifications; commit or stash them first")

    if status.relationship != "in_sync":
        raise SystemExit(
            f"[blueprint-harness] local `{tracking_ref}` is {status.relationship} relative to `{status.upstream_ref}`; "
            f"sync `{tracking_ref}` before landing additional changes"
        )

    source_ref = args.source
    if ref_oid(layout.repo_root, source_ref) is None:
        raise SystemExit(f"[blueprint-harness] unknown source ref `{source_ref}`")
    if source_ref in {tracking_ref, status.upstream_ref}:
        raise SystemExit(f"[blueprint-harness] source ref must not be `{tracking_ref}` itself")
    if not is_ancestor(layout.repo_root, tracking_ref, source_ref):
        raise SystemExit(
            f"[blueprint-harness] source ref `{source_ref}` is not a fast-forward descendant of local `{tracking_ref}`; "
            "rebase or merge it first"
        )

    run(["git", "merge", "--ff-only", source_ref], cwd=layout.repo_root)
    print(f"[blueprint-harness] landed `{source_ref}` onto local `{tracking_ref}`")

    if preferred_release_ref(layout.repo_root) == f"origin/{tracking_ref}" and not args.no_push:
        run(["git", "push", "origin", tracking_ref], cwd=layout.repo_root)
        print(f"[blueprint-harness] pushed `{tracking_ref}` to origin")

    if args.cleanup:
        cleanup_branch = None
        if local_branch_ref(layout.repo_root, source_ref) is not None:
            cleanup_branch = source_ref
        elif source_ref.startswith("origin/"):
            cleanup_branch = source_ref.removeprefix("origin/")

        if cleanup_branch is None:
            print(
                "[blueprint-harness] cleanup skipped: source ref is not a branch name tracked locally or under origin"
            )
        elif cleanup_branch == tracking_ref:
            print(f"[blueprint-harness] cleanup skipped: refusing to clean up `{tracking_ref}`")
        else:
            cleanup_source_branch(layout, cleanup_branch, delete_remote=not args.keep_remote)

    return 0


def command_paths(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    manifest_path = resolve_manifest_path(None, layout.package_root)
    catalog = load_project_catalog_manifest(manifest_path)
    release_target = resolve_release_target(catalog, None, layout.package_root)
    if args.all_projects:
        projects = list(catalog.projects)
    else:
        projects = resolve_projects_for_release(catalog, release_target.release_id, None)
    release_branch = active_release_branch(layout.package_root)
    print(f"package_root={layout.package_root}")
    print(f"repo_root={layout.repo_root}")
    print(f"worktree_name={layout.worktree_name or ''}")
    print(f"artifact_root={layout.artifact_root}")
    print(f"project_manifest={manifest_path}")
    print(f"selected_release_target={release_target.release_id}")
    print(f"project_path_scope={'all' if args.all_projects else 'selected_release'}")
    print("local_override_strategy=ephemeral_lakefile_rewrite")
    print(f"active_release_branch={release_branch}")
    print(f"preferred_release_ref={preferred_release_ref(layout.package_root)}")
    print(f"root_lake={layout.repo_root / '.lake'}")
    print(f"reference_output_root={layout.reference_output_root}")
    print(f"test_blueprint_output_root={layout.test_blueprint_output_root}")
    print(f"preview_runtime_showcase_test_site={canonical_test_blueprint_site_dir('preview_runtime_showcase', Path(__file__))}")
    print(f"reference_source_cache_root={layout.reference_source_cache_root}")
    print(f"reference_dependency_cache_root={layout.reference_dependency_cache_root}")
    print(f"reference_checkout_root={layout.reference_project_checkout_root}")
    print(f"reference_edit_root={layout.reference_project_edit_root}")
    for project in projects:
        canonical_site = canonical_reference_project_site_dir(project.project_id, Path(__file__))
        print(f"{project.project_id}_site={canonical_site}")
    return 0


def command_worktree_prune_candidates(_: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    candidates = merged_clean_worktree_candidates(layout.repo_root, layout.package_root)
    if not candidates:
        print("[blueprint-harness] worktree prune candidates: none")
        return 0
    for name, path, branch in candidates:
        print(f"{name}\tbranch={branch}\tpath={path}")
    return 0


def command_lake_cache_gc(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    stats = gc_lake_artifact_cache(
        layout.lake_artifact_cache_root,
        max_age_hours=args.max_age_hours,
        artifact_grace_hours=args.artifact_grace_hours,
        dry_run=args.dry_run,
    )
    prefix = "[blueprint-harness] lake-cache-gc (dry-run):" if stats.dry_run else "[blueprint-harness] lake-cache-gc:"
    if stats.toolchains_scanned == 0:
        print(f"{prefix} no toolchain caches found under {layout.lake_artifact_cache_root}")
        return 0
    verb = "would remove" if stats.dry_run else "removed"
    print(
        f"{prefix} scanned {stats.toolchains_scanned} toolchain cache(s); "
        f"kept {stats.kept_outputs} outputs / {stats.kept_artifacts} artifacts ({format_mib_or_gib(stats.kept_bytes)}); "
        f"{verb} {stats.removed_outputs} outputs / {stats.removed_artifacts} artifacts ({format_mib_or_gib(stats.removed_bytes)})"
    )
    return 0


def command_worktree_retire(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    release_branch = local_release_ref(layout.repo_root)
    name = resolve_worktree_name(layout.worktree_name, args.name)
    worktrees = git_worktree_map(layout.repo_root)
    if name not in worktrees:
        raise SystemExit(f"[blueprint-harness] unknown worktree `{name}`")
    worktree = worktrees[name]
    path = worktree.path
    branch = worktree.branch
    path_exists = worktree_path_exists(path)
    metadata = load_record(metadata_path(layout.repo_root, name))
    if metadata is not None and metadata.locked:
        raise SystemExit(f"[blueprint-harness] worktree `{name}` is locked; unlock it before retiring")
    if worktree.root_checkout:
        raise SystemExit("[blueprint-harness] cannot retire the root checkout")
    if path.resolve() == layout.package_root.resolve():
        raise SystemExit("[blueprint-harness] cannot retire the current active worktree from inside itself")
    if branch == release_branch:
        raise SystemExit(f"[blueprint-harness] cannot retire a linked worktree attached to `{release_branch}`")
    merged_pr = getattr(args, "merged_pr", None)
    merge_mode = "ancestry"
    # Merge status is verified explicitly against the worktree's release base or merged PR
    # before deleting the local branch; `git branch -d` checks the root checkout's HEAD, which
    # may be on a different release line or behind `origin/<release>`.
    branch_delete_flag = "-D"
    merge_subject = branch or worktree.head
    if path_exists:
        records, _registry = worktree_record_map(layout.repo_root)
        if name not in records:
            raise SystemExit(f"[blueprint-harness] unknown worktree `{name}`")
        if records[name].locked:
            raise SystemExit(f"[blueprint-harness] worktree `{name}` is locked; unlock it before retiring")
        base_ref = resolve_worktree_base_ref(layout.repo_root, path)
        if worktree_attached_release_branch(branch, base_ref):
            raise SystemExit(
                f"[blueprint-harness] cannot retire a linked worktree attached to release branch `{branch}`"
            )
        merged_by_ancestry = ref_merged_into_worktree_base(layout.repo_root, merge_subject, path)
    else:
        if merged_pr is None:
            raise SystemExit(
                f"[blueprint-harness] worktree `{name}` path is missing; "
                "pass `--merged-pr <number>` to verify and finish a partial retirement"
            )
        base_ref, validation_error = worktree_merged_pr_base_ref(layout.repo_root, merged_pr, worktree)
        if validation_error is not None:
            raise SystemExit(f"[blueprint-harness] cannot retire worktree `{name}`: {validation_error}")
        assert base_ref is not None
        if worktree_attached_release_branch(branch, base_ref):
            raise SystemExit(
                f"[blueprint-harness] cannot retire a linked worktree attached to release branch `{branch}`"
            )
        merged_by_ancestry = ref_merged_into_base(layout.repo_root, merge_subject, base_ref)
        merge_mode = f"recovered-github-pr-{merged_pr}"
        if not merged_by_ancestry:
            branch_delete_flag = "-D"

    if not merged_by_ancestry and path_exists:
        if merged_pr is not None:
            validation_error = worktree_merged_pr_validation_error(layout.repo_root, merged_pr, worktree, base_ref)
            if validation_error is None:
                merge_mode = f"github-pr-{merged_pr}"
                branch_delete_flag = "-D"
            else:
                raise SystemExit(f"[blueprint-harness] cannot retire worktree `{name}`: {validation_error}")
        else:
            squash_hint = "; pass `--merged-pr <number>` after a squash merge"
            if branch is None:
                raise SystemExit(
                    f"[blueprint-harness] detached worktree `{name}` is at `{worktree.head}` "
                    f"which is not merged into `{base_ref}`{squash_hint}"
                )
            raise SystemExit(
                f"[blueprint-harness] branch `{branch}` is not merged into `{base_ref}`{squash_hint}"
            )
    if path_exists and not worktree_is_clean(path):
        raise SystemExit(f"[blueprint-harness] worktree `{name}` has local modifications")

    manifest_path = resolve_manifest_path(None, layout.package_root)
    try:
        projects = load_project_catalog_manifest(manifest_path).projects
    except (FileNotFoundError, ValueError) as err:
        raise SystemExit(f"[blueprint-harness] {err}") from err
    active_names = {
        root_checkout_namespace(layout.repo_root) if candidate.root_checkout else candidate.name
        for candidate in git_worktrees(layout.repo_root)
        if candidate.name != name and candidate.path.exists()
    }
    source_identities = reference_source_identities(projects)
    removals = reference_prune_plan(
        active_names,
        source_identities,
        layout.reference_source_cache_root,
        layout.reference_project_root / "by-worktree",
        layout.reference_dependency_cache_root,
    )

    print(f"name={name}")
    print(f"path={path}")
    print(f"branch={branch or ''}")
    print(f"head={worktree.head}")
    print(f"merge_mode={merge_mode}")
    if args.dry_run:
        return 0

    if path_exists:
        run(["git", "worktree", "remove", str(path)], cwd=layout.repo_root)
    else:
        run(["git", "worktree", "prune", "--expire", "now"], cwd=layout.repo_root)
    sync_worktree_registry(layout.repo_root)
    if branch is not None:
        run(["git", "branch", branch_delete_flag, branch], cwd=layout.repo_root)
    for stale_path in removals:
        shutil.rmtree(stale_path)
    print(f"[blueprint-harness] retired worktree `{name}`")
    if removals:
        print(f"[blueprint-harness] removed {len(removals)} stale reference path(s)")
    return 0


def command_worktree_list(_: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    records, registry = sync_worktree_registry(layout.repo_root)
    print_worktree_dashboard(records, registry)
    return 0


def command_worktree_status(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    name = resolve_worktree_name(layout.worktree_name, args.name)
    records, registry = worktree_record_map(layout.repo_root)
    if name not in records:
        raise SystemExit(f"[blueprint-harness] unknown worktree `{name}`")
    record = records[name]
    print(f"worktree_registry={registry}")
    print(f"name={record.name}")
    print(f"path={record.path}")
    print(f"branch={record.branch or ''}")
    print(f"status={record.status}")
    print(f"owner={record.owner or ''}")
    print(f"locked={bool_or_blank(record.locked)}")
    print(f"priority={record.priority or ''}")
    print(f"summary={record.summary or ''}")
    print(f"write_scope={','.join(record.write_scope)}")
    print(f"created_at={record.created_at or ''}")
    print(f"updated_at={record.updated_at or ''}")
    print(f"dirty={bool_or_blank(record.dirty)}")
    print(f"tracked_changes={text_or_blank(record.tracked_changes)}")
    print(f"untracked_changes={text_or_blank(record.untracked_changes)}")
    print(f"base_ref={record.base_ref or ''}")
    print(f"merged_into_base={bool_or_blank(record.merged_into_main)}")
    print(f"base_ahead={text_or_blank(record.main_ahead)}")
    print(f"base_behind={text_or_blank(record.main_behind)}")
    print(f"upstream={record.upstream or ''}")
    print(f"upstream_ahead={text_or_blank(record.upstream_ahead)}")
    print(f"upstream_behind={text_or_blank(record.upstream_behind)}")
    print(f"last_commit={record.last_commit or ''}")
    print(f"last_commit_at={record.last_commit_at or ''}")
    print(f"last_commit_subject={record.last_commit_subject or ''}")
    return 0


def command_worktree_claim(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    name = resolve_worktree_name(layout.worktree_name, args.name)
    record, record_path, registry = update_worktree_record(
        layout.repo_root,
        name,
        owner=args.owner,
        locked=True if args.lock else (False if args.unlock else None),
        priority=normalize_priority(args.priority),
        summary=args.summary,
        status=args.status,
        write_scope=args.scope,
    )
    print(f"worktree_registry={registry}")
    print(f"worktree_record={record_path}")
    print(f"name={record.name}")
    print(f"status={record.status}")
    print(f"owner={record.owner or ''}")
    print(f"locked={bool_or_blank(record.locked)}")
    print(f"priority={record.priority or ''}")
    print(f"summary={record.summary or ''}")
    print(f"write_scope={','.join(record.write_scope)}")
    return 0


def command_worktree_release(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path(__file__))
    name = resolve_worktree_name(layout.worktree_name, args.name)
    record, record_path, registry = update_worktree_record(
        layout.repo_root,
        name,
        status=args.status,
        locked=False,
        summary=args.summary,
        write_scope=[],
    )
    print(f"worktree_registry={registry}")
    print(f"worktree_record={record_path}")
    print(f"name={record.name}")
    print(f"status={record.status}")
    return 0


def command_assemble_changelog(args: argparse.Namespace) -> int:
    layout = detect_harness_layout(Path.cwd())
    if args.check:
        fragments, errors = validate_all_changelog_fragments(layout.package_root)
        if errors:
            for err in errors:
                print(f"[blueprint-harness] {err}", file=sys.stderr)
            return 1
        print(f"changelog fragments ok ({len(fragments)} staged file(s))")
        return 0
    if not args.version:
        raise SystemExit("[blueprint-harness] provide a release version (e.g. `v4.37.1`) or pass `--check`")
    try:
        section, fragments = assemble_changelog(
            layout.package_root,
            args.version,
            dry_run=args.dry_run,
            keep_fragments=args.keep_fragments,
        )
    except ValueError as err:
        raise SystemExit(f"[blueprint-harness] {err}") from err
    if args.dry_run:
        print(section, end="")
    else:
        action = "kept" if args.keep_fragments else "removed"
        print(
            f"[blueprint-harness] assembled {len(fragments)} fragment(s) into CHANGES.md "
            f"for {args.version} ({action} staged files)"
        )
    return 0


def add_release_management_commands(subparsers) -> None:
    sync_root_lake = subparsers.add_parser(
        "sync-root-lake",
        help="Sync `.lake/` from the root checkout into the current linked worktree.",
    )
    sync_root_lake.set_defaults(func=command_sync_root_lake)

    def add_release_dependency_ref_arguments(command_parser: argparse.ArgumentParser) -> None:
        command_parser.add_argument(
            "--verso-ref",
            default=None,
            help="Override the `verso` release tag. Defaults to the normalized Lean toolchain ref.",
        )
        command_parser.add_argument(
            "--verso-slides-ref",
            default=None,
            help="Override the `verso-slides` release tag. Defaults to the normalized Lean toolchain ref.",
        )
        command_parser.add_argument(
            "--subverso-ref",
            default=None,
            help="Override the `subverso` release tag or commit SHA. Defaults to `verso-<verso-ref>`.",
        )
        command_parser.add_argument(
            "--proofwidgets-ref",
            default=None,
            help="Override the `proofwidgets` release tag or commit SHA. Preserves the existing pin when omitted.",
        )
        command_parser.add_argument(
            "--lean-vir-ref",
            default=None,
            help=(
                "Override the `lean_vir` release tag or commit SHA. "
                "Auto-uses `<toolchain>` when pinned to a tag and tagged upstream; "
                "preserves a commit-SHA pin when omitted."
            ),
        )
        command_parser.add_argument(
            "--verso-cast-ref",
            default=None,
            help="Override the `verso-cast` release tag or commit SHA. Preserves the existing pin when omitted.",
        )
        command_parser.add_argument(
            "--rosetta-ref",
            default=None,
            help="Override the `rosetta` (and `verso-rosetta`) release tag or commit SHA. Preserves the existing pin when omitted.",
        )

    bump_toolchain = subparsers.add_parser(
        "bump-toolchain",
        help="Bump managed Lean and direct dependency release pins and refresh tracked manifests.",
    )
    bump_toolchain.add_argument(
        "toolchain",
        help="Lean toolchain ref such as `v4.32.0`, `4.33-rc1`, or `leanprover/lean4:v4.33.0-rc1`.",
    )
    add_release_dependency_ref_arguments(bump_toolchain)
    bump_toolchain.add_argument(
        "--skip-validation",
        action="store_true",
        help="Refresh the pins and manifests but skip the follow-up build/test validation.",
    )
    bump_toolchain.set_defaults(func=command_bump_toolchain)

    start_release_line = subparsers.add_parser(
        "start-release-line",
        help="Prepare the current branch as a new default-development Lean release line.",
    )
    start_release_line.add_argument(
        "toolchain",
        help="Lean toolchain ref for the new line, such as `v4.33.0` or official RC name `4.33-rc1`.",
    )
    add_release_dependency_ref_arguments(start_release_line)
    start_release_line.add_argument(
        "--deploy-pages",
        action="store_true",
        help="Enable Pages deployment for the new release target immediately. RC lines usually leave this unset.",
    )
    start_release_line.add_argument(
        "--keep-maintenance",
        type=int,
        default=None,
        metavar="COUNT",
        help="Keep COUNT inherited maintenance lines requiring backports (0 drops all backport requirements).",
    )
    start_release_line.add_argument(
        "--keep-release-targets",
        action="store_true",
        help="Preserve existing release targets in branch-policy.json and projects.json even when retired from backports.",
    )
    start_release_line.add_argument(
        "--skip-validation",
        action="store_true",
        help="Refresh release-line files but skip the follow-up build/test validation.",
    )
    start_release_line.set_defaults(func=command_start_release_line)

    retire_release_line = subparsers.add_parser(
        "retire-release-line",
        help="Retire the oldest maintenance line (or stop requiring paired backports with --keep-release-target).",
    )
    retire_release_line.add_argument(
        "release",
        metavar="RELEASE",
        help="Oldest required maintenance release, such as `v4.33.0`.",
    )
    retire_release_line.add_argument(
        "--keep-release-target",
        action="store_true",
        help="Remove the release from required backports while keeping its Pages release target and project manifest entries.",
    )
    retire_release_line.set_defaults(func=command_retire_release_line)

    set_default_dev_branch = subparsers.add_parser(
        "set-default-dev-branch",
        help="Update `branch-policy.json` for a new default-development release branch.",
    )
    set_default_dev_branch.add_argument(
        "lean_ref",
        metavar="LEAN_REF",
        help="New default development Lean ref, including an RC ref when applicable.",
    )
    set_default_dev_branch.set_defaults(func=command_set_default_dev_branch)

    release_status = subparsers.add_parser(
        "release-status",
        help="Show whether the active local release branch is in sync with its preferred upstream ref.",
    )
    release_status.add_argument(
        "--require-sync",
        action="store_true",
        help="Exit nonzero when the active local release branch is not in sync with its preferred upstream ref.",
    )
    release_status.set_defaults(func=command_release_status)

    release_tag = subparsers.add_parser(
        "release-tag",
        help="Plan or create an immutable annotated release tag aligned with `lean-toolchain` (never pushes).",
    )
    release_tag.add_argument(
        "--tag",
        default=None,
        help="Explicit release tag (`vX.Y.Z`, `vX.Y.Z-rcN`, or `<toolchain>-bp.<N>`). Defaults to the next unused tag for `lean-toolchain`.",
    )
    release_tag.add_argument(
        "--ref",
        default="HEAD",
        help="Git ref to tag (defaults to `HEAD`).",
    )
    release_tag.add_argument(
        "--message",
        default=None,
        help="Annotated tag message override.",
    )
    release_tag.add_argument(
        "--create",
        action="store_true",
        help="Create the local annotated tag after running precondition checks (never pushes to origin).",
    )
    release_tag.add_argument(
        "--allow-dirty",
        action="store_true",
        help="Allow `--create` from a checkout with uncommitted changes.",
    )
    release_tag.add_argument(
        "--check-mathlib-pins",
        action="store_true",
        help="Run `check_mathlib_pin_alignment` before planning or creating the tag.",
    )
    release_tag.add_argument(
        "--mathlib-manifest",
        type=Path,
        default=None,
        help="Optional local mathlib4 `lake-manifest.json` path when `--check-mathlib-pins` is set.",
    )
    release_tag.add_argument(
        "--strict-inherited",
        action="store_true",
        help="With `--check-mathlib-pins`, also fail on inherited dependency skew.",
    )
    release_tag.add_argument(
        "--allow-missing-mathlib-ref",
        action="store_true",
        help="With `--check-mathlib-pins`, skip cleanly if mathlib4 has no manifest for this Lean ref yet.",
    )
    release_tag.set_defaults(func=command_release_tag)

    assemble_changelog_cmd = subparsers.add_parser(
        "assemble-changelog",
        help="Validate staged `doc/changelog/` fragments or join them into `CHANGES.md` for a release.",
    )
    assemble_changelog_cmd.add_argument(
        "version",
        nargs="?",
        default=None,
        help="Release heading to prepend to `CHANGES.md` (for example `v4.37.1` or `v4.37.1-bp.1`).",
    )
    assemble_changelog_cmd.add_argument(
        "--check",
        action="store_true",
        help="Validate staged fragments under `doc/changelog/` without modifying files.",
    )
    assemble_changelog_cmd.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the assembled release section without modifying `CHANGES.md` or removing fragments.",
    )
    assemble_changelog_cmd.add_argument(
        "--keep-fragments",
        action="store_true",
        help="Keep staged fragment files under `doc/changelog/` after updating `CHANGES.md`.",
    )
    assemble_changelog_cmd.set_defaults(func=command_assemble_changelog)


def add_pr_preparation_commands(subparsers) -> None:
    prepare_backports = subparsers.add_parser(
        "prepare-backports",
        help="Print PR-body lines for the required backport plan on the current default-dev release line.",
    )
    prepare_backports.add_argument(
        "--exempt",
        action="append",
        default=None,
        help="Pre-fill one documentation/metadata-only exemption using `--exempt <branch>=<reason>`. Repeat as needed.",
    )
    prepare_backports.set_defaults(func=command_prepare_backports)

    prepare_pr = subparsers.add_parser(
        "prepare-pr",
        help="Print a public draft PR title and body scaffold for the current default-dev branch.",
    )
    prepare_pr.add_argument(
        "--title",
        default=None,
        help="Override the PR title. Defaults to the current commit subject.",
    )
    prepare_pr.add_argument(
        "--summary",
        default=None,
        help="Pre-fill the opening PR body paragraph. It should usually start with `This PR`.",
    )
    prepare_pr.add_argument(
        "--change",
        action="append",
        default=None,
        help="Add one Changes bullet. Repeat as needed.",
    )
    prepare_pr.add_argument(
        "--single-source",
        default=None,
        help="Pre-fill the one-line single-source check for PRs that change generated data or VIR size caps.",
    )
    prepare_pr.add_argument(
        "--source-branch",
        default=None,
        help="Override the PR head branch. Defaults to the current branch.",
    )
    prepare_pr.add_argument(
        "--exempt",
        action="append",
        default=None,
        help="Pre-fill one documentation/metadata-only backport exemption. Repeat as needed.",
    )
    prepare_pr.add_argument(
        "--release-line-bootstrap",
        action="store_true",
        help="Mark every backport entry as a machine-checked new-release-line bootstrap.",
    )
    prepare_pr.add_argument(
        "--release-line-retirement",
        metavar="RELEASE",
        help="Mark a removed maintenance release with the machine-checked retirement status.",
    )
    prepare_pr.set_defaults(func=command_prepare_pr)

    prepare_backport_pr = subparsers.add_parser(
        "prepare-backport-pr",
        help="Print a standardized paired backport branch name, PR title, and PR body scaffold.",
    )
    prepare_backport_pr.add_argument(
        "release",
        nargs="?",
        help="Backport release branch such as `v4.28.0`. Omit with `--all-required`.",
    )
    prepare_backport_pr.add_argument(
        "--all-required",
        action="store_true",
        help="Print one scaffold block for every required backport release in `branch-policy.json`.",
    )
    prepare_backport_pr.add_argument(
        "--main-pr",
        type=int,
        required=True,
        help="Default-development PR number that remains the primary review surface.",
    )
    prepare_backport_pr.add_argument(
        "--main-title",
        default=None,
        help="Override the default-development PR title. Defaults to the title of `--main-pr` from GitHub.",
    )
    prepare_backport_pr.add_argument(
        "--source-branch",
        default=None,
        help="Override the source branch. Defaults to the head branch and commit series of `--main-pr`.",
    )
    prepare_backport_pr.set_defaults(func=command_prepare_backport_pr)


def add_landing_commands(subparsers) -> None:
    require_role = subparsers.add_parser(
        "require-branch-role",
        help="Exit nonzero unless the current checkout matches the requested branch-policy role.",
    )
    require_role.add_argument(
        "role",
        choices=CHECKOUT_ROLE_CHOICES,
        help="Required checkout role: `default_dev` for the main development line, or `backport` for maintenance-only release lines.",
    )
    require_role.set_defaults(func=command_require_branch_role)

    land_release = subparsers.add_parser(
        "land-release",
        help="Fast-forward land one reviewed source ref onto the active root release branch, optionally push, and clean up the source branch.",
    )
    land_release.add_argument(
        "source",
        help="Source ref to land onto the active release branch. This must be a fast-forward descendant of that local release branch.",
    )
    land_release.add_argument(
        "--no-push",
        action="store_true",
        help="Update the local release branch but do not push the matching `origin/<release>` branch afterward.",
    )
    land_release.add_argument(
        "--cleanup",
        action="store_true",
        help="After landing, remove the source worktree and delete the source branch when it can be identified safely.",
    )
    land_release.add_argument(
        "--keep-remote",
        action="store_true",
        help="With `--cleanup`, keep the remote source branch instead of deleting it.",
    )
    land_release.set_defaults(func=command_land_release)


def add_worktree_commands(subparsers) -> None:
    add_create_worktree_command(subparsers)
    add_worktree_lifecycle_commands(subparsers)


def add_create_worktree_command(subparsers) -> None:
    create_worktree = subparsers.add_parser(
        "create-worktree",
        help=(
            "Create a linked worktree under `.worktrees/<name>`, then by default "
            "sync the root `.lake/` and prepare the reference blueprint clones."
        ),
    )
    create_worktree.add_argument("name", help="Worktree directory name under `.worktrees/`.")
    create_worktree.add_argument(
        "--branch",
        default=None,
        help="Branch to attach to the new worktree. Defaults to `feat/<name>`.",
    )
    create_worktree.add_argument(
        "--base",
        default=None,
        help="Base ref used when creating a new branch. Defaults to the preferred active release ref.",
    )
    create_worktree.add_argument(
        "--skip-sync",
        action="store_true",
        help="Do not sync `.lake/` from the root checkout after creating the worktree.",
    )
    create_worktree.add_argument(
        "--skip-reference-sync",
        action="store_true",
        help="Do not prepare the shared and per-worktree reference blueprint clones after creating the worktree.",
    )
    create_worktree.add_argument(
        "--lightweight",
        action="store_true",
        help="Create only the git worktree and skip both `.lake/` sync and reference-checkout preparation.",
    )
    create_worktree.add_argument("--owner", default=None, help="Owner or agent responsible for the worktree.")
    create_worktree.add_argument("--lock", action="store_true", help="Mark the worktree as locked for active exclusive work.")
    create_worktree.add_argument("--priority", default=None, help="Optional local priority label such as P0, P1, or P2.")
    create_worktree.add_argument("--summary", default=None, help="Short summary of the worktree purpose.")
    create_worktree.add_argument("--status", default=None, help="Initial status label such as active, blocked, review, done, or wip.")
    create_worktree.add_argument("--scope", action="append", default=None, help="Writable scope path. Repeat for multiple scopes.")
    create_worktree.set_defaults(func=command_create_worktree)


def add_worktree_lifecycle_commands(subparsers) -> None:
    worktree_prune_candidates = subparsers.add_parser(
        "worktree-prune-candidates",
        help="List merged clean linked worktrees that are good prune candidates.",
    )
    worktree_prune_candidates.set_defaults(func=command_worktree_prune_candidates)

    worktree_retire = subparsers.add_parser(
        "worktree-retire",
        help="Retire one merged clean linked worktree and prune its stale reference clones.",
    )
    add_optional_worktree_name_argument(worktree_retire)
    worktree_retire.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the target worktree without deleting it.",
    )
    worktree_retire.add_argument(
        "--merged-pr",
        type=int,
        default=None,
        help=(
            "Allow retiring a clean worktree whose branch was squash-merged by "
            "verifying the merged GitHub PR head and base."
        ),
    )
    worktree_retire.set_defaults(func=command_worktree_retire)

    worktree_list = subparsers.add_parser(
        "worktree-list",
        help="Refresh and print the local worktree dashboard.",
    )
    worktree_list.set_defaults(func=command_worktree_list)

    worktree_status = subparsers.add_parser(
        "worktree-status",
        help="Show local coordination metadata for one worktree.",
    )
    add_optional_worktree_name_argument(worktree_status)
    worktree_status.set_defaults(func=command_worktree_status)

    worktree_claim = subparsers.add_parser(
        "worktree-claim",
        help="Set or update local coordination metadata for one worktree.",
    )
    add_optional_worktree_name_argument(worktree_claim)
    worktree_claim.add_argument("--owner", default=None, help="Owner or agent responsible for the worktree.")
    lock_group = worktree_claim.add_mutually_exclusive_group()
    lock_group.add_argument("--lock", action="store_true", help="Mark the worktree as locked for active exclusive work.")
    lock_group.add_argument("--unlock", action="store_true", help="Clear the worktree lock.")
    worktree_claim.add_argument("--priority", default=None, help="Optional local priority label such as P0, P1, or P2.")
    worktree_claim.add_argument("--summary", default=None, help="Short summary of the worktree purpose.")
    worktree_claim.add_argument("--status", default=None, help="Status label such as active, blocked, review, done, or wip.")
    worktree_claim.add_argument("--scope", action="append", default=None, help="Writable scope path. Repeat for multiple scopes.")
    worktree_claim.set_defaults(func=command_worktree_claim)

    worktree_release = subparsers.add_parser(
        "worktree-release",
        help="Mark a worktree as done or otherwise retired in local coordination metadata.",
    )
    add_optional_worktree_name_argument(worktree_release)
    worktree_release.add_argument("--status", default="done", help="Final status label.")
    worktree_release.add_argument("--summary", default=None, help="Optional final summary.")
    worktree_release.set_defaults(func=command_worktree_release)

    lake_cache_gc = subparsers.add_parser(
        "lake-cache-gc",
        help="Garbage-collect stale unreferenced entries from the shared Lake artifact cache.",
    )
    lake_cache_gc.add_argument(
        "--max-age-hours",
        type=float,
        default=24.0,
        help="Retain Lake cache output records accessed or modified within this many hours (default: 24).",
    )
    lake_cache_gc.add_argument(
        "--artifact-grace-hours",
        type=float,
        default=6.0,
        help="Retain recently touched artifacts even if unreferenced by an output record (default: 6).",
    )
    lake_cache_gc.add_argument(
        "--dry-run",
        action="store_true",
        help="Report reclaimable cache entries without deleting anything.",
    )
    lake_cache_gc.set_defaults(func=command_lake_cache_gc)


def add_path_commands(subparsers) -> None:
    paths = subparsers.add_parser(
        "paths",
        help="Print canonical and resolved worktree-aware harness paths.",
    )
    paths.add_argument(
        "--all-projects",
        action="store_true",
        help="Print site paths for every manifest project instead of only the current release selection.",
    )
    paths.set_defaults(func=command_paths)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="python3 -m scripts.blueprint_harness",
        description="Worktree, landing, and local coordination CLI for this repository.",
    )
    subparsers = parser.add_subparsers(dest="command", required=True)
    add_release_management_commands(subparsers)
    add_pr_preparation_commands(subparsers)
    add_landing_commands(subparsers)
    add_worktree_commands(subparsers)
    add_path_commands(subparsers)
    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
