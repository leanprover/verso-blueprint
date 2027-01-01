/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.LeanCodePreviewKey
public import VersoBlueprint.Lib.HoverRender

public section

namespace Informal.LeanCodeLink

open Lean
open Verso.Output.Html

private def renderLinkNode
    (node : Verso.Output.Html) (href? : Option String)
    (className : String) (title? : Option String) : Verso.Output.Html :=
  let attrs :=
    if className.isEmpty then
      #[]
    else
      #[("class", className)]
  let attrs :=
    match title? with
    | some title => attrs.push ("title", title)
    | none => attrs
  match href? with
  | some href => .element "a" (attrs.push ("href", href)) node
  | none => .element "span" attrs node

/-- A declaration link and its preview. Inline code may supply a block key.
Otherwise use the declaration's canonical preview key. -/
def renderResolved
    (decl : Name)
    (node : Verso.Output.Html)
    (className : String := "")
    (href? : Option String := none)
    (linkTitle? : Option String := none)
    (previewTitle : String := s!"{decl}")
    (previewLookupKey? : Option String := none) : Verso.Output.Html :=
  let linkNode := renderLinkNode node href? className linkTitle?
  Informal.HoverRender.inlinePreviewTargetNode linkNode {
    lookupKey := previewLookupKey?.getD (Informal.LeanCodePreviewKey.lookupKey decl)
    title := previewTitle
    eyebrow? := some "Lean declaration"
  }

end Informal.LeanCodeLink
