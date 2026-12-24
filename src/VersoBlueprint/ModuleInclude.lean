/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public meta import VersoManual
public meta import Verso.Doc.Elab
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Graft

public meta section

set_option doc.verso true

namespace Informal.ModuleInclude

open Lean
open Verso Doc Elab Syntax ArgParse

/-- Selection and presentation options for `{includeBlueprintModule ...}`. -/
private structure BlueprintModuleConfig where
  level? : Option Nat := none
  moduleName : Name
  title? : Option String := none
deriving Inhabited, Repr

private instance : FromArgs BlueprintModuleConfig PartElabM where
  fromArgs :=
    ((fun level moduleName title? =>
        { level? := some level, moduleName, title? })
      <$> .positional' `level
      <*> .positional' `module
      <*> .named' `title true) <|>
    ((fun moduleName title? => { moduleName, title? })
      <$> .positional' `module
      <*> .named' `title true)

private def moduleIsImported (env : Lean.Environment) (moduleName : Name) : Bool :=
  env.header.moduleNames.contains moduleName

private def defaultTitle (moduleName : Name) : String :=
  moduleName.getString!

private def mkBlueprintModulePart
    (stx : Syntax) (endPos : String.Pos.Raw) (cfg : BlueprintModuleConfig) :
    PartElabM FinishedPart := do
  unless ← PartElabM.liftDocElabM Informal.Graft.inManualGenre do
    throwErrorAt stx
      "Blueprint module include is only available in Manual documents"
  let env ← getEnv
  unless moduleIsImported env cfg.moduleName do
    throwErrorAt stx
      "Blueprint module include: module '{cfg.moduleName}' is not available through this Lean module's imports; add `import {cfg.moduleName}`"
  Informal.Environment.reportImportedConflicts
  let labels ← Informal.Environment.blueprintAttributeLabelsForModule cfg.moduleName
  if labels.isEmpty then
    throwErrorAt stx
      "Blueprint module include: imported module '{cfg.moduleName}' has no declarations registered with `@[blueprint]`"
  let title := cfg.title?.getD (defaultTitle cfg.moduleName)
  let titleInline ← ``(Verso.Doc.Inline.text $(quote title))
  let blocks ← labels.mapM fun label =>
    PartElabM.liftDocElabM <| Informal.Graft.blueprintNodeBlock {
      label := label.getString!
    }
  pure <| FinishedPart.mk stx stx #[titleInline] title none blocks #[] endPos

open PartElabM in
/--
Include the merged nodes associated with {lit}`@[blueprint]` applications in
the named imported Lean module as a source-ordered Manual part. The optional leading
level controls where the part is inserted; omitting it creates a child part.
Use {lit}`(title := "...")` to replace the default final module-name component.
-/
@[part_command Lean.Doc.Parser.Block.command]
def includeBlueprintModuleCmd : PartCommand
  | .command v => do
    if v.name.getId != `includeBlueprintModule then
      Lean.Elab.throwUnsupportedSyntax
    let stx := v.stx.raw
    let args := v.args
    let ref ← getRef
    Hover.addCustomHover ref
      r#"Includes merged Blueprint nodes whose labels have attribute applications in the named imported Lean module, as one Manual part.

  * `{includeBlueprintModule MODULE}`: Includes the declarations as a child part.
  * `{includeBlueprintModule N MODULE}`: Includes the declarations at header level `N`.
  * `(title := "...")`: Replaces the default title derived from the module name.

The named module must already be available through the document module's Lean imports.
  "#
    let cfg ← Verso.ArgParse.parseThe BlueprintModuleConfig (← parseArgs args)
    let endPos := stx.getTailPos?.get!
    let part ← mkBlueprintModulePart stx endPos cfg
    if let some level := cfg.level? then
      closePartsUntil level endPos
    addPart part
  | _ => (Lean.Elab.throwUnsupportedSyntax : PartElabM Unit)

end Informal.ModuleInclude
