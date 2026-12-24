#!/usr/bin/env python3
"""Check overlapping dependency pins between VersoBlueprint and mathlib4.

Compares `lake-manifest.json` in this repository against the matching
`leanprover-community/mathlib4` release manifest (selected from `lean-toolchain`
unless overridden with `--mathlib-ref` or `--mathlib-manifest`).

- Direct dependencies (`inherited: false` in `verso-blueprint`) that overlap
  with Mathlib (for example `proofwidgets`) fail the check on commit or URL
  mismatch because VersoBlueprint pins them directly in `lakefile.lean`.
- Inherited dependencies (`inherited: true`, for example `plausible` or `Cli`
  pulled through `verso`) are reported as warnings by default and fail only
  when `--strict-inherited` is passed.
"""

from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
import json
from pathlib import Path
import re
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

PACKAGE_ROOT = Path(__file__).resolve().parents[1]

if str(PACKAGE_ROOT) not in sys.path:
    sys.path.insert(0, str(PACKAGE_ROOT))

from scripts.blueprint_harness_releases import clean_lean_ref

DEFAULT_MATHLIB_REPO = "leanprover-community/mathlib4"
DEFAULT_RAW_BASE_URL = "https://raw.githubusercontent.com"
DEFAULT_TIMEOUT_SECONDS = 20.0
GIT_URL_NORMALIZE_RE = re.compile(
    r"^(?:https?://|ssh://git@|git@)(?P<host>[^/:]+)[:/](?P<path>.+?)(?:\.git)?/?$"
)


class MathlibManifestNotFoundError(RuntimeError):
    """Raised when no `lake-manifest.json` exists for the requested Mathlib ref."""


class MathlibManifestFetchError(RuntimeError):
    """Raised when fetching the remote Mathlib manifest fails transiently."""


@dataclass(frozen=True)
class ManifestPackage:
    name: str
    url: str
    rev: str
    input_rev: str | None
    inherited: bool
    sub_dir: str | None


@dataclass(frozen=True)
class OverlapEntry:
    package: str
    mathlib_package: str
    inherited: bool
    status: str  # "aligned" | "direct_skew" | "inherited_skew"
    vbp_url: str
    mathlib_url: str
    vbp_rev: str
    mathlib_rev: str
    vbp_input_rev: str | None
    mathlib_input_rev: str | None


@dataclass(frozen=True)
class AlignmentReport:
    toolchain_ref: str
    mathlib_ref: str
    mathlib_source: str
    overlaps: tuple[OverlapEntry, ...]

    @property
    def direct_skews(self) -> tuple[OverlapEntry, ...]:
        return tuple(entry for entry in self.overlaps if entry.status == "direct_skew")

    @property
    def inherited_skews(self) -> tuple[OverlapEntry, ...]:
        return tuple(entry for entry in self.overlaps if entry.status == "inherited_skew")

    @property
    def aligned(self) -> tuple[OverlapEntry, ...]:
        return tuple(entry for entry in self.overlaps if entry.status == "aligned")

    def ok(self, *, strict_inherited: bool = False) -> bool:
        if self.direct_skews:
            return False
        if strict_inherited and self.inherited_skews:
            return False
        return True

    def to_json_dict(self, *, strict_inherited: bool = False) -> dict[str, object]:
        return {
            "toolchain_ref": self.toolchain_ref,
            "mathlib_ref": self.mathlib_ref,
            "mathlib_source": self.mathlib_source,
            "ok": self.ok(strict_inherited=strict_inherited),
            "strict_inherited": strict_inherited,
            "direct_skew_count": len(self.direct_skews),
            "inherited_skew_count": len(self.inherited_skews),
            "aligned_count": len(self.aligned),
            "overlaps": [asdict(entry) for entry in self.overlaps],
        }


def normalize_git_url(url: str) -> str:
    cleaned = url.strip()
    match = GIT_URL_NORMALIZE_RE.fullmatch(cleaned)
    if match is None:
        return cleaned.rstrip("/").lower()
    host = match.group("host").lower()
    path = match.group("path").rstrip("/").lower()
    return f"{host}/{path}"


def normalize_package_name(name: str) -> str:
    return name.strip().strip("«»").lower()


def load_manifest_packages(manifest_data: dict[str, object], *, source: str) -> list[ManifestPackage]:
    raw_packages = manifest_data.get("packages")
    if not isinstance(raw_packages, list):
        raise ValueError(f"Expected `packages` list in Lake manifest `{source}`")
    packages: list[ManifestPackage] = []
    for raw in raw_packages:
        if not isinstance(raw, dict):
            continue
        if raw.get("type") != "git":
            continue
        name = raw.get("name")
        url = raw.get("url")
        rev = raw.get("rev")
        if not isinstance(name, str) or not isinstance(url, str) or not isinstance(rev, str):
            continue
        input_rev = raw.get("inputRev")
        sub_dir = raw.get("subDir")
        packages.append(
            ManifestPackage(
                name=name,
                url=url,
                rev=rev.lower(),
                input_rev=input_rev if isinstance(input_rev, str) else None,
                inherited=bool(raw.get("inherited", False)),
                sub_dir=sub_dir if isinstance(sub_dir, str) else None,
            )
        )
    return packages


def load_manifest_file(path: Path) -> list[ManifestPackage]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object in `{path}`")
    return load_manifest_packages(data, source=str(path))


def fetch_mathlib_manifest(
    mathlib_ref: str,
    *,
    repo: str = DEFAULT_MATHLIB_REPO,
    raw_base_url: str = DEFAULT_RAW_BASE_URL,
    timeout: float = DEFAULT_TIMEOUT_SECONDS,
    attempts: int = 2,
    retry_delay: float = 1.0,
) -> tuple[str, list[ManifestPackage]]:
    url = f"{raw_base_url.rstrip('/')}/{repo}/{mathlib_ref}/lake-manifest.json"
    request = Request(url, headers={"User-Agent": "verso-blueprint-mathlib-pin-check/1"})
    payload: str | None = None
    last_error: MathlibManifestFetchError | None = None
    for attempt in range(max(1, attempts)):
        try:
            with urlopen(request, timeout=timeout) as response:
                payload = response.read().decode("utf-8")
            break
        except HTTPError as exc:
            if exc.code == 404:
                raise MathlibManifestNotFoundError(
                    f"No mathlib4 lake-manifest.json found at `{url}` (HTTP 404)."
                ) from exc
            last_error = MathlibManifestFetchError(
                f"Failed to fetch `{url}`: HTTP {exc.code} {exc.reason}"
            )
            if attempt + 1 < max(1, attempts) and exc.code >= 500:
                time.sleep(retry_delay)
                continue
            raise last_error from exc
        except (URLError, TimeoutError, OSError) as exc:
            reason = getattr(exc, "reason", exc)
            last_error = MathlibManifestFetchError(f"Failed to fetch `{url}`: {reason}")
            if attempt + 1 < max(1, attempts):
                time.sleep(retry_delay)
                continue
            raise last_error from exc

    assert payload is not None
    data = json.loads(payload)
    if not isinstance(data, dict):
        raise ValueError(f"Expected JSON object from `{url}`")
    return url, load_manifest_packages(data, source=url)


def compare_manifests(
    vbp_packages: list[ManifestPackage],
    mathlib_packages: list[ManifestPackage],
    *,
    toolchain_ref: str,
    mathlib_ref: str,
    mathlib_source: str,
) -> AlignmentReport:
    mathlib_by_name = {normalize_package_name(pkg.name): pkg for pkg in mathlib_packages}
    mathlib_by_repo = {
        (normalize_git_url(pkg.url), pkg.sub_dir or ""): pkg for pkg in mathlib_packages
    }

    overlaps: list[OverlapEntry] = []
    for pkg in sorted(vbp_packages, key=lambda item: (item.inherited, normalize_package_name(item.name))):
        match = mathlib_by_name.get(normalize_package_name(pkg.name))
        if match is None:
            match = mathlib_by_repo.get((normalize_git_url(pkg.url), pkg.sub_dir or ""))
        if match is None:
            continue

        same_url = normalize_git_url(pkg.url) == normalize_git_url(match.url)
        same_rev = pkg.rev == match.rev
        if same_url and same_rev:
            status = "aligned"
        elif pkg.inherited:
            status = "inherited_skew"
        else:
            status = "direct_skew"

        overlaps.append(
            OverlapEntry(
                package=pkg.name,
                mathlib_package=match.name,
                inherited=pkg.inherited,
                status=status,
                vbp_url=pkg.url,
                mathlib_url=match.url,
                vbp_rev=pkg.rev,
                mathlib_rev=match.rev,
                vbp_input_rev=pkg.input_rev,
                mathlib_input_rev=match.input_rev,
            )
        )

    return AlignmentReport(
        toolchain_ref=toolchain_ref,
        mathlib_ref=mathlib_ref,
        mathlib_source=mathlib_source,
        overlaps=tuple(overlaps),
    )


def format_report(report: AlignmentReport, *, strict_inherited: bool = False) -> str:
    lines = [
        f"[mathlib-pins] toolchain={report.toolchain_ref} mathlib_ref={report.mathlib_ref}",
        f"[mathlib-pins] mathlib_manifest={report.mathlib_source}",
    ]
    if not report.overlaps:
        lines.append("[mathlib-pins] no overlapping Git dependencies found.")
        return "\n".join(lines)

    for entry in report.overlaps:
        scope = "inherited" if entry.inherited else "direct"
        vbp_short = entry.vbp_rev[:12]
        mathlib_short = entry.mathlib_rev[:12]
        if entry.status == "aligned":
            lines.append(
                f"  OK      {entry.package} ({scope}): {vbp_short} "
                f"(vbp={entry.vbp_input_rev or '-'}, mathlib={entry.mathlib_input_rev or '-'})"
            )
        elif entry.status == "direct_skew":
            lines.append(
                f"  ERROR   {entry.package} ({scope}): vbp={vbp_short} ({entry.vbp_input_rev or '-'}) "
                f"!= mathlib={mathlib_short} ({entry.mathlib_input_rev or '-'})"
            )
        else:
            level = "ERROR" if strict_inherited else "WARNING"
            lines.append(
                f"  {level:<7} {entry.package} ({scope}): vbp={vbp_short} ({entry.vbp_input_rev or '-'}) "
                f"!= mathlib={mathlib_short} ({entry.mathlib_input_rev or '-'})"
            )

    if report.direct_skews:
        names = ", ".join(entry.package for entry in report.direct_skews)
        lines.append(
            f"[mathlib-pins] FAIL: direct dependency pin skew against mathlib4 ({names}). "
            "Update the pin in `lakefile.lean` and run `lake update` so Mathlib consumers keep cache compatibility."
        )
    elif strict_inherited and report.inherited_skews:
        names = ", ".join(entry.package for entry in report.inherited_skews)
        lines.append(
            f"[mathlib-pins] FAIL: inherited dependency pin skew against mathlib4 ({names}) with --strict-inherited."
        )
    elif report.inherited_skews:
        names = ", ".join(entry.package for entry in report.inherited_skews)
        lines.append(
            f"[mathlib-pins] PASS with advisory warnings: direct pins match mathlib4; "
            f"inherited overlap(s) differ via upstream dependencies ({names}). "
            "Downstream Mathlib workspaces should list `require mathlib` after `VersoBlueprint`."
        )
    else:
        lines.append("[mathlib-pins] PASS: all overlapping dependencies match mathlib4.")

    return "\n".join(lines)


def check_pin_alignment(
    *,
    package_root: Path = PACKAGE_ROOT,
    manifest_path: Path | None = None,
    toolchain_path: Path | None = None,
    mathlib_ref: str | None = None,
    mathlib_manifest_path: Path | None = None,
    mathlib_repo: str = DEFAULT_MATHLIB_REPO,
) -> AlignmentReport:
    resolved_manifest = manifest_path or (package_root / "lake-manifest.json")
    resolved_toolchain = toolchain_path or (package_root / "lean-toolchain")
    toolchain_ref = clean_lean_ref(resolved_toolchain.read_text(encoding="utf-8"))
    selected_mathlib_ref = clean_lean_ref(mathlib_ref) if mathlib_ref is not None else toolchain_ref

    vbp_packages = load_manifest_file(resolved_manifest)
    if mathlib_manifest_path is not None:
        mathlib_source = str(mathlib_manifest_path)
        mathlib_packages = load_manifest_file(mathlib_manifest_path)
    else:
        mathlib_source, mathlib_packages = fetch_mathlib_manifest(
            selected_mathlib_ref,
            repo=mathlib_repo,
        )

    return compare_manifests(
        vbp_packages,
        mathlib_packages,
        toolchain_ref=toolchain_ref,
        mathlib_ref=selected_mathlib_ref,
        mathlib_source=mathlib_source,
    )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Verify that VersoBlueprint's direct Lake dependency pins match "
            "leanprover-community/mathlib4 for the active Lean toolchain."
        )
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=None,
        help="Path to VersoBlueprint's lake-manifest.json (defaults to repo root).",
    )
    parser.add_argument(
        "--toolchain",
        type=Path,
        default=None,
        help="Path to lean-toolchain (defaults to repo root).",
    )
    parser.add_argument(
        "--mathlib-ref",
        default=None,
        help="Git ref in mathlib4 to compare against (defaults to the Lean toolchain ref).",
    )
    parser.add_argument(
        "--mathlib-manifest",
        type=Path,
        default=None,
        help="Local mathlib4 lake-manifest.json path for offline checks and tests.",
    )
    parser.add_argument(
        "--mathlib-repo",
        default=DEFAULT_MATHLIB_REPO,
        help=f"GitHub repository slug for mathlib4 (default: {DEFAULT_MATHLIB_REPO}).",
    )
    parser.add_argument(
        "--strict-inherited",
        action="store_true",
        help="Fail on inherited (transitive) dependency skew in addition to direct dependency skew.",
    )
    parser.add_argument(
        "--allow-missing-mathlib-ref",
        action="store_true",
        help="Exit 0 with a notice when mathlib4 has not yet published a manifest for the toolchain ref (for example brand-new RCs).",
    )
    parser.add_argument(
        "--allow-network-error",
        action="store_true",
        help="Exit 0 with a notice when fetching the remote mathlib4 manifest fails due to a transient network/HTTP error.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit the comparison report as JSON.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        report = check_pin_alignment(
            package_root=PACKAGE_ROOT,
            manifest_path=args.manifest,
            toolchain_path=args.toolchain,
            mathlib_ref=args.mathlib_ref,
            mathlib_manifest_path=args.mathlib_manifest,
            mathlib_repo=args.mathlib_repo,
        )
    except MathlibManifestNotFoundError as exc:
        if args.allow_missing_mathlib_ref:
            message = f"[mathlib-pins] SKIP: {exc}"
            if args.json:
                print(json.dumps({"skipped": True, "reason": str(exc)}, indent=2))
            else:
                print(message)
            return 0
        print(f"[mathlib-pins] ERROR: {exc}", file=sys.stderr)
        return 1
    except MathlibManifestFetchError as exc:
        if args.allow_network_error:
            message = f"[mathlib-pins] SKIP: {exc}"
            if args.json:
                print(json.dumps({"skipped": True, "reason": str(exc)}, indent=2))
            else:
                print(message)
            return 0
        print(f"[mathlib-pins] ERROR: {exc}", file=sys.stderr)
        return 1
    except (OSError, RuntimeError, ValueError, json.JSONDecodeError) as exc:
        print(f"[mathlib-pins] ERROR: {exc}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(report.to_json_dict(strict_inherited=args.strict_inherited), indent=2))
    else:
        print(format_report(report, strict_inherited=args.strict_inherited))
    return 0 if report.ok(strict_inherited=args.strict_inherited) else 1


if __name__ == "__main__":
    raise SystemExit(main())
