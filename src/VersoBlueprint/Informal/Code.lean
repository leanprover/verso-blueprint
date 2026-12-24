/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Informal.Code.Data
public meta import VersoManual
public meta import VersoBlueprint.DependencyAnalysis
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Informal.Block.Common
public meta import VersoBlueprint.Informal.Code.Data
public meta import VersoBlueprint.LabelNameParsing
public meta import VersoBlueprint.Lean
public meta import VersoBlueprint.Profiling

public meta section

open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse
open Lean Lean.Elab

namespace Informal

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
      let decls := (res.definedDefs.map (·.name)) ++ (res.definedTheorems.map (·.name))
      let sourceLocation :=
        ((res.definedDefs.map (·.sourceLocation)) ++ (res.definedTheorems.map (·.sourceLocation)))[0]?.getD
          (Informal.Data.SourceLocationResult.unavailable "inline Lean preview source location unavailable")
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
        declNames := decls
        sourceLocation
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
