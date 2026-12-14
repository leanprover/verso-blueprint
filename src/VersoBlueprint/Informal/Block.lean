/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, David Thrane Christiansen
-/

-- XXX VersoManual is not module yet
-- module

-- Blueprint library extending the Verso `Manual` genre.

import Lean.Elab.InfoTree.Types

import VersoManual

import VersoBlueprint.Commands.Common
import VersoBlueprint.Data
import VersoBlueprint.Docstring.References
import VersoBlueprint.Environment
import VersoBlueprint.Informal.Block.Assets
import VersoBlueprint.Informal.Block.Common
import VersoBlueprint.Informal.Block.Config
import VersoBlueprint.Informal.Block.RelatedPanel
import VersoBlueprint.Informal.Block.RealizationsSection
import VersoBlueprint.Informal.Block.Render
import VersoBlueprint.Informal.Block.Store
import VersoBlueprint.Informal.Block.Splice
import VersoBlueprint.Informal.Block.Traversal
import VersoBlueprint.Informal.CodeSummary
import VersoBlueprint.Informal.ExternalCode
import VersoBlueprint.Informal.ExternalMarkupRender
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.Resolve
import VersoBlueprint.RenderingResolution
import VersoBlueprint.Source.Metadata
import VersoBlueprint.TeX
import VersoBlueprint.TraversalIndex
import VersoBlueprint.Profiling

set_option doc.verso true

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Verso.Output.Html
open Lean Elab

namespace Informal
open CodeSummary

/- "Informal" Verso objects:

  - An informal verso object is identified by a label, and lives in the `informal` Verso domain.
  - For IO (Informal Object), we associate a `Data` entry, which mainly captures other objects the IO depends on
  - Objects are declared via directives / code blocks
  - Dependencies are declared via the {uses ...}`...` role, which _must_ be inside a directive.

Elaboration, traversal, and rendering are standard, using {ref VersoManual} helpers for custom blocks and inlines.

-/

private def hasEnclosingCustomBlock
    (id : Verso.Multi.InternalId) (blockContext : Array Manual.BlockContext) : Bool :=
  let ancestors :=
    match blockContext.back? with
    | some (.other container) =>
      if container.id == some id then blockContext.pop else blockContext
    | _ => blockContext
  ancestors.any fun
    | .other _ => true
    | _ => false

open Verso.Doc.Html in
/-- Render this occurrence with relation previews restricted to the resources
prepared for its output. Semantic resolution and numbering remain occurrence-owned. -/
private def informalBlockToHtml
    (renderPreview : PreviewResources.Render := PreviewResources.immediate)
    (groupTables? : Option RelatedPanel.GroupTableSession := none) :
    BlockToHtml Manual (ReaderT Multi.AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
    fun _goI goB id data blocks => do
      match ← ExtensionDecode.decode? (α := BlockOccurrence) data
          (fun err => s!"Malformed data ({err}): {data}") with
      | none =>
        pure .empty
      | some occurrence =>
        let s ← HtmlT.state
        let ctxt ← HtmlT.context
        let some data ← ExtensionDecode.report? (RenderingResolution.occurrence s occurrence (some ctxt))
          | pure .empty
        let markup :=
          (Informal.TraversalIndex.ExternalMarkup.data? s data.label).map (·.markup.toArray) |>.getD #[]
        let selectedMarkupAndContent? :=
          match data.isProof with
          | false =>
              if blocks.isEmpty then
                Informal.ExternalMarkupRender.selectedContent? {} markup
              else
                none
          | true => none
        let sourceBackedAttrs :=
          match selectedMarkupAndContent? with
          | some (selectedMarkup, _) => Informal.ExternalMarkupRender.sourceBackedAttrs selectedMarkup
          | none => #[]
        let attrs := s.htmlId id ++ sourceBackedAttrs
        let hasSnippet := Informal.TraversalIndex.ExternalDeclSnippets.hasSnippet s
        let lookupSnippet := Informal.TraversalIndex.ExternalDeclSnippets.lookupSnippet? s
        let codeHint? := data.codeData.map fun code =>
          { code with externalDecls := code.externalDecls.map (ExternalCode.withResolvedRenderError hasSnippet) }
        let externalDecls := codeHint?.map (·.displayExternalDecls) |>.getD #[]
        let getDeclHref (decl : Name) : Option String :=
          Resolve.resolveInformalDeclHref? s data.label decl
        let getDeclAnchorAttrs (decl : Data.ExternalRef) : Array (String × String) :=
          Informal.TraversalIndex.ExternalDeclAnchors.htmlIdAttrs s id decl.canonical
        let card := (← ExtensionDecode.report? (Informal.TraversalIndex.RealizationCards.required s data.label)).getD {}
        let headingParts? : Option CodeSummary.RenderParts :=
          match data.isProof with
          | false => some <| CodeSummary.renderParts data {
              codeHref := Informal.TraversalIndex.InlineCode.firstHref? s data.label
              source := codeHint?
              inlineBlocks := Informal.TraversalIndex.InlineCode.blocks s data.label
            } getDeclHref (card := card) (cardPopups := true)
          | true => none
        let display := data.display s
        let externalPanel : Output.Html ← do
          if externalDecls.isEmpty then
            pure .empty
          else
            let externalCdata : CodeSummary.ComputedData := {
              source := some { externalDecls := externalDecls }
            }
            let externalSummary := CodeSummary.renderPanelIndicator data.label externalCdata getDeclHref
            let panelHeader := if data.isProof then proofReferencesPanelHeader (some s!"{data.label}")
              else codePanelHeader display
            ExternalCode.renderPanelWithPageHovers
              panelHeader
              externalSummary.summaryTitle
              externalSummary.indicator
              externalDecls
              lookupSnippet
              getDeclHref
              getDeclAnchorAttrs
              (folded := data.foldCodeBlock)
              (adoptedDocstring? := data.shownAdoptedDocstring?)
              -- One panel per node carries its layers: the first inline block when it
              -- has one, else the statement's panel, else the proof's.
              (wrapBody := if (Informal.TraversalIndex.InlineCode.blockIds s data.label).isEmpty &&
                  (!data.isProof || ((Informal.TraversalIndex.Nodes.node? s data.label).map
                    (·.externalRefs.isEmpty)).getD true) then
                  RealizationsSection.layers (Data.Label.publicString data.label) card
                    (RealizationsSection.Previews.ofState s data.label) s!"bp-layers-{data.label}"
                else fun body => body)
        let content ←
          match selectedMarkupAndContent? with
          | some (_, selectedContent) => pure selectedContent
          | none => blocks.mapM goB
        -- The card's links, always under the statement. Their comparisons are popups
        -- of this card (`popupAnchors` below).
        let content := if data.isProof then content
          else content.push (RealizationsSection.linkStrip (Data.Label.publicString data.label) card)
        let codeEntry := (headingParts?.map (·.codeEntry)).getD .empty
        let usesEntry := RelatedPanel.renderUsesExtra s data renderPreview
        -- Only top-level (or built-in container) blocks can reliably claim a page's
        -- shared group-table slot; a custom enclosing block extension may discard
        -- this child's rendered HTML, so nested occurrences stay self-contained
        -- while still reusing the cached prepared table.
        let pagePath? :=
          if hasEnclosingCustomBlock id ctxt.blockContext then none
          else s.externalTags[id]?.map (·.path)
        let groupExtra? ← RelatedPanel.renderGroupExtra s data pagePath? groupTables? renderPreview
        let headerExtras := HeaderExtras.forFacet data.isProof (HeaderExtra.uses usesEntry) fun _ => {
          group? := groupExtra?.map HeaderExtra.group
          usedBy? := some (HeaderExtra.usedBy (RelatedPanel.renderUsedByExtra s data renderPreview))
          markup? := renderExternalMarkupHeaderExtra? markup
          code? := some (HeaderExtra.code (.seq #[codeEntry,
            RealizationsSection.popupAnchors (Data.Label.publicString data.label) card
              (RealizationsSection.Previews.ofState s data.label)]))
        }
        return renderInformalBlockModel {
          data
          context := InformalBlockRenderContext.forBlock data
            (display.numberedHeading?.getD { caption := toString data.kind, displayLabel := data.label.toString })
            (proofOf? := some display.title)
            (attrs := attrs)
            (headerExtras := headerExtras)
            (sourceDocuments :=
              Informal.TraversalIndex.SourceDocuments.forRefs s data.sourceRef.toArray)
            (folded := data.foldInformalShell)
          content
          companionPanels := #[externalPanel]
          partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id
        }

/- Informal custom blocks -/
block_extension Block.informal (data : BlockOccurrence) where
  -- for TOC
  -- localContentItem _ _ _ := none
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data contents := do
    -- XXX: (maybe) lift the Except into the main monad error thread
    match ← ExtensionDecode.decode? (α := BlockOccurrence) data
        (fun err => s!"Malformed data ({err}): {data}") with
    | none =>
      pure none
    | some occurrence =>
      if occurrence.role == .adoptedStatement then
        let state ← get
        let adopted := (TraversalIndex.Nodes.node? state occurrence.label).bind (·.adoptedStatement)
        let selected := adopted.bind fun adopted => TraversalIndex.DocstringBlocks.lookup? state adopted.key
        if let some updated ← splicePreparedBlocksIfChanged id
            (Block.informal occurrence) contents selected #[(occurrence.label, "statement")] then
          return some updated
      registerTraversedBlock id occurrence contents
      return none
  toTeX := some <| fun _goI goB _id data blocks => do
      let .ok occurrence := fromJson? (α := BlockOccurrence) data
        | Verso.reportError s!"Malformed data in Block.informal.toTeX: {data}"
          pure .empty
      let st ← Verso.Doc.TeX.state
      let some data ← ExtensionDecode.report? (RenderingResolution.occurrence st occurrence)
        | pure .empty
      let title := data.displayTitle st
      let body ← blocks.mapM goB
      pure <| Informal.TeX.quotedBlock title body
  extraCss := Informal.Block.Assets.blockCssAssets
  extraJs := Informal.Block.Assets.blockJsAssets
  toHtml := some (informalBlockToHtml PreviewResources.immediate)

/-- Bind the standard block HTML renderer's relation presentation hook.
Traversal, TeX, and other supplied extension hooks are retained. -/
def Block.withPreviewRendering (impls : ExtensionImpls)
    (renderPreview : PreviewResources.Render)
    (groupTables? : Option RelatedPanel.GroupTableSession := none) : ExtensionImpls :=
  match impls.getBlock? ``Block.informal with
  | none => impls
  | some descriptor =>
    impls.insertBlock ``Block.informal
      { descriptor with toHtml := some (informalBlockToHtml renderPreview groupTables?) }

/-- Resolve page relation previews immediately against prepared resources. -/
def Block.withPreviewAvailability (impls : ExtensionImpls)
    (available : PreviewKey → Bool) : ExtensionImpls :=
  Block.withPreviewRendering impls (PreviewResources.immediate available)

private structure ParsedDirectiveContents where
  sourceRef? : Option Source.Ref := none
  body : Array (Lean.Doc.VersoBlock) := #[]

private def parseDirectiveSourceMetadata
    (cfg : Config) (contents : Array (Lean.Doc.VersoBlock)) : DocElabM ParsedDirectiveContents := do
  let leading ← Source.Metadata.splitLeadingMetadata contents
  let sourceRef? ←
    match leading.term? with
    | some term =>
        let metadata ← Source.Metadata.evalNodeMetadataInput term
        if let some sourceRef := metadata.source? then
          let validationErrors := Source.Ref.validationErrors sourceRef
          for error in validationErrors do
            logErrorAt term m!"Label {cfg.label} has invalid source metadata: {toString error}"
          pure (some sourceRef)
        else
          pure none
    | none =>
        pure none
  let body ← Source.Metadata.visibleBlocksWithoutMetadata leading.body fun block =>
    logErrorAt block m!"Label {cfg.label} has a metadata block after visible content; Blueprint source metadata must be the first block inside the directive"
  pure { sourceRef?, body }

private unsafe def retainElaboratedBlocksUnsafe (stxs : Array (TSyntax `term)) :
    TermElabM (Array (Doc.Block Genre.Manual) × TSyntax `term) := do
  if stxs.isEmpty then
    pure (#[], ← `(#[]))
  else
    let blockType ← Term.elabType (← `(Doc.Block Genre.Manual))
    let arrayType := mkApp (.const ``Array [0]) blockType
    let arraySyntax ← `(#[$stxs,*])
    let arrayExpr ← Term.elabTermAndSynthesize arraySyntax (some arrayType)
    let arrayExpr ← instantiateMVars arrayExpr
    let name ← mkFreshUserName `blueprintDirectiveBodyBlocks
    let decl := Declaration.defnDecl {
      name
      levelParams := []
      type := arrayType
      value := arrayExpr
      hints := .abbrev
      safety := .safe
    }
    Term.ensureNoUnassignedMVars decl
    -- This dynamically compiled declaration must remain a single reusable
    -- environment constant for preview evaluation and final reconstruction.
    withOptions (·.setBool `compiler.extract_closed false) <|
      addAndCompile decl
    let blocks ← Meta.evalExpr
      (Array (Doc.Block Genre.Manual)) arrayType (.const name [])
    let reference ← ``($(mkIdent name))
    pure (blocks, reference)

@[implemented_by retainElaboratedBlocksUnsafe]
private opaque retainElaboratedBlocks
    (stxs : Array (TSyntax `term)) :
    TermElabM (Array (Doc.Block Genre.Manual) × TSyntax `term)

private def expanderImpl (kind : Data.NodeKind) (isProof : Bool := false) : DirectiveExpanderOf Config
  | cfg, contents => do
    let blockRef ← getRef
    let label := cfg.label
    let hasAuthoredBody ← Source.Metadata.hasVisibleBlocks contents
    let some ((retainedContents, sourceRef), count) ←
      Environment.withDirective
        (cfg.resolveForDirective kind isProof hasAuthoredBody) blockRef do
        let parsedContents ← parseDirectiveSourceMetadata cfg contents
        let (blocks, retainedContents) ←
          if parsedContents.body.isEmpty then pure (#[], ← `(#[]))
          else
            let terms ← parsedContents.body.mapM elabBlock
            liftM <| retainElaboratedBlocks terms
        let sourceText := do
          let first ← parsedContents.body[0]?
          let last ← parsedContents.body.back?
          (SourceData.originalSourceSpan? first.raw last.raw).map (·.trimAscii.toString)
        pure {
          value := (retainedContents, parsedContents.sourceRef?)
          blocks, sourceText
        }
      | return ← ``(Block.concat #[])
    Data.NodeInfo.save blockRef label
    let opts ← getOptions
    let sourceLocation :=
      match ← Data.SourceLocation.ofSyntax? cfg.labelSyntax with
      | some location => Data.SourceLocationResult.found location
      | none =>
        Data.SourceLocationResult.unavailable s!"label source location unavailable for {label}"
    let role : OccurrenceRole :=
      if isProof then .proof
      else if !hasAuthoredBody && cfg.leanDocstring.isSome then .adoptedStatement
      else .authoredStatement
    let mainMod ← getMainModule
    let sourceModule? := if mainMod.isAnonymous then none else some mainMod
    let data : BlockOccurrence := {
      role
      sourceRef
      label
      sourceLocation
      sourceModule?
      foldProofBlock := verso.blueprint.foldProofBlocks.get opts
      foldCodeBlock := verso.blueprint.foldCodeBlocks.get opts
      relationPanelsOpenOnHover := verso.blueprint.relationPanels.openOnHover.get opts
      count
      numberingMode := numberingMode opts
      subNumberingPrefix := subNumberingPrefix opts
      subNumberingCounter := subNumberingCounter opts
    }
    ``(Block.other (Block.informal $(quote data)) $retainedContents)

private def directiveName (kind : Data.NodeKind) (isProof : Bool): String :=
  if isProof then "proof" else (toString kind).toLower

private def expander (kind : Data.NodeKind) (isProof : Bool := false) : DirectiveExpanderOf Config
  | cfg, contents => do
    let label := (directiveName kind isProof)
    Profile.withDocElab "directive" label <|
      (expanderImpl kind isProof) cfg contents

@[directive] def «definition» := expander .definition
@[directive] def «proposition» := expander .proposition
@[directive] def «lemma_» := expander .lemma
@[directive] def «theorem» := expander .theorem
@[directive] def «corollary» := expander .corollary
@[directive] def «proof» := expander .lemma (isProof := true)

end Informal
