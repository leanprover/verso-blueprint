/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean
import Verso
import VersoManual
import VersoBlueprint.Lib.HtmlId

open Lean Meta

namespace Informal

namespace Data

/-- Recover a declaration's original `ConstantKind` across exported module
imports, where body-hidden theorems, definitions, and opaques appear as
`.axiomInfo`. Non-axiom constants keep `ConstantKind.ofConstantInfo info`;
exported `.axiomInfo` consults `Lean.getOriginalConstKind? env info.name`. -/
def ConstantInfo.originalKind (env : Environment) (info : ConstantInfo) : Option ConstantKind :=
  if info.isAxiom then
    Lean.getOriginalConstKind? env info.name
  else
    some (ConstantKind.ofConstantInfo info)

/-- The CSS class, kind marker and keyword shown for a Lean declaration. -/
structure ExternalDeclPresentation where
  kindClass : String
  kindMarker : String
  keywordText : String
deriving Repr, DecidableEq, Inhabited

/-- Recover the presentation of a declaration exported as an `.axiomInfo` view. -/
def ConstantKind.exportedAxiomPresentation? : ConstantKind → Option ExternalDeclPresentation
  | .thm => some { kindClass := "theorem", kindMarker := "theorem", keywordText := "theorem" }
  | .defn => some { kindClass := "def", kindMarker := "def", keywordText := "def" }
  | .opaque => some { kindClass := "opaque", kindMarker := "opaque", keywordText := "opaque" }
  | .axiom => some { kindClass := "axiom", kindMarker := "axiom", keywordText := "axiom" }
  | _ => none

end Data

abbrev ExternalDeclHtml := Verso.Output.Html

inductive ExternalDeclRenderError where
  | moduleUnavailable (decl : Name)
  | exception (decl : Name) (message : String)
  deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson, Lean.Quote

def ExternalDeclRenderError.message : ExternalDeclRenderError → String
  | .moduleUnavailable decl => s!"module unavailable for {decl}"
  | .exception decl message => s!"{decl}: {message}"

/-- Run a declaration capture with deterministic snippet-local binder names (`_uniq.<N>`)
and restore the caller's `Core.State.ngen` afterwards (RAII). -/
private def withDeterministicDeclNameGen (decl : Name) (k : MetaM α) : MetaM α := do
  let saved ← getNGen
  setNGen { namePrefix := Name.str `_bp_render decl.eraseMacroScopes.toString, idx := 1 }
  try
    k
  finally
    setNGen saved

/-- Pin options, namespace, open declarations, and fresh-name generation so capturing
a declaration depends only on `(decl, ConstantInfo)` in the environment and never on
chapter-local `pp.*` options, `open` directives, or earlier elaboration state.
Setting `currNamespace` to the declaration's own defining namespace keeps sibling
and self-references (such as inductive constructor return types) concise while
remaining purely a function of `decl`. -/
def withCanonicalDeclRenderContext (decl : Name) (k : MetaM α) : MetaM α := do
  let currentOpts ← getOptions
  let mut canonicalOpts : Options := {}
  if let some maxHb := currentOpts.find? `maxHeartbeats then
    canonicalOpts := canonicalOpts.insert `maxHeartbeats maxHb
  if let some maxRd := currentOpts.find? `maxRecDepth then
    canonicalOpts := canonicalOpts.insert `maxRecDepth maxRd
  let declNs := decl.eraseMacroScopes.getPrefix
  withOptions (fun _ => canonicalOpts) <|
    withTheReader Core.Context
      (fun ctx => { ctx with currNamespace := declNs, openDecls := [] }) <|
      withDeterministicDeclNameGen decl k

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

/-- A declaration row's status: its mark, as headings and the Lean code popup show it,
and a tooltip saying what the mark means. -/
structure ExternalDeclHeaderBadge where
  /-- The declaration status class, such as `bp_external_decl_sorry`. -/
  className : String
  /-- The mark's status class suffix, such as `warning`. -/
  markSuffix : String
  symbol : String
  title : String

def ExternalDeclHeaderBadge.renderHtml (badge : ExternalDeclHeaderBadge) : ExternalDeclHtml :=
  .element "span" #[
    ("class", s!"bp_external_status_badge bp_external_decl_header_status {badge.className} bp_code_link_status_{badge.markSuffix}"),
    ("title", badge.title)
  ] (.element "span" #[("class", "bp_code_status_symbol")] (.text badge.symbol))

/-- Replace an already-filled header status badge inside cached external
declaration HTML with a facet-specific badge while keeping the shared body.
Retained solely for cross-document cache-backed grafts (`Informal.Graft.Render`)
that consume pre-rendered `blueprint-html-cache.json` fragments without `ManualDeclChunk`s. -/
def replaceExternalDeclHeaderBadge (html : String) (badge : ExternalDeclHeaderBadge) : String :=
  let startNeedle := "<span class=\"bp_external_status_badge bp_external_decl_header_status "
  let innerSpan := "<span class=\"bp_code_status_symbol\">"
  let closeSpan := "</span>"
  match html.startPos.find? startNeedle with
  | none => html
  | some startPos =>
    let searchInner := startPos.nextn startNeedle.length
    match searchInner.find? innerSpan with
    | none => html
    | some innerPos =>
      let searchClose1 := innerPos.nextn innerSpan.length
      match searchClose1.find? closeSpan with
      | none => html
      | some close1Pos =>
        let searchClose2 := close1Pos.nextn closeSpan.length
        match searchClose2.find? closeSpan with
        | none => html
        | some close2Pos =>
          let afterEnd := close2Pos.nextn closeSpan.length
          html.extract html.startPos startPos ++ badge.renderHtml.render ++
            html.extract afterEnd html.endPos

/-- Where a declaration comes from: a short origin label, its source path and its link. -/
structure ExternalDeclHeaderSource where
  /-- "source" for this project's code, otherwise the package that defines it. -/
  origin : String := "source"
  /-- The source path, shown as the link's tooltip. -/
  text : String
  href? : Option String := none
deriving Repr, Inhabited, DecidableEq, Lean.ToJson, Lean.FromJson

/-- Where a piece of Lean code comes from, for the end of its first line: "source", a package
name or "Lean core", linked to the pinned lines when there is a link, with the path in the
tooltip. Shared by environment declarations and code written in the blueprint. -/
def codeOriginHtml (origin path : String) (href? : Option String) : ExternalDeclHtml :=
  match href? with
  | some href => .element "a" #[("class", "bp_code_origin"), ("href", href), ("title", path)] (.text origin)
  | none => .element "span" #[("class", "bp_code_origin"), ("title", path)] (.text origin)

/-- `name` written relative to `parent` wherever a token spells it out in full. The token
keeps its hover, so the full name is one hover away. -/
partial def relativeConstName (parent name : Name) :
    SubVerso.Highlighting.Highlighted → SubVerso.Highlighting.Highlighted
  | .token tok =>
    if tok.content == name.toString then
      .token { tok with content := (name.replacePrefix parent .anonymous).toString }
    else .token tok
  | .seq hs => .seq (hs.map (relativeConstName parent name))
  | .span info h => .span info (relativeConstName parent name h)
  | .tactics info startPos endPos h => .tactics info startPos endPos (relativeConstName parent name h)
  | h => h

end Informal
