/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.DeclSnippet.Render
import VersoBlueprintTests.SorryImport.PrivateProvider

open Lean Informal.Data

namespace Verso.VersoBlueprintTests.SorryImport.PrivateBoundary

-- Reuse Lake's actual cache-in-place artifacts and explicitly select visibility;
-- the surrounding legacy module must not accidentally grant import-all coverage.
private unsafe def loadPrivateProviderSetup : CoreM ModuleSetup := do
  let output ← liftM <| IO.Process.output {
    cmd := "./scripts/lean-low-priority"
    args := #["lake", "-q", "query", "-J", "+VersoBlueprintTests.SorryImport.PrivateBoundary:setup"]
  }
  unless output.exitCode == 0 do throwError "Private provider setup failed: {output.stderr}"
  ofExcept <| Json.parse output.stdout >>= fromJson?

private unsafe def withPrivateProviderSetup (setup : ModuleSetup) (importAll : Bool)
    (action : CoreM Bool) : CoreM Bool := do
  -- `importModules` resets `runInitializersRef` in `withImporting`'s `finally`
  -- block, so re-enable initializer execution before each dynamic import.
  liftM enableInitializersExecution
  let env ← liftM <| importModules
    #[{ module := `VersoBlueprintTests.SorryImport.PrivateProvider, importAll }]
    {} (loadExts := true) (level := .exported) (arts := setup.importArts)
  withEnv env action

private def exportedHoleControl : CoreM Bool := do
  let status ← analyzeDeclaration `PrivateSorryBoundary.exposedHoleConsumer
  return !status.isProved && (status.hasKnownSorry || status.hasUnverifiedCoverage)

private def importAllHoleControl : CoreM Bool := do
  let hole ← analyzeDeclaration `PrivateSorryBoundary.exposedHoleConsumer
  let complete ← analyzeDeclaration `PrivateSorryBoundary.exposedCompleteConsumer
  return !hole.isProved && hole.hasKnownSorry && complete.isProved

/-- Every captured variant must open with the recovered kind. Equal wide
and narrow signatures have a single root, so expect a single rendering. -/
private def rendersKind (ref : ExternalRef) (kind : String) : CoreM Bool := do
  if ref.renderError?.isSome then return false
  let some name := ref.boundName? | return false
  let some info := (← getEnv).find? name | return false
  let .ok payload ← (Informal.DeclSnippet.captureDeclPayload name info).run' | return false
  let html := (Informal.DeclSnippet.renderDeclSnippetSelfContained payload.exports payload.snippet).render
  let signatures := (html.splitOn "<pre class=\"bp_external_decl_signature signature hl lean block\">").drop 1
  let hasNarrow := payload.snippet.signatureNarrow?.isSome
  return html.contains s!"class=\"declaration decl {kind}\"" &&
    html.contains s!"data-kind=\"{kind}\"" &&
    signatures.length == (if hasNarrow then 2 else 1) &&
    html.contains "class=\"wide-only\"" == hasNarrow &&
    html.contains "class=\"narrow-only\"" == hasNarrow &&
    signatures.all (fun s => s.trimAsciiStart.startsWith s!"<span class=\"keyword token\">{kind}</span>") &&
    (kind == "axiom" || !html.contains "data-kind=\"axiom\"")

private def exportedKindRecoveryControl : CoreM Bool := do
  -- In exported module imports, body-hidden theorems, definitions, and opaques
  -- appear as `.axiomInfo`; both `registerExternalRef` and rendered HTML must
  -- recover their original declaration kind, while genuine axioms stay axioms.
  let env ← getEnv
  let isAxiom (name : Name) := match env.find? name with
    | some (.axiomInfo _) => true
    | _ => false
  let register (name : Name) :=
    Informal.registerExternalRef (.ofName name)
  let thmRef ← register `PrivateSorryBoundary.completeBridge
  let defRef ← register `PrivateSorryBoundary.hiddenDef
  let opaqueRef ← register `PrivateSorryBoundary.hiddenOpaque
  let axRef ← register `PrivateSorryBoundary.genuineAxiom
  let some thmInfo := env.find? `PrivateSorryBoundary.completeBridge | return false
  let some defInfo := env.find? `PrivateSorryBoundary.hiddenDef | return false
  let some opaqueInfo := env.find? `PrivateSorryBoundary.hiddenOpaque | return false
  let some axInfo := env.find? `PrivateSorryBoundary.genuineAxiom | return false
  let unknownAxiomInfo : ConstantInfo := .axiomInfo {
    name := `PrivateSorryBoundary.syntheticUnknownAxiom
    levelParams := []
    type := .sort .zero
    isUnsafe := false
  }
  return isAxiom `PrivateSorryBoundary.completeBridge &&
    isAxiom `PrivateSorryBoundary.hiddenDef &&
    isAxiom `PrivateSorryBoundary.hiddenOpaque &&
    isAxiom `PrivateSorryBoundary.genuineAxiom &&
    ConstantInfo.originalKind env thmInfo == some .thm &&
    ConstantInfo.originalKind env defInfo == some .defn &&
    ConstantInfo.originalKind env opaqueInfo == some .opaque &&
    ConstantInfo.originalKind env axInfo == some .axiom &&
    ConstantInfo.originalKind env unknownAxiomInfo == none &&
    (match ConstantInfo.blueprintBodyAccess env opaqueInfo with | .unavailable => true | _ => false) &&
    (match ConstantInfo.blueprintBodyAccess env axInfo with | .absent => true | _ => false) &&
    (match ConstantInfo.blueprintBodyAccess env unknownAxiomInfo with | .unavailable => true | _ => false) &&
    ConstantInfo.externalBlueprintNodeKind? env unknownAxiomInfo .theorem == some .theorem &&
    ({ decl := "T", declKind := .«axiom», originalKind? := some .«theorem», signatureWide := 0 :
        VersoBlueprint.DeclSnippet.DeclSnippet Unit }).presentation ==
      { kindClass := "theorem", kindMarker := "theorem", keywordText := "theorem" } &&
    ({ decl := "D", declKind := .«axiom», originalKind? := some .«def», signatureWide := 0 :
        VersoBlueprint.DeclSnippet.DeclSnippet Unit }).presentation ==
      { kindClass := "def", kindMarker := "def", keywordText := "def" } &&
    ({ decl := "O", declKind := .«axiom», originalKind? := some .«opaque», signatureWide := 0 :
        VersoBlueprint.DeclSnippet.DeclSnippet Unit }).presentation ==
      { kindClass := "opaque", kindMarker := "opaque", keywordText := "opaque" } &&
    ({ decl := "A", declKind := .«axiom», originalKind? := some .«axiom», signatureWide := 0 :
        VersoBlueprint.DeclSnippet.DeclSnippet Unit }).presentation ==
      { kindClass := "axiom", kindMarker := "axiom", keywordText := "axiom" } &&
    thmRef.binding?.any (·.kind == .thm) &&
    (← rendersKind thmRef "theorem") &&
    defRef.binding?.any (·.kind == .defn) &&
    (← rendersKind defRef "def") &&
    opaqueRef.binding?.any (·.kind == .opaque) &&
    (← rendersKind opaqueRef "opaque") &&
    axRef.binding?.any (·.kind == .axiom) &&
    (← rendersKind axRef "axiom")

private def importAllOpaqueControl : CoreM Bool := do
  -- Under import-all, `hiddenOpaque` is visible directly as `.opaqueInfo` and
  -- must keep the same stored kind and rendered `opaque` presentation as the
  -- exported `.axiomInfo` view.
  let env ← getEnv
  let some opaqueInfo := env.find? `PrivateSorryBoundary.hiddenOpaque | return false
  let isOpaque := match opaqueInfo with | .opaqueInfo _ => true | _ => false
  let opaqueRef ← Informal.registerExternalRef (.ofName `PrivateSorryBoundary.hiddenOpaque)
  return isOpaque &&
    ConstantInfo.originalKind env opaqueInfo == some .opaque &&
    (match ConstantInfo.blueprintBodyAccess env opaqueInfo with | .available _ => true | _ => false) &&
    opaqueRef.binding?.any (·.kind == .opaque) &&
    (← rendersKind opaqueRef "opaque")

-- Resolve the Lake artifact map once and reuse each imported visibility view
-- across all read-only controls for that view.
/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let setup ← loadPrivateProviderSetup
  let exportedOk ← withPrivateProviderSetup setup false do
    let holeOk ← exportedHoleControl
    let kindsOk ← exportedKindRecoveryControl
    return holeOk && kindsOk
  let importAllOk ← withPrivateProviderSetup setup true do
    let holeOk ← importAllHoleControl
    let opaqueOk ← importAllOpaqueControl
    return holeOk && opaqueOk
  return exportedOk && importAllOk

end Verso.VersoBlueprintTests.SorryImport.PrivateBoundary
