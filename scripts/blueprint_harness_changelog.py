"""Staged changelog fragment validation and release assembly for `CHANGES.md`."""

from __future__ import annotations

import re
from pathlib import Path


CHANGELOG_DIR_REL = Path("doc/changelog")
CHANGELOG_FILE_REL = Path("CHANGES.md")
CHANGELOG_README_NAME = "README.md"
CHANGELOG_BULLET_RE = re.compile(r"^\s*-\s+\[([a-z][a-z0-9-]*)\]\s+\S")
RELEASE_HEADING_RE = re.compile(r"^#\s+(.+?)\s*$")
VERSION_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")


def changelog_dir(repo_root: Path) -> Path:
    return repo_root / CHANGELOG_DIR_REL


def changelog_file(repo_root: Path) -> Path:
    return repo_root / CHANGELOG_FILE_REL


def collect_changelog_fragments(repo_root: Path) -> list[Path]:
    """Return sorted staged fragment paths under `doc/changelog/` (excluding `README.md`)."""
    directory = changelog_dir(repo_root)
    if not directory.is_dir():
        return []
    return sorted(
        path
        for path in directory.iterdir()
        if path.is_file() and path.suffix == ".md" and path.name != CHANGELOG_README_NAME
    )


def parse_fragment_entries(path: Path) -> tuple[list[list[str]], list[str]]:
    """Parse a staged fragment into normalized bullet blocks and validation errors."""
    raw_lines = path.read_text(encoding="utf-8").splitlines()
    entries: list[list[str]] = []
    errors: list[str] = []
    current: list[str] | None = None

    for line_no, raw_line in enumerate(raw_lines, start=1):
        line = raw_line.rstrip()
        if not line.strip():
            if current is not None:
                entries.append(current)
                current = None
            continue
        if CHANGELOG_BULLET_RE.match(line):
            if current is not None:
                entries.append(current)
            # Normalize leading bullet indentation to ` - [area] ...`.
            current = [" " + line.lstrip()]
            continue
        if current is not None and raw_line.startswith("  "):
            current.append("   " + line.lstrip())
            continue
        errors.append(
            f"{path.as_posix()}:{line_no}: expected `- [<area>] <summary>` bullet or indented continuation"
        )

    if current is not None:
        entries.append(current)

    if not entries and not errors:
        errors.append(f"{path.as_posix()}: changelog fragment is empty")

    return entries, errors


def validate_changelog_fragment(path: Path) -> list[str]:
    """Validate one staged changelog fragment and return any error messages."""
    _, errors = parse_fragment_entries(path)
    return errors


def validate_all_changelog_fragments(repo_root: Path) -> tuple[list[Path], list[str]]:
    """Validate every staged fragment under `doc/changelog/`."""
    fragments = collect_changelog_fragments(repo_root)
    errors: list[str] = []
    for fragment in fragments:
        errors.extend(validate_changelog_fragment(fragment))
    return fragments, errors


def render_release_section(version: str, fragments: list[Path]) -> str:
    """Render a release section from validated fragment files."""
    all_entries: list[str] = []
    for fragment in fragments:
        entries, errors = parse_fragment_entries(fragment)
        if errors:
            raise ValueError("; ".join(errors))
        for entry_lines in entries:
            all_entries.append("\n".join(entry_lines))
    if not all_entries:
        raise ValueError("No changelog entries found in staged fragments")
    body = "\n\n".join(all_entries)
    return f"# {version}\n------------------------------\n\n{body}\n"


def insert_release_section(existing_text: str, version: str, section: str) -> str:
    """Insert `section` before the first existing `# <release>` heading in `CHANGES.md`."""
    lines = existing_text.splitlines()
    first_release_idx: int | None = None
    for idx, line in enumerate(lines):
        m = RELEASE_HEADING_RE.match(line)
        if not m:
            continue
        heading = m.group(1).strip()
        if heading.lower() == "changelog":
            continue
        if heading == version:
            raise ValueError(f"CHANGES.md already contains a section for `{version}`")
        if first_release_idx is None:
            first_release_idx = idx

    section_clean = section.rstrip("\n")
    if first_release_idx is None:
        prefix = existing_text.rstrip("\n")
        if not prefix:
            return section_clean + "\n"
        return f"{prefix}\n\n{section_clean}\n"

    prefix = "\n".join(lines[:first_release_idx]).rstrip("\n")
    suffix = "\n".join(lines[first_release_idx:]).lstrip("\n")
    if prefix:
        return f"{prefix}\n\n{section_clean}\n\n{suffix}\n"
    return f"{section_clean}\n\n{suffix}\n"


def assemble_changelog(
    repo_root: Path,
    version: str,
    *,
    dry_run: bool = False,
    keep_fragments: bool = False,
) -> tuple[str, list[Path]]:
    """Assemble staged fragments into `CHANGES.md` for `version`."""
    clean_version = version.strip()
    if not clean_version or not VERSION_RE.match(clean_version):
        raise ValueError(
            f"Invalid release version `{version}`; expected an identifier like `v4.37.0` or `v4.37.1-bp.1`"
        )
    fragments, errors = validate_all_changelog_fragments(repo_root)
    if errors:
        raise ValueError("Invalid staged changelog fragments:\n  " + "\n  ".join(errors))
    if not fragments:
        raise ValueError(f"No staged changelog fragments found under `{CHANGELOG_DIR_REL.as_posix()}/`")

    section = render_release_section(clean_version, fragments)
    target = changelog_file(repo_root)
    existing = target.read_text(encoding="utf-8") if target.is_file() else ""
    updated = insert_release_section(existing, clean_version, section)

    if not dry_run:
        target.write_text(updated, encoding="utf-8")
        if not keep_fragments:
            for fragment in fragments:
                fragment.unlink()

    return section, fragments
