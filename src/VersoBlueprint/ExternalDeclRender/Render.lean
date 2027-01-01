/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoBlueprint.ExternalDeclRender
public import VersoBlueprintRuntime.DeclLayout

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

/-- Build static nodes in the current rendering monad, including when a
declaration is registering highlighted leaves in a page's hover table. -/
def htmlMarkup {m : Type → Type} [Monad m] : VersoBlueprint.Markup m ExternalDeclHtml where
  text value := pure (.text value)
  element _ tag attrs children := pure (.element tag attrs (.seq children))

end Informal
