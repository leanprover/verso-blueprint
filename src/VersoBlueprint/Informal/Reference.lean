/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoManual
public import VersoBlueprint.ConceptMetadata

public section

namespace Informal

open Lean Verso Doc
open Verso.Genre Manual

structure InlineData where
  label : Data.Label
deriving FromJson, ToJson, Quote

/-- Reference payload shared by Manual authoring and compiled docstring conversion. -/
def Inline.informal (data : InlineData) : Manual.Inline where
  data := toJson data

def nodeReference (label : Data.Label) (contents : Array (Inline Manual)) : Inline Manual :=
  .other (Inline.informal { label }) contents

end Informal
