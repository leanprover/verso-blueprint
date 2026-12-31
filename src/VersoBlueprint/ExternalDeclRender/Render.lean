/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoBlueprint.ExternalDeclRender
public import VersoBlueprint.Lib.HtmlId

public section

open Lean

namespace Informal

abbrev ExternalDeclHtml := Verso.Output.Html

/-- The declaration's own name token, with its namespace muted: in a panel of
`A.B.foo` and `A.B.fooTwo`, the part that tells them apart stands out. The token
keeps its hover and binding, so the full name is still there. -/
def muteSignatureNamespace (name : Name) (html : ExternalDeclHtml) : ExternalDeclHtml :=
  let full := name.toString
  let nsText := name.getPrefix.toString ++ "."
  if name.getPrefix.isAnonymous || !full.startsWith nsText then html else
  let binding := s!"const-{full}"
  -- A break opportunity after each dot, so a narrow popup wraps between namespace parts
  -- and before the name rather than inside a word.
  let nsParts := (nsText.splitOn ".").filter (!·.isEmpty)
  let nsHtml : ExternalDeclHtml := .seq <| nsParts.toArray.map fun part =>
    .seq #[.text (part ++ "."), .element "wbr" #[] .empty]
  let muted : ExternalDeclHtml :=
    .seq #[.element "span" #[("class", "bp_decl_namespace")] nsHtml,
      .text (full.drop nsText.length).toString]
  Id.run <| html.rewritePostM fun
    | .element "span" attrs (.text t) =>
      pure <| if t == full && attrs.contains ("data-binding", binding) then
        .element "span" attrs muted
      else .element "span" attrs (.text t)
    | other => pure other

/-- Stable HTML element id for an external declaration subsection heading (`aria-labelledby`). -/
def externalDeclSectionLabelId (decl : Name) (title : String) : String :=
  Informal.HtmlId.prefixed "bp-external-decl-section" s!"{decl.toString}:{title}"

def ExternalDeclHeaderBadge.renderHtml (badge : ExternalDeclHeaderBadge) : ExternalDeclHtml :=
  .element "span" #[
    ("class", badge.classes),
    ("title", badge.title)
  ] (.element "span" #[("class", "bp_code_status_symbol")] (.text badge.mark.symbol))

/-- Where a piece of Lean code comes from, for the end of its first line: "source", a package
name or "Lean core", linked to the pinned lines when there is a link, with the path in the
tooltip. Shared by environment declarations and code written in the blueprint. -/
def codeOriginHtml (origin path : String) (href? : Option String) : ExternalDeclHtml :=
  match href? with
  | some href => .element "a" #[("class", "bp_code_origin"), ("href", href), ("title", path)] (.text origin)
  | none => .element "span" #[("class", "bp_code_origin"), ("title", path)] (.text origin)

end Informal
