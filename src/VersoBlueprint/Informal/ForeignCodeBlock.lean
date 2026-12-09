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
        Informal.TraversalIndex.ForeignInlineCode.saveId s
          cdata.label cdata.origin cdata.language cdata.role id
      modify fun s =>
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
  (fun (labelArg : Verso.ArgParse.WithSyntax String) language display role origin context key =>
    {
      label := LabelNameParsing.parse labelArg.val
      role
      origin
      context
      key
      language
      display
    }) <$> .positional `label (.withSyntax .string)
      <*> .named' `language false
      <*> .named' `display true
      <*> .named' `role true
      <*> .named' `origin true
      <*> .named' `context true
      <*> .named' `key true

instance : FromArgs GenericForeignCodeConfig m where
  fromArgs := GenericForeignCodeConfig.parse
end

private def parseNonEmptyName (field raw : String) : DocElabM Name := do
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then
    throwError "Foreign code block '{field}' must be non-empty"
  let parsed := trimmed.toName
  return if parsed.isAnonymous then LabelNameParsing.parse trimmed else parsed

private def defaultDisplayLanguage (language : String) : String :=
  match language.toLower with
  | "rust" => "Rust"
  | "rocq" | "coq" => "Rocq"
  | "c" => "C"
  | "cpp" | "c++" => "C++"
  | "isabelle" => "Isabelle"
  | other => other

private def foreignCodeImpl
    (language : Name) (displayLanguage : String) : CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents => do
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
    ``(Block.other (Block.informalForeignCode $(quote data)) #[])

@[code_block]
def rust : CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "rust" <| foreignCodeImpl `rust "Rust" cfg contents

@[code_block]
def rocq : CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "rocq" <| foreignCodeImpl `rocq "Rocq" cfg contents

@[code_block]
def c : CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "c" <| foreignCodeImpl `c "C" cfg contents

@[code_block]
def isabelle : CodeBlockExpanderOf ForeignCodeConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "isabelle" <| foreignCodeImpl `isabelle "Isabelle" cfg contents

@[code_block]
def foreign : CodeBlockExpanderOf GenericForeignCodeConfig
  | cfg, contents => do
    let langName ← parseNonEmptyName "language" cfg.language
    if SourceData.isReservedForeignFormat langName then
      throwError "Foreign code block language '{langName}' is reserved"
    let display := match cfg.display with
      | some d =>
          let trimmed := d.trimAscii.toString
          if trimmed.isEmpty then defaultDisplayLanguage cfg.language else trimmed
      | none => defaultDisplayLanguage cfg.language
    Profile.withDocElab "code_block" s!"foreign:{langName}" <|
      foreignCodeImpl langName display cfg.toForeignCodeConfig contents

end Informal
