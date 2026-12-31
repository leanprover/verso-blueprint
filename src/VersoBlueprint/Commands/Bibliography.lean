/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Cite.Data

public meta import Lean
public meta import Verso
public meta import VersoManual
public meta import VersoBlueprint.Cite.Data
public meta import VersoBlueprint.Commands.Common

public section

namespace Informal.Commands

open Lean Elab Command
open Verso.Genre.Manual.Bibliography

structure BibliographyData where
  entries : List Informal.Cite.CiteItem := []
deriving FromJson, ToJson

def Block.bibliography (biblio : BibliographyData) : Verso.Genre.Manual.Block where
  data := toJson biblio

end Informal.Commands

end

public meta section

namespace Informal.Commands

open Lean Elab Command

open Verso Doc Elab Syntax in
def mkBibliographyPart (stx : Syntax) (endPos : String.Pos.Raw) : PartElabM FinishedPart := do
  let titlePreview := "Blueprint Bibliography"
  let titleText ← Lean.Doc.mkVersoTextFromRef "Blueprint Bibliography"
  let titleInlines : Lean.Doc.VersoInline ←
    `(Lean.Doc.Parser.Inline.text| $titleText:versoText)
  let expandedTitle ← #[titleInlines].mapM (elabInline ·)
  let metadata : Option (TSyntax `term) := some (← `(term| { number := false }))
  let entries := Informal.Cite.allBibEntries (← getEnv)
  if verso.blueprint.debug.commands.get (← Lean.getOptions) then
    logInfo m!"Blueprint bibliography for {entries.length} entries"
  let refs : Array (TSyntax `term) ← entries.toArray.mapM fun (label, decl) =>
    `(Informal.Cite.CiteItem.mk $(quote label) $(mkIdent decl))
  let block ← ``(Verso.Doc.Block.other
    (Informal.Commands.Block.bibliography
      (BibliographyData.mk (entries := ([$refs,*] : List Informal.Cite.CiteItem)))) #[])
  let subParts := #[]
  pure <| FinishedPart.mk stx stx expandedTitle titlePreview metadata #[block] subParts endPos

open Verso Doc Elab Syntax PartElabM in
@[part_command Lean.Doc.Parser.Block.command]
def blueprintBibliographyCmd : PartCommand
  | .command v => do
    if v.name.getId != `blueprint_bibliography || !v.args.isEmpty then
      Lean.Elab.throwUnsupportedSyntax
    let stx := v.stx.raw
    let endPos := stx.getTailPos?.get!
    closePartsUntil 1 endPos
    addPart (← mkBibliographyPart stx endPos)
  | _ => (Lean.Elab.throwUnsupportedSyntax : PartElabM Unit)

end Informal.Commands
