"""Enforce Lean module-system boundaries across all production `src/` modules."""

from __future__ import annotations

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SRC_ROOT = REPO_ROOT / "src"
LAKEFILE = REPO_ROOT / "lakefile.lean"

# Lake 4.37.1 keeps `Lake.Load.Lean.Elab` helpers private; ReadConfig is a
# standalone child-process reader that inspects an existing `lakefile.lean`.
# `PreviewManifest.lean` uses private `meta import all` on manifest-field-owning
# modules so `--dump-schema` retains `.olean.server` field docstrings.
ALLOWED_EXTERNAL_IMPORT_ALL = {
    "src/VersoBlueprint/LakeWorkspace/ReadConfig.lean": {"Lake.Load.Lean.Elab"},
    "src/VersoBlueprint/PreviewManifest.lean": {
        "VersoBlueprint.ConceptMetadata",
        "VersoBlueprint.Informal.Block.Model",
        "VersoBlueprint.Informal.RealizationDocuments",
        "VersoBlueprint.PreviewManifest.Data",
        "VersoBlueprint.Realizations",
        "VersoBlueprint.Realizations.Records",
        "VersoBlueprint.Source.Data",
        "VersoBlueprint.SourcePayload",
        "VersoBlueprintRuntime.Chunk",
    },
}

IMPORT_ALL_RE = re.compile(
    r"^\s*(?:public\s+|private\s+)?(?:meta\s+)?import\s+all\s+([A-Za-z0-9_.]+)",
    re.MULTILINE,
)

ESCAPE_HATCH_PATTERNS = (
    re.compile(r"\bset_option\s+experimental\.module\s+false\b"),
    re.compile(r"^\s*public\s+(?:meta\s+)?import\s+all\b", re.MULTILINE),
)


def strip_leading_comments(text: str) -> str:
    idx = 0
    length = len(text)
    while idx < length:
        while idx < length and text[idx].isspace():
            idx += 1
        if text.startswith("--", idx):
            nl = text.find("\n", idx)
            idx = length if nl == -1 else nl + 1
        elif text.startswith("/-", idx):
            depth = 1
            idx += 2
            while idx < length and depth > 0:
                if text.startswith("/-", idx):
                    depth += 1
                    idx += 2
                elif text.startswith("-/", idx):
                    depth -= 1
                    idx += 2
                else:
                    idx += 1
        else:
            break
    return text[idx:]


class ModuleBoundaryTests(unittest.TestCase):
    def test_all_src_lean_files_declare_module(self) -> None:
        non_modules: list[str] = []
        lean_files = sorted(SRC_ROOT.rglob("*.lean"))
        self.assertGreater(len(lean_files), 0)
        for path in lean_files:
            rest = strip_leading_comments(path.read_text(encoding="utf-8"))
            if not re.match(r"^module(?:\s|$)", rest):
                non_modules.append(path.relative_to(REPO_ROOT).as_posix())
        self.assertEqual(
            non_modules,
            [],
            f"All production Lean files under src/ must declare `module`: {non_modules}",
        )

    def test_no_unexpected_import_all_in_src(self) -> None:
        violations: list[str] = []
        for path in sorted(SRC_ROOT.rglob("*.lean")):
            rel = path.relative_to(REPO_ROOT).as_posix()
            targets = IMPORT_ALL_RE.findall(path.read_text(encoding="utf-8"))
            if not targets:
                continue
            if path.name.endswith("Laws.lean"):
                continue
            allowed = ALLOWED_EXTERNAL_IMPORT_ALL.get(rel, set())
            disallowed = [target for target in targets if target not in allowed]
            if disallowed:
                violations.append(f"{rel}: {disallowed}")
        self.assertEqual(
            violations,
            [],
            f"Non-law src/ modules must not use `import all`: {violations}",
        )

    def test_no_module_escape_hatches_in_src(self) -> None:
        violations: list[str] = []
        for path in sorted(SRC_ROOT.rglob("*.lean")):
            rel = path.relative_to(REPO_ROOT).as_posix()
            text = path.read_text(encoding="utf-8")
            for pattern in ESCAPE_HATCH_PATTERNS:
                if pattern.search(text):
                    violations.append(f"{rel}: matched {pattern.pattern!r}")
        self.assertEqual(violations, [], f"Module escape hatches found: {violations}")

    def test_lakefile_enables_module_system(self) -> None:
        text = LAKEFILE.read_text(encoding="utf-8")
        pkg_match = re.search(
            r"package\s+VersoBlueprint\s+where\b(.*?)(?:\n\S|\Z)",
            text,
            re.DOTALL,
        )
        self.assertIsNotNone(pkg_match, "Could not locate `package VersoBlueprint where`")
        self.assertRegex(
            pkg_match.group(1),
            r"`experimental\.module,\s*true",
            "`package VersoBlueprint` must enable `experimental.module`",
        )
        # Do not set `requiresModuleSystem := true` on `package VersoBlueprint`:
        # Lake emits warnings on every non-module downstream file, including
        # standalone `*Main.lean` Blueprint generators that require transitive
        # `.olean.private`/`.olean.server` visibility for capture.
        self.assertNotRegex(
            pkg_match.group(1),
            r"\brequiresModuleSystem\s*:=\s*true\b",
            "`package VersoBlueprint` must not warn on non-module Blueprint generators",
        )

    def test_project_template_uses_module_system(self) -> None:
        template_root = REPO_ROOT / "project_template"
        template_lakefile = (template_root / "lakefile.lean").read_text(encoding="utf-8")
        self.assertRegex(
            template_lakefile,
            r"`experimental\.module,\s*true",
            "`project_template/lakefile.lean` must enable `experimental.module`",
        )
        self.assertFalse(
            (template_root / "ProjectTemplateMain.lean").exists(),
            "project_template must not keep a legacy ProjectTemplateMain.lean generator",
        )
        self.assertFalse(
            (template_root / "ProjectTemplate" / "Site.lean").exists(),
            "project_template should rely on default ProjectTemplate.Blueprint discovery without a Site.lean",
        )
        self.assertTrue(
            (template_root / "ProjectTemplate" / "Blueprint.lean").is_file(),
            "project_template must declare ProjectTemplate/Blueprint.lean",
        )
        non_modules: list[str] = []
        lib_files = [
            path
            for path in sorted(template_root.rglob("*.lean"))
            if ".lake" not in path.parts and path.name != "lakefile.lean"
        ]
        self.assertGreater(len(lib_files), 0)
        for path in lib_files:
            rest = strip_leading_comments(path.read_text(encoding="utf-8"))
            if not re.match(r"^module(?:\s|$)", rest):
                non_modules.append(path.relative_to(REPO_ROOT).as_posix())
        self.assertEqual(
            non_modules,
            [],
            f"All Lean modules under project_template/ must declare `module`: {non_modules}",
        )

    def test_elab_projection_only_called_by_assessment(self) -> None:
        allowed = {
            "src/VersoBlueprint/Realizations/Capture.lean",
            "src/VersoBlueprint/Realizations/Assessment.lean",
        }
        violations: list[str] = []
        for root in (SRC_ROOT, REPO_ROOT / "tests"):
            for path in sorted(root.rglob("*.lean")):
                rel = path.relative_to(REPO_ROOT).as_posix()
                if rel in allowed:
                    continue
                if re.search(r"\belabProjection\b", path.read_text(encoding="utf-8")):
                    violations.append(rel)
        self.assertEqual(
            violations,
            [],
            f"`elabProjection` may only be referenced by Assessment: {violations}",
        )

    def test_vbp_and_widget_do_not_import_site_preview_manifest(self) -> None:
        import_re = re.compile(
            r"^\s*(?:public\s+|private\s+)?(?:meta\s+)?import(?:\s+all)?\s+([A-Za-z0-9_.]+)",
            re.MULTILINE,
        )
        graph: dict[str, list[str]] = {}
        for path in SRC_ROOT.rglob("*.lean"):
            mod = ".".join(path.relative_to(SRC_ROOT).with_suffix("").parts)
            graph[mod] = import_re.findall(path.read_text(encoding="utf-8"))

        def transitive_imports(root: str) -> set[str]:
            seen: set[str] = set()
            stack = [root]
            while stack:
                mod = stack.pop()
                if mod in seen:
                    continue
                seen.add(mod)
                stack.extend(graph.get(mod, ()))
            return seen

        forbidden = {
            "VersoBlueprint.PreviewManifest",
            "VersoBlueprint.Site",
            "VersoBlueprint.Site.Assets",
            "VersoBlueprint.Site.BrowserAssets",
            "VersoBlueprint.Site.EmbeddedAssets",
            "VersoBlueprint.SiteBuild",
            "VersoBlueprint.PageBehavior",
            "VersoBlueprint.Commands.Assets",
            "VersoBlueprint.Rust",
            "VersoBlueprint.ForeignCode.Render",
            "VersoBlueprint.Macros.Render",
            "VersoBlueprint.ExternalDeclRender.Render",
            "VersoBlueprint.DeclSnippet.Render",
            "VersoBlueprintVir.Resources",
        }
        for root in (
            "VersoBlueprint.Authoring",
            "VersoBlueprint",
            "VersoBlueprint.VbpMain",
            "VersoBlueprint.Vbp",
            "VersoBlueprint.Widget",
            "VersoBlueprint.PreviewManifest.RelatedPanel",
            "VersoBlueprint.PreviewManifest.BlockRender",
        ):
            reached = sorted(forbidden & transitive_imports(root))
            self.assertEqual(
                reached,
                [],
                f"{root} must not transitively import site renderer/assets: {reached}",
            )

        self.assertNotIn(
            "VersoBlueprint.Widget",
            transitive_imports("VersoBlueprint.Authoring"),
            "VersoBlueprint.Authoring must not pull in VersoBlueprint.Widget",
        )
        self.assertNotIn(
            "VersoBlueprint.Widget",
            transitive_imports("VersoBlueprint.Site"),
            "VersoBlueprint.Site must not pull in VersoBlueprint.Widget",
        )
        self.assertNotIn(
            "VersoBlueprint.Widget",
            transitive_imports("VersoBlueprint.VbpMain"),
            "VersoBlueprint.VbpMain must not pull in VersoBlueprint.Widget",
        )
        self.assertNotIn(
            "VersoBlueprint.Widget",
            transitive_imports("VersoBlueprint.CliSupport"),
            "VersoBlueprint.CliSupport must not pull in VersoBlueprint.Widget",
        )
        cli_support_mods = {
            "VersoBlueprint.CliSupport",
            "VersoBlueprint.OutputTransaction",
            "VersoBlueprint.OutputTransaction.Handoff",
            "VersoBlueprint.OutputTransaction.Lock",
            "VersoBlueprint.PreviewManifest.Cli",
            "VersoBlueprint.Rosetta.PackageTarget",
            "VersoBlueprint.Informal.ExternalMarkupRender.Config",
        }
        for root in (
            "VersoBlueprint.Authoring",
            "VersoBlueprint.Widget",
            "VersoBlueprint",
        ):
            reached_cli = sorted(cli_support_mods & transitive_imports(root))
            self.assertEqual(
                reached_cli,
                [],
                f"{root} must not pull in CLI/output-transaction support modules: {reached_cli}",
            )
        for root in (
            "VersoBlueprint.Authoring",
            "VersoBlueprint.Widget",
            "VersoBlueprint",
            "VersoBlueprint.CliSupport",
            "VersoBlueprint.Site",
            "VersoBlueprint.Site.Assets",
        ):
            lake_imports = sorted(
                mod for mod in transitive_imports(root)
                if mod == "Lake" or mod.startswith("Lake.")
            )
            self.assertEqual(
                lake_imports,
                [],
                f"{root} must not transitively import Lake.* (links libLake_shared): {lake_imports}",
            )
            law_imports = sorted(
                mod for mod in transitive_imports(root)
                if mod.endswith("Laws")
            )
            self.assertEqual(
                law_imports,
                [],
                f"{root} must not transitively import proof-only *Laws modules: {law_imports}",
            )

        declaration_roles_forbidden = {
            "VersoBlueprint.Util.SHA256",
            "VersoBlueprint.ProvedStatus",
            "VersoBlueprint.SorryAnalysis",
            "VersoBlueprint.Validation.Semantic",
            "VersoBlueprint.Validation.Lean",
            "VersoManual",
        }
        reached = sorted(declaration_roles_forbidden & transitive_imports("VersoBlueprint.DeclarationRoles"))
        self.assertEqual(
            reached,
            [],
            f"VersoBlueprint.DeclarationRoles must stay pure and avoid validation/site imports: {reached}",
        )

        core_validation_forbidden = {
            "VersoBlueprint.Validation.Lean",
            "VersoBlueprint.Validation.Semantic",
            "VersoBlueprint.ProvedStatus",
            "VersoBlueprint.SorryAnalysis",
        }
        for root in ("VersoBlueprint.DependencyAnalysis.Core", "VersoBlueprint.Environment"):
            reached = sorted(core_validation_forbidden & transitive_imports(root))
            self.assertEqual(
                reached,
                [],
                f"{root} must use DeclarationRoles instead of pulling in Validation.Lean: {reached}",
            )

        browser_assets_forbidden = {
            "VersoBlueprint.PreviewManifest",
            "VersoManual",
        }
        reached = sorted(browser_assets_forbidden & transitive_imports("VersoBlueprint.Site.BrowserAssets"))
        self.assertEqual(
            reached,
            [],
            f"VersoBlueprint.Site.BrowserAssets must remain a site-only leaf: {reached}",
        )

        preview_manifest_text = (SRC_ROOT / "VersoBlueprint" / "PreviewManifest.lean").read_text(
            encoding="utf-8"
        )
        self.assertNotIn(
            "include_str",
            preview_manifest_text,
            "PreviewManifest.lean must keep browser asset embeds in Site/BrowserAssets.lean",
        )
        self.assertNotIn(
            "VersoBlueprintVir.Resources",
            graph.get("VersoBlueprint.PreviewManifest", []),
            "PreviewManifest.lean must not directly import VersoBlueprintVir.Resources",
        )

    def test_lakefile_partitions_verso_blueprint_modules_uniquely(self) -> None:
        raw_lines = [line.split("--", 1)[0] for line in LAKEFILE.read_text(encoding="utf-8").splitlines()]
        text = "\n".join(raw_lines)
        libs: dict[str, tuple[list[str], list[tuple[str, str]]]] = {}
        for match in re.finditer(
            r"lean_lib\s+(\S+)\s+where\b(.*?)(?=\n(?:@\[|lean_lib|lean_exe|input_file|input_dir|target\b|private\s+def\b)|\Z)",
            text,
            re.DOTALL,
        ):
            name, body = match.group(1), match.group(2)
            globs = re.findall(r"\.(one|submodules|andSubmodules)\s+`([A-Za-z0-9_.]+)", body)
            roots_match = re.search(r"roots\s*:=\s*#\[(.*?)\]", body, re.DOTALL)
            roots = re.findall(r"`([A-Za-z0-9_.]+)", roots_match.group(1)) if roots_match else []
            libs[name] = (roots, globs)

        for plugin_lib in (
            "VersoBlueprint",
            "VersoBlueprintAuthoring",
            "VersoBlueprintWidget",
            "VersoBlueprintCliSupport",
            "VersoBlueprintSite",
            "VersoBlueprintSiteAssets",
        ):
            self.assertIn(plugin_lib, libs)
            self.assertEqual(
                len(libs[plugin_lib][0]),
                1,
                f"{plugin_lib} must declare a single root so Lake builds it as a Lean plugin",
            )

        def matches_glob(mod: str, kind: str, target: str) -> bool:
            if kind == "one":
                return mod == target
            if kind == "submodules":
                return mod.startswith(target + ".")
            if kind == "andSubmodules":
                return mod == target or mod.startswith(target + ".")
            return False

        checked_libs = (
            "VersoBlueprint",
            "VersoBlueprintAuthoring",
            "VersoBlueprintLaws",
            "VersoBlueprintWidget",
            "VersoBlueprintCliSupport",
            "VersoBlueprintSite",
            "VersoBlueprintSiteAssets",
            "VersoBlueprintHtmlId",
            "VersoBlueprintRuntime",
            "VersoBlueprintLakeWorkspace",
            "VersoBlueprintRosettaAnalysis",
        )
        all_mods = sorted(
            ".".join(path.relative_to(SRC_ROOT).with_suffix("").parts)
            for path in (SRC_ROOT / "VersoBlueprint").rglob("*.lean")
        )
        all_mods.append("VersoBlueprint")

        issues: list[str] = []
        for mod in sorted(all_mods):
            owners = []
            for lib in checked_libs:
                roots, globs = libs[lib]
                if globs:
                    if any(matches_glob(mod, kind, target) for kind, target in globs):
                        owners.append(lib)
                else:
                    if any(mod == root or mod.startswith(root + ".") for root in roots):
                        owners.append(lib)
            if len(owners) != 1:
                issues.append(f"{mod}: {owners}")
        self.assertEqual(
            issues,
            [],
            f"Every VersoBlueprint module must have a unique Lake library owner: {issues}",
        )

    def test_site_entry_points_reach_all_extension_descriptors(self) -> None:
        import_re = re.compile(
            r"^\s*(?:public\s+|private\s+)?(?:meta\s+)?import(?:\s+all)?\s+([A-Za-z0-9_.]+)",
            re.MULTILINE,
        )
        public_import_re = re.compile(
            r"^\s*public\s+(?:meta\s+)?import(?:\s+all)?\s+([A-Za-z0-9_.]+)",
            re.MULTILINE,
        )
        descriptor_re = re.compile(
            r"@\[(?:block_extension|inline_extension)\b"
            r"|^\s*(?:(?:public|private|protected)\s+)?(?:block_extension|inline_extension)\s+\S+\s+where\b",
            re.MULTILINE,
        )
        entry_point_def_re = re.compile(
            r"^\s*(?:public\s+)?def\s+(?:[A-Za-z0-9_.]+\.)?(?:buildSite|blueprintMain)\b",
            re.MULTILINE,
        )

        graph: dict[str, list[str]] = {}
        public_graph: dict[str, list[str]] = {}
        descriptor_mods: set[str] = set()
        entry_point_owners: set[str] = set()

        for path in sorted((SRC_ROOT / "VersoBlueprint").rglob("*.lean")):
            mod = ".".join(path.relative_to(SRC_ROOT).with_suffix("").parts)
            text = path.read_text(encoding="utf-8")
            graph[mod] = import_re.findall(text)
            public_graph[mod] = public_import_re.findall(text)
            if descriptor_re.search(text):
                descriptor_mods.add(mod)
            if entry_point_def_re.search(text):
                entry_point_owners.add(mod)

        self.assertGreaterEqual(
            len(descriptor_mods),
            13,
            f"Expected at least 13 extension descriptor modules, found: {sorted(descriptor_mods)}",
        )
        self.assertEqual(
            entry_point_owners,
            {"VersoBlueprint.Site"},
            f"Only VersoBlueprint.Site should define buildSite/blueprintMain: {sorted(entry_point_owners)}",
        )

        def transitive_imports(root: str, edges: dict[str, list[str]]) -> set[str]:
            seen: set[str] = set()
            stack = [root]
            while stack:
                mod = stack.pop()
                if mod in seen:
                    continue
                seen.add(mod)
                stack.extend(edges.get(mod, ()))
            return seen

        reexporters = {
            mod
            for mod in graph
            if entry_point_owners & transitive_imports(mod, public_graph)
        }
        self.assertIn("VersoBlueprint.Site", reexporters)
        self.assertIn("VersoBlueprint.SiteBuild", reexporters)

        for mod in sorted(reexporters):
            reached = transitive_imports(mod, graph)
            missing = sorted(descriptor_mods - reached)
            self.assertEqual(
                missing,
                [],
                f"{mod} exports buildSite/blueprintMain without reaching all extension descriptors: {missing}",
            )


if __name__ == "__main__":
    unittest.main()
