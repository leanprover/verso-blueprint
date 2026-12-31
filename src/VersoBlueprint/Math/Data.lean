/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoManual
public import VersoBlueprint.Macros.Data

public section

open Verso Doc Elab
open Verso.Genre Manual

namespace Informal.Math

open Lean Syntax

instance : Quote MathMode where
  quote
    | .inline => mkCApp ``Lean.Doc.MathMode.inline #[]
    | .display => mkCApp ``Lean.Doc.MathMode.display #[]

structure BpMathData where
  mode : MathMode
  source : String
deriving FromJson, ToJson, Quote

@[expose] def projectPreludeKey : Name := `Informal.Math.projectPrelude
@[expose] def hasProjectPreludeKey : Name := `Informal.Math.hasProjectPrelude

/-- Record the ordered project TeX prelude chunks and presence flag in traversal state
without installing page HTML/JS math assets. -/
def installProjectPreludeData (state : TraverseState) (chunks : Array String) : TraverseState :=
  let prelude := Macros.joinChunks chunks
  let state := state.set projectPreludeKey chunks (by unfold projectPreludeKey; grind)
  state.set hasProjectPreludeKey (!prelude.trimAscii.isEmpty) (by unfold hasProjectPreludeKey; grind)

/-- Record whether the project has a TeX prelude without installing it, for rendering
math outside the site that owns the prelude. -/
def withProjectPreludeFlag (state : TraverseState) (hasPrelude : Bool) : TraverseState :=
  state.set hasProjectPreludeKey hasPrelude (by unfold hasProjectPreludeKey; grind)

def projectPreludeChunks? (state : TraverseState) : Option (Array String) :=
  (state.get? projectPreludeKey).bind Except.toOption

def projectPrelude? (state : TraverseState) : Option String :=
  (projectPreludeChunks? state).map Macros.joinChunks

/-- Manual inline AST constructor for Blueprint math; its HTML/TeX descriptor lives in `Math.Render`. -/
def Inline.bpMath (data : BpMathData) : Manual.Inline where
  data := toJson data

/-- The shared Manual extension node for Blueprint math. -/
def bpMathInline (data : BpMathData) : Verso.Doc.Inline Verso.Genre.Manual :=
  .other (Inline.bpMath data) #[]

end Informal.Math
