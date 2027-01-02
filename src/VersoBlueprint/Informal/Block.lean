/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, David Thrane Christiansen
-/

module

-- Blueprint library extending the Verso `Manual` genre.

public import Lean.Elab.InfoTree.Types
public import VersoManual
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.Block.Model

public meta import Lean.Elab.InfoTree.Types
public meta import VersoManual
public meta import VersoRosetta
public meta import VersoBlueprint.Data
public meta import VersoBlueprint.Docstring.References
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Informal.RealizationDocuments
public meta import VersoBlueprint.Informal.Block.Common
public meta import VersoBlueprint.Informal.Block.Config
public meta import VersoBlueprint.Informal.Block.Model
public meta import VersoBlueprint.Source.Metadata
public meta import VersoBlueprint.Profiling

public section

set_option doc.verso true

open Verso Doc Elab
open Verso.Genre Manual
open Lean

namespace Informal

/- Informal custom blocks; traversal and HTML/TeX rendering live in `Informal.Block.SiteRender`. -/
def Block.informal (data : BlockOccurrence) : Manual.Block where
  data := toJson data

end Informal

end

public meta section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Elab

namespace Informal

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

/-- The retained definition must be closed. Tell Verso to quote highlighted
code directly while elaborating this body, leaving the page's code table alone. -/
private def retainDirectiveBody (body : Array Lean.Doc.VersoBlock) :
    DocElabM (Array (Doc.Block Genre.Manual) × TSyntax `term) := do
  let elabBody : DocElabM _ := body.mapM elabBlock
  let terms ← fun ctx => elabBody { ctx with docReconstructionPlaceholder := none }
  liftM <| retainElaboratedBlocks terms

private def expanderImpl (kind : Data.NodeKind) (isProof : Bool := false) : DirectiveExpanderOf Config
  | cfg, contents => do
    let blockRef ← getRef
    let label := cfg.label
    let hasAuthoredBody ← Source.Metadata.hasVisibleBlocks contents
    let some ((retainedContents, sourceRef), count, source) ←
      VersoRosetta.withDeferredLiveProjections <|
      Environment.withDirective
        (cfg.resolveForDirective kind isProof hasAuthoredBody) blockRef do
        let parsedContents ← parseDirectiveSourceMetadata cfg contents
        let (blocks, retainedContents) ← retainDirectiveBody parsedContents.body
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
      bodySource := do
        let selected ← source
        return { holder := ← selected.roleKey?
                 selection := RealizationDocuments.selectionId selected.selectedDocumentKey }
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
