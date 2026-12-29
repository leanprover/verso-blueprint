/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Attribute.Placement.Data
public import VersoBlueprint.Graft.Node

public meta import VersoManual
public meta import Verso.Doc.Elab
public meta import VersoBlueprint.Attribute.Placement
public meta import VersoBlueprint.Environment
public meta import VersoBlueprint.Graft.Node
public meta import VersoBlueprint.Slides.Node

public section

set_option doc.verso true

namespace Informal.Graft

open Lean
open Verso Doc Elab
open Verso.Genre Manual

/- A placement registers only destinations emitted by its visible renderer;
traversal and HTML/TeX rendering live in `Graft.Extension`. -/
def Block.blueprintGraftNode (placement : Informal.Graft.Placement) : Manual.Block where
  data := toJson placement

private meta def currentGenreIs (genreTerm : Term) : DocElabM Bool := do
  let current := (← readThe DocElabContext).genre
  let expected ← Lean.Elab.Term.elabTerm genreTerm (some (.const ``Verso.Doc.Genre []))
  Lean.Meta.isDefEq current expected

public meta def inManualGenre : DocElabM Bool := do
  currentGenreIs (← `(Verso.Genre.Manual))

private meta def inSlidesGenre : DocElabM Bool := do
  currentGenreIs (← Informal.Slides.slidesGenreTerm)

private meta def manualBlueprintNodeBlock
    (cfg : Informal.Graft.BlueprintNodeConfig) : DocElabM Term := do
  let placement ← elaboratePlacement cfg
  ``(Verso.Doc.Block.other
      (Informal.Graft.Block.blueprintGraftNode $(quote placement))
      #[])

public meta def blueprintNodeBlock (cfg : Informal.Graft.BlueprintNodeConfig) :
    DocElabM Term := do
  Informal.Environment.reportImportedConflicts
  if ← inManualGenre then
    manualBlueprintNodeBlock cfg
  else if ← inSlidesGenre then
    Informal.Slides.blueprintNodeBlock cfg
  else
    throwError "Blueprint graft nodes are only available in Manual and Slides documents"

public meta def blueprintSideBySide : DirectiveExpanderOf Informal.Slides.SideBySideConfig
  | cfg, stxs => do
      unless ← inSlidesGenre do
        throwError "`blueprint_side_by_side` is only available in Slides decks; \
          in Manual documents, place `\{blueprint_node}` commands one after another"
      let contents ← stxs.mapM elabBlock
      Informal.Slides.sideBySideBlock cfg contents

end Informal.Graft

open Verso Doc Elab

/--
Render a Blueprint preview node by label in either a Manual document or a Slides
deck.
-/
@[block_command]
public meta def blueprint_node : BlockCommandOf Informal.Graft.BlueprintNodeConfig
  | cfg => Informal.Graft.blueprintNodeBlock cfg

/--
Lay out Blueprint graft nodes side by side on a slide. Child blocks are ordinary
`{blueprint_node ...}` commands and keep their own options. Only Slides decks
accept this directive.
-/
@[directive]
public meta def blueprint_side_by_side : DirectiveExpanderOf Informal.Slides.SideBySideConfig :=
  Informal.Graft.blueprintSideBySide
