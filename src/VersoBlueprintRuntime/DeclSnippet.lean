/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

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

/-- Collect every dense `code` root index referenced by this snippet. -/
def rootCodeIds (snippet : DeclSnippet Block) : Array Nat := Id.run do
  let mut ids : Array Nat := #[snippet.signatureWide]
  if let some narrow := snippet.signatureNarrow? then
    ids := ids.push narrow
  for sec in snippet.sections do
    ids := ids ++ sec.parents
    for member in sec.members do
      ids := ids.push member.signature
  return ids

/-- Remap all `code` indices in this snippet through `remap`. -/
def remapCodeIds (snippet : DeclSnippet Block) (remap : Nat → Except String Nat) :
    Except String (DeclSnippet Block) := do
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

/-- CSS class, semantic marker, and Lean keyword shown for a declaration. -/
structure DeclPresentation where
  kindClass : String
  kindMarker : String
  keywordText : String
deriving Repr, DecidableEq, Inhabited, BEq

/-- Occurrence-specific status badge shown at the end of a declaration header. -/
structure DeclHeaderBadge where
  /-- Declaration status CSS class, such as `bp_external_decl_sorry`. -/
  className : String
  /-- Status mark suffix, such as `warning` or `proved`. -/
  markSuffix : String
  symbol : String
  title : String
deriving Repr, DecidableEq, Inhabited, BEq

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

/-- Manifest locator pointing a declaration key to its revisioned snippet chunk. -/
structure DeclSnippetLocator where
  /-- Content-hashed chunk filename under `-verso-data/snippets/`. -/
  chunkName : String
  /-- Content revision hash (FNV-1a 64-bit hex) of the encoded chunk JSON. -/
  revision : String
  /-- Canonical declaration record key inside the chunk's `records` array. -/
  recordKey : String
deriving Repr, DecidableEq, Inhabited, BEq

/-- A declaration occurrence. Loading a snippet changes only how its record is
located. Its badge, origin and the diagnostic rows are fixed by the producer. -/
inductive DeclRow (Locator : Type) where
  | snippet (locator : Locator)
      (badge : Option DeclHeaderBadge)
      (origin : Option DeclHeaderOrigin)
  | missing (written : String)
  | renderError (written : String) (message : String) (sourceHref : Option String)
deriving Repr, DecidableEq, Inhabited, BEq

/-- Manifest rows carry a revisioned chunk locator until the browser loads it. -/
abbrev DeclPopupItem := DeclRow DeclSnippetLocator

end VersoBlueprint.DeclSnippet
