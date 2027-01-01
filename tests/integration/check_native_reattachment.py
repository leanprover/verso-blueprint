"""Compile a provider and consumer with distinct Lean module package IDs."""

from __future__ import annotations

import json
from pathlib import Path
import subprocess
import tempfile


PACKAGE_ROOT = Path(__file__).resolve().parents[2]
LOW_PRIORITY = PACKAGE_ROOT / "scripts" / "lean-low-priority"

PROVIDER = """import VersoBlueprint
open Informal

set_option verso.blueprint.project "logicalA" in
@[blueprint "reattach-logical" (proofUses := ["outstanding"])]
theorem logicalResult : True := trivial

set_option verso.blueprint.project "PkgA" in
@[blueprint "reattach-package" (proofUses := ["outstanding"])]
theorem packageResult : True := trivial

set_option verso.blueprint.project "logicalA" in
@[blueprint "fence-helper" (proofUses := ["outstanding"])]
theorem astraHelp : True := trivial

set_option verso.blueprint.project "logicalA" in
open Verso Verso.Genre.Manual in
#docs (Genre.Manual) fencedProvider "Compiled Lean fence" :=
:::::::
Fenced proof with an inferred Blueprint dependency.

```lean "fenced" (autoDeps := true)
theorem astraFence : True := astraHelp
```
:::::::

set_option verso.blueprint.project "PkgA" in
@[blueprint "edition-helper"]
def editionHelper : Prop := by sorry

set_option verso.blueprint.project "PkgA" in
set_option doc.verso true in
/-- The selected statement needs {uses "edition-helper"}[]. -/
@[blueprint "edition" (docstring := false)]
theorem editionA : True := trivial

set_option verso.blueprint.project "PkgA" in
set_option doc.verso DOC_VERSO in
/-- The selected comment stays word for word. -/
@[blueprint "format-review"]
theorem formatReview : True := trivial
"""

CONSUMER = """import N1bProvider
import VersoBlueprint
open Lean Elab Command Term Informal Realizations Validation
open Verso Verso.Genre.Manual

-- Imported PkgA registrations contain two logical project names. Neither
-- may seed standard policy in a fresh PkgB module.
run_cmd liftTermElabM do
  let env ← getEnv
  let state := Environment.informalExt.getState env
  unless !state.projectsByModule.isEmpty && (state.rootProjects env).isEmpty do
    throwError "Foreign registration projects leaked into standard policy selection"
  let .ok snapshot ← Assessment.run | throwError "Imported projects made standard policy ambiguous"
  if snapshot.completionItems.any (·.policy.isSome) then
    throwError "A foreign project generated root policies"

set_option verso.blueprint.project "OptionProject" in
run_cmd liftTermElabM do
  let before ← getEnv
  try
    let .ok _ ← Environment.configureAuthoringProject `LocalProject
      | throwError "Could not configure the local policy project"
    let some _ ← Environment.contribute `localProjectControl { introduces := true }
      | throwError "Could not register the local policy project"
    let env ← getEnv
    let state := Environment.informalExt.getState env
    unless (← Environment.sourceProject?) == some `LocalProject &&
        state.rootProjects env == #[`LocalProject] do
      throwError "Registration ignored the module-local project override"
  finally
    setEnv before

set_option verso.blueprint.project "PkgB"
set_option verso.blueprint.standardPolicy false

@[blueprint "edition" (docstring := false)]
theorem editionB : True := trivial

#docs (Genre.Manual) reattached "Reattached declarations" :=
:::::::
:::theorem "reattach-logical" (lean := "logicalResult")
The logical project chooses this theorem.
:::

:::theorem "reattach-package" (lean := "packageResult")
The package project chooses this theorem.
:::

:::theorem "fenced" (lean := "astraFence") (autoDeps := false)
The consumer reattaches the existing proof.
:::

:::theorem "edition" (lean := "editionA") (leanDocstring := "editionA")
:::
:::::::

run_cmd liftTermElabM do
  let env ← getEnv
  unless env.getModulePackage? == some "PkgB" &&
      ((env.getModuleIdxFor? `editionA).bind env.getModulePackageByIdx?) == some "PkgA" do
    throwError "The control requires distinct compiled package identities"
  let snapshot ← match ← Assessment.run with
    | .ok snapshot => pure snapshot
    | .error issues => throwError "Capture rejected the consumer: {repr issues}"
  for (label, origin, decl) in #[
      (Name.mkSimple "reattach-logical", `logicalA, `logicalResult),
      (Name.mkSimple "reattach-package", `PkgA, `packageResult),
      (`fenced, `logicalA, `astraFence)] do
    let context := Context.forSystem `lean origin
    let key : RealizationKey := ⟨label, origin, `lean, `proof⟩
    let contract : RequirementKey := .named (.declaration key ⟨context, decl.toString⟩) `proof
    let #[model] := (snapshot.nativeRealizationsFor label).filter (·.key.role == `proof)
      | throwError "Reattachment duplicated the producer's proof contract"
    unless model.key == key && model.context == context &&
        (snapshot.registry.localResult contract).complete &&
        !(snapshot.registry.resultForRequirement contract).complete do
      throwError "Reattachment changed the producer context or bypassed its prerequisite"
  let fenceProof : RequirementKey := .named (.declaration ⟨`fenced, `logicalA, `lean, `proof⟩
    ⟨Context.forSystem `lean `logicalA, "astraFence"⟩) `proof
  let helperProof : RequirementKey := .named (.declaration ⟨Name.mkSimple "fence-helper", `logicalA, `lean, `proof⟩
    ⟨Context.forSystem `lean `logicalA, "astraHelp"⟩) `proof
  unless (snapshot.registry.resultForRequirement fenceProof).blockedBy.contains helperProof do
    throwError "The reattached fence lost its inferred prerequisite"
  let label := `edition
  let #[edge] := snapshot.uses.filter (·.source == label)
    | throwError "Adoption spread its dependencies across multiple editions"
  let key (origin : Name) : RealizationKey := ⟨label, origin, `lean, `statement⟩
  let contract (origin decl : Name) : RequirementKey :=
    .named (.declaration (key origin) ⟨Context.forSystem `lean origin, decl.toString⟩) `statement
  let helper : RealizationKey := ⟨Name.mkSimple "edition-helper", `PkgA, `lean, `statement⟩
  let helperContract : RequirementKey := .named (.declaration helper
    ⟨Context.forSystem `lean `PkgA, "editionHelper"⟩) `statement
  unless edge.use.source == ⟨label, `PkgA, `versodocstring, `statement⟩ &&
      edge.selected.toOption == some #[] && edge.targets == #[helper] &&
      !(snapshot.registry.resultForRequirement helperContract).complete &&
      (snapshot.registry.resultForRequirement (contract `PkgA `editionA)).complete &&
      (snapshot.registry.resultForRequirement (contract `PkgB `editionB)).complete &&
      !snapshot.docstringBlocks.isEmpty do
    throwError "The adopted citation lost its source edition or blocked a native check"

  -- Replay the approval across builds of the same declaration and comment.
  let isVerso := DOC_VERSO
  let bindingFile : System.FilePath := BINDING_FILE
  let label := Name.mkSimple "format-review"
  let source : RealizationKey := ⟨label, `PkgA, if isVerso then `versodocstring else `docstring, `statement⟩
  let target : RealizationKey := ⟨label, `PkgA, `lean, `statement⟩
  let translation : TranslationKey := .authored `PkgA `formatChange
  let claim : ClaimKey := ⟨translation, `correspondence⟩
  let review : RequirementKey := .named (.claim claim) `review
  let producer {α : Type} (id : Name) (value : α) : Contribution α :=
    ⟨{ id, moduleName := `N1bConsumer }, value⟩
  let input := snapshot.registry.contributions
  let input := { input with
    translations := input.translations.push (producer `formatTranslation {
      key := translation, source := #[source], target := #[target] })
    claims := input.claims.push (producer `formatClaim {
      key := claim, interpretation := "The comment describes the theorem", required := #[review] })
    requirements := input.requirements.push (producer `formatReview {
      key := review, expected := .review `correspondence `reviewer }) }
  let .ok registry := Translations.admit input | throwError "Could not admit the format review"
  let some model := registry.realization? source | throwError "Missing the compiled format endpoint"
  unless model.documents.any (fun key =>
      (registry.documents.find? (·.key == key)).any (·.text.contains "stays word for word")) do
    throwError "The review requires real compiled docstring content"
  let some current := registry.bindingFor review | throwError "Missing the format-sensitive binding"
  let original ← if isVerso then IO.FS.readFile bindingFile else pure current
  let .ok replay := Translations.admit { input with
    evidence := input.evidence.push (producer `approval {
      id := `approval, requirement := review, binding := original
      observation := .review { reviewer := `reviewer, criterion := `correspondence, outcome := .passed } })
    reviewSelections := input.reviewSelections.push (producer `selection {
      requirement := review, judgment := some `approval }) }
    | throwError "Could not replay the approval for the stable translation claim"
  let result := replay.localResult review
  if isVerso then
    unless current != original && !result.complete && result.diagnostics.any (·.code == DiagnosticCode.staleContent) do
      throwError "The compiled docstring format edit did not stale the saved review"
  else
    unless result.complete do throwError "The saved review did not approve the Markdown endpoint"
    IO.FS.writeFile bindingFile original
"""

# Load a provider via --setup, without a materialized library path that would
# identify the right file. Only the fifth declaration distinguishes the copies.
SOURCE_CONSUMER = """import VersoBlueprint.ExternalRefSnapshot
import EvidenceSource

open Lean
#eval show CoreM Unit from IO.FS.withTempDir fun root => do
  let env ← getEnv
  let some idx := env.getModuleIdxFor? `witness0 | throwError "Missing provider"
  let some provider := env.header.moduleData[idx.toNat]? | throwError "Missing provider data"
  let #[first, _, _, _, fifth, sixth] := provider.constNames
    | throwError "Expected six provider declarations"
  let source : String := SOURCE_TEXT
  let dep := root / ".lake/packages/Dep"
  for (dir, text) in [("right", source), ("other", source.replace fifth.toString "changedX")] do
    IO.FS.createDirAll (dep / dir)
    IO.FS.writeFile (dep / dir / "EvidenceSource.lean") text
  let opts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate "{relpath}"
  let refresh ← Informal.makeExternalRefRefresher opts root
  -- Excluding the first name makes room for the fifth. The sixth gets only the first four.
  for (decl, expected) in [(first, some ".lake/packages/Dep/right/EvidenceSource.lean"), (sixth, none)] do
    let ref ← refresh {
      written := decl, canonical := decl, present := true
      provenance := .outWorkspace `EvidenceSource (some ".lake/packages/Dep/EvidenceSource.lean")
    }
    unless ref.sourceHref? == expected do
      throwError "Expected {expected} for {decl}, got {ref.sourceHref?}"
"""


def run(args: list[str], *, capture: bool = False) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(LOW_PRIORITY), "lake", *args],
        cwd=PACKAGE_ROOT,
        check=True,
        text=True,
        stdout=subprocess.PIPE if capture else None,
    )


def main() -> int:
    result = run(
        ["-q", "query", "-J", "+VersoBlueprintTests.BlueprintRealizationDependencies:setup"],
        capture=True,
    )
    setup = json.loads(result.stdout)
    with tempfile.TemporaryDirectory(prefix="vbp-native-reattachment-") as tmp:
        root = Path(tmp)

        def compile_module(
            name: str, package: str, source: str, *, imports: dict | None = None
        ) -> list[list[str]]:
            input_path = root / f"{name}.lean"
            config_path = root / f"{name}.json"
            artifact_path = root / f"{name}.olean"
            input_path.write_text(source, encoding="utf-8")
            config = {
                **setup,
                "name": name,
                "package": package,
                "importArts": {**setup["importArts"], **(imports or {})},
            }
            config.pop("imports", None)
            config_path.write_text(json.dumps(config), encoding="utf-8")
            run(["env", "lean", f"--root={root}", f"--setup={config_path}", "-o", str(artifact_path), str(input_path)])
            parts = (artifact_path, Path(f"{artifact_path}.server"), Path(f"{artifact_path}.private"))
            return [[str(path) for path in parts if path.is_file()]]

        source = "".join(f"def witness{i} : Nat := {i}\n" for i in range(6))
        imports = {"EvidenceSource": compile_module("EvidenceSource", "PkgA", source)}
        consumer = SOURCE_CONSUMER.replace("SOURCE_TEXT", json.dumps(source))
        compile_module("EvidenceConsumer", "PkgB", consumer, imports=imports)

        binding_file = json.dumps(str(root / "review-binding.txt"))
        for is_verso in ("false", "true"):
            provider = compile_module("N1bProvider", "PkgA", PROVIDER.replace("DOC_VERSO", is_verso))
            consumer = CONSUMER.replace("DOC_VERSO", is_verso).replace("BINDING_FILE", binding_file)
            compile_module("N1bConsumer", "PkgB", consumer, imports={"N1bProvider": provider})
    print("Native reattachment passed for source evidence, package contexts, fences, adoption and docstring reviews")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
