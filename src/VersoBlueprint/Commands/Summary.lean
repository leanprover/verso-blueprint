/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Commands.Summary.Data
public import VersoBlueprint.Commands.SerializedExtension
public meta import Lean
public meta import Lean.Elab.Command
public meta import Verso
public meta import VersoManual
public meta import VersoBlueprint.Commands.Common
public meta import VersoBlueprint.Commands.SerializedExtension
public meta import VersoBlueprint.Commands.Summary.Data
public meta import VersoBlueprint.Environment

public meta section

namespace Informal.Commands

open Lean Elab Command
open Informal Data Environment

open Verso Doc Elab Syntax in
def mkSummaryPart (stx : Syntax) (endPos : String.Pos.Raw) : PartElabM FinishedPart := do
  let titlePreview := "Blueprint Summary"
  let titleText ← Lean.Doc.mkVersoTextFromRef "Blueprint Summary"
  let titleInlines : Lean.Doc.VersoInline ←
    `(Lean.Doc.Parser.Inline.text| $titleText:versoText)
  let expandedTitle ← #[titleInlines].mapM (elabInline ·)
  let metadata : Option (TSyntax `term) := some (← `(term| { number := false }))
  reportImportedConflicts
  let options ← Lean.getOptions
  if verso.blueprint.debug.commands.get (← Lean.getOptions) then
    let count := (informalExt.getState (← getEnv)).inventory.size
    logInfo m!"Blueprint summary for {count} entries"
  let block ← serializedBlockTerm `Informal.Commands.Block.summary
    ({ showDebugDiagnostics := verso.blueprint.summary.debugDiagnostics.get options } : SummaryBlockData)
  let subParts := #[]
  pure <| FinishedPart.mk stx stx expandedTitle titlePreview metadata #[block] subParts endPos

open Verso Doc Elab Syntax PartElabM in
@[part_command Lean.Doc.Parser.Block.command]
def blueprintSummaryCmd : PartCommand
  | .command v => do
    if v.name.getId != `blueprint_summary || !v.args.isEmpty then
      Lean.Elab.throwUnsupportedSyntax
    let stx := v.stx.raw
    let endPos := stx.getTailPos?.get!
    closePartsUntil 1 endPos
    addPart (← mkSummaryPart stx endPos)
  | _ => (Lean.Elab.throwUnsupportedSyntax : PartElabM Unit)

end Informal.Commands
