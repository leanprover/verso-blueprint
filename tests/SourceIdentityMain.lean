import VersoBlueprintTests.BlueprintSourceIdentity

open Lean Informal Frontier Realizations
open Verso.VersoBlueprintTests.BlueprintSourceIdentity

-- Export the actual integration fixture through Lean's serializers, not a
-- hand-written JSON facsimile. The schema and instances come from one build.
def main (args : List String) : IO Unit := do
  let [output] := args
    | throw <| IO.userError "Usage: SourceIdentityMain.lean OUTPUT.json"
  let cases ← sourceCases.mapM fun (name, source) => do
    let snapshot ← render source
    pure <| Json.mkObj [("name", toJson name), ("manifest", toJson snapshot.files.manifest)]
  let popupRows : Array VersoBlueprint.DeclSnippet.DeclPopupItem := #[
    .snippet { chunkName := "decls-0-abc.json", revision := "abc", recordKey := "Foo.bar" }
      (some { className := "bp_external_decl_ok", markSuffix := "proved", symbol := "✓", title := "complete" })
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
  let translation : TranslationKey := ⟨`Edition, `relation⟩
  let requirement : RequirementKey := ⟨.realization key, `check⟩
  let claim : RequirementKey := ⟨.claim ⟨translation, `claim⟩, `review⟩
  let selectors : Array AuthoredTarget := #[.bare key.node, .reachedBase key.base .complete, .exact key]
  let frontier : Frontier.Snapshot := {
    uses := selectors.map fun selector => {
      source := key, authoredSelector := selector, selectedTargets := #[key]
      edgePurpose := .validation, origin := .manual, intent := .technical, defaultVisible := true
      resolutionOutcome := { requirements := #[requirement] } }
    requirements := #[{ key := claim, prerequisites := #[requirement], status := .blocked }]
    relations := #[{ key := translation, kind := .formalization, source := #[{ key with format := `verso }], target := #[key] }]
    actions := (#[.createTarget key, .finishNative requirement, .reviewCorrespondence translation claim] :
      Array Action).map (fun action => { action, anchors := #[key] }) }
  IO.FS.writeFile output <| (Json.mkObj [
    ("schema", PreviewManifest.schemaJson), ("cases", toJson cases),
    ("popupRows", toJson popupRows), ("statusCases", toJson statuses), ("frontier", toJson frontier)
  ]).compress
