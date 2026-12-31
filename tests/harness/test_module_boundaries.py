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
            "VersoBlueprintVir.Resources",
        }
        for root in (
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
                f"{root} must use PreviewManifest.{{Data,Index}} instead of site renderer/assets: {reached}",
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


if __name__ == "__main__":
    unittest.main()
