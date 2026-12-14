/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

/-! Graph presentation data shared by the Lean server and the VIR Infoview component.
The host passes DOT and navigation targets separately, without decoding them in VIR. -/

public section
namespace Informal.Widget

structure GraphNote where
  message : String
  detail : Option String := none

structure GraphPanelData where
  shownNodes : Nat := 0
  totalNodes : Nat := 0
  /-- Display name of the actual neighborhood seed. Absent for file fallback and All. -/
  focus : Option String := none
  warnings : Array String := #[]
  notes : Array GraphNote := #[]

end Informal.Widget
