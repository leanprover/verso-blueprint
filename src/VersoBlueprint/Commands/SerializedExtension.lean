/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean.Data.Json.Parser
public import Verso.Doc.Elab
public import VersoManual.Basic

public section

namespace Informal.Commands

open Lean

/--
Construct a Manual block from extension data serialized while elaborating a document command.

Keeping a large computed payload in a string literal avoids generating and then re-elaborating an
equivalent constructor-sized Lean term. This is an internal document-construction helper, not a
persisted VBP artifact format.
-/
def blockFromJsonString! (name : Name) (serialized : String) : Verso.Genre.Manual.Block :=
  let data :=
    match Json.parse serialized with
    | .ok data => data
    | .error error => panic! s!"invalid serialized Blueprint extension data: {error}"
  { name, data }

/--
Serialize extension data into a compact string literal and reconstruct its Manual block when the
generated document term is evaluated.
-/
def serializedBlockTerm {m} [Monad m] [MonadQuotation m] [ToJson α] (name : Name) (data : α) :
    m (TSyntax `term) := do
  let serialized := (toJson data).compress
  ``(Verso.Doc.Block.other
    (Informal.Commands.blockFromJsonString! $(quote name) $(quote serialized)) #[])

/--
Construct a Manual inline from extension data serialized while elaborating a document role.
-/
def inlineFromJsonString! (name : Name) (serialized : String) : Verso.Genre.Manual.Inline :=
  let data :=
    match Json.parse serialized with
    | .ok data => data
    | .error error => panic! s!"invalid serialized Blueprint inline extension data: {error}"
  { name, data }

/--
Serialize extension data into a compact string literal and reconstruct its Manual inline when the
generated document term is evaluated.
-/
def serializedInlineTerm {m} [Monad m] [MonadQuotation m] [ToJson α] (name : Name) (data : α) :
    m (TSyntax `term) := do
  let serialized := (toJson data).compress
  ``(Verso.Doc.Inline.other
    (Informal.Commands.inlineFromJsonString! $(quote name) $(quote serialized)) #[])

end Informal.Commands
