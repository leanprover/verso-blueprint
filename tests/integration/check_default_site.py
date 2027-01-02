#!/usr/bin/env python3
"""End-to-end tests for optional `<Lib>/Site.lean` default `<Lib>.Blueprint` builds."""

from __future__ import annotations

import difflib
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
LEAN_LOW_PRIORITY = PACKAGE_ROOT / "scripts" / "lean-low-priority"
VBP = PACKAGE_ROOT / ".lake" / "build" / "bin" / "vbp"
LEAN_TOOLCHAIN = (PACKAGE_ROOT / "lean-toolchain").read_text(encoding="utf-8")


def fixture_env() -> dict[str, str]:
    env = os.environ.copy()
    env.pop("VBP_SITE_SOURCE_FILE", None)
    return env


def run_vbp(cwd: Path, *args: str, timeout: int = 180) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(LEAN_LOW_PRIORITY), "lake", "env", str(VBP), *args],
        cwd=cwd,
        env=fixture_env(),
        check=False,
        text=True,
        capture_output=True,
        timeout=timeout,
    )


def snapshot_tree(root: Path) -> dict[str, bytes]:
    return {
        path.relative_to(root).as_posix(): path.read_bytes()
        for path in sorted(root.rglob("*"))
        if path.is_file()
    }


def normalize_build_stamp(rel_path: str, raw: bytes) -> bytes:
    if rel_path.endswith("build-metadata.json"):
        data = json.loads(raw.decode("utf-8"))
        for key in ("builtAt", "compiledAt", "generatedAt", "timestamp"):
            if key in data:
                data[key] = "<normalized>"
        return json.dumps(data, sort_keys=True).encode("utf-8")
    if rel_path.endswith(".html"):
        text = raw.decode("utf-8")
        text = re.sub(
            r'(<span class="bp_build_metadata_label">Compiled</span><span class="bp_build_metadata_value">)\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z(</span>)',
            r"\1<normalized>\2",
            text,
        )
        return text.encode("utf-8")
    return raw


def write_lakefile(project: Path, body: str, *, name: str = "SiteDiscovery") -> None:
    (project / "lakefile.toml").write_text(
        f'name = "{name}"\n'
        f'packagesDir = {json.dumps(str(PACKAGE_ROOT / ".lake" / "packages"), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(PACKAGE_ROOT), ensure_ascii=False)}\n'
        + body,
        encoding="utf-8",
    )


def discover(project: Path) -> dict:
    result = run_vbp(project, "discover", timeout=90)
    if result.returncode != 0:
        raise SystemExit(f"discover failed: {result!r}")
    return json.loads(result.stdout)


def write_module_site(lib: Path) -> Path:
    site = lib / "Site.lean"
    site.write_text(
        f"module\npublic import VersoBlueprint.Site\npublic import {lib.name}.Blueprint\n"
        f"public def {lib.name}.site : Informal.SiteBuild := fun capture args =>\n"
        f"  Informal.buildSite capture (%doc {lib.name}.Blueprint) args\n",
        encoding="utf-8",
    )
    return site


def policy_obligations(manifest: dict) -> list[dict]:
    return [row["spec"]["policy"]["obligation"] for row in manifest["frontier"]["relations"]
            if "policy" in row["spec"]]


def check_parity_and_extensions(proj: Path) -> None:
    """Case 1: deterministic parity with/without Site.lean, custom extension, library options."""
    # A path dependency owns Facts.Claim even though the consumer contains
    # a shadow at the same module-relative path, with the same declaration.
    vendor = proj / "Vendor"
    (vendor / "Src/Facts").mkdir(parents=True)
    (vendor / "lakefile.toml").write_text(
        'name = "Vendor"\n[[lean_lib]]\nname = "Facts"\nsrcDir = "Src"\n', encoding="utf-8"
    )
    claim = "module\npublic def remoteWitness : Nat := 2\n"
    (vendor / "Src/Facts/Claim.lean").write_text(claim, encoding="utf-8")
    (proj / "Facts").mkdir()
    (proj / "Facts/Claim.lean").write_text(claim, encoding="utf-8")
    write_lakefile(
        proj,
        "[leanOptions]\n"
        'experimental.module = true\n'
        'weak.verso.blueprint.project = "PkgFallback"\n'
        'weak.verso.blueprint.standardPolicy = false\n'
        '[[require]]\nname = "Vendor"\npath = "Vendor"\n'
        '[[lean_lib]]\nname = "ParityLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LibOverride"\n'
        'weak.verso.blueprint.standardPolicy = true\n'
        'weak.trace.blueprint.capture = true\n'
        'weak.verso.blueprint.externalCode.sourceLinkTemplate = "https://example.org/{relpath}#L{line}"\n'
        '[[lean_lib]]\nname = "Main"\nsrcDir = "src"\n'
        '[[lean_lib]]\nname = "Unrelated"\nsrcDir = "other"\n',
    )
    # MD4Lean also ships an executable Main. Only our library owns this import.
    (proj / "src").mkdir()
    provider = proj / "src/Main.lean"
    provider.write_text("module\npublic def parityWitness : Nat := 7\n", encoding="utf-8")
    (proj / "other/ParityLib").mkdir(parents=True)
    (proj / "ParityLib").mkdir()
    (proj / "ParityLib/Extension.lean").write_text(
        "module\n\n"
        "public import VersoManual\n"
        "public meta import VersoManual\n\n"
        "public section\n\n"
        "open Verso Doc Genre Manual Output Html\n\n"
        "inline_extension Inline.parityTag where\n"
        "  traverse _ _ _ := pure none\n"
        "  toTeX := none\n"
        "  toHtml := some fun go _ _ content => do\n"
        '    pure <| .element "span" #[("class", "parity-custom-ext")] (.seq (← content.mapM go))\n\n'
        "public meta section\n\n"
        "@[role_expander parityTag]\n"
        "def parityTag : Verso.Doc.Elab.RoleExpander\n"
        "  | #[], contents => do\n"
        "    let contents ← contents.mapM Verso.Doc.Elab.elabInline\n"
        "    pure #[← ``(Verso.Doc.Inline.other (Inline.parityTag) #[$contents,*])]\n"
        "  | _, _ => Lean.Elab.throwUnsupportedSyntax\n",
        encoding="utf-8",
    )
    (proj / "ParityLib/Blueprint.lean").write_text(
        "module\n\n"
        "public import Verso\n"
        "public import VersoManual\n"
        "public import VersoBlueprint\n"
        "public import Main\n"
        "public import Facts.Claim\n"
        "public import ParityLib.Extension\n\n"
        "open Verso.Genre Manual Informal\n\n"
        '#doc (Manual) "Parity Book" =>\n\n'
        "Custom extension: {parityTag}[custom extension body].\n\n"
        ':::definition "parity.import" (lean := "parityWitness")\nA number.\n:::\n\n'
        ':::definition "parity.dependency" (lean := "remoteWitness")\nA dependency.\n:::\n\n'
        ':::definition "parity.inline"\nIts successor.\n:::\n\n'
        '```lean "parity.inline"\ndef parityNext := parityWitness + 1\n```\n\n'
        ':::theorem "parity.thm" (lean := "Nat.add_zero")\n'
        "Zero is a right identity for addition.\n"
        ":::\n\n"
        "{blueprint_graph}\n"
        "{blueprint_summary}\n",
        encoding="utf-8",
    )
    site_file = write_module_site(proj / "ParityLib")

    # Both builders must select the right files with competing copies on LEAN_SRC_PATH.
    (proj / "other/Main.lean").write_text(
        provider.read_text(encoding="utf-8").replace(":= 7", ":= 9"), encoding="utf-8"
    )
    shutil.copyfile(proj / "ParityLib/Blueprint.lean", proj / "other/ParityLib/Blueprint.lean")

    r_custom = run_vbp(proj, "build", "--output", "out-custom")
    if r_custom.returncode != 0:
        raise SystemExit(f"Case 1 custom build failed: {r_custom!r}")

    site_file.unlink()

    disc = discover(proj)
    if (
        disc.get("siteModule") != "ParityLib.Blueprint"
        or disc.get("siteDecl") is not None
        or not str(disc.get("siteFile", "")).endswith("ParityLib/Blueprint.lean")
        or disc.get("topLevelBlueprintModuleGuess") != "ParityLib.Blueprint"
        or disc.get("discoveryErrors") != []
    ):
        raise SystemExit(f"Case 1 default discover payload unexpected: {disc!r}")

    r_default = run_vbp(proj, "build", "--output", "out-default")
    if r_default.returncode != 0:
        raise SystemExit(f"Case 1 default build failed: {r_default!r}")

    for build in (r_custom, r_default):
        stages = re.findall(r"\[blueprint\.capture\] (\w+):", build.stdout + build.stderr)
        if stages != ["resolveInventory", "configuredPolicies", "collect", "elaborate"]:
            raise SystemExit(f"Unexpected capture stages for {build.args!r}: {stages!r}")

    custom_files = snapshot_tree(proj / "out-custom")
    default_files = snapshot_tree(proj / "out-default")
    if set(custom_files.keys()) != set(default_files.keys()):
        raise SystemExit(
            f"Case 1 file sets differ: custom-only={sorted(set(custom_files) - set(default_files))}, "
            f"default-only={sorted(set(default_files) - set(custom_files))}"
        )
    for rel in sorted(custom_files):
        lhs = normalize_build_stamp(rel, custom_files[rel])
        rhs = normalize_build_stamp(rel, default_files[rel])
        if lhs != rhs:
            diff_preview = ""
            try:
                diff_lines = list(
                    difflib.unified_diff(
                        lhs.decode("utf-8").splitlines(),
                        rhs.decode("utf-8").splitlines(),
                        fromfile=f"custom/{rel}",
                        tofile=f"default/{rel}",
                        lineterm="",
                    )
                )
                diff_preview = "\n" + "\n".join(diff_lines[:40])
            except UnicodeDecodeError:
                pass
            raise SystemExit(
                f"Case 1 file mismatch at {rel}: "
                f"custom={hashlib.sha256(lhs).hexdigest()[:12]} default={hashlib.sha256(rhs).hexdigest()[:12]}"
                f"{diff_preview}"
            )

    index_html = (proj / "out-default/html-multi/index.html").read_text(encoding="utf-8")
    if '<span class="parity-custom-ext">custom extension body</span>' not in index_html:
        raise SystemExit("Case 1 custom Verso extension missing from default-site HTML")

    # Origin alone comes from the chapter. Check that the library's enabled
    # standard rule also reached capture, overriding the package's false.
    manifest = json.loads(default_files["html-multi/-verso-data/blueprint-manifest.json"])
    policies = policy_obligations(manifest)
    if not policies or any(o["source"]["origin"] != "LibOverride" or o["target"]["origin"] != "LibOverride"
                           for o in policies):
        raise SystemExit(f"Case 1 expected library policy and project overrides: {policies!r}")

    def check_link(line: int) -> None:
        result = run_vbp(proj, "query", "--site", "out-default", "node", "parity.import")
        expected = f"https://example.org/src/Main.lean#L{line}"
        page = (proj / "out-default/html-multi/index.html").read_text(encoding="utf-8")
        if result.returncode or expected not in result.stdout or expected not in page:
            raise SystemExit(f"Expected {expected} on the page and in the node query: {result!r}")

    check_link(2)
    # The file parity check above covers both builders. Inspect the selected
    # paths as well, since both could agree on an incorrect or missing location.
    rows = manifest["previews"]
    for kind in ("inlineLeanCode", "block"):
        paths = {(row["sourceLocation"]["location"] or {}).get("path")
                 for row in rows if row["targetKind"] == kind}
        if paths != {"ParityLib/Blueprint.lean"}:
            raise SystemExit(f"Expected the captured chapter for {kind}, got {paths}")
    declarations = {row["label"]: row["sourceLocation"]["location"]
                    for row in rows if row["targetKind"] == "leanDecl"}
    remote = declarations.get("remoteWitness") or {}
    if remote.get("path") != "Vendor/Src/Facts/Claim.lean" or remote.get("href") != (
        "https://example.org/Vendor/Src/Facts/Claim.lean#L2"
    ):
        raise SystemExit(f"Expected the source selected in the path dependency, got {remote}")
    core = declarations.get("Nat.add_zero") or {}
    if not core.get("path", "").startswith("Init/") or core.get("href") is not None:
        raise SystemExit(f"Expected a portable toolchain location without a workspace URL, got {core}")
    provider.write_text("-- shifted\n" + provider.read_text(encoding="utf-8"), encoding="utf-8")
    edited = run_vbp(proj, "build", "--output", "out-default")
    if edited.returncode:
        raise SystemExit(f"Edited build failed: {edited!r}")
    check_link(3)


def check_broken_site_never_falls_back(proj: Path) -> None:
    """Case 2: P/Site.lean without a valid P.site is an error, never falls through to P.Blueprint."""
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "BrokenLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "BrokenProj"\n'
        'weak.verso.blueprint.standardPolicy = false\n',
    )
    (proj / "BrokenLib").mkdir()
    (proj / "BrokenLib/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Broken Fallback Test" =>\n'
        ':::theorem "broken.thm"\nBody.\n:::\n',
        encoding="utf-8",
    )
    site_file = proj / "BrokenLib/Site.lean"
    site_file.write_text("def BrokenLib.siteConfig : Nat := 1\n", encoding="utf-8")

    disc = discover(proj)
    if disc.get("siteModule") != "BrokenLib.Site" or disc.get("siteDecl") != "BrokenLib.site":
        raise SystemExit(f"Case 2 discover fell through instead of selecting BrokenLib.Site: {disc!r}")

    r_missing = run_vbp(proj, "build", "--output", "out-missing")
    missing_out = r_missing.stdout + r_missing.stderr
    if (
        r_missing.returncode == 0
        or (proj / "out-missing").exists()
        or "BrokenLib/Site.lean" not in missing_out
        or "rename this file" not in missing_out
    ):
        raise SystemExit(f"Case 2 missing P.site did not fail cleanly: {r_missing!r}")

    site_file.write_text("def BrokenLib.site : Nat := 42\n", encoding="utf-8")
    r_wrong = run_vbp(proj, "build", "--output", "out-wrong-type")
    wrong_out = r_wrong.stdout + r_wrong.stderr
    if (
        r_wrong.returncode == 0
        or (proj / "out-wrong-type").exists()
        or "Informal.SiteBuild" not in wrong_out
    ):
        raise SystemExit(f"Case 2 mistyped P.site did not fail cleanly: {r_wrong!r}")


def check_legacy_and_harmless_preview_manifest(proj: Path) -> None:
    """Case 3: nested legacy lean_exe blocks default, dedups files, and --site P overrides harmless script."""
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "LegacyLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LegacyProj"\n'
        'weak.verso.blueprint.standardPolicy = false\n'
        '[[lean_exe]]\nname = "nested-old-gen"\nsrcDir = "exe"\nroot = "LegacyMain"\n'
        '[[lean_exe]]\nname = "root-old-gen"\nroot = "Main"\n',
    )
    (proj / "LegacyLib").mkdir()
    (proj / "LegacyLib/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Legacy Block Test" =>\n'
        ':::theorem "legacy.thm"\nBody.\n:::\n',
        encoding="utf-8",
    )
    (proj / "exe").mkdir()
    (proj / "exe/LegacyMain.lean").write_text(
        "import VersoBlueprint.PreviewManifest\n"
        "def main := Informal.PreviewManifest.manualMainWithPreviewData\n",
        encoding="utf-8",
    )
    (proj / "Main.lean").write_text(
        "import VersoBlueprint.PreviewManifest\n"
        "def main := Informal.PreviewManifest.manualMainWithSharedPreviewManifest\n",
        encoding="utf-8",
    )

    r_legacy = run_vbp(proj, "build", "--output", "out-legacy", timeout=90)
    legacy_out = r_legacy.stdout + r_legacy.stderr
    if (
        r_legacy.returncode == 0
        or (proj / "out-legacy").exists()
        or "found legacy Blueprint Main file(s)" not in legacy_out
        or "exe/LegacyMain.lean" not in legacy_out
        or legacy_out.count("Main.lean") != 2  # Main.lean and exe/LegacyMain.lean each once
        or "--site LegacyLib" not in legacy_out
    ):
        raise SystemExit(f"Case 3 legacy exe detection failed: {r_legacy!r}")

    # Replace legacy exes with a harmless script importing PreviewManifest.
    (proj / "exe/LegacyMain.lean").unlink()
    (proj / "Main.lean").unlink()
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "LegacyLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LegacyProj"\n'
        'weak.verso.blueprint.standardPolicy = false\n',
    )
    (proj / "InspectManifest.lean").write_text(
        "import VersoBlueprint.PreviewManifest\n"
        "#eval IO.println Informal.PreviewManifest.schemaString\n",
        encoding="utf-8",
    )

    r_blocked = run_vbp(proj, "build", "--output", "out-blocked", timeout=90)
    blocked_out = r_blocked.stdout + r_blocked.stderr
    if (
        r_blocked.returncode == 0
        or "InspectManifest.lean" not in blocked_out
        or "--site LegacyLib" not in blocked_out
    ):
        raise SystemExit(f"Case 3 harmless PreviewManifest script should require --site: {r_blocked!r}")

    r_override = run_vbp(proj, "build", "--site", "LegacyLib", "--output", "out-override")
    if r_override.returncode != 0 or not (proj / "out-override/html-multi/index.html").is_file():
        raise SystemExit(f"Case 3 explicit --site LegacyLib override failed: {r_override!r}")

    # Distinct library name vs root prefix (`lean_lib Manual`, `roots = ["Book"]`,
    # `Book/Blueprint.lean`): the legacy hint must suggest `--site Book` (not
    # `--site Manual`), and that suggested command must succeed.
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "Manual"\nroots = ["Book"]\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LegacyPrefixProj"\n'
        'weak.verso.blueprint.standardPolicy = false\n',
    )
    (proj / "Book").mkdir()
    (proj / "Book/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Root Prefix Book" =>\n'
        ':::theorem "book.thm"\nBody.\n:::\n',
        encoding="utf-8",
    )
    r_pref_blocked = run_vbp(proj, "build", "--output", "out-pref-blocked", timeout=90)
    pref_out = r_pref_blocked.stdout + r_pref_blocked.stderr
    if (
        r_pref_blocked.returncode == 0
        or "--site Book" not in pref_out
        or "--site Manual" in pref_out
    ):
        raise SystemExit(f"Case 3b legacy hint used library name instead of root prefix Book: {r_pref_blocked!r}")
    r_pref_ok = run_vbp(proj, "build", "--site", "Book", "--output", "out-pref-ok")
    (proj / "InspectManifest.lean").unlink()
    if r_pref_ok.returncode != 0 or not (proj / "out-pref-ok/html-multi/index.html").is_file():
        raise SystemExit(f"Case 3b suggested --site Book failed: {r_pref_ok!r}")


def check_multi_library_and_owners(proj: Path) -> None:
    """Case 4: custom wins over default, two defaults fail, conflicting owners fail, explicit roots work."""
    # 4a. One custom site + one default library: custom wins automatically; --site selects default.
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "LibCustom"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "MixedCustom"\n'
        'weak.verso.blueprint.standardPolicy = false\n'
        '[[lean_lib]]\nname = "LibDefault"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "MixedDefault"\n'
        'weak.verso.blueprint.standardPolicy = false\n',
    )
    (proj / "LibCustom").mkdir()
    (proj / "LibCustom/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Custom Book" =>\n'
        "CUSTOM-BOOK-MARKER\n",
        encoding="utf-8",
    )
    (proj / "LibCustom/Site.lean").write_text(
        "import VersoBlueprint.Site\nimport LibCustom.Blueprint\n"
        "def LibCustom.site : Informal.SiteBuild := fun capture args =>\n"
        "  Informal.buildSite capture (%doc LibCustom.Blueprint) args\n",
        encoding="utf-8",
    )
    (proj / "LibDefault").mkdir()
    (proj / "LibDefault/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Default Book" =>\n'
        "DEFAULT-BOOK-MARKER\n",
        encoding="utf-8",
    )

    disc = discover(proj)
    if disc.get("siteModule") != "LibCustom.Site" or disc.get("siteDecl") != "LibCustom.site":
        raise SystemExit(f"Case 4a custom site did not win over default: {disc!r}")

    unknown = run_vbp(proj, "build", "--site", "Unknown")
    if unknown.returncode != 1 or any(
        name not in unknown.stderr for name in ("LibCustom.Site", "LibDefault.Blueprint")
    ):
        raise SystemExit(f"Unknown selector should list custom and default sites: {unknown!r}")

    r_auto = run_vbp(proj, "build", "--output", "out-auto")
    if r_auto.returncode != 0 or "CUSTOM-BOOK-MARKER" not in (
        proj / "out-auto/html-multi/index.html"
    ).read_text(encoding="utf-8"):
        raise SystemExit(f"Case 4a automatic build did not render LibCustom: {r_auto!r}")

    r_sel = run_vbp(proj, "build", "--site", "LibDefault", "--output", "out-selected")
    if r_sel.returncode != 0 or "DEFAULT-BOOK-MARKER" not in (
        proj / "out-selected/html-multi/index.html"
    ).read_text(encoding="utf-8"):
        raise SystemExit(f"Case 4a explicit --site LibDefault failed: {r_sel!r}")

    # 4b. Remove custom site -> two defaults -> automatic fails listing both, --site LibDefault works.
    (proj / "LibCustom/Site.lean").unlink()
    r_two = run_vbp(proj, "build", "--output", "out-two", timeout=90)
    two_out = r_two.stdout + r_two.stderr
    if (
        r_two.returncode == 0
        or "found multiple default Blueprint documents" not in two_out
        or "LibCustom.Blueprint" not in two_out
        or "LibDefault.Blueprint" not in two_out
    ):
        raise SystemExit(f"Case 4b two defaults did not report ambiguity: {r_two!r}")

    r_two_sel = run_vbp(proj, "build", "--site", "LibCustom", "--output", "out-two-custom")
    if r_two_sel.returncode != 0 or "CUSTOM-BOOK-MARKER" not in (
        proj / "out-two-custom/html-multi/index.html"
    ).read_text(encoding="utf-8"):
        raise SystemExit(f"Case 4b explicit --site LibCustom failed: {r_two_sel!r}")

    # 4c. Conflicting owners for Shared.Blueprint.
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "OwnerOne"\nroots = ["Shared"]\n'
        '[[lean_lib]]\nname = "OwnerTwo"\nroots = ["Shared"]\n',
    )
    (proj / "Shared").mkdir()
    (proj / "Shared/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        '#doc (Manual) "Shared Book" =>\nBody.\n',
        encoding="utf-8",
    )
    for selection in ([], ["--site", "Shared"]):
        result = run_vbp(proj, "build", *selection, "--output", "out-conf", timeout=90)
        if result.returncode != 1 or any(
            part not in result.stderr for part in ("OwnerOne", "OwnerTwo", "roots", "only one library owns")
        ):
            raise SystemExit(f"Case 4c expected conflicting library roots for {selection}: {result!r}")


def check_exact_roots(proj: Path) -> None:
    """The document prefix need not be a library name. Hooks may belong to another library."""
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "Manual"\n'
        'roots = ["ExplicitDef.Chapter", "ExplicitDef.Blueprint"]\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "ExplicitDefault"\n'
        'weak.verso.blueprint.standardPolicy = false\n',
    )
    (proj / "ExplicitDef").mkdir()
    (proj / "ExplicitDef/Chapter.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Explicit Chapter" =>\n'
        ':::theorem "expdef.thm"\nExplicit default chapter.\n:::\n',
        encoding="utf-8",
    )
    (proj / "ExplicitDef/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\nimport ExplicitDef.Chapter\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Explicit Default Book" =>\n'
        "{include 0 ExplicitDef.Chapter}\n",
        encoding="utf-8",
    )
    exp_disc = discover(proj)
    if (
        exp_disc.get("siteModule") != "ExplicitDef.Blueprint"
        or exp_disc.get("siteDecl") is not None
        or exp_disc.get("discoveryErrors") != []
    ):
        raise SystemExit(f"Case 4d explicit-roots default discover failed: {exp_disc!r}")
    r_exp_build = run_vbp(proj, "build", "--output", "out-exp")
    if r_exp_build.returncode != 0 or not (proj / "out-exp/html-multi/index.html").is_file():
        raise SystemExit(f"Case 4d explicit-roots default build failed: {r_exp_build!r}")

    before = snapshot_tree(proj / "out-exp")
    # Manual is a discovery prefix even though its declared roots are under ExplicitDef.
    manual_hook = proj / "Manual/Site.lean"
    manual_hook.parent.mkdir()
    manual_hook.write_text(
        "import VersoBlueprint.Site\ndef Manual.site : Informal.SiteBuild := fun _ _ => pure 0\n",
        encoding="utf-8",
    )
    discovery = discover(proj)
    if discovery["siteModule"] or "no root library owns `Manual.Site`" not in str(discovery["discoveryErrors"]):
        raise SystemExit(f"Unowned hook under the library name was ignored: {discovery!r}")
    manual_hook.unlink()

    (proj / "ExplicitDef/Site.lean").write_text(
        "import VersoBlueprint.Site\nimport ExplicitDef.Blueprint\n"
        "def ExplicitDef.site : Informal.SiteBuild := fun _ _ => do\n"
        '  IO.eprintln "CUSTOM-HOOK"\n  return 17\n',
        encoding="utf-8",
    )
    # An unowned hook must stop the build. Registering it in a second library must
    # run it, even when automatic discovery starts from the document's library.
    for owned in (False, True):
        if owned:
            with (proj / "lakefile.toml").open("a", encoding="utf-8") as lakefile:
                lakefile.write('[[lean_lib]]\nname = "Hooks"\nroots = ["ExplicitDef.Site"]\n')
        discovery = discover(proj)
        if owned:
            if (discovery["siteModule"], discovery["siteDecl"], discovery["discoveryErrors"]) != (
                "ExplicitDef.Site", "ExplicitDef.site", []
            ):
                raise SystemExit(f"Missed custom hook in a separate library: {discovery!r}")
            expected = "CUSTOM-HOOK"
        else:
            expected = "ExplicitDef.Site"
            if discovery["siteModule"] or expected not in str(discovery["discoveryErrors"]):
                raise SystemExit(f"Unowned Site.lean was ignored: {discovery!r}")
        for selection in ([], ["--site", "ExplicitDef"]):
            result = run_vbp(proj, "build", *selection, "--output", "out-exp")
            if result.returncode != 1 or expected not in result.stderr:
                raise SystemExit(f"Expected {expected} for {selection}: {result!r}")
            if snapshot_tree(proj / "out-exp") != before:
                raise SystemExit(f"Failed build replaced the last good site: {selection}")


def check_default_diagnostics_and_rollback(proj: Path) -> None:
    """Case 5: synthetic capture failure reports doc file+line, preserves chapter spans & previous site."""
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "DiagLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "DiagProject"\n'
        "weak.verso.blueprint.externalCode.strictResolve = false\n"
    )
    (proj / "DiagLib").mkdir()
    (proj / "DiagLib/Chapter.lean").write_text(
        f"-- fixture: {proj.name}\n"
        "import Verso\n"
        "import VersoManual\n"
        "import VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Diag Chapter" =>\n'
        ':::theorem "diag.thm" (lean := "MissingDefaultChapterDecl")\n'
        "Unresolved Lean decl produces a chapter warning.\n"
        ":::\n",
        encoding="utf-8",
    )
    # Multi-block book where the final block sits far down the file; default-mode
    # synthetic diagnostics must still report `DiagLib/Blueprint.lean:1:0`
    # (never the last block or the generated wrapper).
    book = proj / "DiagLib/Blueprint.lean"
    imports = (
        "import Verso\n"
        "import VersoManual\n"
        "import VersoBlueprint\n"
        "import DiagLib.Chapter\n"
    )
    document = (
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Diag Book" =>\n\n'
        "Intro paragraph.\n\n"
        "{include 0 DiagLib.Chapter}\n\n"
        "# Trailing Section\n\n"
        "Trailing paragraph far from line 1.\n"
    )
    book.write_text(imports + document, encoding="utf-8")

    r_ok = run_vbp(proj, "build", "--output", "out-diag")
    ok_out = r_ok.stdout + r_ok.stderr
    if (
        r_ok.returncode != 0
        or "DiagLib/Chapter.lean:7:" not in ok_out
        or "MissingDefaultChapterDecl" not in ok_out
        or "VbpBuildWrapper.lean" in ok_out
    ):
        raise SystemExit(
            f"Case 5a expected the chapter diagnostic at its original source: {r_ok!r}"
        )

    before_snap = snapshot_tree(proj / "out-diag")

    # This rule elaborates, then fails during capture. An invalid Lake
    # setting would fail before the document's location is available.
    (proj / "DiagLib/Rules.lean").write_text(
        "import VersoBlueprint.Realizations.Authoring\n"
        "open Informal.Realizations\n"
        "run_cmd Lean.Elab.Command.liftCoreM do\n"
        "  Authoring.configureProject `DiagProject\n"
        "  let rule := TranslationPolicy.standard `DiagProject\n"
        "  Authoring.stage `invalid { policies := #[{ rule with targetFormat := `rocq }] }\n",
        encoding="utf-8",
    )
    book.write_text(imports + "import DiagLib.Rules\n" + document, encoding="utf-8")
    r_fail = run_vbp(proj, "build", "--output", "out-diag")
    fail_out = r_fail.stdout + r_fail.stderr
    if (
        r_fail.returncode != 1
        or "Unsupported policy direction" not in fail_out
        or "DiagLib.Rules" not in r_fail.stdout
        or "DiagLib/Blueprint.lean:1:0:" not in fail_out
        or "VbpBuildWrapper.lean" in fail_out
    ):
        raise SystemExit(
            f"Case 5b synthetic capture failure did not point to DiagLib/Blueprint.lean:1:0: {r_fail!r}"
        )
    after_snap = snapshot_tree(proj / "out-diag")
    if before_snap != after_snap:
        raise SystemExit("Case 5b failed default-mode rebuild modified previously published site")


def check_non_manual_blueprint_module_errors(proj: Path) -> None:
    """Case 6: P/Blueprint.lean without `#doc (Manual)` (or wrong genre) fails cleanly at P/Blueprint.lean:1:0."""
    cases = [
        ("NoDocLib", "import VersoBlueprint\ntheorem plainHelper : True := trivial\n",
         "has no `#doc (Manual)` document"),
        ("WrongGenreLib", 'import VersoBlueprint.Slides\nopen VersoSlides\n#doc (Slides) "Not a Manual" =>\nSlide body.\n',
         "is not a `#doc (Manual)` document"),
    ]
    for lib, source, diagnostic in cases:
        write_lakefile(proj, f'[[lean_lib]]\nname = "{lib}"\n')
        (proj / lib).mkdir()
        (proj / lib / "Blueprint.lean").write_text(source, encoding="utf-8")
        output = f"out-{lib}"
        result = run_vbp(proj, "build", "--output", output)
        text = result.stdout + result.stderr
        if (
            result.returncode == 0
            or (proj / output).exists()
            or f"{lib}/Blueprint.lean:1:0:" not in text
            or diagnostic not in text
            or f"{lib}/Site.lean" not in text
            or "VbpBuildWrapper.lean" in text
            or "sorryAx" in text
        ):
            raise SystemExit(f"Case 6 expected clean diagnostic for {lib}: {result!r}")


def check_document_rebuild(proj: Path) -> None:
    """Warm builds must recheck external evidence even when the Lean inputs stay fixed."""
    fixture = PACKAGE_ROOT / "tests/test_blueprints/visual_inspection"
    relative = "Rocq/Insertion.v"
    source = proj / relative
    write_lakefile(
        proj,
        '[[lean_lib]]\nname = "VisualInspection"\n[lean_lib.leanOptions]\n'
        'weak.verso.blueprint.project = "VisualInspection"\n',
    )
    for path in ("VisualInspection/Chapters/CardLinks.lean", relative):
        (proj / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(fixture / path, proj / path)
    # Stage two current approvals once, when Lake compiles the site module.
    # Only rocqVerified reads the file. The chapter's prose review is already stale.
    (proj / "VisualInspection/Site.lean").write_text(
        """import VersoBlueprint.Site
import VisualInspection.Chapters.CardLinks

open Informal.Realizations Informal.Translations
run_cmd Lean.Elab.Command.liftCoreM do
  let claim : ClaimKey := ⟨.authored `VisualInspection `special_case, `statement⟩
  let requirement : RequirementKey := .named (.claim claim) `review
  Authoring.configureProject `VisualInspection
  Authoring.stage `independentControl {
    claims := #[{ key := claim, required := #[requirement]
                  interpretation := "The sorting statement specializes the general statement." }]
    requirements := #[{ key := requirement, expected := .review `mathematicalCorrespondence `ControlMock }] }
run_cmd VisualInspection.CardLinks.stageCompleteMockReview
run_cmd VisualInspection.CardLinks.stageMockReview `special_case `ControlMock `controlMockReview

def VisualInspection.site : Informal.SiteBuild := fun capture args =>
  Informal.buildSite capture (%doc VisualInspection.Chapters.CardLinks) args
""", encoding="utf-8")

    def query(selector: str, *flags: str) -> dict:
        result = run_vbp(proj, "query", "--site", "out-document", selector, "links_sort", *flags)
        if result.returncode:
            raise SystemExit(f"Document query failed: {result!r}")
        return json.loads(result.stdout)

    def build() -> dict:
        result = run_vbp(proj, "build", "--output", "out-document")
        if result.returncode:
            raise SystemExit(f"Document rebuild failed: {result!r}")
        data = query("realizations", "--full")["realizations"]
        independent = link(data, "special_case")
        if independent["standing"] != "complete":
            raise SystemExit(f"Independent prose review should remain complete: {independent!r}")
        return data

    def link(data: dict, name: str) -> dict:
        key = {"authored": {"project": "VisualInspection", "name": name}}
        match, = (row for row in data["links"] if row["key"] == key)
        return match

    def verify(data: dict, contents: bytes) -> str:
        docs = [(r["role"], doc) for r in data["realizations"] if r["key"]["format"] == "rocq"
                for doc in r["documents"]]
        if sorted(role for role, _ in docs) != ["proof", "statement"] or docs[0][1] != docs[1][1]:
            raise SystemExit("Expected one shared Rocq selection on both roles")
        doc = docs[0][1]
        if (doc["text"].encode() != contents or doc["byteCount"] != len(contents)
                or doc["digest"] != hashlib.sha256(contents).hexdigest()):
            raise SystemExit("Rebuilt document does not match the current Rocq source")
        return doc["selection"]

    # Change only a comment, keeping path and byte count identical.
    original = source.read_bytes()
    source.write_bytes(original + b"\n(* A *)\n")
    initial = build()
    control = verify(initial, source.read_bytes())
    if link(initial, "rocqVerified")["standing"] != "complete":
        raise SystemExit("Expected a current Rocq review before editing")
    source.write_bytes(original + b"\n(* B *)\n")
    edited = build()
    if (verify(edited, source.read_bytes()) != control
            or link(edited, "rocqVerified")["standing"] != "review-out-of-date"):
        raise SystemExit("External edit should stale the Rocq review without renaming its selection")
    for row in edited["realizations"]:
        for doc in row["documents"]:
            doc.pop("text", None)
    if edited != query("realizations")["realizations"]:
        raise SystemExit("Compact and full reads disagree after an external edit")

    # A missing source publishes a diagnostic and blocks the review.
    source.unlink()
    missing = build()
    if verify(missing, b"") != control:
        raise SystemExit("Missing evidence changed the Rocq selection")
    review = link(missing, "rocqVerified")
    issues = query("status")["validation"]["sourceDiagnostics"]
    if review["claims"][0]["requirements"][0]["localStatus"] != "blocked" or not any(
        issue["code"] == "source-unavailable" and issue["subject"] == relative for issue in issues
    ):
        raise SystemExit(f"Missing Rocq evidence should block the review: {review!r}, {issues!r}")
    source.write_bytes(original + b"\n(* A *)\n")
    restored = build()
    if (verify(restored, source.read_bytes()) != control
            or link(restored, "rocqVerified") != link(initial, "rocqVerified")):
        raise SystemExit("Restoring the evidence did not recover the original selection and review")


def check_policy_inference(proj: Path) -> None:
    """Infer from local registrations only, while retaining dependency rules."""
    dep = proj / "PolicyDep"
    lib = proj / "PolicyBook"
    dep.mkdir()
    lib.mkdir()
    write_lakefile(dep, '[[lean_lib]]\nname = "Foreign"\n', name="PolicyDep")
    library = (
        '[[require]]\nname = "PolicyDep"\npath = "PolicyDep"\n'
        '[[lean_lib]]\nname = "PolicyBook"\n[lean_lib.leanOptions]\n'
    )
    write_lakefile(proj, library)
    imports = "module\npublic import Verso\npublic import VersoManual\npublic import VersoBlueprint\n"
    for origin in ("Foreign", "A", "B"):
        directory = dep if origin == "Foreign" else lib
        rule = (
            "public meta import VersoBlueprint.Realizations.Authoring\n"
            "open Informal.Realizations\n"
            "run_cmd Lean.Elab.Command.liftCoreM do\n"
            "  Authoring.configureProject `Foreign\n"
            "  Authoring.stage `rule { policies := #[TranslationPolicy.standard `Foreign] }\n"
        ) if origin == "Foreign" else ""
        (directory / f"{origin}.lean").write_text(
            imports + rule + "open Verso.Genre Manual Informal\n"
            f'set_option verso.blueprint.project "{origin}"\n'
            f'#doc (Manual) "{origin}" =>\n:::theorem "goal{origin}"\nA theorem.\n:::\n',
            encoding="utf-8",
        )

    def book(*chapters: str) -> None:
        (lib / "Blueprint.lean").write_text(
            imports + "".join(f"public import {chapter}\n" for chapter in chapters)
            + 'open Verso.Genre Manual Informal\n#doc (Manual) "Book" =>\n'
            + "".join(f"{{include 0 {chapter}}}\n\n" for chapter in chapters),
            encoding="utf-8",
        )

    def check(*origins: str) -> None:
        result = run_vbp(proj, "build", "--output", "out")
        if result.returncode:
            raise SystemExit(f"Policy build failed: {result!r}")
        manifest = json.loads((proj / "out/html-multi/-verso-data/blueprint-manifest.json").read_bytes())
        expected = sorted(
            (f"goal{origin}", origin, f"goal{origin}", origin, slot)
            for origin in origins for slot in ("statement", "proofCoverage")
        )
        actual = sorted(
            (row["source"]["node"], row["source"]["origin"], row["target"]["node"], row["target"]["origin"], row["slot"])
            for row in policy_obligations(manifest)
        )
        if actual != expected:
            raise SystemExit(f"Expected {expected!r}, got {actual!r}")

    book("Foreign", "PolicyBook.A")
    check("Foreign", "A")
    write_module_site(lib)
    check("Foreign", "A")
    before = snapshot_tree(proj / "out")
    book("Foreign", "PolicyBook.A", "PolicyBook.B")
    result = run_vbp(proj, "build", "--output", "out")
    if result.returncode != 1 or "Multiple Blueprint projects" not in result.stdout + result.stderr:
        raise SystemExit(f"Expected ambiguous local projects: {result!r}")
    if snapshot_tree(proj / "out") != before:
        raise SystemExit("Ambiguous policy selection replaced the previous site")
    write_lakefile(proj, library + 'weak.verso.blueprint.project = "B"\n')
    check("Foreign", "B")
    write_lakefile(proj, library + "weak.verso.blueprint.standardPolicy = false\n")
    check("Foreign")


def main() -> int:
    if not VBP.is_file():
        raise SystemExit(f"Expected built vbp executable at {VBP}; run `lake build vbp` first.")
    if not (PACKAGE_ROOT / ".lake" / "packages").is_dir():
        raise SystemExit("Expected populated .lake/packages directory.")

    with tempfile.TemporaryDirectory(prefix="vbp-default-site-") as tmp:
        # Reuse the same Lake workspace for cases with identical dependencies.
        # Each scenario declares its own modules and uses distinct output paths.
        root = Path(tmp)
        (root / "lean-toolchain").write_text(LEAN_TOOLCHAIN, encoding="utf-8")
        check_parity_and_extensions(root)
        check_broken_site_never_falls_back(root)
        check_legacy_and_harmless_preview_manifest(root)
        check_multi_library_and_owners(root)
        check_exact_roots(root)
        check_default_diagnostics_and_rollback(root)
        check_non_manual_blueprint_module_errors(root)
        check_document_rebuild(root)

        # The extra path dependency needs its own Lake manifest.
        policy_book = root / "policy-book"
        policy_book.mkdir()
        (policy_book / "lean-toolchain").write_text(LEAN_TOOLCHAIN, encoding="utf-8")
        check_policy_inference(policy_book)

    print("Default-site discovery, parity, precedence, diagnostics, rollback and external rebuild checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
