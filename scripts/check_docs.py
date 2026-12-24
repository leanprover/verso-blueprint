#!/usr/bin/env python3
"""Zero-dependency documentation integrity checker for Verso Blueprint.

Verifies:
1. Relative Markdown links (inline, multiline, angle-bracket, and
   reference-style) resolve inside the repository without escaping the repo root.
2. Markdown `#anchor` targets match GFM heading slugs or explicit HTML
   `id`/`name` anchors (skipping `#L12` / `#L12-L34` line ranges).
3. Every tracked `doc/**/*.md` file (excluding `doc/roadmap/cards/` and staged
   fragments under `doc/changelog/`) is linked from `doc/README.md`.
4. Every `doc/roadmap/cards/{UPC,BPC}-*/README.md` card is linked from
   `doc/roadmap/README.md`.
5. Staged changelog fragments under `doc/changelog/` follow `- [<area>] ...`.
6. Documented `npm run <script>` and `(./)scripts/<file>` invocations exist.
"""

from __future__ import annotations

import argparse
import json
import posixpath
import re
import subprocess
import sys
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterable

REPO_SCRIPTS_PARENT = Path(__file__).resolve().parents[1]
if str(REPO_SCRIPTS_PARENT) not in sys.path:
    sys.path.insert(0, str(REPO_SCRIPTS_PARENT))

from scripts.blueprint_harness_changelog import (
    CHANGELOG_README_NAME,
    validate_changelog_fragment,
)


EXTERNAL_SCHEME_RE = re.compile(r"^(?:https?:|mailto:|file:|data:)", re.IGNORECASE)
FENCE_RE = re.compile(r"^\s*(`{3,}|~{3,})")
HEADING_RE = re.compile(r"^(#{1,6})\s+(.+?)\s*#*\s*$")
HTML_COMMENT_RE = re.compile(r"<!--.*?-->", re.DOTALL)
HTML_ANCHOR_RE = re.compile(
    r"""<(?:a|span|div|h[1-6])\s+(?:[^>]*\s+)?(?:id|name)=["']([^"']+)["']""",
    re.IGNORECASE,
)
INLINE_LINK_RE = re.compile(
    r"""!?\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\((?:<([^>\n]+)>|((?:[^()\s]|\([^()\s]*\))+))(?:\s+"[^"]*")?\)"""
)
REF_DEF_RE = re.compile(r"""^\s*\[([^\]]+)\]:\s*<?([^\s>]+)>?""")
LINE_RANGE_RE = re.compile(r"^L\d+(?:-L\d+)?$")
NPM_RUN_RE = re.compile(r"\bnpm\s+run\s+([A-Za-z0-9:_-]+)([*<.{]?)")
LOCAL_SCRIPT_RE = re.compile(
    r"(?<![A-Za-z0-9_./-])(?:\./)?scripts/([A-Za-z0-9._*<>{}$-]+)"
)
PLACEHOLDER_CHARS = frozenset("*<>{}$")


@dataclass
class MarkdownDoc:
    rel: str
    raw_lines: list[str]
    prose_lines: list[str]
    anchors: set[str]
    outgoing: list[str] = field(default_factory=list)


def slugify_heading(text: str) -> str:
    """Compute a GitHub-Flavored Markdown heading slug (preserving `_`)."""
    s = text.strip()
    s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", s)
    # Strip inline code ticks, bold/italic `*`, strikethrough `~`, and emphasis `_`
    # only at word boundaries so identifier underscores like `toggle_twice` stay intact.
    s = re.sub(r"[`*~]", "", s)
    s = re.sub(r"(?<!\w)_+|_+(?!\w)", "", s)
    s = re.sub(r"<[^>]+>", "", s)
    s = s.lower()
    out: list[str] = []
    for ch in s:
        if ch in " _-" or unicodedata.category(ch)[0] in ("L", "N"):
            out.append(ch)
    return "".join(out).replace(" ", "-")


def strip_fenced_code(lines: Iterable[str]) -> list[str]:
    """Replace fenced code-block lines with empty strings, preserving line count."""
    out: list[str] = []
    fence_char: str | None = None
    fence_len = 0
    for line in lines:
        m = FENCE_RE.match(line)
        if m:
            token = m.group(1)
            ch = token[0]
            length = len(token)
            if fence_char is None:
                # Per CommonMark, a backtick fence info string cannot contain '`'.
                if ch == "`" and "`" in line[m.end() :]:
                    out.append(line)
                    continue
                fence_char = ch
                fence_len = length
                out.append("")
                continue
            if ch == fence_char and length >= fence_len and line.strip() == token:
                fence_char = None
                fence_len = 0
                out.append("")
                continue
        out.append("" if fence_char is not None else line)
    return out


def strip_html_comments(text: str) -> str:
    """Replace HTML comments with line-preserving spaces."""
    return HTML_COMMENT_RE.sub(
        lambda m: re.sub(r"[^\n]", " ", m.group(0)),
        text,
    )


def mask_inline_code(text: str) -> str:
    """Replace inline backtick code spans with line-preserving spaces."""
    result: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        if text[i] != "`":
            result.append(text[i])
            i += 1
            continue
        tick_end = i
        while tick_end < n and text[tick_end] == "`":
            tick_end += 1
        ticks = text[i:tick_end]
        close = text.find(ticks, tick_end)
        if close == -1:
            result.append(ticks)
            i = tick_end
        else:
            span_end = close + len(ticks)
            span = text[i:span_end]
            result.append(re.sub(r"[^\n]", " ", span))
            i = span_end
    return "".join(result)


def collect_markdown_files(repo_root: Path) -> list[str]:
    """Return sorted relative POSIX paths of tracked/unignored doc Markdown files."""
    if (repo_root / ".git").exists():
        proc = subprocess.run(
            ["git", "ls-files", "--cached", "--others", "--exclude-standard", "--", "*.md"],
            cwd=repo_root,
            capture_output=True,
            text=True,
            check=True,
        )
        candidates = sorted(set(line for line in proc.stdout.splitlines() if line))
    else:
        candidates = sorted(
            p.relative_to(repo_root).as_posix() for p in repo_root.rglob("*.md")
        )

    files: list[str] = []
    for rel in candidates:
        if rel.startswith(".") and not rel.startswith(".github/"):
            continue
        if rel.startswith("tests/fixtures/") or rel.startswith("tests/test_blueprints/"):
            continue
        if (repo_root / rel).is_file():
            files.append(rel)
    return files


def load_package_scripts(repo_root: Path) -> set[str] | None:
    pkg_path = repo_root / "package.json"
    if not pkg_path.is_file():
        return None
    data = json.loads(pkg_path.read_text(encoding="utf-8"))
    scripts = data.get("scripts")
    if not isinstance(scripts, dict):
        return set()
    return set(scripts.keys())


def strip_prose_html_comments(lines: Iterable[str]) -> list[str]:
    """Strip HTML comments outside fenced code blocks, preserving line count."""
    out: list[str] = []
    prose_buf: list[str] = []
    fence_char: str | None = None
    fence_len = 0

    def flush_prose() -> None:
        if prose_buf:
            out.extend(strip_html_comments("\n".join(prose_buf)).split("\n"))
            prose_buf.clear()

    for line in lines:
        m = FENCE_RE.match(line)
        if m:
            token = m.group(1)
            ch = token[0]
            length = len(token)
            if fence_char is None:
                if not (ch == "`" and "`" in line[m.end() :]):
                    flush_prose()
                    fence_char = ch
                    fence_len = length
                    out.append(line)
                    continue
            elif ch == fence_char and length >= fence_len and line.strip() == token:
                fence_char = None
                fence_len = 0
                out.append(line)
                continue
        if fence_char is not None:
            out.append(line)
        else:
            prose_buf.append(line)
    flush_prose()
    return out


def parse_markdown_doc(repo_root: Path, rel: str) -> MarkdownDoc:
    raw_lines = (repo_root / rel).read_text(encoding="utf-8").splitlines()
    fenced_stripped = strip_fenced_code(raw_lines)
    prose_lines = strip_html_comments("\n".join(fenced_stripped)).split("\n")
    anchors: set[str] = set()
    heading_anchors: set[str] = set()

    for line in prose_lines:
        m = HEADING_RE.match(line)
        if m:
            base = slugify_heading(m.group(2))
            candidate = base
            suffix = 1
            while candidate in heading_anchors:
                candidate = f"{base}-{suffix}"
                suffix += 1
            heading_anchors.add(candidate)
            anchors.add(candidate)
        for am in HTML_ANCHOR_RE.finditer(line):
            anchors.add(am.group(1))

    return MarkdownDoc(
        rel=rel,
        raw_lines=raw_lines,
        prose_lines=prose_lines,
        anchors=anchors,
    )


def _check_link_target(
    repo_root: Path,
    doc: MarkdownDoc,
    line_no: int,
    target_raw: str,
    file_index: dict[str, MarkdownDoc],
    errors: list[str],
) -> None:
    if not target_raw or EXTERNAL_SCHEME_RE.match(target_raw):
        return
    file_part, _, anchor_part = target_raw.partition("#")
    if file_part:
        parent = posixpath.dirname(doc.rel)
        joined = posixpath.join(parent, file_part) if parent else file_part
        target_rel = posixpath.normpath(joined)
    else:
        target_rel = doc.rel

    if target_rel == ".." or target_rel.startswith("../") or target_rel.startswith("/"):
        errors.append(
            f"[broken-link] {doc.rel}:{line_no} -> {target_raw} "
            f"(escapes repo root: {target_rel})"
        )
        return

    doc.outgoing.append(target_rel)

    target_full = repo_root / target_rel
    if not target_full.exists():
        errors.append(
            f"[broken-link] {doc.rel}:{line_no} -> {target_raw} "
            f"(resolved: {target_rel})"
        )
        return

    if anchor_part and target_rel in file_index:
        if not LINE_RANGE_RE.match(anchor_part) and anchor_part not in file_index[target_rel].anchors:
            errors.append(
                f"[broken-anchor] {doc.rel}:{line_no} -> {target_raw} "
                f"(missing #{anchor_part} in {target_rel})"
            )


def check_repo(repo_root: Path) -> tuple[list[str], int]:
    """Validate documentation in `repo_root` and return `(errors, file_count)`."""
    md_files = collect_markdown_files(repo_root)
    npm_scripts = load_package_scripts(repo_root)
    file_index = {rel: parse_markdown_doc(repo_root, rel) for rel in md_files}
    errors: list[str] = []

    for rel, doc in file_index.items():
        prose_joined = mask_inline_code("\n".join(doc.prose_lines))
        masked_lines = prose_joined.split("\n")

        for m in INLINE_LINK_RE.finditer(prose_joined):
            line_no = prose_joined.count("\n", 0, m.start()) + 1
            target = m.group(2) if m.group(2) is not None else m.group(3)
            _check_link_target(repo_root, doc, line_no, target, file_index, errors)

        for idx, line in enumerate(masked_lines, start=1):
            rm = REF_DEF_RE.match(line)
            if rm:
                _check_link_target(repo_root, doc, idx, rm.group(2), file_index, errors)

        command_lines = strip_prose_html_comments(doc.raw_lines)
        for line_no, raw_line in enumerate(command_lines, start=1):
            if npm_scripts is not None:
                for sm in NPM_RUN_RE.finditer(raw_line):
                    script = sm.group(1)
                    trailing = sm.group(2)
                    if (
                        trailing in ("*", "<", "{")
                        or script.endswith(":")
                        or any(ch in script for ch in PLACEHOLDER_CHARS)
                    ):
                        continue
                    if script not in npm_scripts:
                        errors.append(
                            f"[missing-npm-script] {rel}:{line_no} -> npm run {script}"
                        )

            for lm in LOCAL_SCRIPT_RE.finditer(raw_line):
                script_name = lm.group(1).rstrip(".,;:")
                if not script_name or any(ch in script_name for ch in PLACEHOLDER_CHARS):
                    continue
                in_root = (repo_root / "scripts" / script_name).is_file()
                in_template = (repo_root / "project_template" / "scripts" / script_name).is_file()
                if not in_root and not in_template:
                    errors.append(
                        f"[missing-script] {rel}:{line_no} -> scripts/{script_name}"
                    )

    # Check doc/README.md index coverage (excluding roadmap cards and staged changelog fragments).
    docs_index = file_index.get("doc/README.md")
    if docs_index is None:
        errors.append("[missing-index] doc/README.md not found")
    else:
        indexed = set(docs_index.outgoing)
        for rel in md_files:
            is_changelog_fragment = (
                rel.startswith("doc/changelog/")
                and rel != f"doc/changelog/{CHANGELOG_README_NAME}"
            )
            if (
                rel.startswith("doc/")
                and rel != "doc/README.md"
                and not rel.startswith("doc/roadmap/cards/")
                and not is_changelog_fragment
                and rel not in indexed
            ):
                errors.append(f"[unindexed-doc] {rel} is not linked from doc/README.md")

    # Validate staged changelog fragments under doc/changelog/.
    for rel in md_files:
        if rel.startswith("doc/changelog/") and rel != f"doc/changelog/{CHANGELOG_README_NAME}":
            for frag_err in validate_changelog_fragment(repo_root / rel):
                errors.append(f"[invalid-changelog-fragment] {frag_err}")

    # Check doc/roadmap/README.md UPC-* and BPC-* card index coverage.
    roadmap_cards = [
        rel
        for rel in md_files
        if rel.startswith(("doc/roadmap/cards/UPC-", "doc/roadmap/cards/BPC-"))
        and rel.endswith("/README.md")
    ]
    roadmap_index = file_index.get("doc/roadmap/README.md")
    if roadmap_cards and roadmap_index is None:
        errors.append("[missing-index] doc/roadmap/README.md not found")
    elif roadmap_index is not None:
        indexed_cards = set(roadmap_index.outgoing)
        for rel in roadmap_cards:
            if rel not in indexed_cards:
                errors.append(
                    f"[unindexed-card] {rel} is not linked from doc/roadmap/README.md"
                )

    return errors, len(md_files)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parents[1],
        help="Repository root to check (defaults to the package root).",
    )
    args = parser.parse_args(argv)
    errors, count = check_repo(args.repo_root.resolve())
    if errors:
        plural = "" if len(errors) == 1 else "s"
        print(
            f"Documentation check failed ({len(errors)} issue{plural}):",
            file=sys.stderr,
        )
        for err in errors:
            print(f"  {err}", file=sys.stderr)
        return 1
    print(
        f"check_docs ok ({count} markdown files verified: links, anchors, doc/README.md index, roadmap cards, scripts)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
