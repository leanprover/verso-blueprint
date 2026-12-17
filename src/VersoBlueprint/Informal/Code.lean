/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoBlueprint.DependencyAnalysis
import VersoBlueprint.Environment
import VersoBlueprint.Informal.Block.Assets
import VersoBlueprint.Informal.Block
import VersoBlueprint.Informal.Block.Common
import VersoBlueprint.Informal.Block.Store
import VersoBlueprint.Informal.LeanCodePreview
import VersoBlueprint.Informal.CodeSummary
import VersoBlueprint.Informal.ExternalMarkupView
import VersoBlueprint.LabelNameParsing
import VersoBlueprint.Lean
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.Profiling
import VersoBlueprint.Resolve
import VersoBlueprint.Source.Resolution
import VersoBlueprint.TeX
import VersoBlueprint.TraversalIndex

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Lean.Elab

namespace Informal
open CodeSummary

private def preservePreviewBlock (container : Verso.Genre.Manual.Block) : Bool :=
  container.name == ``Manual.InlineLean.Block.lean ||
    container.name == ``Manual.Block.lean

private partial def previewCodeBlocks
    (id : Verso.Multi.InternalId)
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) :
    Array (Verso.Doc.Block Verso.Genre.Manual) :=
  blocks.foldl (init := #[]) fun acc block =>
    acc ++
      match block with
      | .concat contents =>
        previewCodeBlocks id contents
      | .other container contents =>
        if preservePreviewBlock container then
          #[.other { container with id := some id } contents]
        else if contents.isEmpty then
          #[block]
        else
          previewCodeBlocks id contents
      | _ =>
        #[block]

/-- The origin of code written in the blueprint: "source", linked to the block's pinned lines in
the blueprint's own file. -/
private def inlineCodeOrigin (cdata : InlineCodeData) : IO Output.Html := do
  let locations := cdata.declarations.filterMap (·.sourceLocation.location)
  let some first := locations[0]? | return .empty
  let startLine := locations.foldl (fun line loc => min line loc.range.start.line) first.range.start.line
  let endLine := locations.foldl (fun line loc => max line loc.range.end.line) first.range.end.line
  let fragment := if endLine > startLine then s!"#L{startLine + 1}-L{endLine + 1}" else s!"#L{startLine + 1}"
  let wsRoot ← IO.currentDir
  let (path, absPath) ← match cdata.sourceModule? with
    | some mod =>
        let some abs ← SourceResolution.resolveOwnedModuleSourceFile? mod (System.FilePath.mk first.path)
          | return .empty
        let some rel ← SourcePath.relativizeWorkspacePath? wsRoot abs | return .empty
        pure (rel, abs)
    | none =>
        let some rel ← SourcePath.relativizeWorkspacePath? wsRoot (System.FilePath.mk first.path)
          | return .empty
        pure (rel, wsRoot / rel)
  let href? := (← RuntimeCache.pinnedUrl? absPath).map (· ++ fragment)
  return codeOriginHtml "source" path href?

block_extension Block.informalCode (data : InlineCodeData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := InlineCodeData) data
        (fun _ => s!"Malformed data: {data}")
      | pure none
    if let .some _d := Informal.TraversalIndex.InlineCode.object? (← get) cdata.blockId then
      pure none
    else
      let previewBlocks := previewCodeBlocks id _contents
      let declarations := cdata.declarations
      if !declarations.isEmpty then
        let previewKey := Informal.TraversalIndex.LeanCodePreviews.lookupInlineKey cdata.blockId
        let sourceLocation :=
          match declarations[0]? with
          | some decl => decl.sourceLocation
          | none =>
              Informal.Data.SourceLocationResult.unavailable
                "inline Lean preview source location unavailable"
        let previewData := toJson
          (LeanCodePreview.Entry.ofInlineBlocks cdata.blockId cdata.label previewBlocks sourceLocation
            (sourceModule? := cdata.sourceModule?))
        let existingPreview? := Informal.TraversalIndex.LeanCodePreviews.object? (← get) previewKey
        modify fun s => Informal.TraversalIndex.LeanCodePreviews.saveData s previewKey previewData
        if existingPreview?.isNone then
          let path ← (·.path) <$> read
          let _ ← Verso.Genre.Manual.externalTag id path s!"--lean-code-preview-{previewKey}"
          modify fun s => Informal.TraversalIndex.LeanCodePreviews.saveId s previewKey id
      let path ← (·.path) <$> read
      let _ ← Verso.Genre.Manual.externalTag id path s!"--informal-code-{cdata.blockId}"
      modify λ s => Informal.TraversalIndex.InlineCode.saveId s cdata.blockId id
      modify λ s => Informal.TraversalIndex.InlineCode.saveData s cdata
      pure none
  toTeX := some <| fun _goI goB _id data blocks => do
      let title ←
        match fromJson? (α := InlineCodeData) data with
        | .ok cdata => pure s!"Lean code for {cdata.label}"
        | .error err =>
          Verso.reportError s!"Malformed data in Block.informalCode.toTeX ({err}): {data}"
          pure "Lean code"
      let body ← blocks.mapM goB
      pure <| Informal.TeX.boldHeadingBlocks title body
  extraCss := Informal.Block.Assets.codeCssAssets
  extraJs := ([] : List String)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _goI goB id data blocks => do
      let some cdata ← ExtensionDecode.decode? (α := InlineCodeData) data
          (fun _ => s!"Malformed data: {data}")
        | pure .empty
      let { label, foldCodeBlock, foldProofs, .. } := cdata
      let s ← HtmlT.state
      let attrs := s.htmlId id
      let panelHeader :=
        match Informal.TraversalIndex.Nodes.display? s label with
        | some display => codePanelHeader display
        | none => fallbackCodePanelHeader
      let getDeclHref (decl : Name) : Option String :=
        Resolve.resolveInlineLeanDeclHref? s decl
      let panelSummary :=
        renderPanelIndicator label
          (CodeSummary.ComputedData.ofInlineBlocks #[cdata])
          getDeclHref
      let panelAttrs := attrs.push ("data-bp-proof-fold", if foldProofs then "on" else "off")
      let origin ← inlineCodeOrigin cdata
      let code : Output.Html := .seq (← blocks.mapM goB)
      let panelBody := html%{
        <div class="bp_inline_code_rows">
          <div class="bp_inline_code_body">{code}</div>
          <span class="bp_inline_code_end">{origin}</span>
        </div>
      }
      -- One panel per node carries its layers, so `#bp-view` names one switcher: the
      -- first inline block, where the heading's Lean mark points.
      let carriesLayers := (Informal.TraversalIndex.InlineCode.blockIds s label)[0]? == some cdata.blockId
      let panelBody := match Informal.TraversalIndex.Nodes.node? s label with
        | some node =>
          if !carriesLayers then panelBody else
          RealizationsSection.layers (Data.Label.publicString label) node.realizations
            (RealizationsSection.Previews.ofState s label) s!"bp-layers-{cdata.blockId}" panelBody
        | none => panelBody
      pure <| mkCodePanel panelHeader panelSummary.summaryTitle panelSummary.indicator panelBody panelAttrs
        (folded := foldCodeBlock) (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

structure CodeConfig where
  label : Data.Label
  leanLabel : Name
  autoDeps : Option Bool := none

section
variable [Monad m] [MonadInfoTree m] [MonadResolveName m] [MonadLiftT CoreM m] [MonadEnv m]
    [MonadError m] [MonadOptions m] [MonadLog m] [AddMessageContext m]

def CodeConfig.parse : ArgParse m CodeConfig :=
  (fun (labelArg : Verso.ArgParse.WithSyntax String) autoDeps opts =>
    let label := LabelNameParsing.parse labelArg.val
    let leanLabel := LabelNameParsing.parse labelArg.val (some opts)
    {
      label
      leanLabel
      autoDeps
    }) <$> .positional `label (.withSyntax .string)
      <*> .named' `autoDeps true
      <*> .lift "current elaboration options" getOptions

instance : FromArgs CodeConfig m where
  fromArgs := CodeConfig.parse

end

/-- How external markup code blocks should be rendered in the current document. -/
inductive ExternalMarkupDisplayMode where
  | hidden
  | summary
  | source
deriving Repr, Inhabited, BEq, ToJson, FromJson, Quote

def ExternalMarkupDisplayMode.parse? (raw : String) : Option ExternalMarkupDisplayMode :=
  match raw.trimAscii.toString.toLower with
  | "hidden" | "hide" | "none" => some .hidden
  | "summary" | "metadata" => some .summary
  | "source" | "raw" => some .source
  | _ => none

register_option verso.blueprint.externalMarkup.display : String := {
  defValue := "hidden"
  descr := "Default display mode for external markup blocks: `hidden` (default), `summary`, or `source`"
}

def ExternalMarkupDisplayMode.fromOptions (opts : Lean.Options) : ExternalMarkupDisplayMode :=
  match ExternalMarkupDisplayMode.parse? (verso.blueprint.externalMarkup.display.get opts) with
  | some mode => mode
  | none => .hidden

structure ExternalMarkupConfig where
  label? : Option Data.Label := none
  slot : String := Data.defaultExternalMarkupSlot
  path? : Option String := none
  startLine? : Option Nat := none
  startCharacter? : Option Nat := none
  endLine? : Option Nat := none
  endCharacter? : Option Nat := none
  display : Option ExternalMarkupDisplayMode := none

section
variable [Monad m] [MonadError m]

private def externalMarkupSlot : ValDesc m String := {
  description := "an external markup slot name"
  signature := CanMatch.Ident ∪ CanMatch.String
  get := fun
    | .name id =>
      pure id.getId.toString
    | .str s =>
      let slot := s.getString.trimAscii.toString
      if slot.isEmpty then
        throwErrorAt s "Expected a non-empty external markup slot"
      else
        pure slot
    | other =>
      throwError "Expected an external markup slot identifier or string, got {toMessageData other}"
}

private def externalMarkupDisplay : ValDesc m ExternalMarkupDisplayMode := {
  description := "an external markup display mode"
  signature := CanMatch.Ident ∪ CanMatch.String
  get := fun
    | .name id =>
      match ExternalMarkupDisplayMode.parse? id.getId.toString with
      | some mode => pure mode
      | none =>
          throwErrorAt id "Expected external markup display mode 'hidden', 'summary', or 'source'"
    | .str s =>
      match ExternalMarkupDisplayMode.parse? s.getString with
      | some mode => pure mode
      | none =>
          throwErrorAt s "Expected external markup display mode 'hidden', 'summary', or 'source'"
    | other =>
      throwError "Expected an external markup display mode identifier or string, got {toMessageData other}"
}

def ExternalMarkupConfig.parse : ArgParse m ExternalMarkupConfig :=
  (fun labelArg? slotArg? path? startLine? startCharacter? endLine? endCharacter? display? =>
    {
      label? := labelArg?.map (fun labelArg => LabelNameParsing.parse labelArg.val)
      slot := slotArg?.getD Data.defaultExternalMarkupSlot
      path? := path?.map (·.trimAscii.toString)
      startLine?
      startCharacter?
      endLine?
      endCharacter?
      display := display?
    }) <$> ((some <$> .positional `label (.withSyntax .string)) <|> pure none)
        <*> .named `slot externalMarkupSlot true
        <*> .named `path .string true
        <*> .named' `start_line true
        <*> .named' `start_character true
        <*> .named' `end_line true
        <*> .named' `end_character true
        <*> .named `display externalMarkupDisplay true

instance : FromArgs ExternalMarkupConfig m where
  fromArgs := ExternalMarkupConfig.parse

end

structure ExternalMarkupBlockData where
  label : Data.Label
  markup : Data.ExternalMarkup
  display : ExternalMarkupDisplayMode := .hidden
deriving Repr, Inhabited, FromJson, ToJson, Quote

block_extension Block.externalMarkup (data : ExternalMarkupBlockData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := ExternalMarkupBlockData) data
        (fun _ => s!"Malformed external markup data: {data}")
      | pure none
    let existingData := (Informal.TraversalIndex.ExternalMarkup.data? (← get) cdata.label).getD {
      label := cdata.label
    }
    let existing := existingData.markup
    match existing.find? cdata.markup.language cdata.markup.slot with
    | some value =>
        unless value == cdata.markup.value do
          Verso.reportError s!"Label {cdata.label} already has associated {cdata.markup.language} external markup in slot '{cdata.markup.slot}'"
    | none =>
      let updated : Data.ExternalMarkupData := {
        existingData with
        label := cdata.label
        markup := existing.insert cdata.markup
      }
      modify fun s => Informal.TraversalIndex.ExternalMarkup.saveId s cdata.label id
      modify fun s => Informal.TraversalIndex.ExternalMarkup.saveData s cdata.label (toJson updated)
    pure none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _goI _goB _id data _blocks => do
      let .ok cdata := fromJson? (α := ExternalMarkupBlockData) data
        | Verso.reportError s!"Malformed external markup data in Block.externalMarkup.toTeX: {data}"
          pure .empty
      let summary := ExternalMarkupView.displaySummary cdata.markup
      match cdata.display with
      | .hidden => pure .empty
      | .summary => pure <| .text summary
      | .source =>
        pure <| Informal.TeX.verbatimBlock summary cdata.markup.raw
  extraCss := ({} : Std.HashSet CSS)
  extraJs := ([] : List String)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _goI _goB _id data _blocks => do
      let some cdata ← ExtensionDecode.decode? (α := ExternalMarkupBlockData) data
          (fun _ => s!"Malformed external markup data: {data}")
        | pure .empty
      pure <|
        match cdata.display with
        | .hidden => .empty
        | .summary => ExternalMarkupView.summaryHtml (ExternalMarkupView.displaySummary cdata.markup)
        | .source => ExternalMarkupView.sourceDetailsHtml cdata.markup

/-- Interpreting Embedded Lean Code blocks -/
private def leanImpl : CodeBlockExpanderOf CodeConfig
  | cfg, contents => do
    let codeRef ← getRef
    let some position := codeRef.getPos?
      | throwError "Blueprint code blocks require a source position"
    let moduleName ← getMainModule
    let blockId := Name.num (Name.str moduleName "blueprintCode") position.byteIdx
    let leanCfg : Lean.LeanBlockConfig := { Lean.defaultConfig with name := some cfg.leanLabel }
    let some block ← Environment.withCodeRegistration (Lean.elabCommands leanCfg contents) fun res => do
      let codeBlock := res.block
      let definedDefs := res.definedDefs.map fun decl => CodeDeclData.ofLiterateDef decl decl.sourceLocation
      let definedTheorems := res.definedTheorems.map fun decl => CodeDeclData.ofLiterateThm decl decl.sourceLocation
      let decls := (res.definedDefs.map (·.name)) ++ (res.definedTheorems.map (·.name))
      let project ← liftM <| Environment.sourceProject
      let opts ← getOptions
      let autoDeps : Array SourceData.AutoDepSpec ←
        if DependencyAnalysis.enabled opts cfg.autoDeps then
          let autoDecls ← liftM <| DependencyAnalysis.autoDepDecls decls
          if autoDecls.isEmpty then pure #[]
          else pure #[{
            base := ⟨cfg.label, project, `lean⟩
            decls := autoDecls
            expandHelpers := DependencyAnalysis.verso.blueprint.autoDeps.expandUntagged.get opts }]
        else pure #[]
      let code : Data.Code := {
        moduleName
        definedDefs := res.definedDefs
        definedTheorems := res.definedTheorems }
      let source ← liftM <| Environment.sourceAt cfg.label project none (some `lean) `lean (.leanInline code) codeRef
      let some _ ← Environment.contribute cfg.label { introduces := true, sources := #[source], autoDeps }
        | return none
      let data : InlineCodeData := {
        blockId
        label := cfg.label
        sourceModule? := if moduleName.isAnonymous then none else some moduleName
        definedDefs
        definedTheorems
        foldCodeBlock := verso.blueprint.foldCodeBlocks.get (← getOptions)
        foldProofs := verso.blueprint.foldProofs.get (← getOptions)
      }
      return some (← ``(Block.other (Block.informalCode $(quote data)) #[$codeBlock]))
      | ``(Block.concat #[])
    pure block

@[code_block]
def lean : CodeBlockExpanderOf CodeConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "lean" <| leanImpl cfg contents

/-- Internal Lean setup blocks: executed but not rendered and not tracked as blueprint code blocks. -/
private def internalImpl : CodeBlockExpanderOf Unit
  | _, contents => do
    let leanCfg : Lean.LeanBlockConfig := { Lean.defaultConfig with «show» := false, name := none }
    let _ ← Lean.elabCommands leanCfg contents
    ``(Block.concat #[])

@[code_block]
def internal : CodeBlockExpanderOf Unit
  | cfg, contents => do
    Profile.withDocElab "code_block" "internal" <| internalImpl cfg contents

private def ExternalMarkupConfig.location? (cfg : ExternalMarkupConfig) :
    DocElabM (Option Data.ExternalMarkupLocation) := do
  match cfg.path?, cfg.startLine?, cfg.startCharacter?, cfg.endLine?, cfg.endCharacter? with
  | none, none, none, none, none => pure none
  | some path, some startLine, some startCharacter, some endLine, some endCharacter =>
      if path.trimAscii.isEmpty then
        throwError "External markup location path must be non-empty"
      if Informal.SourcePath.isHostAbsoluteOrFileUri path ||
          path.contains '\\' ||
          (path.splitOn "/").any (· == "..") then
        throwError "External markup location path must be project-relative"
      if endLine < startLine || (endLine == startLine && endCharacter <= startCharacter) then
        throwError "External markup location range must be non-empty and end-exclusive"
      pure <| some {
        path
        range := {
          start := { line := startLine, character := startCharacter }
          «end» := { line := endLine, character := endCharacter }
        }
      }
  | _, _, _, _, _ =>
      throwError "External markup location requires all of '(path := ...)', '(start_line := ...)', '(start_character := ...)', '(end_line := ...)', and '(end_character := ...)'"

private def externalMarkupImpl
    (language : Data.ExternalMarkupLanguage) : CodeBlockExpanderOf ExternalMarkupConfig
  | cfg, contents => do
    let location? ← cfg.location?
    let raw := contents.getVersoCodeBlock
    let markup : Data.ExternalMarkup := {
      language
      slot := cfg.slot
      raw
      location := location?
    }
    match cfg.label? with
    | some label =>
      let fenceRef ← getRef
      let sourceText := SourceData.originalCodeBlockText? contents
      let project ← liftM <| Environment.sourceProject
      let origin := if cfg.slot == "statement" then project else Name.str project cfg.slot
      let source ← liftM <| Environment.sourceAt label origin (some `statement) none (Name.mkSimple language.key)
        (.markup markup sourceText) fenceRef
      let some _ ← Environment.contribute label { introduces := true, sources := #[source] }
        | ``(Block.concat #[])
      let display := cfg.display.getD <| ExternalMarkupDisplayMode.fromOptions (← getOptions)
      let data : ExternalMarkupBlockData := {
        label
        markup
        display
      }
      ``(Block.other (Block.externalMarkup $(quote data)) #[])
    | none =>
      ``(Block.concat #[])

@[code_block]
def tex : CodeBlockExpanderOf ExternalMarkupConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "tex" <| externalMarkupImpl .tex cfg contents

@[code_block]
def md : CodeBlockExpanderOf ExternalMarkupConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "md" <| externalMarkupImpl .markdown cfg contents

end Informal
