/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Docstring.Manual
public import VersoBlueprint.Lib.ExtensionDecode

public section

namespace Informal.Docstring

open Verso.Genre Manual

@[inline_extension Inline.bpExternalImage]
public def Inline.bpExternalImage.descr : InlineDescr where
  traverse := fun _ _ _ => pure none
  toHtml := some <| fun _go _id data _contents => do
    let some { url, alt } ← ExtensionDecode.decode? (α := ExternalImage) data
        (fun error => s!"Malformed docstring image: {error}")
      | pure .empty
    pure (.element "img" #[("src", url), ("alt", alt)] .empty)
  toTeX := some <| fun _go _id data _contents => do
    let some image ← ExtensionDecode.decode? (α := ExternalImage) data
        (fun error => s!"Malformed docstring image: {error}")
      | pure .empty
    pure (.text (if image.alt.trimAscii.isEmpty then "[image]" else image.alt))

end Informal.Docstring
