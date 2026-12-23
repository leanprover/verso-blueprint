/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Std.Data.HashSet
public import Verso.Output.Html

public section

namespace VersoBlueprint.Html

open Verso.Output

/--
Escape plain text for insertion into HTML text content.

This intentionally returns raw escaped text because the current Verso
`Html.text true` renderer escapes `<` and `>` but not `&`. Use this helper only
for text content that must preserve literal ampersands faithfully.
-/
def escapeText (text : String) : String :=
  ((text.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;"

/-- Plain HTML text content escaped with `escapeText`. -/
def text (text : String) : Html :=
  Lean.Html.raw <| escapeText text

/--
Append an HTML node unless an existing node renders to the same string.

Use this for structured head snippets where `Html` does not provide a semantic
equality instance but repeated asset installation should remain idempotent.
-/
def pushIfRenderedMissing (values : Array Html) (value : Html) : Array Html :=
  let valueString := Lean.Html.render value
  if values.any (fun item => Lean.Html.render item == valueString) then
    values
  else
    values.push value

private partial def collectHtmlIds (html : Html) (ids : Std.HashSet String) :
    Std.HashSet String :=
  match html with
  | .text _ | .raw _ => ids
  | .seq children => children.foldl (fun acc child => collectHtmlIds child acc) ids
  | .element _ attrs contents =>
      let ids := attrs.foldl (init := ids) fun acc (name, value) =>
        if name == "id" && !value.isEmpty then acc.insert value else acc
      collectHtmlIds contents ids

private def isHtmlAsciiWhitespace (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c.toNat == 0x0c

private def isSingleIdRefAttr (attr : String) : Bool :=
  attr == "id" || attr == "for" || attr == "popovertarget" ||
    attr == "commandfor" || attr == "list" ||
    attr == "aria-activedescendant" || attr == "aria-errormessage"

private def isIdRefListAttr (attr : String) : Bool :=
  attr == "aria-controls" || attr == "aria-labelledby" ||
    attr == "aria-describedby" || attr == "aria-details" ||
    attr == "aria-flowto" || attr == "aria-owns" || attr == "headers"

private def rewriteIdRefList
    (knownIds : Std.HashSet String) (idPrefix value : String) : String := Id.run do
  let mut out := ""
  let mut token := ""
  let flushToken (out token : String) : String :=
    if token.isEmpty then out
    else if knownIds.contains token then out ++ s!"{idPrefix}-{token}"
    else out ++ token
  for c in value.toList do
    if isHtmlAsciiWhitespace c then
      out := flushToken out token
      token := ""
      out := out.push c
    else
      token := token.push c
  flushToken out token

private partial def rewriteScopedHtmlIds
    (knownIds : Std.HashSet String) (idPrefix : String) (html : Html) : Html :=
  match html with
  | .text s => .text s
  | .raw s => .raw s
  | .seq children => .seq (children.map (rewriteScopedHtmlIds knownIds idPrefix))
  | .element name attrs contents =>
      let attrs := attrs.map fun (attr, value) =>
        if isSingleIdRefAttr attr && knownIds.contains value then
          (attr, s!"{idPrefix}-{value}")
        else if isIdRefListAttr attr then
          (attr, rewriteIdRefList knownIds idPrefix value)
        else
          (attr, value)
      .element name attrs (rewriteScopedHtmlIds knownIds idPrefix contents)

/--
Scope element `id` attributes (and matching internal ID-reference attributes
such as `for`, `popovertarget`, and `aria-*`) within a duplicated HTML fragment
while preserving `href` navigation targets and references to external IDs.
-/
def scopeIds (idPrefix : String) (html : Html) : Html :=
  let ids := collectHtmlIds html {}
  if ids.isEmpty then html else rewriteScopedHtmlIds ids idPrefix html

end VersoBlueprint.Html
