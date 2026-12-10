/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoRosetta
import VersoBlueprint.Environment
import VersoBlueprint.ForeignCode
import VersoBlueprint.Informal.Block.Assets
import VersoBlueprint.Informal.Block.Common
import VersoBlueprint.Informal.Block.Store
import VersoBlueprint.LabelNameParsing
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.Profiling
import VersoBlueprint.TeX
import VersoBlueprint.TraversalIndex

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Lean.Elab

namespace Informal

def foreignCodeAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Block.Assets.codeAssetBundle.withCss [Informal.ForeignCode.css]

block_extension Block.informalForeignCode (data : Informal.ForeignCode.InlineCodeData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
        (fun _ => s!"Malformed foreign code data: {data}")
      | pure none
    if let some _ := Informal.TraversalIndex.ForeignInlineCode.object? (← get)
        cdata.label cdata.origin cdata.language cdata.role then
      pure none
    else
      let path ← (·.path) <$> read
      let _ ← Verso.Genre.Manual.externalTag id path
        s!"--informal-foreign-code-{cdata.label}-{cdata.origin}-{cdata.language}-{cdata.role}"
      modify fun s =>
        let s := Informal.TraversalIndex.ForeignInlineCode.saveId s
          cdata.label cdata.origin cdata.language cdata.role id
        Informal.TraversalIndex.ForeignInlineCode.saveData s
          cdata.label cdata.origin cdata.language cdata.role cdata
      pure none
  toTeX := some <| fun _goI goB _id data blocks => do
      let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
          (fun _ => s!"Malformed foreign code data: {data}")
        | pure .empty
      let title := s!"{cdata.displayLanguage} code for {cdata.label}"
      if blocks.isEmpty then
        pure <| Informal.TeX.verbatimBlock title cdata.raw
      else
        let body ← blocks.mapM goB
        pure <| Informal.TeX.boldHeadingBlocks title body
  extraCss := foreignCodeAssetBundle.css
  extraJs := foreignCodeAssetBundle.js
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _goI goB id data blocks => do
      let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
          (fun _ => s!"Malformed foreign code data: {data}")
        | pure .empty
      let s ← HtmlT.state
      let attrs := s.htmlId id
      let panelHeader :=
        match Informal.TraversalIndex.Nodes.display? s cdata.label with
        | some display => Informal.codePanelHeaderFor cdata.displayLanguage display
        | none => Informal.fallbackCodePanelHeaderFor cdata.displayLanguage
      let panelBody ←
        if blocks.isEmpty then
          pure <| Informal.ForeignCode.renderFallbackHtml cdata
        else
          .seq <$> blocks.mapM goB
      pure <| mkCodePanel panelHeader s!"{cdata.displayLanguage} code for {cdata.label}"
        .empty panelBody attrs (folded := cdata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

-- Internal wrapper holding an analyzed Rosetta reference inside
-- `Block.informalForeignDecl` so offline replay remains idempotent without
-- disturbing authored body blocks.
block_extension Block.informalForeignDeclRef where
  data := .null
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _ _ _ := pure none
  toTeX := some <| fun _goI goB _ _ blocks => .seq <$> blocks.mapM goB
  toHtml := some <| fun _goI goB _ _ blocks => .seq <$> blocks.mapM goB

private def splitDeclRefBlocks (blocks : Array (Verso.Doc.Block Manual)) :
    Option (Verso.Doc.Block Manual) × Array (Verso.Doc.Block Manual) :=
  match blocks.toList with
  | (Verso.Doc.Block.other container children) :: rest =>
    if container.name == ``Block.informalForeignDeclRef then
      (some (Verso.Doc.Block.other container children), rest.toArray)
    else
      (none, blocks)
  | _ => (none, blocks)

block_extension Block.informalForeignDecl (data : Informal.ForeignCode.ExternalDeclData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some ddata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalDeclData) data
        (fun _ => s!"Malformed foreign declaration data: {data}")
      | pure none
    if let some _ := Informal.TraversalIndex.ForeignInlineCode.declObject? (← get)
        ddata.label ddata.origin ddata.language ddata.role ddata.symbol then
      pure none
    else
      let path ← (·.path) <$> read
      let _ ← Verso.Genre.Manual.externalTag id path
        s!"--informal-foreign-decl-{ddata.label}-{ddata.origin}-{ddata.language}-{ddata.role}-{ddata.symbol}"
      modify fun s =>
        let s := Informal.TraversalIndex.ForeignInlineCode.saveDeclId s
          ddata.label ddata.origin ddata.language ddata.role ddata.symbol id
        Informal.TraversalIndex.ForeignInlineCode.saveDeclData s
          ddata.label ddata.origin ddata.language ddata.role ddata.symbol ddata
      pure none
  toTeX := some <| fun _goI goB _id data blocks => do
      let some ddata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalDeclData) data
          (fun _ => s!"Malformed foreign declaration data: {data}")
        | pure .empty
      let locSuffix := match ddata.resolvedLocation? with
        | some loc => s!" ({loc})"
        | none => ""
      let title := s!"{ddata.displayLanguage} declaration {ddata.symbol}{locSuffix} for {ddata.label}"
      let (_, authoredBlocks) := splitDeclRefBlocks blocks
      let symbolTeX : Verso.Output.TeX :=
        .seq #[.command "texttt" #[] #[.text ddata.symbol], .raw "\\par\n"]
      let authoredTeX ← authoredBlocks.mapM goB
      let diagTeX : Array Verso.Output.TeX :=
        if ddata.diagnostics.isEmpty then #[]
        else
          #[Informal.TeX.boldHeading "Diagnostics" <|
            .environment "itemize" #[] #[] <|
              ddata.diagnostics.map fun msg => .seq #[.raw "\\item ", .text msg, .raw "\n"]]
      pure <| Informal.TeX.boldHeadingBlocks title (#[symbolTeX] ++ authoredTeX ++ diagTeX)
  extraCss := foreignCodeAssetBundle.css
  extraJs := foreignCodeAssetBundle.js
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _goI goB id data blocks => do
      let some ddata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalDeclData) data
          (fun _ => s!"Malformed foreign declaration data: {data}")
        | pure .empty
      let s ← HtmlT.state
      let attrs := s.htmlId id
      let panelHeader :=
        match Informal.TraversalIndex.Nodes.display? s ddata.label with
        | some display => Informal.codePanelHeaderFor ddata.displayLanguage display
        | none => Informal.fallbackCodePanelHeaderFor ddata.displayLanguage
      let (refBlock?, authoredBlocks) := splitDeclRefBlocks blocks
      let symbolHtml ← match refBlock? with
        | some refBlock => goB refBlock
        | none => pure <| Informal.ForeignCode.renderExternalDeclFallbackHtml ddata
      let locationHtml : Verso.Output.Html := match ddata.resolvedLocation? with
        | some loc =>
          Lean.Html.element "span" #[("class", "bp_foreign_decl_location")] (Lean.Html.text loc)
        | none => .empty
      let headerRow := Lean.Html.element "div" #[("class", "bp_foreign_decl_header")]
        (symbolHtml ++ locationHtml)
      let diagHtml : Verso.Output.Html :=
        if ddata.diagnostics.isEmpty then .empty
        else
          Lean.Html.element "ul" #[("class", "bp_foreign_decl_diagnostics")]
            (.seq (ddata.diagnostics.map fun msg => Lean.Html.element "li" #[] (Lean.Html.text msg)))
      let bodyHtml : Verso.Output.Html ←
        if authoredBlocks.isEmpty then
          pure Verso.Output.Html.empty
        else
          let rendered ← Verso.Output.Html.seq <$> authoredBlocks.mapM goB
          pure <| Lean.Html.element "div" #[("class", "bp_foreign_decl_body")] rendered
      let panelBody := headerRow ++ diagHtml ++ bodyHtml
      pure <| mkCodePanel panelHeader s!"{ddata.displayLanguage} declaration {ddata.symbol} for {ddata.label}"
        .empty panelBody attrs (folded := ddata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

structure ForeignCodeConfig where
  label : Data.Label
  role : Option String := none
  origin : Option String := none
  context : Option String := none
  key : Option String := none

structure GenericForeignCodeConfig extends ForeignCodeConfig where
  language : String
  display : Option String := none

structure ForeignDeclConfig extends ForeignCodeConfig where
  symbol : String
  symbolStx : Syntax

structure GenericForeignDeclConfig extends ForeignDeclConfig where
  language : String
  display : Option String := none

section
variable [Monad m] [MonadInfoTree m] [MonadResolveName m] [MonadLiftT CoreM m] [MonadEnv m]
    [MonadError m] [MonadOptions m] [MonadLog m] [AddMessageContext m]

def ForeignCodeConfig.parse : ArgParse m ForeignCodeConfig :=
  (fun (labelArg : Verso.ArgParse.WithSyntax String) role origin context key =>
    {
      label := LabelNameParsing.parse labelArg.val
      role
      origin
      context
      key
    }) <$> .positional `label (.withSyntax .string)
      <*> .named' `role true
      <*> .named' `origin true
      <*> .named' `context true
      <*> .named' `key true

instance : FromArgs ForeignCodeConfig m where
  fromArgs := ForeignCodeConfig.parse

def GenericForeignCodeConfig.parse : ArgParse m GenericForeignCodeConfig :=
  (fun toForeignCodeConfig language display => { toForeignCodeConfig, language, display }) <$>
    ForeignCodeConfig.parse <*> .named' `language false <*> .named' `display true

instance : FromArgs GenericForeignCodeConfig m where
  fromArgs := GenericForeignCodeConfig.parse

def ForeignDeclConfig.parse : ArgParse m ForeignDeclConfig :=
  (fun toForeignCodeConfig (symbolArg : Verso.ArgParse.WithSyntax String) =>
    { toForeignCodeConfig, symbol := symbolArg.val, symbolStx := symbolArg.syntax }) <$>
    ForeignCodeConfig.parse <*> .positional `symbol (.withSyntax .string)

instance : FromArgs ForeignDeclConfig m where
  fromArgs := ForeignDeclConfig.parse

def GenericForeignDeclConfig.parse : ArgParse m GenericForeignDeclConfig :=
  (fun toForeignDeclConfig language display => { toForeignDeclConfig, language, display }) <$>
    ForeignDeclConfig.parse <*> .named' `language false <*> .named' `display true

instance : FromArgs GenericForeignDeclConfig m where
  fromArgs := GenericForeignDeclConfig.parse
end

private def parseNonEmptyName (kindDesc field raw : String) : DocElabM Name := do
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then
    throwError "{kindDesc} '{field}' must be non-empty"
  let parsed := trimmed.toName
  return if parsed.isAnonymous then LabelNameParsing.parse trimmed else parsed

private def parseRosettaTargetArgs (kindDesc : String) (cfg : ForeignCodeConfig)
    (defaultKey : String) : DocElabM (Option (String × String)) := do
  match cfg.context, cfg.key with
  | none, some _ =>
      throwError "{kindDesc} '(key := ...)' requires '(context := ...)'"
  | none, none => pure none
  | some rawCtx, key? =>
      let ctx := rawCtx.trimAscii.toString
      if ctx.isEmpty then
        throwError "{kindDesc} '(context := ...)' must be non-empty"
      let key := match key? with
        | some rawKey => rawKey.trimAscii.toString
        | none => defaultKey
      if key.isEmpty then
        throwError "{kindDesc} '(key := ...)' must be non-empty"
      return some (ctx, key)

private def resolveGenericLanguage (kindDesc language : String) (display? : Option String) :
    DocElabM (Name × String) := do
  let langName ← parseNonEmptyName kindDesc "language" language
  if SourceData.isReservedForeignFormat langName then
    throwError "{kindDesc} language '{langName}' is reserved"
  let display := match display? with
    | some d =>
        let trimmed := d.trimAscii.toString
        if trimmed.isEmpty then Informal.ForeignCode.defaultDisplayLanguage language else trimmed
    | none => Informal.ForeignCode.defaultDisplayLanguage language
  return (langName, display)

private def isVirtualBufferName (fileName : String) : Bool :=
  (fileName.startsWith '<' && fileName.endsWith '>') ||
  fileName.toLower.startsWith "untitled:" ||
  match fileName.splitOn ":/" with
  | scheme :: _ :: _ => scheme.length ≥ 2 && scheme.front.isAlpha &&
      scheme.all (fun c => c.isAlpha || c.isDigit || c == '+' || c == '.' || c == '-') &&
      scheme.toLower != "file"
  | _ => false

/-- Build a relocatable `VersoRosetta.PendingRequest` (`.reference`) for a
single-line external declaration symbol, matching `VersoRosetta`'s authored
source metadata contract so standalone `lspCode`/`lspRef`, inline foreign code
panels, and external foreign declaration directives share one module hash. -/
private def pendingSymbolRefRequest (context key symbol : String) (symbolStx : Syntax) :
    DocElabM VersoRosetta.PendingRequest := do
  let fileMap ← getFileMap
  let fileName ← getFileName
  let source? : Option VersoRosetta.AuthoredSource ←
    if isVirtualBufferName fileName then
      pure none
    else
      let mod ← getMainModule
      if mod.isAnonymous || mod == `_stdin then
        throwError "Foreign declaration in authored file '{fileName}' requires a named Lean module"
      let contentHash := (hash fileMap.source).toBitVec.toHex
      let packageId? := (← getEnv).getModulePackage?
      pure <| some { module := mod, contentHash, packageId? }
  let some range := symbolStx.getRange?
    | throwErrorAt symbolStx "Foreign declaration symbol requires source positions"
  let rawSlice := range.start.extract fileMap.source range.stop
  let startByte :=
    if rawSlice == "\"" ++ symbol ++ "\"" then range.start.byteIdx + 1 else range.start.byteIdx
  let sourceIndex := Rosetta.SourceIndex.ofString fileMap.source
  let some position := sourceIndex.position? startByte
    | throwErrorAt symbolStx "Invalid authored foreign declaration source offset"
  return {
    key := VersoRosetta.requestKey context key
    context
    kind := .reference
    text := symbol
    source?
    lineStarts := s!"{position.line}:{position.character}"
  }

private def foreignCodeImpl
    (language : Name) (displayLanguage : String)
    (profileTag : String := language.toString (escape := false)) :
    CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents =>
    Profile.withDocElab "code_block" profileTag do
      let role ← match cfg.role with
        | some raw => parseNonEmptyName "Foreign code block" "role" raw
        | none => pure `implementation
      let origin ← match cfg.origin with
        | some raw => parseNonEmptyName "Foreign code block" "origin" raw
        | none => liftM <| Environment.sourceProject
      let defaultKey := Informal.ForeignCode.indexKey cfg.label origin language role
      let rosetta? ← match ← parseRosettaTargetArgs "Foreign code block" cfg defaultKey with
        | none => pure none
        | some (ctx, key) =>
            some <$> VersoRosetta.pendingCodeRequest { key? := some key, context := ctx } contents
      let raw := contents.getVersoCodeBlock
      let data : Informal.ForeignCode.InlineCodeData := {
        label := cfg.label
        origin
        language
        displayLanguage
        role
        raw
        foldCodeBlock := verso.blueprint.foldCodeBlocks.get (← getOptions)
        rosetta?
      }
      let fenceRef ← getRef
      let sourceText := SourceData.originalCodeBlockText? contents
      let source ← liftM <| Environment.sourceAt cfg.label origin (some role) (some language) language
        (.text raw sourceText) fenceRef
      let some _ ← Environment.contribute cfg.label { introduces := true, sources := #[source] }
        | ``(Block.concat #[])
      ``(Block.other (Block.informalForeignCode $(quote data)) #[])

@[code_block]
def rust : CodeBlockExpanderOf ForeignCodeConfig := foreignCodeImpl `rust "Rust"

@[code_block]
def rocq : CodeBlockExpanderOf ForeignCodeConfig := foreignCodeImpl `rocq "Rocq"

@[code_block]
def c : CodeBlockExpanderOf ForeignCodeConfig := foreignCodeImpl `c "C"

@[code_block]
def isabelle : CodeBlockExpanderOf ForeignCodeConfig := foreignCodeImpl `isabelle "Isabelle"

@[code_block]
def foreign : CodeBlockExpanderOf GenericForeignCodeConfig
  | cfg, contents => do
    let (langName, display) ← resolveGenericLanguage "Foreign code block" cfg.language cfg.display
    foreignCodeImpl langName display s!"foreign:{langName}" cfg.toForeignCodeConfig contents

private def parseNonEmptySingleLineSymbol (stx : Syntax) (raw : String) : DocElabM String := do
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then
    throwErrorAt stx "Foreign declaration symbol must be non-empty"
  if trimmed.any (fun c => c == '\n' || c == '\r') then
    throwErrorAt stx "Foreign declaration symbol must be single-line"
  return trimmed

private def foreignDeclImpl
    (language : Name) (displayLanguage : String)
    (profileTag : String := s!"{language.toString (escape := false)}_decl") :
    DirectiveExpanderOf ForeignDeclConfig
  | cfg, blocks =>
    Profile.withDocElab "directive" profileTag do
      let symbol ← parseNonEmptySingleLineSymbol cfg.symbolStx cfg.symbol
      let role ← match cfg.role with
        | some raw => parseNonEmptyName "Foreign declaration" "role" raw
        | none => pure `statement
      let origin ← match cfg.origin with
        | some raw => parseNonEmptyName "Foreign declaration" "origin" raw
        | none => liftM <| Environment.sourceProject
      let defaultKey := Informal.ForeignCode.indexKey cfg.label origin language role (some symbol)
      let rosetta? ← match ← parseRosettaTargetArgs "Foreign declaration" cfg.toForeignCodeConfig defaultKey with
        | none => pure none
        | some (ctx, key) =>
            some <$> pendingSymbolRefRequest ctx key symbol cfg.symbolStx
      let data : Informal.ForeignCode.ExternalDeclData := {
        label := cfg.label
        symbol
        origin
        language
        displayLanguage
        role
        foldCodeBlock := verso.blueprint.foldCodeBlocks.get (← getOptions)
        rosetta?
      }
      let declRef ← getRef
      let source ← liftM <| Environment.sourceAt cfg.label origin (some role) (some language) language
        (.text symbol (some symbol)) declRef
      let some _ ← Environment.contribute cfg.label { introduces := true, sources := #[source] }
        | ``(Block.concat #[])
      let bodyBlocks ← blocks.mapM elabBlock
      ``(Block.other (Block.informalForeignDecl $(quote data)) #[$bodyBlocks,*])

@[directive]
def isabelle_decl : DirectiveExpanderOf ForeignDeclConfig := foreignDeclImpl `isabelle "Isabelle"

@[directive]
def rust_decl : DirectiveExpanderOf ForeignDeclConfig := foreignDeclImpl `rust "Rust"

@[directive]
def rocq_decl : DirectiveExpanderOf ForeignDeclConfig := foreignDeclImpl `rocq "Rocq"

@[directive]
def c_decl : DirectiveExpanderOf ForeignDeclConfig := foreignDeclImpl `c "C"

@[directive]
def foreign_decl : DirectiveExpanderOf GenericForeignDeclConfig
  | cfg, blocks => do
    let (langName, display) ← resolveGenericLanguage "Foreign declaration" cfg.language cfg.display
    foreignDeclImpl langName display s!"foreign_decl:{langName}" cfg.toForeignDeclConfig blocks

end Informal
