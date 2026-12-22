/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoRosetta
public import VersoBlueprint.ForeignCode
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.Informal.Block.Common
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public meta import VersoManual
public meta import VersoRosetta
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.ForeignCode
public meta import VersoBlueprint.Informal.Block.Common
public meta import VersoBlueprint.LabelNameParsing
public meta import VersoBlueprint.Profiling

public section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Lean.Elab

namespace Informal

def foreignCodeAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Block.Assets.codeAssetBundle.withCss [Informal.ForeignCode.css]

private def registerForeignPanelTraverse [ToJson α]
    (id : Verso.Multi.InternalId) (tagPrefix : String)
    (label origin language role : Name) (data : α)
    (targetKey? : Option String := none) :
    ReaderT TraverseContext (StateT TraverseState (BuildLogT IO))
      (Option (Verso.Doc.Block Manual)) := do
  if let some _ := Informal.TraversalIndex.ForeignInlineCode.object? (← get)
      label origin language role targetKey? then
    pure none
  else
    let path ← (·.path) <$> read
    let _ ← Verso.Genre.Manual.externalTag id path
      s!"{tagPrefix}-{label}-{origin}-{language}-{role}"
    modify fun s =>
      let s := Informal.TraversalIndex.ForeignInlineCode.saveId s
        label origin language role id targetKey?
      Informal.TraversalIndex.ForeignInlineCode.saveData s
        label origin language role data targetKey?
    pure none

private def foreignPanelHeader (s : TraverseState) (label : Data.Label)
    (displayLanguage : String) : Informal.CodePanelHeader :=
  match Informal.TraversalIndex.Nodes.display? s label with
  | some display => Informal.codePanelHeaderFor displayLanguage display
  | none => Informal.fallbackCodePanelHeaderFor displayLanguage

block_extension Block.informalForeignCode (data : Informal.ForeignCode.InlineCodeData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
        (fun _ => s!"Malformed foreign code data: {data}")
      | pure none
    registerForeignPanelTraverse id "--informal-foreign-code"
      cdata.label cdata.origin cdata.language cdata.role cdata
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
      let panelHeader := foreignPanelHeader s cdata.label cdata.displayLanguage
      let panelBody ←
        if blocks.isEmpty then
          pure <| Informal.ForeignCode.renderFallbackHtml cdata
        else
          .seq <$> blocks.mapM goB
      pure <| mkCodePanel panelHeader s!"{cdata.displayLanguage} code for {cdata.label}"
        .empty panelBody attrs (folded := cdata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

-- Internal wrapper holding an analyzed `VersoRosetta.Block.lspSource` excerpt
-- inside `Block.informalForeignSource` so offline replay remains idempotent
-- without disturbing authored body notes.
block_extension Block.informalForeignSourceExcerpt where
  data := .null
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _ _ _ := pure none
  toTeX := some <| fun _goI goB _ _ blocks => .seq <$> blocks.mapM goB
  toHtml := some <| fun _goI goB _ _ blocks => .seq <$> blocks.mapM goB

private def splitSourceExcerptBlocks (blocks : Array (Verso.Doc.Block Manual)) :
    Option (Verso.Doc.Block Manual) × Array (Verso.Doc.Block Manual) :=
  match blocks.toList with
  | (Verso.Doc.Block.other container children) :: rest =>
    if container.name == ``Block.informalForeignSourceExcerpt then
      (some (Verso.Doc.Block.other container children), rest.toArray)
    else
      (none, blocks)
  | _ => (none, blocks)

block_extension Block.informalForeignSource (data : Informal.ForeignCode.ExternalSourceData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some sdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalSourceData) data
        (fun _ => s!"Malformed foreign source data: {data}")
      | pure none
    let targetKey := (sdata.rosetta?.map (·.key)).getD sdata.targetSummary
    registerForeignPanelTraverse id "--informal-foreign-source"
      sdata.label sdata.origin sdata.language sdata.role sdata (some targetKey)
  toTeX := some <| fun _goI goB _id data blocks => do
      let some sdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalSourceData) data
          (fun _ => s!"Malformed foreign source data: {data}")
        | pure .empty
      let title := s!"{sdata.displayLanguage} source ({sdata.targetSummary}) for {sdata.label}"
      let (excerptBlock?, authoredBlocks) := splitSourceExcerptBlocks blocks
      let excerptTeX ← match excerptBlock? with
        | some excerptBlock => goB excerptBlock
        | none => pure <| .seq #[.command "texttt" #[] #[.text sdata.targetSummary], .raw "\\par\n"]
      let authoredTeX ← authoredBlocks.mapM goB
      pure <| Informal.TeX.boldHeadingBlocks title (#[excerptTeX] ++ authoredTeX)
  extraCss := foreignCodeAssetBundle.css
  extraJs := foreignCodeAssetBundle.js
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _goI goB id data blocks => do
      let some sdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalSourceData) data
          (fun _ => s!"Malformed foreign source data: {data}")
        | pure .empty
      let s ← HtmlT.state
      let attrs := s.htmlId id
      let panelHeader := foreignPanelHeader s sdata.label sdata.displayLanguage
      let (excerptBlock?, authoredBlocks) := splitSourceExcerptBlocks blocks
      let excerptHtml ← match excerptBlock? with
        | some excerptBlock => goB excerptBlock
        | none => pure <| Informal.ForeignCode.renderExternalSourceFallbackHtml sdata
      let bodyHtml ←
        if authoredBlocks.isEmpty then
          pure Verso.Output.Html.empty
        else
          let rendered ← Verso.Output.Html.seq <$> authoredBlocks.mapM goB
          pure <| Lean.Html.element "div" #[("class", "bp_foreign_source_body")] rendered
      pure <| mkCodePanel panelHeader
        s!"{sdata.displayLanguage} source ({sdata.targetSummary}) for {sdata.label}"
        .empty (excerptHtml ++ bodyHtml) attrs (folded := sdata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

end Informal

end

public meta section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Lean.Elab

namespace Informal

structure ForeignCodeConfig where
  label : Data.Label
  role : Option String := none
  origin : Option String := none
  context : Option String := none
  key : Option String := none

structure GenericForeignCodeConfig extends ForeignCodeConfig where
  language : String
  display : Option String := none

structure ForeignSourceConfig extends GenericForeignCodeConfig where
  definition : Option String := none
  extraLines : Option Nat := none
  symbol : Option String := none
  container : Option String := none
  file : Option String := none
  startLine : Option Nat := none
  endLine : Option Nat := none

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

def ForeignSourceConfig.parse : ArgParse m ForeignSourceConfig :=
  (fun toGenericForeignCodeConfig definition extraLines symbol container file startLine endLine =>
    { toGenericForeignCodeConfig, definition, extraLines, symbol, container, file, startLine, endLine }) <$>
    GenericForeignCodeConfig.parse
      <*> .named' `definition true
      <*> .named' `extraLines true
      <*> .named' `symbol true
      <*> .named' `container true
      <*> .named' `file true
      <*> .named' `startLine true
      <*> .named' `endLine true

instance : FromArgs ForeignSourceConfig m where
  fromArgs := ForeignSourceConfig.parse
end

private def parseNonEmptyName (kindDesc field raw : String) : DocElabM Name := do
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then
    throwError "{kindDesc} '{field}' must be non-empty"
  let parsed := trimmed.toName
  return if parsed.isAnonymous then LabelNameParsing.parse trimmed else parsed

private def parseRosettaContextAndKey (kindDesc : String) (cfg : ForeignCodeConfig)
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

private def resolveRoleAndOrigin (kindDesc : String) (cfg : ForeignCodeConfig)
    (defaultRole : Name) : DocElabM (Name × Name) := do
  let role ← match cfg.role with
    | some raw => parseNonEmptyName kindDesc "role" raw
    | none => pure defaultRole
  let origin ← match cfg.origin with
    | some raw => parseNonEmptyName kindDesc "origin" raw
    | none => liftM <| Environment.sourceProject
  return (role, origin)

private def foreignCodeImpl
    (language : Name) (displayLanguage : String)
    (profileTag : String := language.toString (escape := false)) :
    CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents =>
    Profile.withDocElab "code_block" profileTag do
      let (role, origin) ← resolveRoleAndOrigin "Foreign code block" cfg `implementation
      let defaultKey := Informal.ForeignCode.indexKey cfg.label origin language role
      let rosetta? ← match ← parseRosettaContextAndKey "Foreign code block" cfg defaultKey with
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
      if let some pending := rosetta? then
        VersoRosetta.projectLivePendingRequest pending fenceRef (checkProfile? := some fun profile =>
          Informal.ForeignCode.checkDeclaredLanguageMatchesProfile cfg.label language pending.context profile.languageId)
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

private def resolveForeignSourceTarget (cfg : ForeignSourceConfig) : DocElabM Rosetta.SourceTarget := do
  let count :=
    (if cfg.definition.isSome then 1 else 0) +
    (if cfg.symbol.isSome then 1 else 0) +
    (if cfg.file.isSome then 1 else 0)
  if count == 0 then
    throwError "Foreign source directive requires one of '(definition := ...)', '(symbol := ...)', or '(file := ...)'"
  if count > 1 then
    throwError "Foreign source directive accepts only one of '(definition := ...)', '(symbol := ...)', or '(file := ...)'"
  if cfg.extraLines.isSome && cfg.definition.isNone then
    throwError "Foreign source directive '(extraLines := ...)' requires '(definition := ...)'"
  if cfg.container.isSome && cfg.symbol.isNone then
    throwError "Foreign source directive '(container := ...)' requires '(symbol := ...)'"
  if (cfg.startLine.isSome || cfg.endLine.isSome) && cfg.file.isNone then
    throwError "Foreign source directive '(startLine := ...)' and '(endLine := ...)' require '(file := ...)'"
  let target ← match cfg.definition, cfg.symbol, cfg.file with
    | some ref, none, none =>
        pure <| Rosetta.SourceTarget.definition ref.trimAscii.toString (cfg.extraLines.getD 0)
    | none, some name, none =>
        let container? := cfg.container.map (·.trimAscii.toString)
        pure <| Rosetta.SourceTarget.symbol name.trimAscii.toString container?
    | none, none, some path =>
        match cfg.startLine, cfg.endLine with
        | none, none =>
            pure <| Rosetta.SourceTarget.file path.trimAscii.toString none
        | none, some _ =>
            throwError "Foreign source directive '(endLine := ...)' requires '(startLine := ...)'"
        | some startLine, endLine? =>
            pure <| Rosetta.SourceTarget.fileLines path.trimAscii.toString startLine (endLine?.getD startLine)
    | _, _, _ =>
        throwError "Foreign source directive requires exactly one target selector"
  if let .error err := target.validate then
    throwError err
  return target

@[directive]
def foreign_source : DirectiveExpanderOf ForeignSourceConfig
  | cfg, blocks => do
    let (langName, display) ← resolveGenericLanguage "Foreign source directive" cfg.language cfg.display
    Profile.withDocElab "directive" s!"foreign_source:{langName}" do
      let target ← resolveForeignSourceTarget cfg
      let (role, origin) ← resolveRoleAndOrigin "Foreign source directive" cfg.toForeignCodeConfig `statement
      let targetJsonKey := (toJson target).compress
      let defaultKey := Informal.ForeignCode.indexKey cfg.label origin langName role (some targetJsonKey)
      let rosetta? ← match ← parseRosettaContextAndKey "Foreign source directive" cfg.toForeignCodeConfig defaultKey with
        | none => pure none
        | some (ctx, key) => do
            let ex ← VersoRosetta.pendingSourceExcerpt ctx target (some key)
            pure <| some { context := ex.context, key := ex.key }
      let data : Informal.ForeignCode.ExternalSourceData := {
        label := cfg.label
        origin
        language := langName
        displayLanguage := display
        role
        foldCodeBlock := verso.blueprint.foldCodeBlocks.get (← getOptions)
        target
        rosetta?
      }
      let declRef ← getRef
      let binding := data.bindingPayload
      let source ← liftM <| Environment.sourceAt cfg.label origin (some role) (some langName) langName
        (.text binding (some binding)) declRef
      let some bodyBlocks ←
        VersoRosetta.withDeferredLiveProjections <|
        Environment.withCodeRegistration (blocks.mapM elabBlock) fun bodyBlocks => do
          let some _ ← Environment.contribute cfg.label { introduces := true, sources := #[source] }
            | return none
          return some bodyBlocks
        | return ← ``(Block.concat #[])
      ``(Block.other (Block.informalForeignSource $(quote data)) #[$bodyBlocks,*])

end Informal

end
