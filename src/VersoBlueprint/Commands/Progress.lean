/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Commands.Progress.Data
public import VersoBlueprint.Commands.SerializedExtension
public meta import Lean
public meta import Verso
public meta import VersoManual
public meta import VersoBlueprint.Commands.Progress.Data
public meta import VersoBlueprint.Commands.SerializedExtension
public meta import VersoBlueprint.DirectiveArgParsing
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Progress

public meta section

namespace Informal.Commands

open Lean Verso.ArgParse

/-- Shared filter options accepted by `{blueprint_count}` and `{blueprint_list}`,
matching `vbp query labels` and `vbp query work-queue`. -/
structure BlueprintFilterConfig where
  tag : Option (WithSyntax String) := none
  exclude_tag : Option (WithSyntax String) := none
  completion : Option (WithSyntax String) := none
  native_state : Option (WithSyntax String) := none
  owner : Option (WithSyntax String) := none
  group : Option (WithSyntax String) := none
  kind : Option (WithSyntax String) := none
  ready : Option Bool := none
  action : Option (WithSyntax String) := none

def parseBlueprintFilterArgs : Verso.ArgParse Verso.Doc.Elab.DocElabM BlueprintFilterConfig :=
  BlueprintFilterConfig.mk <$>
    .named `tag (.withSyntax .string) true <*>
    .named `exclude_tag (.withSyntax .string) true <*>
    .named `completion (.withSyntax .string) true <*>
    .named `native_state (.withSyntax .string) true <*>
    .named `owner (.withSyntax .string) true <*>
    .named `group (.withSyntax .string) true <*>
    .named `kind (.withSyntax .string) true <*>
    .named' `ready true <*>
    .named `action (.withSyntax .string) true

instance : FromArgs BlueprintFilterConfig Verso.Doc.Elab.DocElabM where
  fromArgs := parseBlueprintFilterArgs

/-- Arguments accepted by `{blueprint_list ...}`. -/
structure BlueprintListConfig where
  filter : BlueprintFilterConfig := {}
  title : Option String := none
  empty_text : Option String := none

instance : FromArgs BlueprintListConfig Verso.Doc.Elab.DocElabM where
  fromArgs :=
    BlueprintListConfig.mk <$>
      parseBlueprintFilterArgs <*>
      .named `title .string true <*>
      .named `empty_text .string true

private def parseOptionalNonEmpty (name : String) (raw? : Option (WithSyntax String)) :
    Verso.Doc.Elab.DocElabM (Option String) := do
  match raw? with
  | none => pure none
  | some arg =>
    let trimmed := arg.val.trimAscii.toString
    if trimmed.isEmpty then
      throwErrorAt arg.syntax "'{name}' must not be empty"
    pure (some trimmed)

private def parseOptionalTagList (name : String) (raw? : Option (WithSyntax String)) :
    Verso.Doc.Elab.DocElabM (Array String) := do
  match raw? with
  | none => pure #[]
  | some arg =>
    let tags := Informal.DirectiveArgParsing.normalizeTagList arg.val
    if tags.isEmpty then
      throwErrorAt arg.syntax "'{name}' must contain at least one non-empty tag"
    pure tags

private def resolveBlueprintFilter (cfg : BlueprintFilterConfig) :
    Verso.Doc.Elab.DocElabM Informal.Progress.NodeFilter := do
  let tags ← parseOptionalTagList "tag" cfg.tag
  let excludeTags ← parseOptionalTagList "exclude_tag" cfg.exclude_tag
  let completionState? ← match cfg.completion with
    | none => pure none
    | some arg =>
      let val := arg.val.trimAscii.toString.toLower
      unless Informal.Progress.validCompletionStates.contains val do
        throwErrorAt arg.syntax
          "unknown completion value '{arg.val}'; expected one of {String.intercalate ", " Informal.Progress.validCompletionStates}"
      pure (some val)
  let nativeState? ← match cfg.native_state with
    | none => pure none
    | some arg =>
      let val := arg.val.trimAscii.toString.toLower
      unless Informal.Progress.validNativeStates.contains val do
        throwErrorAt arg.syntax
          "unknown native_state value '{arg.val}'; expected one of {String.intercalate ", " Informal.Progress.validNativeStates}"
      pure (some val)
  let owner? ← parseOptionalNonEmpty "owner" cfg.owner
  let group? ← parseOptionalNonEmpty "group" cfg.group
  let kind? ← match cfg.kind with
    | none => pure none
    | some arg =>
      let val := arg.val.trimAscii.toString.toLower
      unless Informal.Progress.validNodeKinds.contains val do
        throwErrorAt arg.syntax
          "unknown kind value '{arg.val}'; expected one of {String.intercalate ", " Informal.Progress.validNodeKinds}"
      pure (some val)
  let actionKind? ← match cfg.action with
    | none => pure none
    | some arg =>
      match Informal.Progress.ReadyActionKind.parse? arg.val with
      | some actionKind => pure (some actionKind)
      | none =>
        throwErrorAt arg.syntax
          "unknown action value '{arg.val}'; expected one of {String.intercalate ", " Informal.Progress.validReadyActionKinds}"
  let readyOnly := cfg.ready.getD false || actionKind?.isSome
  pure {
    completionState?
    nativeState?
    owner?
    group?
    tags
    excludeTags
    kind?
    readyOnly
    actionKind?
  }

private def trimOptionalString (raw? : Option String) : Option String :=
  raw?.bind fun raw =>
    let trimmed := raw.trimAscii.toString
    if trimmed.isEmpty then none else some trimmed

open Verso Doc Elab in
/--
Render a live count of site Blueprint entries matching the shared node filter.
-/
@[role]
def _root_.blueprint_count : RoleExpanderOf BlueprintFilterConfig
  | cfg, contents => do
    Informal.Environment.reportImportedConflicts
    unless contents.isEmpty do
      throwError "blueprint_count expects an empty body `[]`; configure filters with named options such as `(tag := \"...\") (completion := \"incomplete\")`"
    let filter ← resolveBlueprintFilter cfg
    serializedInlineTerm `Informal.Commands.Inline.blueprintCount ({ filter } : BlueprintCountInlineData)

open Verso Doc Elab in
/--
Render a live linked list of site Blueprint entries matching the shared node filter.
-/
@[block_command]
def _root_.blueprint_list : BlockCommandOf BlueprintListConfig := fun cfg => do
  Informal.Environment.reportImportedConflicts
  let filter ← resolveBlueprintFilter cfg.filter
  let data : BlueprintListBlockData := {
    filter
    title := trimOptionalString cfg.title
    emptyText := trimOptionalString cfg.empty_text
  }
  serializedBlockTerm `Informal.Commands.Block.blueprintList data

end Informal.Commands
