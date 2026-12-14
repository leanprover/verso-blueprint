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

structure ForeignCodeConfig where
  label : Data.Label
  role : Option String := none
  origin : Option String := none
  context : Option String := none
  key : Option String := none

structure GenericForeignCodeConfig extends ForeignCodeConfig where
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
end

private def parseNonEmptyName (field raw : String) : DocElabM Name := do
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then
    throwError "Foreign code block '{field}' must be non-empty"
  let parsed := trimmed.toName
  return if parsed.isAnonymous then LabelNameParsing.parse trimmed else parsed

/-- Live Rosetta projection queued until an enclosing Blueprint directive
transaction commits. -/
private structure DeferredForeignLiveProjection where
  label : Data.Label
  language : Name
  pending : VersoRosetta.PendingRequest
  fenceRef : Syntax

private initialize deferredForeignLiveProjectionsExt :
    EnvExtension (Array DeferredForeignLiveProjection) ←
  registerEnvExtension (pure #[]) (asyncMode := .local)

private def projectLiveForeignCode (label : Data.Label) (language : Name)
    (pending : VersoRosetta.PendingRequest) (fenceRef : Syntax) : DocElabM Unit :=
  VersoRosetta.projectLivePendingRequest pending fenceRef (checkProfile? := some fun profile =>
    Informal.ForeignCode.checkDeclaredLanguageMatchesProfile label language pending.context profile.languageId)

/-- Run an enclosing Blueprint directive transaction (`action`) with an isolated
deferred live-projection queue, flushing queued foreign-code live projections in
document order only after `action` commits (`some _`) and discarding them on
rollback (`none`) or exception. -/
def withDeferredForeignLiveProjections (action : DocElabM (Option α)) : DocElabM (Option α) := do
  let prev := deferredForeignLiveProjectionsExt.getState (← getEnv)
  modifyEnv fun env => deferredForeignLiveProjectionsExt.setState env #[]
  let result ← try action catch err =>
    modifyEnv fun env => deferredForeignLiveProjectionsExt.setState env prev
    throw err
  let queued := deferredForeignLiveProjectionsExt.getState (← getEnv)
  modifyEnv fun env => deferredForeignLiveProjectionsExt.setState env prev
  if result.isSome then
    for entry in queued do
      projectLiveForeignCode entry.label entry.language entry.pending entry.fenceRef
  return result

private def foreignCodeImpl
    (language : Name) (displayLanguage : String)
    (profileTag : String := language.toString (escape := false)) :
    CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents =>
    Profile.withDocElab "code_block" profileTag do
      let role ← match cfg.role with
        | some raw => parseNonEmptyName "role" raw
        | none => pure `implementation
      let origin ← match cfg.origin with
        | some raw => parseNonEmptyName "origin" raw
        | none => liftM <| Environment.sourceProject
      let rosetta? ← match cfg.context, cfg.key with
        | none, some _ =>
            throwError "Foreign code block '(key := ...)' requires '(context := ...)'"
        | none, none => pure none
        | some rawCtx, key? =>
            let ctx := rawCtx.trimAscii.toString
            if ctx.isEmpty then
              throwError "Foreign code block '(context := ...)' must be non-empty"
            let key := match key? with
              | some rawKey => rawKey.trimAscii.toString
              | none => Informal.ForeignCode.indexKey cfg.label origin language role
            if key.isEmpty then
              throwError "Foreign code block '(key := ...)' must be non-empty"
            let pending ← VersoRosetta.pendingCodeRequest { key? := some key, context := ctx } contents
            pure (some pending)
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
        if ← Environment.inActiveDirective then
          modifyEnv fun env =>
            deferredForeignLiveProjectionsExt.setState env <|
              (deferredForeignLiveProjectionsExt.getState env).push
                { label := cfg.label, language, pending, fenceRef }
        else
          projectLiveForeignCode cfg.label language pending fenceRef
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
    let langName ← parseNonEmptyName "language" cfg.language
    if SourceData.isReservedForeignFormat langName then
      throwError "Foreign code block language '{langName}' is reserved"
    let display := match cfg.display with
      | some d =>
          let trimmed := d.trimAscii.toString
          if trimmed.isEmpty then Informal.ForeignCode.defaultDisplayLanguage cfg.language else trimmed
      | none => Informal.ForeignCode.defaultDisplayLanguage cfg.language
    foreignCodeImpl langName display s!"foreign:{langName}" cfg.toForeignCodeConfig contents

end Informal
