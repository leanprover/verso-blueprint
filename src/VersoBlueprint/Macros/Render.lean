/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoBlueprint.Macros.Data

public section

namespace Informal.Macros

open Lean

def texPreludeTableJs (prelude : String) : String :=
  let payload : Json := Json.mkObj [("default", Json.str prelude)]
  "window.bpTexPreludeTable = Object.assign({}, window.bpTexPreludeTable || {}, " ++
    (Json.compress payload).replace "<" "\\u003c" ++
    ");"

end Informal.Macros
