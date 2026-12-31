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
private unsafe def withPrivateProvider (importAll : Bool) (action : CoreM Bool) : CoreM Bool := do
  liftM enableInitializersExecution
  let output ← liftM <| IO.Process.output {
    cmd := "./scripts/lean-low-priority"
    args := #["lake", "-q", "query", "-J", "+VersoBlueprintTests.SorryImport.PrivateBoundary:setup"]
  }
  unless output.exitCode == 0 do throwError "Private provider setup failed: {output.stderr}"
  let setup : ModuleSetup ← ofExcept <| Json.parse output.stdout >>= fromJson?
  let env ← liftM <| importModules
    #[{ module := `VersoBlueprintTests.SorryImport.PrivateProvider, importAll }]
    {} (loadExts := true) (level := .exported) (arts := setup.importArts)
  withEnv env action

/-- info: true -/
#guard_msgs in
#eval withPrivateProvider false do
  let status ← analyzeDeclaration `PrivateSorryBoundary.exposedHoleConsumer
  return !status.isProved && (status.hasKnownSorry || status.hasUnverifiedCoverage)

/-- info: true -/
#guard_msgs in
#eval withPrivateProvider true do
  let hole ← analyzeDeclaration `PrivateSorryBoundary.exposedHoleConsumer
  let complete ← analyzeDeclaration `PrivateSorryBoundary.exposedCompleteConsumer
  return !hole.isProved && hole.hasKnownSorry && complete.isProved

private def hasLeadingSignatureKeyword (html variantClass keyword : String) : Bool :=
  match html.splitOn s!"<div class=\"{variantClass}\">" with
  | [_, rest] =>
    let variantBody := (rest.splitOn "</div>").headD ""
    match variantBody.splitOn "<pre class=\"bp_external_decl_signature signature hl lean block\">" with
    | [_, afterPre] =>
      afterPre.trimAsciiStart.startsWith s!"<span class=\"keyword token\">{keyword}</span>"
    | _ => false
  | _ => false

private def hasRenderedDeclKind (html kind : String) : Bool :=
  html.contains s!"class=\"declaration decl {kind}\"" &&
  html.contains s!"data-kind=\"{kind}\"" &&
  hasLeadingSignatureKeyword html "wide-only" kind &&
  hasLeadingSignatureKeyword html "narrow-only" kind &&
  (kind == "axiom" || !html.contains "data-kind=\"axiom\"")

/-- info: true -/
#guard_msgs in
#eval withPrivateProvider false do
  -- In exported module imports, body-hidden theorems, definitions, and opaques
  -- appear as `.axiomInfo`; both `registerExternalRef` and rendered HTML must
  -- recover their original declaration kind, while genuine axioms stay axioms.
  let env ← getEnv
  let isAxiom (name : Name) := match env.find? name with
    | some (.axiomInfo _) => true
    | _ => false
  let register (name : Name) :=
    Informal.registerExternalRef {} (System.FilePath.mk ".") { written := name, canonical := name }
  let htmlOf (ref : ExternalRef) : CoreM String := do
    if ref.renderError?.isSome then return ""
    let some cinfo := (← getEnv).find? ref.canonical | return ""
    match ← (Informal.DeclSnippet.captureDeclPayload ref.canonical cinfo).run' with
    | .ok payload =>
      return (Informal.DeclSnippet.renderDeclSnippetSelfContained payload.exports payload.snippet).render
    | .error _ => return ""
  let thmRef ← register `PrivateSorryBoundary.completeBridge
  let defRef ← register `PrivateSorryBoundary.hiddenDef
  let opaqueRef ← register `PrivateSorryBoundary.hiddenOpaque
  let axRef ← register `PrivateSorryBoundary.genuineAxiom
  let thmHtml ← htmlOf thmRef
  let defHtml ← htmlOf defRef
  let opaqueHtml ← htmlOf opaqueRef
  let axHtml ← htmlOf axRef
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
    thmRef.present && thmRef.kind == .thm &&
    hasRenderedDeclKind thmHtml "theorem" &&
    defRef.present && defRef.kind == .defn &&
    hasRenderedDeclKind defHtml "def" &&
    opaqueRef.present && opaqueRef.kind == .opaque &&
    hasRenderedDeclKind opaqueHtml "opaque" &&
    axRef.present && axRef.kind == .axiom &&
    hasRenderedDeclKind axHtml "axiom"

/-- info: true -/
#guard_msgs in
#eval withPrivateProvider true do
  -- Under import-all, `hiddenOpaque` is visible directly as `.opaqueInfo` and
  -- must keep the same stored kind and rendered `opaque` presentation as the
  -- exported `.axiomInfo` view.
  let env ← getEnv
  let some opaqueInfo := env.find? `PrivateSorryBoundary.hiddenOpaque | return false
  let isOpaque := match opaqueInfo with | .opaqueInfo _ => true | _ => false
  let opaqueRef ← Informal.registerExternalRef {} (System.FilePath.mk ".") {
    written := `PrivateSorryBoundary.hiddenOpaque
    canonical := `PrivateSorryBoundary.hiddenOpaque
  }
  let opaqueHtml ← do
    if opaqueRef.renderError?.isSome then pure ""
    else
      match ← (Informal.DeclSnippet.captureDeclPayload opaqueRef.canonical opaqueInfo).run' with
      | .ok payload =>
        pure (Informal.DeclSnippet.renderDeclSnippetSelfContained payload.exports payload.snippet).render
      | .error _ => pure ""
  return isOpaque &&
    ConstantInfo.originalKind env opaqueInfo == some .opaque &&
    (match ConstantInfo.blueprintBodyAccess env opaqueInfo with | .available _ => true | _ => false) &&
    opaqueRef.present && opaqueRef.kind == .opaque &&
    hasRenderedDeclKind opaqueHtml "opaque"

end Verso.VersoBlueprintTests.SorryImport.PrivateBoundary
