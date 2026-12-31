/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoRosetta
public import VersoBlueprint.ForeignCode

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

def Block.informalForeignCode (data : Informal.ForeignCode.InlineCodeData) : Manual.Block where
  data := toJson data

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

end
