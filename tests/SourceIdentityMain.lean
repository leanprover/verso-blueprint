import VersoBlueprint.SiteBuild
import VersoBlueprintTests.BlueprintSourceIdentity
import VersoBlueprintTests.FrontierFixture

open Lean Informal Frontier Realizations
open Verso.VersoBlueprintTests.BlueprintSourceIdentity

-- Export the actual integration fixture through Lean's serializers, not a
-- hand-written JSON facsimile. The schema and instances come from one build.
def exportFixture : Informal.SiteBuild := fun capture _ => do
  let some output ← IO.getEnv "VBP_SOURCE_IDENTITY_OUTPUT"
    | throw <| IO.userError "Missing VBP_SOURCE_IDENTITY_OUTPUT environment variable"
  let cases ← sourceCases.mapM fun (name, source) => do
    let snapshot ← render capture.model source
    pure <| Json.mkObj [("name", toJson name), ("manifest", ← IO.ofExcept snapshot.files.manifest.encode)]
  let popupRows : Array VersoBlueprint.DeclSnippet.DeclPopupItem := #[
    .snippet { chunkName := "decls-0-abc.json", revision := "abc", recordKey := "Foo.bar" }
      (some .proved)
      (some { origin := "Lean core", text := "Init/Prelude.lean", href? := some "https://example.com" }),
    .snippet { chunkName := "decls-0-abc.json", revision := "abc", recordKey := "Foo.baz" } none none,
    .missing "MissingDecl",
    .renderError "BrokenDecl" "exception" (some "https://example.com"),
    .renderError "BrokenDecl2" "unavailable" none
  ]
  unless (fromJson? (toJson popupRows)).toOption == some popupRows do
    throw <| IO.userError "declaration popup rows failed to round-trip"
  let statuses : Array Data.ProvedStatus := #[
    .incomplete {},
    .incomplete { unverified := #[{ location := .proof, declaration := `hidden, reason := .bodyUnavailable }] },
    .incomplete { knownSorry := #[{ location := .unknown, origin := .unknown }] },
    .incomplete { knownSorry := #[{ location := .proof, origin := .unknown }] },
    .incomplete { knownSorry := #[{ location := .statement, origin := .dependency },
                    { location := .unknown, origin := .unknown }] },
    .incomplete { knownSorry := #[{ location := .statement, refs? := some 1 },
                    { location := .proof, origin := .dependency }] }
  ]
  let key : RealizationKey := ⟨`schemaFixture, `Edition, `lean, `statement⟩
  let translation : TranslationKey := .authored `Edition `relation
  let requirement : RequirementKey := .named (.realization key) `check
  let claim : RequirementKey := .named (.claim ⟨translation, `claim⟩) `review
  let obligation := TranslationKey.policy ⟨.formalization, { key with format := `verso }, key.base, .statement⟩
  let review := RequirementKey.policyReview obligation `alignment (.num `reviewer 9007199254740993)
  let selectors : Array AuthoredTarget := #[.bare key.node, .reachedBase key.base .complete, .exact key]
  let frontier := Verso.VersoBlueprintTests.fixtureSnapshot {
    uses := selectors.map fun selector => {
      source := key, authoredSelector := selector, selectedTargets := #[key]
      edgePurpose := .validation, origin := .manual, intent := .technical, defaultVisible := true
      resolutionOutcome := { requirements := #[requirement] }
      citationChecks := #[{ target := key, status := .pending, outstanding := #[key] }] }
    realizations := #[{ key, project := "Edition", standing := .unfinished, required := #[requirement] }]
    requirements := #[
      { key := claim, prerequisites := #[requirement], blockedBy := #[requirement]
        status := .blocked, localStatus := .complete, contract := .review "faithful" "Alice" },
      { key := requirement, prerequisites := #[], status := .pending, localStatus := .pending
        contract := .check "lean" }]
    relations := #[{
      spec := .authored `Edition `relation .formalization
        #[{ realization := { key with format := `verso } },
          { realization := { key with format := `markdown }, role := .context }] #[key] none
      claims := #[{ name := `claim, interpretation := "Alignment", standing := .waiting, required := #[claim] }] },
      { spec := .policy ⟨.formalization, { key with format := `verso }, key.base, .statement⟩
          #[`statement, `implementation] }]
    actions := (#[.createTarget key, .finishNative requirement, .reviewCorrespondence claim, .reviewCorrespondence review] :
      Array Action).map (fun action => { action, anchors := #[key] }) }
  IO.FS.writeFile output <| (Json.mkObj [
    ("schema", PreviewManifest.schemaJson), ("cases", toJson cases),
    ("popupRows", toJson popupRows), ("statusCases", toJson statuses),
    ("frontier", toJson (← IO.ofExcept frontier.pack))
  ]).compress
  return 0

#blueprint_build exportFixture
