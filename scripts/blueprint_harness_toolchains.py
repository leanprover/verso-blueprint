from __future__ import annotations

from dataclasses import dataclass
import re
import subprocess
import tempfile
from pathlib import Path

from scripts.blueprint_harness_releases import (
    lean_toolchain_spec,
    normalize_lean_release_ref,
    release_branch_from_lean_ref,
    rewrite_lean_toolchain,
)
from scripts.blueprint_harness_project_commands import (
    maybe_in_repo_blueprint_dependency_override,
    rewrite_pinned_blueprint_dependency,
)
from scripts.blueprint_harness_utils import lean_low_priority_command, run


VERSO_REPOSITORY_URL = "https://github.com/leanprover/verso"
VERSO_SLIDES_REPOSITORY_URL = "https://github.com/leanprover/verso-slides"
SUBVERSO_REPOSITORY_URL = "https://github.com/leanprover/subverso"
PROOFWIDGETS_REPOSITORY_URL = "https://github.com/leanprover-community/ProofWidgets4"
LEAN_VIR_REPOSITORY_URL = "https://github.com/leanprover/lean-vir"
VERSO_CAST_REPOSITORY_URL = "https://github.com/ejgallego/verso-cast"
ROSETTA_REPOSITORY_URL = "https://github.com/ejgallego/rosetta"
OFFICIAL_VERSO_URL_PATTERNS = (
    r"https://github\.com/leanprover/verso(?:\.git)?",
    r"git@github\.com:leanprover/verso\.git",
    r"ssh://git@github\.com/leanprover/verso\.git",
)
OFFICIAL_VERSO_SLIDES_URL_PATTERNS = (
    r"https://github\.com/leanprover/verso-slides(?:\.git)?",
    r"git@github\.com:leanprover/verso-slides\.git",
    r"ssh://git@github\.com/leanprover/verso-slides\.git",
)
OFFICIAL_SUBVERSO_URL_PATTERNS = (
    r"https://github\.com/leanprover/subverso(?:\.git)?",
    r"git@github\.com:leanprover/subverso\.git",
    r"ssh://git@github\.com/leanprover/subverso\.git",
)
OFFICIAL_PROOFWIDGETS_URL_PATTERNS = (
    r"https://github\.com/leanprover-community/ProofWidgets4(?:\.git)?",
    r"git@github\.com:leanprover-community/ProofWidgets4\.git",
    r"ssh://git@github\.com/leanprover-community/ProofWidgets4\.git",
)
OFFICIAL_LEAN_VIR_URL_PATTERNS = (
    r"https://github\.com/leanprover/lean-vir(?:\.git)?",
    r"git@github\.com:leanprover/lean-vir\.git",
    r"ssh://git@github\.com/leanprover/lean-vir\.git",
    r"https://github\.com/ejgallego/lean-vir(?:\.git)?",
    r"git@github\.com:ejgallego/lean-vir\.git",
    r"ssh://git@github\.com/ejgallego/lean-vir\.git",
)
OFFICIAL_VERSO_CAST_URL_PATTERNS = (
    r"https://github\.com/ejgallego/verso-cast(?:\.git)?",
    r"git@github\.com:ejgallego/verso-cast\.git",
    r"ssh://git@github\.com/ejgallego/verso-cast\.git",
)
OFFICIAL_ROSETTA_URL_PATTERNS = (
    r"https://github\.com/ejgallego/rosetta(?:\.git)?",
    r"git@github\.com:ejgallego/rosetta\.git",
    r"ssh://git@github\.com/ejgallego/rosetta\.git",
)
VERSO_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+verso\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?[ \t]*$',
    re.MULTILINE,
)
VERSO_SLIDES_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+«verso-slides»\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?[ \t]*$',
    re.MULTILINE,
)
SUBVERSO_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+subverso\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?[ \t]*$',
    re.MULTILINE,
)
PROOFWIDGETS_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+proofwidgets\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?[ \t]*$',
    re.MULTILINE,
)
LEAN_VIR_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+lean_vir\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?[ \t]*$',
    re.MULTILINE,
)
VERSO_CAST_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+«verso-cast»\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?[ \t]*$',
    re.MULTILINE,
)
ROSETTA_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+rosetta\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?[ \t]*$',
    re.MULTILINE,
)
VERSO_ROSETTA_REQUIRE_PATTERN = re.compile(
    r'^(?P<indent>[ \t]*)require\s+«verso-rosetta»\s+from\s+git\s+"(?P<url>[^"]+)"(?:\s*@\s*"(?P<ref>[^"]+)")?\s*/\s*"verso"[ \t]*$',
    re.MULTILINE,
)
VERSO_ROSETTA_DECLARED_PATTERN = re.compile(
    r'^[ \t]*require\s+«verso-rosetta»(?:\s|$)',
    re.MULTILINE,
)
COMMIT_SHA_PATTERN = re.compile(r"[0-9a-fA-F]{40}")


@dataclass(frozen=True)
class ManagedReleaseDependency:
    package_name: str
    require_name: str
    repository_url: str
    official_url_patterns: tuple[str, ...]
    require_pattern: re.Pattern[str]
    sub_dir: str | None = None


VERSO_DEPENDENCY = ManagedReleaseDependency(
    package_name="verso",
    require_name="verso",
    repository_url=VERSO_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_VERSO_URL_PATTERNS,
    require_pattern=VERSO_REQUIRE_PATTERN,
)
VERSO_SLIDES_DEPENDENCY = ManagedReleaseDependency(
    package_name="verso-slides",
    require_name="«verso-slides»",
    repository_url=VERSO_SLIDES_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_VERSO_SLIDES_URL_PATTERNS,
    require_pattern=VERSO_SLIDES_REQUIRE_PATTERN,
)
SUBVERSO_DEPENDENCY = ManagedReleaseDependency(
    package_name="subverso",
    require_name="subverso",
    repository_url=SUBVERSO_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_SUBVERSO_URL_PATTERNS,
    require_pattern=SUBVERSO_REQUIRE_PATTERN,
)
PROOFWIDGETS_DEPENDENCY = ManagedReleaseDependency(
    package_name="proofwidgets",
    require_name="proofwidgets",
    repository_url=PROOFWIDGETS_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_PROOFWIDGETS_URL_PATTERNS,
    require_pattern=PROOFWIDGETS_REQUIRE_PATTERN,
)
LEAN_VIR_DEPENDENCY = ManagedReleaseDependency(
    package_name="lean_vir",
    require_name="lean_vir",
    repository_url=LEAN_VIR_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_LEAN_VIR_URL_PATTERNS,
    require_pattern=LEAN_VIR_REQUIRE_PATTERN,
)
VERSO_CAST_DEPENDENCY = ManagedReleaseDependency(
    package_name="verso-cast",
    require_name="«verso-cast»",
    repository_url=VERSO_CAST_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_VERSO_CAST_URL_PATTERNS,
    require_pattern=VERSO_CAST_REQUIRE_PATTERN,
)
ROSETTA_DEPENDENCY = ManagedReleaseDependency(
    package_name="rosetta",
    require_name="rosetta",
    repository_url=ROSETTA_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_ROSETTA_URL_PATTERNS,
    require_pattern=ROSETTA_REQUIRE_PATTERN,
)
VERSO_ROSETTA_DEPENDENCY = ManagedReleaseDependency(
    package_name="verso-rosetta",
    require_name="«verso-rosetta»",
    repository_url=ROSETTA_REPOSITORY_URL,
    official_url_patterns=OFFICIAL_ROSETTA_URL_PATTERNS,
    require_pattern=VERSO_ROSETTA_REQUIRE_PATTERN,
    sub_dir="verso",
)


@dataclass(frozen=True)
class ToolchainBumpResult:
    lean_ref: str
    toolchain_spec: str
    verso_ref: str
    verso_tag_oid: str
    verso_slides_ref: str
    verso_slides_tag_oid: str
    subverso_ref: str | None = None
    subverso_tag_oid: str | None = None
    proofwidgets_ref: str | None = None
    proofwidgets_tag_oid: str | None = None
    lean_vir_ref: str | None = None
    lean_vir_tag_oid: str | None = None
    verso_cast_ref: str | None = None
    verso_cast_tag_oid: str | None = None
    rosetta_ref: str | None = None
    rosetta_tag_oid: str | None = None


def standalone_test_blueprint_dirs(package_root: Path) -> tuple[Path, ...]:
    """Every standalone test Blueprint package; each owns a toolchain and manifest."""
    return tuple(sorted(lakefile.parent for lakefile in (package_root / "tests" / "test_blueprints").glob("*/lakefile.lean")))


def managed_toolchain_project_dirs(package_root: Path) -> tuple[Path, ...]:
    return (
        package_root,
        package_root / "project_template",
        *standalone_test_blueprint_dirs(package_root),
    )


def _matches_any(patterns: tuple[str, ...], value: str) -> bool:
    return any(re.fullmatch(pattern, value) for pattern in patterns)


def _find_managed_git_dependency(
    project_dir: Path,
    dependency: ManagedReleaseDependency,
) -> tuple[Path, str, re.Match[str] | None]:
    lakefile = project_dir / "lakefile.lean"
    if not lakefile.exists():
        raise SystemExit(f"[blueprint-harness] missing lakefile: {lakefile}")

    text = lakefile.read_text(encoding="utf-8")
    match = next(
        (
            candidate
            for candidate in dependency.require_pattern.finditer(text)
            if _matches_any(dependency.official_url_patterns, candidate.group("url"))
        ),
        None,
    )
    return lakefile, text, match


def _require_managed_git_dependency(
    project_dir: Path,
    dependency: ManagedReleaseDependency,
    *,
    action: str,
) -> tuple[Path, str, re.Match[str]]:
    lakefile, text, match = _find_managed_git_dependency(project_dir, dependency)
    if match is None:
        raise SystemExit(
            f"[blueprint-harness] expected the managed project to declare `{dependency.package_name}` in "
            f"`lakefile.lean` from the official `{dependency.repository_url}` Git source; cannot {action}."
        )
    return lakefile, text, match


def current_pinned_release_dependency_ref(
    project_dir: Path,
    dependency: ManagedReleaseDependency,
) -> str | None:
    if not (project_dir / "lakefile.lean").exists():
        return None
    _lakefile, _text, match = _find_managed_git_dependency(project_dir, dependency)
    return match.group("ref") if match is not None else None


def rewrite_pinned_release_dependency(
    project_dir: Path,
    dependency: ManagedReleaseDependency,
    ref: str,
) -> tuple[Path, str | None]:
    if not ref or any(char.isspace() for char in ref) or any(char in ref for char in {'"', "\n", "\r"}):
        raise SystemExit(
            f"[blueprint-harness] expected a non-empty `{dependency.package_name}` ref without whitespace, "
            "quotes, or newlines"
        )

    lakefile, text, match = _require_managed_git_dependency(
        project_dir,
        dependency,
        action=f"rewrite the pinned `{dependency.package_name}` ref automatically",
    )
    suffix = f' / "{dependency.sub_dir}"' if dependency.sub_dir is not None else ""
    replacement = (
        f'{match.group("indent")}require {dependency.require_name} from git "{dependency.repository_url}"@"{ref}"{suffix}'
    )
    rewritten = text[: match.start()] + replacement + text[match.end() :]
    lakefile.write_text(rewritten, encoding="utf-8")
    return lakefile, match.group("ref")


def rewrite_pinned_verso_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    return rewrite_pinned_release_dependency(project_dir, VERSO_DEPENDENCY, ref)


def rewrite_pinned_verso_slides_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    return rewrite_pinned_release_dependency(project_dir, VERSO_SLIDES_DEPENDENCY, ref)


def rewrite_pinned_subverso_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    return rewrite_pinned_release_dependency(project_dir, SUBVERSO_DEPENDENCY, ref)


def rewrite_pinned_proofwidgets_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    return rewrite_pinned_release_dependency(project_dir, PROOFWIDGETS_DEPENDENCY, ref)


def rewrite_pinned_lean_vir_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    return rewrite_pinned_release_dependency(project_dir, LEAN_VIR_DEPENDENCY, ref)


def rewrite_pinned_verso_cast_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    return rewrite_pinned_release_dependency(project_dir, VERSO_CAST_DEPENDENCY, ref)


def rewrite_pinned_verso_rosetta_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    return rewrite_pinned_release_dependency(project_dir, VERSO_ROSETTA_DEPENDENCY, ref)


def rewrite_pinned_rosetta_dependency(project_dir: Path, ref: str) -> tuple[Path, str | None]:
    lakefile = project_dir / "lakefile.lean"
    has_verso_rosetta = lakefile.exists() and bool(
        VERSO_ROSETTA_DECLARED_PATTERN.search(lakefile.read_text(encoding="utf-8"))
    )
    if has_verso_rosetta:
        _require_managed_git_dependency(
            project_dir,
            VERSO_ROSETTA_DEPENDENCY,
            action=f"rewrite the pinned `{VERSO_ROSETTA_DEPENDENCY.package_name}` ref automatically",
        )
    lakefile, previous_ref = rewrite_pinned_release_dependency(project_dir, ROSETTA_DEPENDENCY, ref)
    if has_verso_rosetta:
        rewrite_pinned_verso_rosetta_dependency(project_dir, ref)
    return lakefile, previous_ref


def verify_remote_commit_oid(
    dependency: ManagedReleaseDependency,
    sha: str,
) -> str | None:
    normalized_sha = sha.lower()
    with tempfile.TemporaryDirectory() as tmp:
        repo_dir = Path(tmp)
        subprocess.run(
            ["git", "init", "-q"],
            cwd=repo_dir,
            check=True,
            text=True,
            capture_output=True,
        )
        fetch = subprocess.run(
            ["git", "fetch", "--no-tags", "--depth=1", dependency.repository_url, normalized_sha],
            cwd=repo_dir,
            check=False,
            text=True,
            capture_output=True,
        )
        if fetch.returncode != 0:
            detail = fetch.stderr.strip() or fetch.stdout.strip() or f"exit code {fetch.returncode}"
            detail_lower = detail.lower()
            if any(
                marker in detail_lower
                for marker in (
                    "not our ref",
                    "couldn't find remote ref",
                    "unadvertised object",
                    "no such ref",
                    "not a valid object",
                )
            ):
                return None
            raise SystemExit(
                f"[blueprint-harness] failed to verify `{dependency.package_name}` commit `{sha}` "
                f"in `{dependency.repository_url}`: {detail}"
            )
        obj_type = subprocess.run(
            ["git", "cat-file", "-t", "FETCH_HEAD"],
            cwd=repo_dir,
            check=False,
            text=True,
            capture_output=True,
        )
        if obj_type.returncode != 0 or obj_type.stdout.strip() != "commit":
            return None
        resolved = subprocess.run(
            ["git", "rev-parse", "FETCH_HEAD"],
            cwd=repo_dir,
            check=False,
            text=True,
            capture_output=True,
        )
        if resolved.returncode != 0 or resolved.stdout.strip().lower() != normalized_sha:
            return None
        return normalized_sha


def resolve_remote_tag_oid(
    package_root: Path,
    dependency: ManagedReleaseDependency,
    ref: str,
) -> str | None:
    if COMMIT_SHA_PATTERN.fullmatch(ref):
        return verify_remote_commit_oid(dependency, ref)
    result = subprocess.run(
        ["git", "ls-remote", "--exit-code", "--refs", "--tags", dependency.repository_url, f"refs/tags/{ref}"],
        cwd=package_root,
        check=False,
        text=True,
        capture_output=True,
    )
    if result.returncode == 2:
        return None
    if result.returncode != 0:
        detail = result.stderr.strip() or result.stdout.strip() or f"exit code {result.returncode}"
        raise SystemExit(f"[blueprint-harness] failed to query `{dependency.package_name}` tag `{ref}`: {detail}")
    expected_ref = f"refs/tags/{ref}"
    for line in result.stdout.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1] == expected_ref:
            return parts[0]
    return None


def resolve_remote_verso_tag_oid(package_root: Path, ref: str) -> str | None:
    return resolve_remote_tag_oid(package_root, VERSO_DEPENDENCY, ref)


def resolve_remote_verso_slides_tag_oid(package_root: Path, ref: str) -> str | None:
    return resolve_remote_tag_oid(package_root, VERSO_SLIDES_DEPENDENCY, ref)


def resolve_remote_subverso_tag_oid(package_root: Path, ref: str) -> str | None:
    return resolve_remote_tag_oid(package_root, SUBVERSO_DEPENDENCY, ref)


def resolve_remote_proofwidgets_tag_oid(package_root: Path, ref: str) -> str | None:
    return resolve_remote_tag_oid(package_root, PROOFWIDGETS_DEPENDENCY, ref)


def resolve_remote_lean_vir_tag_oid(package_root: Path, ref: str) -> str | None:
    return resolve_remote_tag_oid(package_root, LEAN_VIR_DEPENDENCY, ref)


def resolve_remote_verso_cast_tag_oid(package_root: Path, ref: str) -> str | None:
    return resolve_remote_tag_oid(package_root, VERSO_CAST_DEPENDENCY, ref)


def resolve_remote_rosetta_tag_oid(package_root: Path, ref: str) -> str | None:
    return resolve_remote_tag_oid(package_root, ROSETTA_DEPENDENCY, ref)


def refresh_managed_manifest(package_root: Path, project_dir: Path) -> None:
    with maybe_in_repo_blueprint_dependency_override(project_dir, package_root, relative=True):
        run(lean_low_priority_command(package_root, "lake", "update"), cwd=project_dir)


def validate_bumped_toolchain(package_root: Path) -> None:
    run(lean_low_priority_command(package_root, "lake", "build"), cwd=package_root)
    run(lean_low_priority_command(package_root, "lake", "test"), cwd=package_root)
    run(lean_low_priority_command(package_root, "lake", "build"), cwd=package_root / "project_template")
    for project_dir in standalone_test_blueprint_dirs(package_root):
        run(lean_low_priority_command(package_root, "lake", "build"), cwd=project_dir)


def bump_toolchain_checkout(
    package_root: Path,
    requested_toolchain: str,
    *,
    verso_ref: str | None = None,
    verso_slides_ref: str | None = None,
    subverso_ref: str | None = None,
    proofwidgets_ref: str | None = None,
    lean_vir_ref: str | None = None,
    verso_cast_ref: str | None = None,
    rosetta_ref: str | None = None,
    validate: bool = True,
) -> ToolchainBumpResult:
    lean_ref = normalize_lean_release_ref(requested_toolchain)
    selected_verso_ref = normalize_lean_release_ref(verso_ref) if verso_ref is not None else lean_ref
    selected_verso_slides_ref = (
        normalize_lean_release_ref(verso_slides_ref) if verso_slides_ref is not None else lean_ref
    )
    verso_tag_oid = resolve_remote_verso_tag_oid(package_root, selected_verso_ref)
    if verso_tag_oid is None:
        raise SystemExit(
            f"[blueprint-harness] no matching `verso` tag `{selected_verso_ref}` found in `{VERSO_REPOSITORY_URL}`. "
            "Pass `--verso-ref` explicitly if the Lean toolchain and `verso` release names differ."
        )
    verso_slides_tag_oid = resolve_remote_verso_slides_tag_oid(package_root, selected_verso_slides_ref)
    if verso_slides_tag_oid is None:
        raise SystemExit(
            f"[blueprint-harness] no matching `verso-slides` tag `{selected_verso_slides_ref}` found in "
            f"`{VERSO_SLIDES_REPOSITORY_URL}`. Pass `--verso-slides-ref` explicitly if the Lean toolchain and "
            "`verso-slides` release names differ."
        )

    existing_subverso_ref = current_pinned_release_dependency_ref(package_root, SUBVERSO_DEPENDENCY)
    selected_subverso_ref: str | None = None
    subverso_tag_oid: str | None = None
    if subverso_ref is not None or existing_subverso_ref is not None:
        selected_subverso_ref = subverso_ref if subverso_ref is not None else f"verso-{selected_verso_ref}"
        subverso_tag_oid = resolve_remote_subverso_tag_oid(package_root, selected_subverso_ref)
        if subverso_tag_oid is None:
            raise SystemExit(
                f"[blueprint-harness] no matching `subverso` tag `{selected_subverso_ref}` found in "
                f"`{SUBVERSO_REPOSITORY_URL}`. Pass `--subverso-ref` explicitly if the `subverso` tag differs."
            )

    existing_proofwidgets_ref = current_pinned_release_dependency_ref(package_root, PROOFWIDGETS_DEPENDENCY)
    selected_proofwidgets_ref: str | None = existing_proofwidgets_ref
    proofwidgets_tag_oid: str | None = None
    rewrite_proofwidgets = False
    if proofwidgets_ref is not None:
        selected_proofwidgets_ref = proofwidgets_ref
        proofwidgets_tag_oid = resolve_remote_proofwidgets_tag_oid(package_root, selected_proofwidgets_ref)
        if proofwidgets_tag_oid is None:
            raise SystemExit(
                f"[blueprint-harness] no matching `proofwidgets` tag `{selected_proofwidgets_ref}` found in "
                f"`{PROOFWIDGETS_REPOSITORY_URL}`."
            )
        rewrite_proofwidgets = True

    existing_lean_vir_ref = current_pinned_release_dependency_ref(package_root, LEAN_VIR_DEPENDENCY)
    selected_lean_vir_ref: str | None = existing_lean_vir_ref
    lean_vir_tag_oid: str | None = None
    rewrite_lean_vir = False
    if lean_vir_ref is not None:
        selected_lean_vir_ref = lean_vir_ref
        lean_vir_tag_oid = resolve_remote_lean_vir_tag_oid(package_root, selected_lean_vir_ref)
        if lean_vir_tag_oid is None:
            raise SystemExit(
                f"[blueprint-harness] no matching `lean_vir` tag `{selected_lean_vir_ref}` found in "
                f"`{LEAN_VIR_REPOSITORY_URL}`."
            )
        rewrite_lean_vir = True
    elif existing_lean_vir_ref is not None and not COMMIT_SHA_PATTERN.fullmatch(existing_lean_vir_ref):
        auto_lean_vir_oid = resolve_remote_lean_vir_tag_oid(package_root, lean_ref)
        if auto_lean_vir_oid is not None:
            selected_lean_vir_ref = lean_ref
            lean_vir_tag_oid = auto_lean_vir_oid
            rewrite_lean_vir = True

    existing_verso_cast_ref = current_pinned_release_dependency_ref(package_root, VERSO_CAST_DEPENDENCY)
    selected_verso_cast_ref: str | None = existing_verso_cast_ref
    verso_cast_tag_oid: str | None = None
    rewrite_verso_cast = False
    if verso_cast_ref is not None:
        selected_verso_cast_ref = verso_cast_ref
        verso_cast_tag_oid = resolve_remote_verso_cast_tag_oid(package_root, selected_verso_cast_ref)
        if verso_cast_tag_oid is None:
            raise SystemExit(
                f"[blueprint-harness] no matching `verso-cast` tag or commit `{selected_verso_cast_ref}` found in "
                f"`{VERSO_CAST_REPOSITORY_URL}`. Pass a release tag or full 40-character commit SHA via `--verso-cast-ref`."
            )
        rewrite_verso_cast = True

    existing_rosetta_ref = current_pinned_release_dependency_ref(package_root, ROSETTA_DEPENDENCY)
    selected_rosetta_ref: str | None = existing_rosetta_ref
    rosetta_tag_oid: str | None = None
    rewrite_rosetta = False
    if rosetta_ref is not None:
        selected_rosetta_ref = rosetta_ref
        rosetta_tag_oid = resolve_remote_rosetta_tag_oid(package_root, selected_rosetta_ref)
        if rosetta_tag_oid is None:
            raise SystemExit(
                f"[blueprint-harness] no matching `rosetta` tag or commit `{selected_rosetta_ref}` found in "
                f"`{ROSETTA_REPOSITORY_URL}`. Pass a release tag or full 40-character commit SHA via `--rosetta-ref`."
            )
        rewrite_rosetta = True

    for project_dir in managed_toolchain_project_dirs(package_root):
        rewrite_lean_toolchain(project_dir / "lean-toolchain", lean_ref)

    rewrite_pinned_verso_dependency(package_root, selected_verso_ref)
    rewrite_pinned_verso_slides_dependency(package_root, selected_verso_slides_ref)
    if selected_subverso_ref is not None:
        rewrite_pinned_subverso_dependency(package_root, selected_subverso_ref)
    if rewrite_proofwidgets and selected_proofwidgets_ref is not None:
        rewrite_pinned_proofwidgets_dependency(package_root, selected_proofwidgets_ref)
    if rewrite_lean_vir and selected_lean_vir_ref is not None:
        rewrite_pinned_lean_vir_dependency(package_root, selected_lean_vir_ref)
    if rewrite_verso_cast and selected_verso_cast_ref is not None:
        rewrite_pinned_verso_cast_dependency(package_root, selected_verso_cast_ref)
    if rewrite_rosetta and selected_rosetta_ref is not None:
        rewrite_pinned_rosetta_dependency(package_root, selected_rosetta_ref)
    rewrite_pinned_blueprint_dependency(
        package_root / "project_template",
        release_branch_from_lean_ref(lean_ref),
    )

    for project_dir in managed_toolchain_project_dirs(package_root):
        refresh_managed_manifest(package_root, project_dir)

    if validate:
        validate_bumped_toolchain(package_root)

    return ToolchainBumpResult(
        lean_ref=lean_ref,
        toolchain_spec=lean_toolchain_spec(lean_ref),
        verso_ref=selected_verso_ref,
        verso_tag_oid=verso_tag_oid,
        verso_slides_ref=selected_verso_slides_ref,
        verso_slides_tag_oid=verso_slides_tag_oid,
        subverso_ref=selected_subverso_ref,
        subverso_tag_oid=subverso_tag_oid,
        proofwidgets_ref=selected_proofwidgets_ref,
        proofwidgets_tag_oid=proofwidgets_tag_oid,
        lean_vir_ref=selected_lean_vir_ref,
        lean_vir_tag_oid=lean_vir_tag_oid,
        verso_cast_ref=selected_verso_cast_ref,
        verso_cast_tag_oid=verso_cast_tag_oid,
        rosetta_ref=selected_rosetta_ref,
        rosetta_tag_oid=rosetta_tag_oid,
    )
