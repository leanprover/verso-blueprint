/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public section

namespace Informal.BrowserString

/-- ECMAScript whitespace and line terminators used by `String.trim()`. -/
def isWhitespace (char : Char) : Bool :=
  let code := char.toNat
  (0x0009 ≤ code && code ≤ 0x000D) ||
  (0x2000 ≤ code && code ≤ 0x200A) ||
  #[0x0020, 0x00A0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF].contains code

/-- Blank text under the browser's `String.trim()` contract. -/
def isBlank (text : String) : Bool := text.all isWhitespace

/-- Trim only the edges, preserving non-whitespace and interior characters. -/
def trim (text : String) : String :=
  (text.dropWhile isWhitespace |>.dropEndWhile isWhitespace).toString

private def hexDigitVal? (b : UInt8) : Option UInt8 :=
  if 0x30 ≤ b && b ≤ 0x39 then some (b - 0x30)
  else if 0x41 ≤ b && b ≤ 0x46 then some (b - 0x41 + 10)
  else if 0x61 ≤ b && b ≤ 0x66 then some (b - 0x61 + 10)
  else none

/-- Decode a percent-encoded UTF-8 URI component (`decodeURIComponent`), returning
`none` on malformed `%` escapes or invalid UTF-8 sequences. -/
def decodeUriComponent? (raw : String) : Option String := do
  let src := raw.toUTF8
  let mut out := ByteArray.emptyWithCapacity src.size
  let mut i : Nat := 0
  while h : i < src.size do
    let b := src[i]
    if b == 0x25 then
      if h2 : i + 2 < src.size then
        let hi ← hexDigitVal? src[i + 1]
        let lo ← hexDigitVal? src[i + 2]
        out := out.push ((hi <<< 4) ||| lo)
        i := i + 3
      else
        none
    else
      out := out.push b
      i := i + 1
  String.fromUTF8? out

/-- Strip an optional leading `#` and percent-decode a URL hash fragment, falling back
to the stripped raw text if the fragment contains malformed percent escapes. -/
def decodeHashFragment (hash : String) : String :=
  let stripped := if hash.startsWith "#" then (hash.drop 1).toString else hash
  (decodeUriComponent? stripped).getD stripped

end Informal.BrowserString
