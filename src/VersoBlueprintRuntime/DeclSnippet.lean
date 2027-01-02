/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprintRuntime.Chunk

/-! Pure `Init`-only declaration snippet types shared between the native Blueprint
generator (`VersoBlueprint.DeclSnippet`) and the browser VIR React runtime
(`VersoBlueprintVir.Program`).

Intentionally imports NOTHING outside `Init` (no `Lean.*`, `Verso.*`, `SubVerso.*`,
or `Vir.*`) so `VersoBlueprintRuntime` stays a zero-dependency leaf library while
both native and VIR sides instantiate the exact same types with
`SubVerso.Highlighting.Export` and `Verso.Doc.Block Verso.Genre.Manual`. -/

public section
namespace VersoBlueprint.DeclSnippet

/-- Dense 0-based array tables for deduplicated highlighted code exports.
Instantiated with `SubVerso.Highlighting.{Token, Export.MessageContents, Export.Goal, Export.Highlighted}`. -/
structure DenseExport (Token Msg Goal Code : Type) where
  tokens : Array Token := #[]
  messageContents : Array Msg := #[]
  goals : Array Goal := #[]
  code : Array Code := #[]
deriving Repr, Inhabited, BEq

/-- Semantic kind of a Lean declaration. -/
inductive DeclKind where
  | «theorem»
  | «def»
  | «abbrev»
  | «opaque»
  | «axiom»
  | «structure»
  | «class»
  | «inductive»
  | ctor
  | recursor
  | primitive
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

/-- Declaration or member visibility. -/
inductive Visibility where
  | «public»
  | «private»
  | «protected»
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

/-- Semantic declaration modifier. -/
inductive DeclModifier where
  | «noncomputable»
  | «unsafe»
  | «partial»
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

/-- Semantic kind of a declaration sub-section. -/
inductive DeclSectionKind where
  | constructors
  | parents
  | fields
  | methods
deriving Repr, DecidableEq, Inhabited, BEq, Hashable

/-- A constructor, structure field, or class method inside a `DeclSection`. -/
structure DeclMember (Block : Type) where
  owner : String
  name : String
  visibility : Visibility := .«public»
  signature : Nat
  inheritedFrom : Array String := #[]
  docstring? : Option (Array Block) := none
deriving Repr, Inhabited, BEq

/-- A grouped declaration section (constructors, parents, fields, or methods). -/
structure DeclSection (Block : Type) where
  kind : DeclSectionKind
  label : String
  parents : Array Nat := #[]
  members : Array (DeclMember Block) := #[]
deriving Repr, Inhabited, BEq

/-- Blueprint declaration snippet directly over Verso blocks and dense highlighted
code indices. `signatureNarrow?` is omitted when equal to `signatureWide`. -/
structure DeclSnippet (Block : Type) where
  decl : String
  declKind : DeclKind
  originalKind? : Option DeclKind := none
  bodyHidden : Bool := false
  visibility : Visibility := .«public»
  modifiers : Array DeclModifier := #[]
  signatureWide : Nat
  signatureNarrow? : Option Nat := none
  docstring? : Option (Array Block) := none
  sections : Array (DeclSection Block) := #[]
deriving Repr, Inhabited, BEq

namespace DeclSnippet

/-- Visit every dense code root in the snippet. Capture, validation and
chunk merging all use this traversal. -/
def remapCodeIds {m : Type → Type} [Monad m] (snippet : DeclSnippet Block)
    (remap : Nat → m Nat) : m (DeclSnippet Block) := do
  let signatureWide ← remap snippet.signatureWide
  let signatureNarrow? ← snippet.signatureNarrow?.mapM remap
  let sections ← snippet.sections.mapM fun sec => do
    let parents ← sec.parents.mapM remap
    let members ← sec.members.mapM fun m => do
      return { m with signature := ← remap m.signature }
    return { sec with parents, members }
  return { snippet with signatureWide, signatureNarrow?, sections }

end DeclSnippet

/-- Standalone single-declaration payload carrying its dense code export table. -/
structure DeclPayload (Export Block : Type) where
  exports : Export
  snippet : DeclSnippet Block
deriving Repr, Inhabited, BEq

/-- Multi-declaration chunk bundling sorted declarations sharing one deduplicated
dense code export table. -/
structure DeclChunk (Export Block : Type) where
  exports : Export
  records : Array (String × DeclSnippet Block) := #[]
deriving Repr, Inhabited, BEq

/-- The record stored under `recordKey` in this chunk. -/
def DeclChunk.record? (chunk : DeclChunk Export Block) (recordKey : String) :
    Option (DeclSnippet Block) :=
  (chunk.records.find? (·.1 == recordKey)).map (·.2)

/-- CSS class, semantic marker, and Lean keyword shown for a declaration. -/
structure DeclPresentation where
  kindClass : String
  kindMarker : String
  keywordText : String
deriving Repr, DecidableEq, Inhabited, BEq

end VersoBlueprint.DeclSnippet

namespace Informal

/-- A Lean status mark shared by headings, declaration badges, the legend and
related blocks. Keep its meaning distinct even when two marks use the same colour. -/
inductive StatusKeyEntry where
  | proved
  | requirementsOpen
  | warning
  | axiomLike
  | missing
  | unassessed
  | awaiting
  | absent
deriving BEq, DecidableEq, Inhabited, Repr

namespace StatusKeyEntry

def symbol : StatusKeyEntry → String
  | .proved => "✓"
  | .requirementsOpen => "◐"
  | .warning => "⚠"
  | .axiomLike => "A"
  | .missing => "!"
  | .unassessed => "?"
  | .awaiting => "…"
  | .absent => "○"

def classSuffix : StatusKeyEntry → String
  | .proved => "proved"
  | .requirementsOpen => "requirements_open"
  | .warning | .unassessed => "warning"
  | .axiomLike => "axiom"
  | .missing => "missing"
  | .awaiting => "awaiting"
  | .absent => "absent"

def meaning : StatusKeyEntry → String
  | .proved => "complete: the Lean code checks, and so does everything it relies on"
  | .requirementsOpen => "the Lean code checks, but something it relies on is unfinished"
  | .warning => "the Lean code is unfinished"
  | .axiomLike => "relies on an axiom-like declaration, so it is assumed rather than proved"
  | .missing => "a Lean declaration named here was not found"
  | .unassessed => "the Lean code has not been assessed"
  | .awaiting => "the declaration awaits capture"
  | .absent => "no Lean code yet"

end StatusKeyEntry

/-- Every Lean status mark a page shows, in the order a legend lists them. Headings, rows,
popups, tooltips and the summary's legend all read their wording here. -/
def statusKey : Array StatusKeyEntry := #[
  .proved, .requirementsOpen, .warning, .axiomLike, .missing, .unassessed, .awaiting, .absent
]

end Informal

namespace VersoBlueprint.DeclSnippet

/-- The part of an occurrence's proof status needed by its header. Full evidence
and locations stay with the occurrence. A missing badge means no badge was requested. -/
inductive DeclHeaderBadge where
  | proved
  | awaiting
  | missing
  | axiomLike
  | containsSorry
  | dependsOnSorry
  | sorryDetected
  | unverified
deriving Repr, DecidableEq, Inhabited, BEq

namespace DeclHeaderBadge

def mark : DeclHeaderBadge → Informal.StatusKeyEntry
  | .proved => .proved
  | .awaiting => .awaiting
  | .missing => .missing
  | .axiomLike => .axiomLike
  | _ => .warning

def className : DeclHeaderBadge → String
  | .proved => "bp_external_decl_ok"
  | .awaiting => "bp_external_decl_awaiting"
  | .missing => "bp_external_decl_missing"
  | _ => "bp_external_decl_sorry"

def headerText : DeclHeaderBadge → String
  | .proved => "complete"
  | .awaiting => "awaiting capture"
  | .missing => "missing"
  | .axiomLike => "axiom-like"
  | .containsSorry => "contains sorry"
  | .dependsOnSorry => "depends on sorry"
  | .sorryDetected => "sorry detected"
  | .unverified => "unverified"

/-- Short label on the declaration summary or a missing declaration row.
A native summary also adds the location of any known sorry. -/
def summaryText (badge : DeclHeaderBadge) : String :=
  match badge with
  | .missing => "missing declaration"
  | .axiomLike => "axiom-like (no body)"
  | .containsSorry => "sorry"
  | _ => badge.headerText

def title (badge : DeclHeaderBadge) : String :=
  let mark := badge.mark
  if mark == .warning then s!"{mark.meaning} ({badge.headerText})" else mark.meaning

def classes (badge : DeclHeaderBadge) : String :=
  s!"bp_external_status_badge bp_external_decl_header_status {badge.className} bp_code_link_status_{badge.mark.classSuffix}"

end DeclHeaderBadge

/-- Occurrence-specific source origin link shown at the end of a declaration header. -/
structure DeclHeaderOrigin where
  /-- `"source"` for workspace code, `"Lean core"` for toolchain modules, or package name. -/
  origin : String := "source"
  /-- Source path or module text shown as tooltip. -/
  text : String
  href? : Option String := none
deriving Repr, DecidableEq, Inhabited, BEq

/-- Effective presentation kind/keyword respecting `#549` body-hidden recovery. -/
def DeclSnippet.presentation (snippet : DeclSnippet Block) : DeclPresentation :=
  let effectiveKind := snippet.originalKind?.getD snippet.declKind
  let safetyPrefix :=
    if snippet.modifiers.contains .«unsafe» then "unsafe "
    else if snippet.modifiers.contains .«partial» then "partial "
    else ""
  match effectiveKind with
  | .«theorem» => { kindClass := "theorem", kindMarker := "theorem", keywordText := "theorem" }
  | .«abbrev» => { kindClass := "def abbrev", kindMarker := "abbrev", keywordText := s!"{safetyPrefix}abbrev" }
  | .«def» => { kindClass := "def", kindMarker := "def", keywordText := s!"{safetyPrefix}def" }
  | .«opaque» => { kindClass := "opaque", kindMarker := "opaque", keywordText := "opaque" }
  | .«axiom» => { kindClass := "axiom", kindMarker := "axiom", keywordText := "axiom" }
  | .«structure» => { kindClass := "structure", kindMarker := "structure", keywordText := "structure" }
  | .«class» => { kindClass := "class", kindMarker := "class", keywordText := "class" }
  | .«inductive» => { kindClass := "inductive", kindMarker := "inductive", keywordText := "inductive" }
  | .ctor => { kindClass := "constructor", kindMarker := "constructor", keywordText := "constructor" }
  | .recursor => { kindClass := "recursor", kindMarker := "recursor", keywordText := "recursor" }
  | .primitive => { kindClass := "primitive", kindMarker := "primitive", keywordText := "primitive" }

/-- A declaration occurrence. Loading a snippet changes only how its record is
located. Its badge, origin and the diagnostic rows are fixed by the producer. -/
inductive DeclRow (Locator Inline : Type) where
  | snippet (locator : Locator)
      (badge : Option DeclHeaderBadge)
      (origin : Option DeclHeaderOrigin)
  | inlineCode (body : Inline)
  | missing (written : String)
  | renderError (written : String) (message : String) (sourceHref : Option String)
deriving Repr, DecidableEq, Inhabited, BEq

/-- Manifest rows carry a revisioned chunk locator until the browser loads it. -/
abbrev DeclPopupItem := DeclRow ChunkLocator ChunkLocator

end VersoBlueprint.DeclSnippet
