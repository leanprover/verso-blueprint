"""Compile multi-package Lean libraries and manuals verifying logical project origins."""

from __future__ import annotations

import json
from pathlib import Path
import subprocess
import tempfile


PACKAGE_ROOT = Path(__file__).resolve().parents[2]
LOW_PRIORITY = PACKAGE_ROOT / "scripts" / "lean-low-priority"

LIB_A = """import VersoBlueprint
open Informal

namespace LibA
theorem completeA : True := trivial
theorem sorryA : True := by sorry
theorem sharedA : True := trivial

/-- Unannotated foreign docstring from LibA. -/
theorem docThmA : True := trivial

set_option verso.blueprint.project "LogicalLibA" in
/-- Producer-owned attribute docstring under LogicalLibA. -/
@[blueprint "attr-from-lib-a" (docstring := false)]
theorem attrThmA : True := trivial
end LibA
"""

POLICY = """module

public meta import VersoBlueprint.Realizations.Authoring
open Informal.Realizations

run_cmd Lean.Elab.Command.liftCoreM do
  Authoring.configureProject `LogicalLibB
  let rule := TranslationPolicy.standard `LogicalLibB
  Authoring.stage `theorems { policies := #[{
    rule with nodeKinds := #[.theorem], requireReview := some (`faithful, `Reviewer) }] }
"""

LIB_B = """module

public import SplitPolicy

public section
namespace LibB
theorem completeB : True := trivial
end LibB
"""

MANUAL = """import SplitLibA
import SplitLibB
import VersoBlueprint
import VersoBlueprint.Informal.RealizationDocuments.Store
open Lean Elab Command Term Informal Realizations Validation
open Verso Verso.Genre.Manual

-- The imported review must compose with the manual's default rule.
-- Logical project name intentionally differs from the Lake package name ("ManualPkg").
set_option verso.blueprint.project "LogicalManual"

theorem localComplete : True := trivial
theorem sharedLocal : True := trivial

#docs (Genre.Manual) splitManual "Split-package logical origin test" :=
:::::::
:::theorem "local-complete" (lean := "localComplete")
Prose formalized locally in ManualPkg.
:::

:::theorem "lib-a-complete" (lean := "LibA.completeA")
Prose formalized in sibling package LibA.
:::

:::theorem "lib-a-sorry" (lean := "LibA.sorryA")
Prose with unfinished Lean proof in sibling package LibA.
:::

:::theorem "lib-b-complete" (lean := "LibB.completeB")
Prose formalized in sibling package LibB.
:::

:::theorem "multi-origin-complete" (lean := "sharedLocal, LibA.sharedA")
Prose formalized across both ManualPkg and LibA in one directive.
:::

:::theorem "foreign-adopted-doc" (lean := "LibA.docThmA") (leanDocstring := "LibA.docThmA")
:::

:::theorem "attr-from-lib-a" (lean := "LibA.attrThmA") (leanDocstring := "LibA.attrThmA")
:::

:::theorem "prose-ready"
Prose-only theorem citing completed ancestors across ManualPkg, LibA, LibB, and multi-origin.
{uses "local-complete"}[] {uses "lib-a-complete"}[] {uses "lib-b-complete"}[] {uses "multi-origin-complete"}[]
:::

:::proof "prose-ready"
Prose proof citing an unfinished proof in LibA.
{uses "lib-a-sorry"}[]
:::

:::theorem "prose-blocked"
Prose-only theorem citing an unformalized prose theorem.
{uses "prose-ready"}[]
:::
:::::::

-- Cross-package bare proofUses and autoDeps from ManualPkg to LibA-backed nodes.
@[blueprint "local-proof-uses-lib-a" (autoDeps := false) (proofUses := ["lib-a-complete"])]
theorem localProofUsesLibA : True := trivial

@[blueprint "local-auto-deps-lib-a" (autoDeps := true)]
theorem localAutoDepsLibA : True := LibA.completeA

run_cmd liftTermElabM do
  let env ← getEnv
  unless env.getModulePackage? == some "ManualPkg" &&
      ((env.getModuleIdxFor? `LibA.completeA).bind env.getModulePackageByIdx?) == some "LibA" &&
      ((env.getModuleIdxFor? `LibB.completeB).bind env.getModulePackageByIdx?) == some "LibB" do
    throwError "Test requires three distinct compiled Lake package identities"
  let state ← Environment.resolvedState
  let .ok active ← Environment.configuredPolicies state | throwError "Cannot select policies"
  let .ok #[dep] ← withOptions (·.setBool `verso.blueprint.standardPolicy false) <|
      Environment.configuredPolicies state | throwError "Disabling the standard rule lost the imported rule"
  unless dep.sourceOrigin == `LogicalLibB && dep.requireReview == some (`faithful, `Reviewer) &&
      active.size == 2 && active.contains dep && active.any (·.sourceOrigin == `LogicalManual) do
    throwError "Expected the manual's standard rule alongside LibB's review: {repr active}"
  let snapshot ← match ← Assessment.run with
    | .ok snapshot => pure snapshot
    | .error issues => throwError "Capture rejected split-package manual: {repr issues}"
  let (completion, frontier, realizationDocuments) := snapshot.completionWithFrontier
  let created := frontier.actions.filterMap fun row =>
    match row.action with | .createTarget target => some target | _ => none
  for label in #["local-complete", "lib-a-complete", "lib-a-sorry", "lib-b-complete", "multi-origin-complete",
      "foreign-adopted-doc", "attr-from-lib-a"] do
    let name := Name.mkSimple label
    if created.any (·.node == name) then
      throwError "Formalized node '{label}' fabricated a createTarget action: {repr created}"
  -- Multi-package single-directive node collapses into 1 logical Lean base with 2 declarations and 1 statement obligation.
  let multiLabel := Name.mkSimple "multi-origin-complete"
  let multiStmts := (snapshot.nativeRealizationsFor multiLabel).filter (·.key.role == `statement)
  unless multiStmts.size == 1 &&
      multiStmts[0]!.key == ⟨multiLabel, `LogicalManual, `lean, `statement⟩ &&
      multiStmts[0]!.declarations.size == 2 do
    throwError "Expected multi-origin-complete to share one LogicalManual base with 2 declarations, got {repr multiStmts}"
  let multiObligations := snapshot.registry.translations.filter fun tr =>
    tr.source.any (·.realization.node == multiLabel) && tr.target.any (·.realization.role == `statement)
  unless multiObligations.size == 1 do
    throwError "Expected exactly 1 statement obligation for multi-origin-complete, got {multiObligations.size}"
  -- Adopted docstring on unannotated LibA.docThmA inherits LogicalManual (matching its Lean base).
  let adoptedLabel := Name.mkSimple "foreign-adopted-doc"
  unless (snapshot.registry.realization? ⟨adoptedLabel, `LogicalManual, `lean, `statement⟩).isSome &&
      (snapshot.registry.realization? ⟨adoptedLabel, `LogicalManual, `docstring, `statement⟩).isSome do
    throwError "Expected unannotated foreign docstring and Lean base to share LogicalManual origin"
  -- Adopted docstring on @[blueprint] producer under LogicalLibA preserves LogicalLibA (not Lake package LibA).
  let attrLabel := Name.mkSimple "attr-from-lib-a"
  unless (snapshot.registry.realization? ⟨attrLabel, `LogicalLibA, `lean, `statement⟩).isSome &&
      (snapshot.registry.realization? ⟨attrLabel, `LogicalLibA, `docstring, `statement⟩).isSome do
    throwError "Expected producer-owned attribute docstring and Lean base to both use LogicalLibA"
  -- Cross-package bare proofUses and autoDeps resolve cleanly to LogicalManual.
  let proofUsesLabel := Name.mkSimple "local-proof-uses-lib-a"
  let autoDepsLabel := Name.mkSimple "local-auto-deps-lib-a"
  let libACompleteTarget : RealizationKey := ⟨Name.mkSimple "lib-a-complete", `LogicalManual, `lean, `proof⟩
  unless snapshot.uses.any (fun e => e.source == proofUsesLabel && e.diagnostic.isNone && e.targets == #[libACompleteTarget]) do
    throwError "Cross-package bare proofUses failed to resolve to LogicalManual"
  unless snapshot.uses.any (fun e => e.source == autoDepsLabel && e.diagnostic.isNone && e.targets == #[libACompleteTarget]) do
    throwError "Cross-package autoDeps failed to resolve to LogicalManual"
  -- Prose-only readiness and pending LibA ancestor check.
  let proseReady := Name.mkSimple "prose-ready"
  let proseBlocked := Name.mkSimple "prose-blocked"
  unless created.contains ⟨proseReady, `LogicalManual, `lean, `statement⟩ do
    throwError "Expected ready prose-only statement to emit createTarget in LogicalManual, got {repr created}"
  if created.contains ⟨proseReady, `LogicalManual, `lean, `proof⟩ then
    throwError "Prose proof citing sorry LibA ancestor must not emit proof createTarget"
  if created.any (·.node == proseBlocked) then
    throwError "Prose-only theorem citing unformalized ancestor must not emit createTarget"
  for edge in frontier.uses do
    if edge.source == ⟨proseReady, `LogicalManual, `verso, `statement⟩ then
      if edge.citationChecks.any (·.status != .complete) then
        throwError "Completed foreign ancestor reported non-complete citation check: {repr edge}"
    if edge.source == ⟨proseReady, `LogicalManual, `verso, `proof⟩ && edge.authoredSelector.node == Name.mkSimple "lib-a-sorry" then
      unless edge.citationChecks.any (fun c =>
          edge.citationDestination c.target == ⟨Name.mkSimple "lib-a-sorry", `LogicalManual, `lean⟩ && c.status == .pending) do
        throwError "Expected pending proof citation check against LogicalManual destination, got {repr edge.citationChecks}"
  let assessments := snapshot.assessmentMap
  let nodes : Array Informal.PreviewManifest.NodeRow := snapshot.registry.nodes.map fun node =>
    let label := node.label
    { label
      bodyless := some { label, title := node.title }
      assessment := assessments.get? label
      completion := completion.byNode[label]? }
  -- The manifest locates its document texts in the site's store, which readers check.
  let .ok (documentChunks, realizationDocuments) := RealizationDocuments.pack realizationDocuments
    | throwError "Realization document store rejected"
  let manifest : Informal.PreviewManifest.File := {
    nodes, frontier, realizationDocuments, completion := some completion.progress }
  IO.FS.writeFile MANIFEST_PATH (← IO.ofExcept manifest.encode).pretty
  let some dataDir := (System.FilePath.mk MANIFEST_PATH).parent
    | throwError "Manifest path has no data directory"
  let store := dataDir / VersoBlueprint.realizationDocumentStore.directory
  IO.FS.createDirAll store
  for chunk in documentChunks do
    IO.FS.writeFile (store / chunk.chunkName) chunk.json
"""

MANUAL_B = """import SplitManual
import VersoBlueprint
open Lean Elab Command Term Informal Realizations Validation
open Verso Verso.Genre.Manual

-- Independent downstream manual importing SplitManual and mentioning the SAME
-- unannotated LibA.completeA declaration under its own logical project.
set_option verso.blueprint.project "SecondManual"

#docs (Genre.Manual) secondManual "Independent downstream manual" :=
:::::::
:::theorem "lib-a-complete" (lean := "LibA.completeA")
Independent edition attaching the same unannotated foreign theorem.
:::
:::::::

run_cmd liftTermElabM do
  let snapshot ← match ← Assessment.run with
    | .ok snapshot => pure snapshot
    | .error issues => throwError "Capture rejected second manual importing first manual: {repr issues}"
  let label := Name.mkSimple "lib-a-complete"
  unless (snapshot.registry.realization? ⟨label, `LogicalManual, `lean, `statement⟩).isSome &&
      (snapshot.registry.realization? ⟨label, `SecondManual, `lean, `statement⟩).isSome do
    throwError "Second manual must own its own SecondManual realization without stealing or colliding with LogicalManual"
"""


def run(
    args: list[str], *, capture: bool = False, reject: tuple[str, ...] = ()
) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        [str(LOW_PRIORITY), "lake", *args],
        cwd=PACKAGE_ROOT,
        check=not reject,
        text=True,
        stdout=subprocess.PIPE if capture or reject else None,
        stderr=subprocess.STDOUT if reject else None,
    )
    if reject and (result.returncode != 1 or not all(text in result.stdout for text in reject)):
        raise AssertionError(f"Expected failure containing {reject}, got {result}")
    return result


def check_citation_imports(compile_module) -> None:
    # Each chapter elaborates independently. No bibliography or new citation in
    # the importing book should be needed to uncover a conflicting binding.
    def chapter(decl: str, registered: bool) -> str:
        attr = '@[bib "work"]' if registered else ""
        return f'''import VersoBlueprint
open Verso Verso.Genre Verso.Genre.Manual Informal
{attr}
def {decl} : Bibliography.Citable := .arXiv
  {{ title := .text "{decl}", authors := #[.text "Author"], year := 2026, id := "{decl}" }}
#doc (Manual) "Chapter" =>
See {{Informal.citet "work"}}[].
'''

    first = compile_module("ChapterA", "A", chapter("paperA", True))
    for other in ("paperB", "work"):
        name = f"Chapter_{other}"
        second = compile_module(name, "B", chapter(other, other != "work"))
        imports = {"ChapterA": [first], name: [second]}
        for left, right in (("ChapterA", name), (name, "ChapterA")):
            decls = ("paperA", other) if left == "ChapterA" else (other, "paperA")
            compile_module(
                "Book", "Book", f"import {left}\nimport {right}\n", imports=imports,
                reject=("Conflicting bibliography label 'work'", f"'{decls[0]}' and '{decls[1]}'"),
            )


def main() -> int:
    result = run(
        ["-q", "query", "-J", "+VersoBlueprintTests.BlueprintFrontierExcerpt:setup"],
        capture=True,
    )
    setup = json.loads(result.stdout)
    with tempfile.TemporaryDirectory(prefix="vbp-split-package-policy-") as tmp:
        root = Path(tmp)
        site_dir = root / "site"
        data_dir = site_dir / "-verso-data"
        data_dir.mkdir(parents=True)
        manifest_path = data_dir / "blueprint-manifest.json"

        def compile_module(
            name: str, package: str, source: str, *, imports: dict | None = None, reject: tuple[str, ...] = ()
        ) -> list[str]:
            input_path = root / f"{name}.lean"
            config_path = root / f"{name}.json"
            artifact_path = root / f"{name}.olean"
            input_path.write_text(source, encoding="utf-8")
            options = {
                k: v for k, v in setup.get("options", {}).items()
                if k not in ("verso.blueprint.standardPolicy", "weak.verso.blueprint.standardPolicy")
            }
            config = {
                **setup,
                "name": name,
                "package": package,
                "options": options,
                "importArts": {**setup["importArts"], **(imports or {})},
            }
            config.pop("imports", None)
            config_path.write_text(json.dumps(config), encoding="utf-8")
            run(
                ["env", "lean", f"--root={root}", f"--setup={config_path}", "-o", str(artifact_path), str(input_path)],
                reject=reject,
            )
            output_parts = (artifact_path, Path(f"{artifact_path}.server"), Path(f"{artifact_path}.private"))
            return [str(path) for path in output_parts if path.is_file()]

        check_citation_imports(compile_module)

        lib_a_arts = compile_module("SplitLibA", "LibA", LIB_A)
        policy_arts = compile_module("SplitPolicy", "LibB", POLICY)
        lib_b_arts = compile_module("SplitLibB", "LibB", LIB_B, imports={"SplitPolicy": [policy_arts]})
        imports = {"SplitLibA": [lib_a_arts], "SplitLibB": [lib_b_arts], "SplitPolicy": [policy_arts]}
        manual_arts = compile_module(
            "SplitManual",
            "ManualPkg",
            MANUAL.replace("MANIFEST_PATH", json.dumps(str(manifest_path))),
            imports=imports,
        )
        compile_module(
            "SplitManualB",
            "SecondManualPkg",
            MANUAL_B,
            imports={**imports, "SplitManual": [manual_arts]},
        )

        backlog_out = run(
            ["exe", "vbp", "query", "--site", str(site_dir), "prose-backlog"],
            capture=True,
        )
        backlog = json.loads(backlog_out.stdout)
        assert backlog["totalCount"] == 2, f"Expected prose-backlog totalCount=2, got {backlog}"
        assert backlog["readyCount"] == 1, f"Expected prose-backlog readyCount=1, got {backlog}"
        backlog_labels = sorted(item["label"] for item in backlog["entries"])
        assert backlog_labels == ["prose-blocked", "prose-ready"], f"Unexpected backlog items: {backlog_labels}"

        frontier_ready = json.loads(
            run(["exe", "vbp", "query", "--site", str(site_dir), "frontier", "prose-ready"], capture=True).stdout
        )
        completed_labels = {"local-complete", "lib-a-complete", "lib-b-complete", "multi-origin-complete"}
        assert not any(dep["label"] in completed_labels for dep in frontier_ready["unresolvedPrerequisites"]), (
            f"False pending citation on completed foreign ancestor: {frontier_ready}"
        )
        assert any(dep["label"] == "lib-a-sorry" and dep["reason"] == "policy-citation-pending"
                   for dep in frontier_ready["unresolvedPrerequisites"]), frontier_ready
        assert any(act["kind"] == "create-target" and act["label"] == "prose-ready"
                   for act in frontier_ready["nextActions"]), frontier_ready

        frontier_blocked = json.loads(
            run(["exe", "vbp", "query", "--site", str(site_dir), "frontier", "prose-blocked"], capture=True).stdout
        )
        assert any(dep["label"] == "prose-ready" and dep["reason"] == "policy-citation-pending"
                   for dep in frontier_blocked["unresolvedPrerequisites"]), frontier_blocked

    print("Split-package origins: 3-package fan-out, cross-package proofUses/autoDeps, adopted docstrings, multi-manual isolation, and vbp query checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
