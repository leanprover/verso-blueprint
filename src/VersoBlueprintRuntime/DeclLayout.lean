/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.DeclSnippet

/-! A declaration has one layout. Native HTML and Cast supply the operations
that depend on the destination. Each builds its own nodes directly, including
the highlighted leaves that register hovers with that destination. -/

public section
namespace VersoBlueprint

/-- Construct the destination's own nodes. A key distinguishes siblings in
React. The static renderer ignores it. -/
structure Markup (m : Type → Type) (Node : Type) where
  text : String → m Node
  element : (key tag : String) → Array (String × String) → Array Node → m Node

namespace DeclSnippet

variable {m : Type → Type} [Monad m] {Node Block : Type}

/-- Captured roots and Manual blocks are opaque to the layout. Static
signatures mute the declaration namespace and Cast owns token interactions. -/
structure Renderer (m : Type → Type) (Node Block : Type) extends Markup m Node where
  signature : Nat → m Node
  parent : Nat → m Node
  member : DeclMember Block → m Node
  blocks : Array Block → m Node

def DeclHeaderOrigin.render (origin : DeclHeaderOrigin) (out : Markup m Node) : m Node := do
  let attrs := #[("class", "bp_code_origin")]
  let (tag, attrs) := match origin.href? with
    | some href => ("a", attrs.push ("href", href))
    | none => ("span", attrs)
  out.element "origin" tag (attrs.push ("title", origin.text)) #[← out.text origin.origin]

private def DeclHeaderBadge.render (badge : DeclHeaderBadge) (out : Markup m Node) : m Node := do
  let symbol ← out.element "mark" "span" #[("class", "bp_code_status_symbol")] #[← out.text badge.mark.symbol]
  out.element "badge" "span" #[("class", badge.classes), ("title", badge.title)] #[symbol]

/-- An empty docstring leaves no gap in a member or the declaration body. -/
def renderDocstring (out : Markup m Node) (renderBlocks : Array Block → m Node)
    (blocks? : Option (Array Block)) : m (Option Node) := do
  let some blocks := blocks? | return none
  if blocks.isEmpty then return none
  return some (← out.element "doc" "div" #[("class", "docstring")] #[← renderBlocks blocks])

namespace Renderer

variable (out : Renderer m Node Block)

private def signatureVariant (keywordText : String) (root : Nat) : m Node := do
  let kw ← out.element "keyword" "span" #[("class", "keyword token")] #[← out.text keywordText]
  out.element "signature" "pre" #[("class", "bp_external_decl_signature signature hl lean block")]
    #[kw, ← out.text " ", ← out.signature root]

private def signatures (keywordText : String) (snippet : DeclSnippet Block) : m Node := do
  let wide ← out.signatureVariant keywordText snippet.signatureWide
  let children ← match snippet.signatureNarrow? with
    | none => pure #[wide]
    | some narrow => do
      let narrow ← out.signatureVariant keywordText narrow
      pure #[← out.element "wide" "div" #[("class", "wide-only")] #[wide],
             ← out.element "narrow" "div" #[("class", "narrow-only")] #[narrow]]
  out.element "signatures" "div" #[("class", "bp_external_decl_signature_wrap")] children

private def renderMember (kind : DeclSectionKind) (idx : Nat) (member : DeclMember Block) : m Node := do
  let ctor := kind == .constructors
  let mut sig := #[]
  if !ctor && member.visibility == .«private» then
    sig := #[← out.element "visibility" "span" #[("class", "keyword token")] #[← out.text "private"],
             ← out.text " "]
  let signature ← out.element "signature" "pre" #[("class", "name-and-type hl lean")]
    (sig.push (← out.member member))
  let mut children := #[signature]
  if !ctor && !member.inheritedFrom.isEmpty then
    let parents ← member.inheritedFrom.mapIdxM fun i name => do
      out.element s!"parent:{i}" "li" #[] #[← out.element "name" "code" #[] #[← out.text name]]
    children := children.push (← out.element "inheritance" "div" #[("class", "inheritance docs")]
      #[← out.text "Inherited from ", ← out.element "parents" "ol" #[] parents])
  if let some docs ← renderDocstring out.toMarkup out.blocks member.docstring? then
    children := children.push (← out.element "docs" "div" #[("class", "docs")] #[docs])
  let (tag, cls) := if ctor then ("div", "constructor") else ("section", "subdocs")
  out.element s!"member:{idx}" tag #[("class", cls)] children

private def renderSection (idx : Nat) (sec : DeclSection Block) : m (Option Node) := do
  if sec.parents.isEmpty && sec.members.isEmpty then return none
  let label ← out.element "label" "p" #[("class", "bp_external_decl_section_label")] #[← out.text sec.label]
  let mut children := #[label]
  if !sec.parents.isEmpty then
    let items ← sec.parents.mapIdxM fun i root => do
      out.element s!"parent:{i}" "li" #[] #[← out.parent root]
    children := children.push (← out.element "extends" "ul" #[("class", "extends")] items)
  for member in sec.members, i in [:sec.members.size] do
    children := children.push (← out.renderMember sec.kind i member)
  return some (← out.element s!"section:{idx}" "div"
    #[("class", "bp_external_decl_section"), ("role", "group"), ("aria-label", sec.label)] children)

/-- Render one occurrence. The stored snippet supplies content. Each use
supplies its own badge and origin. -/
def render (snippet : DeclSnippet Block) (badge? : Option DeclHeaderBadge)
    (origin? : Option DeclHeaderOrigin) : m Node := do
  let pres := snippet.presentation
  let signature ← out.signatures pres.keywordText snippet
  let mut marks := #[]
  if let some badge := badge? then marks := marks.push (← badge.render out.toMarkup)
  if let some origin := origin? then marks := marks.push (← origin.render out.toMarkup)
  let line ← out.element "line" "div" #[("class", "bp_external_decl_line")]
    #[signature, ← out.element "marks" "span" #[("class", "bp_external_decl_end")] marks]
  let mut content := (← renderDocstring out.toMarkup out.blocks snippet.docstring?).toArray
  for sec in snippet.sections, i in [:snippet.sections.size] do
    if let some group ← out.renderSection i sec then content := content.push group
  let body ← out.element "body" "div" #[("class", "bp_external_decl_body")] content
  out.element "declaration" "div"
    #[("class", s!"declaration decl {pres.kindClass}"), ("data-decl", snippet.decl), ("data-kind", pres.kindMarker)]
    #[line, body]

end Renderer

end DeclSnippet
end VersoBlueprint
