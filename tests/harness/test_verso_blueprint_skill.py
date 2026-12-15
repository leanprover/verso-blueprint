from __future__ import annotations

from pathlib import Path
import unittest


PACKAGE_ROOT = Path(__file__).resolve().parents[2]
SKILL_ROOT = PACKAGE_ROOT / "skills" / "verso-blueprint"


class VersoBlueprintSkillTests(unittest.TestCase):
    def test_skill_frontmatter_and_references_are_present(self) -> None:
        skill = SKILL_ROOT / "SKILL.md"
        text = skill.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("---\n"))
        self.assertIn("name: verso-blueprint", text)
        self.assertIn("description: Work with Verso Blueprint Lean projects.", text)
        self.assertNotIn("Use when Codex", text)
        self.assertIn("references/vbp.md", text)
        self.assertIn("references/authoring-patterns.md", text)
        self.assertIn("JSON shapes as unstable", text)
        self.assertNotIn("TODO", text)

    def test_quick_start_does_not_present_check_as_a_routine_build_step(self) -> None:
        text = (SKILL_ROOT / "SKILL.md").read_text(encoding="utf-8")
        quick_start = text.split("## Quick Start", 1)[1].split("Read `references/vbp.md`", 1)[0]
        self.assertIn("lake exe vbp build", quick_start)
        self.assertIn("lake exe vbp query labels", quick_start)
        self.assertNotIn("lake exe vbp check", quick_start)
        self.assertIn("Use `lake exe vbp check` when auditing", text)

    def test_vbp_reference_documents_public_surface(self) -> None:
        text = (SKILL_ROOT / "references" / "vbp.md").read_text(encoding="utf-8")
        self.assertIn("lake exe vbp build [--output <dir>] [--pdf] [--verbose] [--serve] [--port <n>]", text)
        self.assertIn("lake exe vbp serve [--site <dir>] [--port <n>]", text)
        self.assertIn("lake exe vbp <subcommand> --help", text)
        self.assertIn("labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]", text)
        self.assertIn("Pass `--pdf` to build `_out/site/pdf/main.pdf` from the generated TeX.", text)
        self.assertIn("`build --verbose` passes `--verbose` through to the generator run", text)
        self.assertIn("lake exe vbp query [--site <dir>] <selector>", text)
        self.assertIn("lake exe vbp check [--site <dir>]", text)
        self.assertIn("lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --output <output>", text)
        self.assertIn("selectors`: query selector forms", text)
        self.assertIn("does not require generated Blueprint data", text)
        self.assertIn("node <label>", text)
        self.assertIn("node-compact <label>", text)
        self.assertIn("status <label>", text)
        self.assertIn("frontier <label> [--full]", text)
        self.assertIn("outstanding [--offset <n>] [--limit <n>]", text)
        self.assertIn("readyToCreate", text)
        self.assertIn("prose-backlog [--ready-only] [--full]", text)
        self.assertIn("diagnostics [--full]", text)
        self.assertNotIn("all <label>", text)
        self.assertIn("search <text>", text)
        self.assertIn("case-insensitively", text)
        self.assertIn("code <decl>", text)
        self.assertIn("stats", text)
        self.assertIn("used-by <label>", text)
        self.assertIn("Pass `--output <dir>` only", text)
        self.assertIn("Pass `--site <dir>`", text)
        self.assertIn("`--port` is accepted only with `--serve`", text)
        self.assertIn('"apiStability":"unstable"', text)
        self.assertIn("discoveryErrors", text)
        self.assertIn("validated before generated data is read", text)
        self.assertIn("Query reads the semantic manifest only", text)
        self.assertIn("topLevelBlueprintModuleGuess", text)
        self.assertIn("chapterCandidateGuesses", text)
        self.assertIn("print compact JSON to stdout on success", text)
        self.assertIn(".lake/packages/VersoBlueprint/.lake/build/bin/vbp", text)
        self.assertNotIn("lake --no-build -q exe vbp", text)
        self.assertIn("writes `vbp build: generator run failed ...` to stderr", text)
        self.assertIn("fully unstable", text)
        self.assertIn("Fallback Without `vbp`", text)
        skill = (SKILL_ROOT / "SKILL.md").read_text(encoding="utf-8")
        self.assertIn("statement-review", skill)
        self.assertIn("nested subproject", skill)
        authoring = (SKILL_ROOT / "references" / "authoring-patterns.md").read_text(encoding="utf-8")
        self.assertIn("addDeclarationRangesFromSyntax", authoring)
        self.assertIn("verso.blueprint.policies", authoring)

    def test_vbp_reference_documents_build_check_boundary(self) -> None:
        text = (SKILL_ROOT / "references" / "vbp.md").read_text(encoding="utf-8")
        self.assertIn("audits an already-generated artifact boundary", text)
        self.assertIn("not a repair phase or a required second step", text)
        self.assertIn("constructs and finalizes the manifest/cache pair together", text)
        self.assertIn("Lean/Lake compilation", text)

    def test_vbp_reference_documents_realization_status_and_frontier_contract(self) -> None:
        skill = (SKILL_ROOT / "SKILL.md").read_text(encoding="utf-8")
        text = (SKILL_ROOT / "references" / "vbp.md").read_text(encoding="utf-8")
        self.assertIn("lake exe vbp query stats", skill)
        self.assertIn("lake exe vbp query frontier <label>", skill)
        self.assertIn("lake exe vbp query prose-backlog", skill)
        self.assertIn("lake exe vbp query node-compact <label>", skill)
        self.assertIn("why-not-complete <label>", skill)
        for key in ("byCompletionState", "byNativeState", "validation.completion", "validation.nativeState"):
            self.assertIn(key, skill)
            self.assertIn(key, text)
        self.assertIn("actionableCount", text)
        self.assertIn("readyProseCount", text)
        self.assertIn("validation.sourceDiagnostics", text)
        self.assertIn("why-not-complete <label>", text)
        for role in ("statement", "implementation", "proof"):
            self.assertIn(f"validation.standing.{role}", text)
        self.assertIn("externalDeclarationChecks", text)
        self.assertIn("unresolvedPrerequisites", text)
        self.assertIn("cycles[*].requirements", text)
        self.assertIn("proseCorrespondence", text)
        self.assertIn("readyForFormalization", text)
        self.assertIn("edgePurpose", text)
        self.assertIn("targetCandidates", text)
        self.assertIn("unresolvedReferences", text)
        self.assertIn("unresolvedReferenceCount", text)
        self.assertIn("failedSelectionCount", text)
        self.assertIn("failedNativeSelectionCount", text)
        self.assertIn("failedSelectionsByCode", text)
        self.assertIn("nextActions[*].action", text)
        for action in ("create-target", "finish-native", "review-correspondence"):
            self.assertIn(action, text)
        for obsolete in ("openProsePrerequisites", "pathLabels", "complete-native-proof", "validation.details"):
            self.assertNotIn(obsolete, text)
            self.assertNotIn(obsolete, skill)
        self.assertIn("failedSelectionCount", skill)
        self.assertIn("lake exe vbp query diagnostics", skill)
        self.assertIn("sourceDiagnosticCount", skill)
        self.assertIn("sourceDiagnosticCount", text)
        self.assertIn("unexplainedFailedSelectionCount", text)
        self.assertIn("docstring", text)

    def test_vbp_reference_documents_adoption_boundary(self) -> None:
        text = (SKILL_ROOT / "references" / "vbp.md").read_text(encoding="utf-8")
        self.assertIn("lake exe vbp discover", text)
        self.assertIn("lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean", text)
        self.assertIn("fully unstable", text)

    def test_readme_marks_vbp_json_unstable(self) -> None:
        text = (PACKAGE_ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("Treat `vbp` query JSON as an unstable", text)
        normalized = " ".join(text.split())
        self.assertIn("not a public compatibility contract", normalized)
        self.assertIn("not part of the documented integration API", normalized)

    def test_maintainer_guide_records_vbp_boundary(self) -> None:
        text = (PACKAGE_ROOT / "doc" / "MAINTAINER_GUIDE.md").read_text(encoding="utf-8")
        self.assertIn("Agent-Facing `vbp` Helper", text)
        self.assertIn("fully unstable", text)
        self.assertIn("lake exe vbp query selectors", text)

    def test_authoring_reference_records_dependency_guardrails(self) -> None:
        text = (SKILL_ROOT / "references" / "authoring-patterns.md").read_text(encoding="utf-8")
        self.assertIn('Use `{uses "target"}[]`', text)
        self.assertIn('Use `{bpref "target"}[]`', text)
        self.assertIn("Statement and proof dependencies are separate.", text)
        self.assertIn("Do not rename existing labels casually", text)
        self.assertIn("origin-based `docstring`", text)
        self.assertIn("`context.language`", text)
        self.assertIn("`@[blueprint (docstring := false)]`", text)
        self.assertIn("takes default display precedence", text)
        self.assertIn("{includeBlueprintModule", text)
        self.assertIn("{blueprint_graph}", text)
        self.assertIn("verso.blueprint.project", text)
        self.assertIn("(uses := [Producer.target])", text)
        self.assertIn("lean-beam", text)

    def test_openai_metadata_matches_skill(self) -> None:
        text = (SKILL_ROOT / "agents" / "openai.yaml").read_text(encoding="utf-8")
        self.assertIn('display_name: "Verso Blueprint"', text)
        self.assertIn('short_description: "Work with Verso Blueprint projects"', text)
        self.assertIn('default_prompt: "Use $verso-blueprint', text)


if __name__ == "__main__":
    unittest.main()
