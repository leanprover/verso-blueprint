/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.ExternalRefSnapshot
public import VersoBlueprint.Math
public import Lean
public import VersoManual
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.Realizations.Snapshot
public import VersoBlueprint.Graph

public section

namespace Informal

def discardRenderError (_msg : String) : IO Unit := pure ()

private def callbackLogger (logMessage : String → IO Unit) : Verso.Logger IO where
  log _severity text _loc := logMessage text
  errors := pure #[]
  warnings := pure #[]

structure RenderedManualHtml where
  html : Verso.Output.Html
  hoverState : Verso.Code.Hover.State Verso.Output.Html

def initTraverseState (impls : Verso.Genre.Manual.ExtensionImpls)
    (initial : Verso.Genre.Manual.TraverseState) : Verso.Genre.Manual.TraverseState :=
  Id.run do
    let mut st := initial
    for ⟨_, b⟩ in impls.blockDescrs do
      if let some descr := b.get? Verso.Genre.Manual.BlockDescr then
        st := descr.init st
    for ⟨_, i⟩ in impls.inlineDescrs do
      if let some descr := i.get? Verso.Genre.Manual.InlineDescr then
        st := descr.init st
    return st

open Verso
open Verso.Genre (Manual)

/-- Reserve IDs in memory through Verso's JSON codec until it exposes an ID setter. -/
def withTraversalIds (state : Manual.TraverseState) (ids : Std.TreeSet Multi.InternalId) :
    Except String Manual.TraverseState :=
  if ids == state.ids then .ok state
  else (Lean.fromJson? ((Lean.toJson state).setObjVal! "ids" (Lean.toJson ids.toArray))).mapError
    (fun error => s!"Could not reserve retained traversal IDs: {error}")

private partial def collectInlineIds (ids : Std.TreeSet Multi.InternalId) :
    Doc.Inline Manual → Std.TreeSet Multi.InternalId
  | .emph children | .bold children | .concat children | .footnote _ children | .link children _ =>
      children.foldl collectInlineIds ids
  | .other container children =>
      children.foldl collectInlineIds (container.id.elim ids ids.insert)
  | .text .. | .linebreak .. | .image .. | .code .. | .math .. => ids

private partial def collectBlockIds (ids : Std.TreeSet Multi.InternalId) :
    Doc.Block Manual → Std.TreeSet Multi.InternalId
  | .para inlines => inlines.foldl collectInlineIds ids
  | .blockquote children | .concat children => children.foldl collectBlockIds ids
  | .ul items | .ol _ items =>
      items.foldl (fun ids item => item.contents.foldl collectBlockIds ids) ids
  | .dl items => items.foldl (fun ids item =>
      item.desc.foldl collectBlockIds (item.term.foldl collectInlineIds ids)) ids
  | .other container children =>
      children.foldl collectBlockIds (container.id.elim ids ids.insert)
  | .code .. => ids

/-- Collect all retained internal IDs from a Manual part tree (part metadata, title inlines,
blocks, and subparts) so whole-document re-traversal reserves them before allocating new IDs. -/
partial def collectPartIds (ids : Std.TreeSet Multi.InternalId) :
    Doc.Part Manual → Std.TreeSet Multi.InternalId
  | .mk title _ «meta» content subParts =>
      let ids := match «meta».bind (·.id) with
        | some id => ids.insert id
        | none => ids
      let ids := title.foldl collectInlineIds ids
      let ids := content.foldl collectBlockIds ids
      subParts.foldl collectPartIds ids

def traverseManualBlocks
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (impls : Verso.Genre.Manual.ExtensionImpls)
    (logError : String → IO Unit := discardRenderError) :
    IO (Array (Verso.Doc.Block Verso.Genre.Manual) × Verso.Genre.Manual.TraverseState) := do
  let ctxt : Verso.Genre.Manual.TraverseContext := {}
  -- Reserve retained IDs before the first block can splice or allocate descendants.
  let initial := Manual.TraverseState.initialize {}
  let initial ← match withTraversalIds initial (blocks.foldl collectBlockIds initial.ids) with
    | .ok state => pure state
    | .error error => throw (IO.userError error)
  let mut st := initTraverseState impls initial
  let mut cur := blocks
  for _ in [0:4] do
    let (next, st') ←
      (Verso.Genre.Manual.TraverseM.run impls ctxt st <| cur.mapM Verso.Genre.Manual.traverseBlock)
        |>.run (callbackLogger logError)
    if next == cur && st' == st then
      return (next, st')
    cur := next
    st := st'
  return (cur, st)

def renderManualHtmlWithStateAndHovers
    (htmlState : Verso.Doc.Html.HtmlT Verso.Genre.Manual
      (ReaderT Verso.Multi.AllRemotes (ReaderT Verso.Genre.Manual.ExtensionImpls (Verso.BuildLogT IO)))
      Verso.Output.Html)
    (impls : Verso.Genre.Manual.ExtensionImpls)
    (st : Verso.Genre.Manual.TraverseState)
    (linkTargets : Verso.Code.LinkTargets Verso.Genre.Manual.TraverseContext := st.localTargets)
    (logError : String → IO Unit := discardRenderError)
    (hoverState : Verso.Code.Hover.State Verso.Output.Html := {}) :
    IO RenderedManualHtml := do
  let opts : Verso.Doc.Html.Options := {
    headerLevel := 1
  }
  let ctxt : Verso.Genre.Manual.TraverseContext := {}
  let definitionIds : Lean.NameMap String := {}
  let codeOptions : Verso.Code.HighlightHtmlM.Options := {}
  let remotes : Verso.Multi.AllRemotes := {}
  let htmlContext : Verso.Doc.Html.HtmlT.Context Verso.Genre.Manual := {
    options := opts
    traverseContext := ctxt
    traverseState := st
    definitionIds := definitionIds
    linkTargets := linkTargets
    codeOptions := codeOptions
  }
  let htmlState := Informal.HoverRender.withInlinePreviewRenderContext htmlState
  let (html, hoverState) ←
    ((htmlState htmlContext).run hoverState)
      |>.run remotes
      |>.run impls
      |>.run (callbackLogger logError)
  pure { html, hoverState }

def renderManualHtmlWithState
    (htmlState : Verso.Doc.Html.HtmlT Verso.Genre.Manual
      (ReaderT Verso.Multi.AllRemotes (ReaderT Verso.Genre.Manual.ExtensionImpls (Verso.BuildLogT IO)))
      Verso.Output.Html)
    (impls : Verso.Genre.Manual.ExtensionImpls)
    (st : Verso.Genre.Manual.TraverseState)
    (linkTargets : Verso.Code.LinkTargets Verso.Genre.Manual.TraverseContext := st.localTargets)
    (logError : String → IO Unit := discardRenderError) :
    IO Verso.Output.Html := do
  return (← renderManualHtmlWithStateAndHovers htmlState impls st linkTargets (logError := logError)).html

def renderManualBlocksHtmlWithStateAndHovers
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (impls : Verso.Genre.Manual.ExtensionImpls)
    (st : Verso.Genre.Manual.TraverseState)
    (linkTargets : Verso.Code.LinkTargets Verso.Genre.Manual.TraverseContext := st.localTargets)
    (logError : String → IO Unit := discardRenderError)
    (hoverState : Verso.Code.Hover.State Verso.Output.Html := {}) :
    IO RenderedManualHtml := do
  let block := Verso.Doc.Block.concat blocks
  renderManualHtmlWithStateAndHovers
    (Verso.Doc.Html.ToHtml.toHtml (genre := Verso.Genre.Manual) block)
    impls st linkTargets (logError := logError) (hoverState := hoverState)

def renderManualBlocksHtmlWithState
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (impls : Verso.Genre.Manual.ExtensionImpls)
    (st : Verso.Genre.Manual.TraverseState)
    (linkTargets : Verso.Code.LinkTargets Verso.Genre.Manual.TraverseContext := st.localTargets)
    (logError : String → IO Unit := discardRenderError) :
    IO Verso.Output.Html := do
  return (← renderManualBlocksHtmlWithStateAndHovers blocks impls st linkTargets
    (logError := logError)).html

private unsafe def getExtensionImpls : Lean.Elab.Term.TermElabM Verso.Genre.Manual.ExtensionImpls := do
  let tyExpr ← Lean.Elab.Term.elabType (← `(Verso.Genre.Manual.ExtensionImpls))
  let implExpr ← Lean.Elab.Term.elabTermAndSynthesize (← `(extension_impls%)) (some tyExpr)
  Lean.Meta.evalExpr Verso.Genre.Manual.ExtensionImpls tyExpr implExpr

private unsafe def renderPreviewBlocksHtmlUsingCaptureUnsafe
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (snapshot? : Option Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM Verso.Output.Html := do
  let impls ← getExtensionImpls
  let env ← Lean.getEnv
  let state ← if snapshot?.isSome then
      pure (Informal.Environment.informalExt.getState env)
    else
      liftM Informal.Environment.resolvedState
  let assessments := (snapshot?.map (·.assessmentMap)).getD {}
  let projectOpts ← Lean.getOptions
  let root ← workspaceRoot
  let nodes ← (TraversalIndex.Nodes.capture state snapshot? assessments.get?).mapM fun node => do
    let externalRefs ← liftM <| node.externalRefs.mapM (refreshExternalRefSourceHref projectOpts root)
    let proofExternalRefs ← liftM <| node.proofExternalRefs.mapM (refreshExternalRefSourceHref projectOpts root)
    pure { node with externalRefs, proofExternalRefs }
  let docstringBlocks := (snapshot?.map (·.renderDocstringBlocks)).getD {}
  let externalDeclSnippets ← checkedExternalDeclSnippetStore
  let projectPreludeChunks := Macros.texPreludeChunksOfEnv env
  let impls := TraversalIndex.withInitializer impls fun traverseState =>
    TraversalIndex.installRenderSources traverseState nodes docstringBlocks
      projectPreludeChunks externalDeclSnippets
  monadLift <| do
    let (rendered, traversal) ← traverseManualBlocks blocks impls discardRenderError
    -- Graph blocks register during traversal, including graphs introduced by grafts.
    -- Every graph, including a selection, is resolved against the project model.
    let needsGraph := (TraversalIndex.Graphs.entries traversal).any (·.isOk)
    let traversal := match snapshot?, needsGraph with
      | some snapshot, true =>
        let roots := snapshot.registry.nodes.map Realizations.Node.label
        let graph := Graph.buildModel snapshot roots (groupTitles := state.groups.toArray)
          (assessmentFor := fun label =>
            match assessments.get? label with
            | some assessment => assessment
            | none => snapshot.assessmentFor label)
        TraversalIndex.RenderOverviews.saveData traversal `graph graph
      | _, _ => traversal
    renderManualBlocksHtmlWithState rendered impls traversal

@[implemented_by renderPreviewBlocksHtmlUsingCaptureUnsafe]
private opaque renderPreviewBlocksHtmlUsingCapture
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (snapshot? : Option Realizations.Assessment.Snapshot) :
    Lean.Elab.Term.TermElabM Verso.Output.Html

/-- Source-only producer previews do not capture or infer validation. -/
def renderPreviewBlocksHtml
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) : Lean.Elab.Term.TermElabM Verso.Output.Html :=
  renderPreviewBlocksHtmlUsingCapture blocks none

/-- Render preview blocks with the node data from an already completed capture. -/
def renderPreviewBlocksHtmlWithSnapshot
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual))
    (snapshot : Informal.Realizations.Assessment.Snapshot) : Lean.Elab.Term.TermElabM Verso.Output.Html :=
  renderPreviewBlocksHtmlUsingCapture blocks (some snapshot)

end Informal
