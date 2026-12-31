/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.Site
import VersoBlueprint.Realizations.Authoring
import VersoManual
import VersoBlueprintTests.TestBlueprintRegistry

namespace Verso.VersoBlueprintTests.Blueprint.Support

open Verso
open Verso.Genre.Manual

def hasSubstr (s needle : String) : Bool :=
  (s.splitOn needle).length > 1

def countSubstr (s needle : String) : Nat :=
  (s.splitOn needle).length.pred

/-- Inspect matching elements in document order without depending on attribute order. -/
partial def collectHtmlElements (select : Array (String × String) → Bool) : Output.Html → Array Output.Html
  | node@(.element _ attrs contents) =>
    let here := if select attrs then #[node] else #[]
    here ++ collectHtmlElements select contents
  | .seq items => items.flatMap (collectHtmlElements select)
  | .text .. | .raw .. => #[]

def collectHtmlBodies (select : Array (String × String) → Bool) (html : Output.Html) : Array String :=
  (collectHtmlElements select html).filterMap fun
    | .element _ _ body => some body.render
    | _ => none

/-- Collect rendered prose separately from heading and code-panel HTML. -/
def collectProseBodies : Output.Html → Array String :=
  collectHtmlBodies fun attrs =>
    attrs.any fun (k, v) => k == "class" && (v.splitOn " ").contains "bp_content"

def appearsBefore (s lhs rhs : String) : Bool :=
  match s.splitOn lhs with
  | _ :: tail => hasSubstr (String.intercalate lhs tail) rhs
  | [] => false

def hasSummaryCardValue (s label value : String) : Bool :=
  hasSubstr s s!"{label}</span><span class=\"bp_summary_value\">{value}</span>"

def hasSummaryMetricBadge (s label value : String) : Bool :=
  hasSubstr s s!"{label}: {value}"

private partial def collectBlocks (part : Doc.Part Genre.Manual) : Array (Doc.Block Genre.Manual) :=
  let childBlocks := part.subParts.foldl (init := #[]) fun acc child =>
    acc ++ collectBlocks child
  part.content ++ childBlocks

def traverseManualDocBlocksAndState
    (impls : ExtensionImpls)
    (doc : Doc.VersoDoc Genre.Manual)
    (logError : String → IO Unit := fun message => throw <| IO.userError message)
    (model : Informal.RenderModel) :
    IO (Array (Doc.Block Genre.Manual) × TraverseState) :=
  Informal.traverseManualBlocks (collectBlocks doc.toPart) (model.withExtensions impls) logError

private def testLogger : Logger IO where
  log severity text _loc :=
    if severity == .error then throw <| IO.userError text else pure ()
  errors := pure #[]
  warnings := pure #[]

def renderManualBlocksTeXWithState (impls : ExtensionImpls)
    (blocks : Array (Doc.Block Genre.Manual)) (state : TraverseState) : IO String := do
  let (tex, _) ← ((Doc.Block.concat blocks).toTeX
    (m := ReaderT ExtensionImpls (BuildLogT IO))
      ({ headerLevel := none }, {}, state, {}) {}).run impls |>.run testLogger
  pure tex.asString

/-- Keep extension impls explicit so each test renders with its own imported extension set. -/
def renderManualDocHtmlAndState
    (impls : ExtensionImpls)
    (doc : Doc.VersoDoc Genre.Manual)
    (model : Informal.RenderModel) : IO (Output.Html × TraverseState) := do
  let opts : Doc.Html.Options := {
    headerLevel := 1
  }
  let (blocks, st) ← traverseManualDocBlocksAndState impls doc (model := model)
  let ctxt : TraverseContext := {}
  let definitionIds : Lean.NameMap String := {}
  let linkTargets : Code.LinkTargets TraverseContext := {}
  let codeOptions : Code.HighlightHtmlM.Options := {}
  let remotes : Multi.AllRemotes := {}
  let block := Doc.Block.concat blocks
  let htmlState :
      StateT (Code.Hover.State Output.Html)
        (ReaderT Multi.AllRemotes (ReaderT ExtensionImpls (BuildLogT IO)))
        Output.Html :=
    Verso.Genre.Manual.toHtml opts ctxt st definitionIds linkTargets codeOptions block
  let (html, _hover) ←
    ((htmlState.run {}).run remotes)
      |>.run impls
      |>.run testLogger
  pure (html, st)

def renderManualDocHtml (impls : ExtensionImpls) (doc : Doc.VersoDoc Genre.Manual)
    (model : Informal.RenderModel) : IO Output.Html := do
  let (html, _st) ← renderManualDocHtmlAndState impls doc (model := model)
  pure html

def renderManualDocHtmlStringAndState
    (impls : ExtensionImpls)
    (doc : Doc.VersoDoc Genre.Manual)
    (model : Informal.RenderModel) : IO (String × TraverseState) := do
  let (html, st) ← renderManualDocHtmlAndState impls doc (model := model)
  pure (html.render, st)

def renderManualDocHtmlString (impls : ExtensionImpls) (doc : Doc.VersoDoc Genre.Manual)
    (model : Informal.RenderModel) : IO String := do
  let html ← renderManualDocHtml impls doc (model := model)
  pure html.render

def buildManualPreviewDataFiles
    (impls : ExtensionImpls)
    (doc : Doc.VersoDoc Genre.Manual)
    (logError : String → IO Unit := fun _ => pure ())
    (model : Informal.RenderModel) :
    IO Informal.PreviewManifest.Files := do
  let (_html, st) ← renderManualDocHtmlStringAndState impls doc (model := model)
  Informal.PreviewManifest.buildPreviewDataFiles none impls logError
    (Informal.PreviewManifest.PreparedPreviewState.prepare st)

open Informal in
/-- Vary one declaration occurrence before export. Leave the canonical panel
and other occurrences untouched, and produce matching stores for native replay. -/
def exportExternalStatement (impls : ExtensionImpls) (state : TraverseState)
    (node : RenderNode) (decl : Data.ExternalRef) (adoptedKey? : Option String := none) :
    IO PreviewManifest.Files := do
  let key := PreviewCache.statementKey node.label
  let .ok (some facet) := RenderingResolution.facetByKey? state key
    | throw <| IO.userError s!"Missing statement {key}"
  let node := { node with
    externalRefs := #[decl]
    statementExternalChecks := #[]
    adoptedStatement := adoptedKey?.map fun key => { decl := decl.requestName, key } }
  let preview := { facet.preview with
    blocks := if adoptedKey?.isSome then facet.preview.blocks else #[]
    occurrenceRole := some (if adoptedKey?.isSome then .adoptedStatement else .authoredStatement) }
  let updated := TraversalIndex.Nodes.saveNode state node
  let updated := TraversalIndex.TraversalPreviews.saveData updated key (Lean.toJson preview)
  PreviewManifest.buildPreviewDataFiles none impls (fun msg => throw <| IO.userError msg)
    (PreviewManifest.PreparedPreviewState.prepare updated)

def findExtraJsContaining? (st : TraverseState) (needle : String) : Option String :=
  st.toHtmlAssets.extraJs.toArray.findSome? fun js =>
    if hasSubstr js.js needle then some js.js else none

def hasExtraJs (st : TraverseState) (needle : String) : Bool :=
  st.toHtmlAssets.extraJs.toArray.any fun js => hasSubstr js.js needle

def hasExtraCss (st : TraverseState) (needle : String) : Bool :=
  st.toHtmlAssets.extraCss.toArray.any fun css => hasSubstr css.css needle

/-- These two review names share their unescaped spelling but have distinct keys. -/
def sameSpelledProofReviews (proof : Informal.Realizations.RealizationKey) :
    Array Informal.Realizations.RequirementKey :=
  #[`editorial.review, Lean.Name.mkSimple "editorial.review"].map fun name => .named (.realization proof) name

def stageSameSpelledProofReviews (node : Lean.Name) : Lean.CoreM Unit := do
  let proof : Informal.Realizations.RealizationKey := ⟨node, `blueprintFixtures, `lean, `proof⟩
  let required := sameSpelledProofReviews proof
  Informal.Realizations.Authoring.stage node {
    realizations := #[{ key := proof, context := .forSystem `lean `blueprintFixtures, body := .planned, required }]
    requirements := required.map fun key => { key, expected := .review `editorial `reviewer } }

open Informal.Realizations Informal.Translations in
/-- Stage a review on the implicit proof-coverage link, directly or as a prerequisite. -/
def stageProofCoverageReview (node : Lean.Name) (prerequisiteName? : Option Lean.Name := none)
    (claimName : Lean.Name := `forbidden) : Lean.CoreM Unit := do
  let proof : RealizationKey := ⟨node, `blueprintFixtures, `lean, `proof⟩
  let source : RealizationKey := ⟨node, `blueprintFixtures, `verso, `statement⟩
  let link := (Policies.Obligation.mk .formalization source proof.base .proofCoverage).key
  let claim : ClaimKey := ⟨link, claimName⟩
  let review : RequirementKey := .named (.claim claim) (prerequisiteName?.getD `review)
  let retired : Informal.Validation.Requirement := { key := review, expected := .review `correspondence `reviewer }
  let live : Informal.Validation.Requirement := {
    key := .named (.realization proof) `selectedReview
    expected := .review `editorial `reviewer
    prerequisites := #[review] }
  Authoring.stage node {
    realizations := #[{
      key := proof, context := .forSystem `lean `blueprintFixtures, body := .planned
      required := #[if prerequisiteName?.isSome then live.key else review] }]
    claims := #[{ key := claim, interpretation := "Proof correspondence", required := #[review] }]
    requirements := if prerequisiteName?.isSome then #[retired, live] else #[retired] }

/-- Capture a typed `RenderModel` using the standard formalization policy despite
the test library disabling it. -/
def captureDefaultFormalizationModel : Lean.Elab.Term.TermElabM Informal.RenderModel :=
  Lean.withOptions (·.erase `verso.blueprint.standardPolicy) (Informal.captureRenderModel none)

/-- Capture a typed `RenderModel` at the call site and run an `IO` test body with it. -/
def withCapturedModel (k : Informal.RenderModel → IO α) : Lean.Elab.Term.TermElabM α := do
  liftM (k (← Informal.captureRenderModel none))

/-- Capture a typed `RenderModel` under the standard formalization policy and run an `IO`
test body with it. -/
def withDefaultFormalizationModel (k : Informal.RenderModel → IO α) : Lean.Elab.Term.TermElabM α := do
  liftM (k (← captureDefaultFormalizationModel))

def renderManualBlocksHtml (impls : ExtensionImpls)
    (blocks : Array (Doc.Block Genre.Manual))
    (model : Informal.RenderModel) : IO Output.Html := do
  if blocks.isEmpty then return .empty
  let impls := model.withExtensions impls
  let (rendered, traversal) ← Informal.traverseManualBlocks blocks impls Informal.discardRenderError
  Informal.renderManualBlocksHtmlWithState rendered impls traversal

def renderManualSelectionHtml (impls : ExtensionImpls)
    (selection? : Option Informal.PreviewSource.Selection)
    (model : Informal.RenderModel) : IO Output.Html :=
  match selection? with
  | none => pure .empty
  | some selection => renderManualBlocksHtml impls selection.blocks model

/-- Minimal unassessed `RenderModel` from the resolved environment alone, for tests
verifying fallback rendering when realization capture fails. -/
def unassessedRenderModel : Lean.Elab.Term.TermElabM Informal.RenderModel := do
  let env ← Lean.getEnv
  let state ← liftM Informal.Environment.resolvedState
  let tags : Array Informal.Data.TagDeclaration := state.declaredTags
  let authors := state.authors.toArray.qsort fun a b =>
    Informal.Data.Label.publicString a.1 < Informal.Data.Label.publicString b.1
  return {
    nodes := Informal.RenderNode.capture state none
    tags
    authors
    projectTexPreludeChunks := Informal.Macros.texPreludeChunksOfEnv env
  }

/-- A preview's body as readers see it: its typed body rendered natively, else its
rendered fragment. -/
def previewBodyHtml? (files : Informal.PreviewManifest.Files) (key : String) : IO (Option String) := do
  match files.manifest.findEntry? key with
  | some entry => (← Informal.Graft.RenderContext.ofFiles files).bodyHtml? entry
  | none => pure (files.htmlCache.findHtml? key)

end Verso.VersoBlueprintTests.Blueprint.Support
