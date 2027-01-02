/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.ExternalRefSnapshot.Data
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

private abbrev IdOwnerMap := Std.HashMap Multi.InternalId String

private def recordInternalId (seen : IdOwnerMap) (id? : Option Multi.InternalId) (desc : String) :
    Except String IdOwnerMap := do
  let some id := id? | return seen
  if let some first := seen[id]? then
    throw s!"Duplicate internal ID {id}: both {first} and {desc}"
  return seen.insert id desc

private partial def checkDuplicateInlineIds (seen : IdOwnerMap) :
    Doc.Inline Manual → Except String IdOwnerMap
  | .emph children | .bold children | .concat children | .footnote _ children | .link children _ =>
      children.foldlM checkDuplicateInlineIds seen
  | .other container children => do
      let seen ← recordInternalId seen container.id s!"inline '{container.name}'"
      children.foldlM checkDuplicateInlineIds seen
  | .text .. | .linebreak .. | .image .. | .code .. | .math .. => pure seen

private partial def checkDuplicateBlockIds (seen : IdOwnerMap) :
    Doc.Block Manual → Except String IdOwnerMap
  | .para inlines => inlines.foldlM checkDuplicateInlineIds seen
  | .blockquote children | .concat children => children.foldlM checkDuplicateBlockIds seen
  | .ul items | .ol _ items =>
      items.foldlM (fun seen item => item.contents.foldlM checkDuplicateBlockIds seen) seen
  | .dl items => items.foldlM (fun seen item => do
      let seen ← item.term.foldlM checkDuplicateInlineIds seen
      item.desc.foldlM checkDuplicateBlockIds seen) seen
  | .other container children => do
      let seen ← recordInternalId seen container.id s!"block '{container.name}'"
      children.foldlM checkDuplicateBlockIds seen
  | .code .. => pure seen

private partial def checkDuplicatePartIdsAux (seen : IdOwnerMap) :
    Doc.Part Manual → Except String IdOwnerMap
  | .mk title titleString «meta» content subParts => do
      let seen ← recordInternalId seen («meta».bind (·.id)) s!"part '{titleString}'"
      let seen ← title.foldlM checkDuplicateInlineIds seen
      let seen ← content.foldlM checkDuplicateBlockIds seen
      subParts.foldlM checkDuplicatePartIdsAux seen

/-- Verify that no two parts, blocks, or inlines in a traversed Manual document share an internal ID. -/
def checkDuplicatePartIds (part : Doc.Part Manual) : Except String Unit := do
  let _ ← checkDuplicatePartIdsAux {} part
  pure ()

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

end Informal
