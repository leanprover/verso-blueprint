#!/usr/bin/env python3
"""End-to-end tests for optional `<Lib>/Site.lean` default `<Lib>.Blueprint` builds."""

from __future__ import annotations

import difflib
import hashlib
import json
import os
import re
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


def write_lakefile(project_dir: Path, body: str) -> None:
    (project_dir / "lean-toolchain").write_text(LEAN_TOOLCHAIN, encoding="utf-8")
    (project_dir / "lakefile.toml").write_text(
        body.replace("__PACKAGES_DIR__", json.dumps(str(PACKAGE_ROOT / ".lake" / "packages"), ensure_ascii=False))
        .replace("__VBP_PATH__", json.dumps(str(PACKAGE_ROOT), ensure_ascii=False)),
        encoding="utf-8",
    )


def check_parity_and_extensions(root: Path) -> None:
    """Case 1: deterministic parity with/without Site.lean, custom extension, library options."""
    proj = root / "parity-proj"
    proj.mkdir()
    write_lakefile(
        proj,
        'name = "ParityProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        "[leanOptions]\n"
        'experimental.module = true\n'
        'weak.verso.blueprint.project = "PkgFallback"\n'
        'weak.verso.blueprint.policies = "[]"\n'
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "ParityLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LibOverride"\n'
        'weak.verso.blueprint.policies = "[{\\"kind\\":\\"formalization\\",\\"sourceOrigin\\":\\"LibOverride\\",\\"sourceFormat\\":\\"verso\\",\\"targetOrigin\\":\\"LibOverride\\",\\"targetFormat\\":\\"lean\\"}]"\n',
    )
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
        "public import ParityLib.Extension\n\n"
        "open Verso.Genre Manual Informal\n\n"
        '#doc (Manual) "Parity Book" =>\n\n'
        "Custom extension: {parityTag}[custom extension body].\n\n"
        ':::theorem "parity.thm" (lean := "Nat.add_zero")\n'
        "Zero is a right identity for addition.\n"
        ":::\n\n"
        "{blueprint_graph}\n"
        "{blueprint_summary}\n",
        encoding="utf-8",
    )
    site_file = proj / "ParityLib/Site.lean"
    site_file.write_text(
        "module\n\n"
        "public import VersoBlueprint.Site\n"
        "public import ParityLib.Blueprint\n\n"
        "public section\n\n"
        "def ParityLib.site : Informal.SiteBuild := fun capture args =>\n"
        "  Informal.buildSite capture (%doc ParityLib.Blueprint) args\n",
        encoding="utf-8",
    )

    r_custom = run_vbp(proj, "build", "--output", "out-custom")
    if r_custom.returncode != 0:
        raise SystemExit(f"Case 1 custom build failed: {r_custom!r}")

    site_file.unlink()

    r_disc = run_vbp(proj, "discover", timeout=90)
    if r_disc.returncode != 0:
        raise SystemExit(f"Case 1 default discover failed: {r_disc!r}")
    disc = json.loads(r_disc.stdout)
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

    manifest_text = (proj / "out-default/html-multi/-verso-data/blueprint-manifest.json").read_text(
        encoding="utf-8"
    )
    if '"LibOverride"' not in manifest_text or '"PkgFallback"' in manifest_text:
        raise SystemExit(f"Case 1 library leanOptions did not override package leanOptions: {manifest_text[:500]}")


def check_broken_site_never_falls_back(root: Path) -> None:
    """Case 2: P/Site.lean without a valid P.site is an error, never falls through to P.Blueprint."""
    proj = root / "broken-site-proj"
    proj.mkdir()
    write_lakefile(
        proj,
        'name = "BrokenSiteProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "BrokenLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "BrokenProj"\n'
        'weak.verso.blueprint.policies = "[]"\n',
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

    r_disc = run_vbp(proj, "discover", timeout=90)
    disc = json.loads(r_disc.stdout)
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


def check_legacy_and_harmless_preview_manifest(root: Path) -> None:
    """Case 3: nested legacy lean_exe blocks default, dedups files, and --site P overrides harmless script."""
    proj = root / "legacy-proj"
    proj.mkdir()
    write_lakefile(
        proj,
        'name = "LegacyProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "LegacyLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LegacyProj"\n'
        'weak.verso.blueprint.policies = "[]"\n'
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
        'name = "LegacyProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "LegacyLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LegacyProj"\n'
        'weak.verso.blueprint.policies = "[]"\n',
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
    prefixed = root / "legacy-root-prefix-proj"
    prefixed.mkdir()
    write_lakefile(
        prefixed,
        'name = "LegacyPrefixProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "Manual"\nroots = ["Book"]\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "LegacyPrefixProj"\n'
        'weak.verso.blueprint.policies = "[]"\n',
    )
    (prefixed / "Book").mkdir()
    (prefixed / "Book/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Root Prefix Book" =>\n'
        ':::theorem "book.thm"\nBody.\n:::\n',
        encoding="utf-8",
    )
    (prefixed / "InspectManifest.lean").write_text(
        "import VersoBlueprint.PreviewManifest\n"
        "#eval IO.println Informal.PreviewManifest.schemaString\n",
        encoding="utf-8",
    )
    r_pref_blocked = run_vbp(prefixed, "build", "--output", "out-pref-blocked", timeout=90)
    pref_out = r_pref_blocked.stdout + r_pref_blocked.stderr
    if (
        r_pref_blocked.returncode == 0
        or "--site Book" not in pref_out
        or "--site Manual" in pref_out
    ):
        raise SystemExit(f"Case 3b legacy hint used library name instead of root prefix Book: {r_pref_blocked!r}")
    r_pref_ok = run_vbp(prefixed, "build", "--site", "Book", "--output", "out-pref-ok")
    if r_pref_ok.returncode != 0 or not (prefixed / "out-pref-ok/html-multi/index.html").is_file():
        raise SystemExit(f"Case 3b suggested --site Book failed: {r_pref_ok!r}")


def check_multi_library_and_owners(root: Path) -> None:
    """Case 4: custom wins over default, two defaults fail, conflicting owners fail, explicit roots work."""
    # 4a. One custom site + one default library: custom wins automatically; --site selects default.
    mixed = root / "mixed-proj"
    mixed.mkdir()
    write_lakefile(
        mixed,
        'name = "MixedProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "LibCustom"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "MixedCustom"\n'
        'weak.verso.blueprint.policies = "[]"\n'
        '[[lean_lib]]\nname = "LibDefault"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "MixedDefault"\n'
        'weak.verso.blueprint.policies = "[]"\n',
    )
    (mixed / "LibCustom").mkdir()
    (mixed / "LibCustom/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Custom Book" =>\n'
        "CUSTOM-BOOK-MARKER\n",
        encoding="utf-8",
    )
    (mixed / "LibCustom/Site.lean").write_text(
        "import VersoBlueprint.Site\nimport LibCustom.Blueprint\n"
        "def LibCustom.site : Informal.SiteBuild := fun capture args =>\n"
        "  Informal.buildSite capture (%doc LibCustom.Blueprint) args\n",
        encoding="utf-8",
    )
    (mixed / "LibDefault").mkdir()
    (mixed / "LibDefault/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Default Book" =>\n'
        "DEFAULT-BOOK-MARKER\n",
        encoding="utf-8",
    )

    r_disc = run_vbp(mixed, "discover", timeout=90)
    disc = json.loads(r_disc.stdout)
    if disc.get("siteModule") != "LibCustom.Site" or disc.get("siteDecl") != "LibCustom.site":
        raise SystemExit(f"Case 4a custom site did not win over default: {disc!r}")

    r_auto = run_vbp(mixed, "build", "--output", "out-auto")
    if r_auto.returncode != 0 or "CUSTOM-BOOK-MARKER" not in (
        mixed / "out-auto/html-multi/index.html"
    ).read_text(encoding="utf-8"):
        raise SystemExit(f"Case 4a automatic build did not render LibCustom: {r_auto!r}")

    r_sel = run_vbp(mixed, "build", "--site", "LibDefault", "--output", "out-default")
    if r_sel.returncode != 0 or "DEFAULT-BOOK-MARKER" not in (
        mixed / "out-default/html-multi/index.html"
    ).read_text(encoding="utf-8"):
        raise SystemExit(f"Case 4a explicit --site LibDefault failed: {r_sel!r}")

    # 4b. Remove custom site -> two defaults -> automatic fails listing both, --site LibDefault works.
    (mixed / "LibCustom/Site.lean").unlink()
    r_two = run_vbp(mixed, "build", "--output", "out-two", timeout=90)
    two_out = r_two.stdout + r_two.stderr
    if (
        r_two.returncode == 0
        or "found multiple default Blueprint documents" not in two_out
        or "LibCustom.Blueprint" not in two_out
        or "LibDefault.Blueprint" not in two_out
    ):
        raise SystemExit(f"Case 4b two defaults did not report ambiguity: {r_two!r}")

    r_two_sel = run_vbp(mixed, "build", "--site", "LibCustom", "--output", "out-two-custom")
    if r_two_sel.returncode != 0 or "CUSTOM-BOOK-MARKER" not in (
        mixed / "out-two-custom/html-multi/index.html"
    ).read_text(encoding="utf-8"):
        raise SystemExit(f"Case 4b explicit --site LibCustom failed: {r_two_sel!r}")

    # 4c. Conflicting owners for Shared.Blueprint.
    conflict = root / "conflict-proj"
    conflict.mkdir()
    write_lakefile(
        conflict,
        'name = "ConflictProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "OwnerOne"\nroots = ["Shared"]\n'
        '[[lean_lib]]\nname = "OwnerTwo"\nroots = ["Shared"]\n',
    )
    (conflict / "Shared").mkdir()
    (conflict / "Shared/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        '#doc (Manual) "Shared Book" =>\nBody.\n',
        encoding="utf-8",
    )
    r_conf_auto = run_vbp(conflict, "build", "--output", "out-conf-auto", timeout=90)
    conf_auto_out = r_conf_auto.stdout + r_conf_auto.stderr
    if r_conf_auto.returncode == 0 or "OwnerOne" not in conf_auto_out or "OwnerTwo" not in conf_auto_out:
        raise SystemExit(f"Case 4c automatic conflicting owners did not fail: {r_conf_auto!r}")

    r_conf_sel = run_vbp(conflict, "build", "--site", "Shared", "--output", "out-conf-sel", timeout=90)
    conf_sel_out = r_conf_sel.stdout + r_conf_sel.stderr
    if r_conf_sel.returncode == 0 or "OwnerOne" not in conf_sel_out or "OwnerTwo" not in conf_sel_out:
        raise SystemExit(f"Case 4c explicit conflicting owners did not fail: {r_conf_sel!r}")

    # 4d. Explicit module roots (`roots = ["ExplicitDef.Chapter", "ExplicitDef.Blueprint"]`).
    explicit = root / "explicit-default-proj"
    explicit.mkdir()
    write_lakefile(
        explicit,
        'name = "ExplicitDefaultProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "ExplicitDef"\n'
        'roots = ["ExplicitDef.Chapter", "ExplicitDef.Blueprint"]\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "ExplicitDefault"\n'
        'weak.verso.blueprint.policies = "[]"\n',
    )
    (explicit / "ExplicitDef").mkdir()
    (explicit / "ExplicitDef/Chapter.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Explicit Chapter" =>\n'
        ':::theorem "expdef.thm"\nExplicit default chapter.\n:::\n',
        encoding="utf-8",
    )
    (explicit / "ExplicitDef/Blueprint.lean").write_text(
        "import Verso\nimport VersoManual\nimport VersoBlueprint\nimport ExplicitDef.Chapter\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Explicit Default Book" =>\n'
        "{include 0 ExplicitDef.Chapter}\n",
        encoding="utf-8",
    )
    r_exp_disc = run_vbp(explicit, "discover", timeout=90)
    exp_disc = json.loads(r_exp_disc.stdout)
    if (
        exp_disc.get("siteModule") != "ExplicitDef.Blueprint"
        or exp_disc.get("siteDecl") is not None
        or exp_disc.get("discoveryErrors") != []
    ):
        raise SystemExit(f"Case 4d explicit-roots default discover failed: {exp_disc!r}")
    r_exp_build = run_vbp(explicit, "build", "--output", "out-exp")
    if r_exp_build.returncode != 0 or not (explicit / "out-exp/html-multi/index.html").is_file():
        raise SystemExit(f"Case 4d explicit-roots default build failed: {r_exp_build!r}")


def check_default_diagnostics_and_rollback(root: Path) -> None:
    """Case 5: synthetic capture failure reports doc file+line, preserves chapter spans & previous site."""
    proj = root / "diag-proj"
    proj.mkdir()
    good_lakefile = (
        'name = "DiagProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "DiagLib"\n'
        "[lean_lib.leanOptions]\n"
        'weak.verso.blueprint.project = "DiagProject"\n'
    )
    write_lakefile(proj, good_lakefile)
    (proj / "DiagLib").mkdir()
    (proj / "DiagLib/Chapter.lean").write_text(
        f"-- fixture: {root.name}\n"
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
    (proj / "DiagLib/Blueprint.lean").write_text(
        "-- line 1\n"
        "-- line 2\n"
        "import Verso\n"
        "import VersoManual\n"
        "import VersoBlueprint\n"
        "import DiagLib.Chapter\n"
        "open Verso.Genre Manual Informal\n"
        '#doc (Manual) "Diag Book" =>\n\n'
        "Intro paragraph.\n\n"
        "{include 0 DiagLib.Chapter}\n\n"
        "# Trailing Section\n\n"
        "Trailing paragraph far from line 1.\n",
        encoding="utf-8",
    )

    r_ok = run_vbp(proj, "build", "--output", "out-diag")
    ok_out = r_ok.stdout + r_ok.stderr
    if (
        r_ok.returncode != 0
        or "DiagLib/Blueprint.lean:1:0:" not in ok_out
        or "Blueprint selected the implicit Verso-to-Lean policy for 'DiagProject'" not in ok_out
        or "DiagLib/Chapter.lean" not in ok_out
        or "VbpBuildWrapper.lean" in ok_out
    ):
        raise SystemExit(
            f"Case 5a default build warnings/locations wrong (expected Blueprint.lean:1:0 and Chapter.lean): {r_ok!r}"
        )

    before_snap = snapshot_tree(proj / "out-diag")

    # Introduce a synthetic capture failure via invalid library policies option.
    write_lakefile(
        proj,
        good_lakefile + 'weak.verso.blueprint.policies = "not-valid-json"\n',
    )
    r_fail = run_vbp(proj, "build", "--output", "out-diag")
    fail_out = r_fail.stdout + r_fail.stderr
    if (
        r_fail.returncode == 0
        or "DiagLib/Blueprint.lean:1:0:" not in fail_out
        or "VbpBuildWrapper.lean" in fail_out
    ):
        raise SystemExit(
            f"Case 5b synthetic capture failure did not point to DiagLib/Blueprint.lean:1:0: {r_fail!r}"
        )
    after_snap = snapshot_tree(proj / "out-diag")
    if before_snap != after_snap:
        raise SystemExit("Case 5b failed default-mode rebuild modified previously published site")


def check_non_manual_blueprint_module_errors(root: Path) -> None:
    """Case 6: P/Blueprint.lean without `#doc (Manual)` (or wrong genre) fails cleanly at P/Blueprint.lean:1:0."""
    # 6a. Plain Lean module with no `#doc`.
    no_doc = root / "no-doc-proj"
    no_doc.mkdir()
    write_lakefile(
        no_doc,
        'name = "NoDocProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "NoDocLib"\n',
    )
    (no_doc / "NoDocLib").mkdir()
    (no_doc / "NoDocLib/Blueprint.lean").write_text(
        "import VersoBlueprint\n"
        "theorem plainHelper : True := trivial\n",
        encoding="utf-8",
    )
    r_no_doc = run_vbp(no_doc, "build", "--output", "out-no-doc")
    no_doc_out = r_no_doc.stdout + r_no_doc.stderr
    if (
        r_no_doc.returncode == 0
        or (no_doc / "out-no-doc").exists()
        or "NoDocLib/Blueprint.lean:1:0:" not in no_doc_out
        or "has no `#doc (Manual)` document" not in no_doc_out
        or "NoDocLib/Site.lean" not in no_doc_out
        or "VbpBuildWrapper.lean" in no_doc_out
        or "sorryAx" in no_doc_out
    ):
        raise SystemExit(f"Case 6a missing #doc error not clean: {r_no_doc!r}")

    # 6b. Wrong Verso genre (`#doc (Slides)` instead of `#doc (Manual)`).
    wrong_genre = root / "wrong-genre-proj"
    wrong_genre.mkdir()
    write_lakefile(
        wrong_genre,
        'name = "WrongGenreProj"\n'
        "packagesDir = __PACKAGES_DIR__\n"
        '[[require]]\nname = "VersoBlueprint"\npath = __VBP_PATH__\n'
        '[[lean_lib]]\nname = "WrongGenreLib"\n',
    )
    (wrong_genre / "WrongGenreLib").mkdir()
    (wrong_genre / "WrongGenreLib/Blueprint.lean").write_text(
        "import VersoBlueprint.Slides\n"
        "open VersoSlides\n"
        '#doc (Slides) "Not a Manual" =>\n'
        "Slide body.\n",
        encoding="utf-8",
    )
    r_wrong = run_vbp(wrong_genre, "build", "--output", "out-wrong-genre")
    wrong_out = r_wrong.stdout + r_wrong.stderr
    if (
        r_wrong.returncode == 0
        or (wrong_genre / "out-wrong-genre").exists()
        or "WrongGenreLib/Blueprint.lean:1:0:" not in wrong_out
        or "is not a `#doc (Manual)` document" not in wrong_out
        or "WrongGenreLib/Site.lean" not in wrong_out
        or "VbpBuildWrapper.lean" in wrong_out
        or "sorryAx" in wrong_out
    ):
        raise SystemExit(f"Case 6b wrong-genre #doc error not clean: {r_wrong!r}")


def main() -> int:
    if not VBP.is_file():
        raise SystemExit(f"Expected built vbp executable at {VBP}; run `lake build vbp` first.")
    if not (PACKAGE_ROOT / ".lake" / "packages").is_dir():
        raise SystemExit("Expected populated .lake/packages directory.")

    with tempfile.TemporaryDirectory(prefix="vbp-default-site-") as tmp:
        root = Path(tmp)
        check_parity_and_extensions(root)
        check_broken_site_never_falls_back(root)
        check_legacy_and_harmless_preview_manifest(root)
        check_multi_library_and_owners(root)
        check_default_diagnostics_and_rollback(root)
        check_non_manual_blueprint_module_errors(root)

    print("Default-site discovery, parity, precedence, diagnostics, and rollback checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
