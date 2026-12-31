/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, Wojciech Nawrocki
-/

module

public import Lean
public import VersoBlueprint.Lib.VersoCast
public import VersoBlueprint.Lib.PreviewSource.Env
public import VersoBlueprintRuntime.Widget
public import VersoBlueprintRuntime.Statement
meta import Vir.Compiler.Interface.JsonSafeWriter

public section

namespace Informal.Widget

open Lean
open Informal

-- Generate matching encoders for the VIR widget components' Js.FromJsonSafe decoders.
-- Ordinary Lean JSON encodes Nat and Option differently from VIR json-safe-v1.
run_elab do
  Vir.Interface.JsonSafeWriter.generateJson
    `Informal.Widget.writeGraphPanelJson (Lean.mkConst ``GraphPanelData)

abbrev StatementData := StatementPanelData PreviewSource.ManualBlock

run_elab do
  Vir.Interface.JsonSafeWriter.generateJson
    `Informal.Widget.writeStatementJson (Lean.mkConst ``StatementData)

abbrev DocumentData := DocumentPanelData ManualPage

run_elab do
  Vir.Interface.JsonSafeWriter.generateJson
    `Informal.Widget.writeDocumentJson (Lean.mkConst ``DocumentData)

end Informal.Widget
