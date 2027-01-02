/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import VersoManual.Bibliography
import Vir.Package.Name
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.Block.Model
public import VersoBlueprint.Lib.HtmlId

public section

open Lean Elab Command
open Verso Doc Elab
open Verso.Genre Manual
open Verso.ArgParse

namespace Informal.Cite

open Verso.Genre.Manual.Bibliography

def parseBibLabel (s : String) : Name :=
  let s := s.trimAscii.toString
  let n := s.toName
  if n.isAnonymous then Name.mkSimple s else n

def normalizeLabel (label : String) : String :=
  (parseBibLabel label).toString

/-- Identity shared by the bibliography row and previews of a registered work.
Keep name components distinct and use a fragment-safe separator. -/
def citationAnchorId (label : String) : String :=
  (Vir.nameKey (parseBibLabel label)).replace "/" "_"

/-- The entry fragment shared by inline citations and their bibliography rows. -/
def bibliographyEntryId (label : String) : String :=
  s!"bp-bib-{citationAnchorId label}"

/-- A direct citation reserves its declaration name without adding a bibliography row.
Only an explicit attribute can promote that same declaration to a listed work. -/
private structure Binding where
  label : Name
  decl : Name
  listed : Bool

private structure Registry where
  byLabel : Lean.NameMap Binding := {}
  localEntries : Array Binding := #[]
deriving Inhabited

private def bindLabel (bindings : Lean.NameMap Binding) (entry : Binding) :
    Except String (Lean.NameMap Binding) := do
  if let some prev := bindings.find? entry.label then
    if prev.decl != entry.decl then
      throw s!"Conflicting bibliography label '{entry.label}' for '{prev.decl}' and '{entry.decl}'. Use distinct labels."
    if prev.listed || !entry.listed then return bindings
  return bindings.insert entry.label entry

private initialize bibExt : PersistentEnvExtension Binding Empty Registry ←
  registerPersistentEnvExtension {
    mkInitial := pure {}
    addImportedFn := fun modules => do
      let mut byLabel := {}
      for entries in modules do
        for entry in entries do
          byLabel ← IO.ofExcept (bindLabel byLabel entry)
      pure { byLabel }
    addEntryFn := fun _ impossible => nomatch impossible
    exportEntriesFn := fun st => st.localEntries
  }

/-- Reserve the label at elaboration so importing a chapter preserves exactly
the declaration its inline citation used, even without a bibliography block. -/
def registerBinding (label decl : Name) (listed : Bool) : CoreM Unit := do
  let entry : Binding := { label, decl, listed }
  let st := bibExt.getState (← getEnv)
  let byLabel ← ofExcept (bindLabel st.byLabel entry)
  modifyEnv fun env => bibExt.setState env { byLabel, localEntries := st.localEntries.push entry }

def lookupDecl? (env : Environment) (label : String) : Option Name :=
  ((bibExt.getState env).byLabel.find? (parseBibLabel label)).map (·.decl)

def allBibEntries (env : Environment) : List (String × Name) :=
  let entries := (bibExt.getState env).byLabel.toArray.filterMap fun (label, entry) =>
    if entry.listed then some (label.toString, entry.decl) else none
  let entries := Array.qsort entries (fun a b => a.1 < b.1)
  Array.toList entries

inductive CitePartKind where
  | chapter
  | section
  | theorem
  | proposition
  | lemma
  | corollary
  | page
  | equation
  | figure
deriving Inhabited, Repr, BEq, FromJson, ToJson, Quote

def CitePartKind.parse? (s : String) : Option CitePartKind :=
  match s.trimAscii.toString.toLower with
  | "chapter" | "ch" => some .chapter
  | "section" | "sec" => some .section
  | "theorem" | "thm" => some .theorem
  | "proposition" | "prop" => some .proposition
  | "lemma" | "lem" => some .lemma
  | "corollary" | "cor" => some .corollary
  | "page" | "p" | "pp" => some .page
  | "equation" | "eq" => some .equation
  | "figure" | "fig" => some .figure
  | _ => none

def CitePartKind.text : CitePartKind → String
  | .chapter => "Chapter"
  | .section => "Section"
  | .theorem => "Theorem"
  | .proposition => "Proposition"
  | .lemma => "Lemma"
  | .corollary => "Corollary"
  | .page => "p."
  | .equation => "Equation"
  | .figure => "Figure"

inductive CitationStyle where
  | textual
  | parenthetical
  | here
deriving Inhabited, Repr, BEq, FromJson, ToJson, Quote

structure CiteItem where
  label : String
  citation : Citable
deriving FromJson, ToJson

/-- Use the registry's exact constant even when the chapter shadows its name. -/
meta def CiteItem.mkTerm [Monad m] [MonadQuotation m] (label : String) (decl : Name) :
    m (TSyntax `term) :=
  `(Informal.Cite.CiteItem.mk $(quote label) $(mkCIdent decl))

/--
Serialized payload for one bibliography citation inline.

This keeps the citation targets plus any locator information (`kind` / `index`)
so traversal can later register reverse-usage metadata for the bibliography panel.
-/
structure CiteInlineData where
  citations : List CiteItem := []
  style : CitationStyle := .parenthetical
  kind : Option CitePartKind := none
  index : Option String := none
deriving Inhabited, FromJson, ToJson

/--
One numbered document location extracted from the current part-header stack.

`number` is already normalized to display text because the underlying Manual
numbering can be numeric or alphabetic (for example appendices).
-/
structure HeaderLocation where
  title : String
  number : Option String := none
deriving Inhabited, FromJson, ToJson

/--
Reference to the informal block surrounding a bibliography citation use site.

The label and facet identify the use site; its kind and number come from the
shared rendering registry when the citation summary is displayed.
-/
structure TheoremContext where
  label : Informal.Data.Label
  isProof : Bool := false
deriving Inhabited, FromJson, ToJson

/--
Structured location summary for a bibliography citation use.

This is intentionally stored as data rather than preformatted text so the final
"Cited from" panel can render numbering using the same block-numbering policy as
the main blueprint HTML.
-/
structure CitationSummary where
  chapter : Option HeaderLocation := none
  sectionLoc : Option HeaderLocation := none
  theoremCtx : Option TheoremContext := none
  documentName : Option String := none
deriving Inhabited, FromJson, ToJson

/-- One authored citation occurrence. Verso's external tag supplies its destination. -/
structure CitationUse where
  id : Verso.Multi.InternalId
  summary : CitationSummary
  kind : Option CitePartKind := none
  index : Option String := none
deriving FromJson, ToJson

/-- Traversal indexes each cited work by its registered label. The work supplies
one preview, even when the bibliography is absent. Its uses supply backlinks. -/
structure CitedWork where
  citation : Citable
  uses : Array CitationUse := #[]
deriving FromJson, ToJson

private partial def inlineToPlain : Doc.Inline Manual → String
  | .text s | .code s | .math _ s => s
  | .bold xs | .emph xs | .concat xs | .other _ xs | .link xs _ =>
    xs.toList.foldl (init := "") fun acc x => acc ++ inlineToPlain x
  | .linebreak .. => " "
  | .footnote _ xs => xs.toList.foldl (init := "") fun acc x => acc ++ inlineToPlain x
  | .image alt _ => alt

private def authorText (c : Citable) : String :=
  let last (x : Doc.Inline Manual) := inlineToPlain (Bibliography.lastName x)
  match c.authors.toList with
  | [] => "?"
  | [a] => last a
  | [a, b] => s!"{last a} and {last b}"
  | a :: _ => s!"{last a} et al."

def normalizedLocatorIndex (index : Option String) : Option String :=
  match index.map (·.trimAscii.toString) with
  | some i =>
    if i.isEmpty then Option.none else some i
  | Option.none => Option.none

def locatorText (kind : Option CitePartKind) (index : Option String) : Option String :=
  let index := normalizedLocatorIndex index
  match kind, index with
  | Option.none, Option.none => Option.none
  | some k, Option.none => some k.text
  | Option.none, some i => some i
  | some k, some i =>
    some s!"{k.text} {i}"

/-- Arrange citation pieces, the locator and an authored note in the order every
output uses. `group` wraps a composite part, such as an HTML span; text outputs
pass `id`. -/
def CiteInlineData.layout [Append α] (cfg : CiteInlineData) (text : String → α) (group : α → α)
    (pieces : List α) (note? : Option α) : α :=
  let body := match pieces with
    | [] => text ""
    | first :: rest => rest.foldl (init := first) fun acc piece => acc ++ group (text "; ") ++ piece
  let core := match locatorText cfg.kind cfg.index with
    | some loc => group (body ++ text ", " ++ group (text loc))
    | none => body
  match cfg.style, note? with
  | .parenthetical, none => group (text "(" ++ core ++ text ")")
  | .parenthetical, some note => group (text "(" ++ core ++ text ", " ++ note ++ text ")")
  | .textual, none | .here, none => core
  | .textual, some note | .here, some note => group (core ++ text ", " ++ note)

def pieceText (style : CitationStyle) (c : Citable) : String :=
  let who := authorText c
  let year := c.year
  match style with
  | .textual => s!"{who} ({year})"
  | .parenthetical | .here => s!"{who}, {year}"

/-- The work determines the body and its destination. Style and notes stay
inline, and the trigger supplies the locator for this occurrence. -/
def CiteItem.previewKey (item : CiteItem) : String :=
  s!"bp-cite-{citationAnchorId item.label}"

def CiteItem.previewTitle (item : CiteItem) : String :=
  s!"Bibliography: {item.label}"

def CiteInlineData.previewEyebrow (cfg : CiteInlineData) : String :=
  match locatorText cfg.kind cfg.index with
  | none => "Citation"
  | some loc => s!"Citation · {loc}"

def Inline.bpCite (citations : List CiteItem) (style : CitationStyle := .parenthetical)
    (kind : Option CitePartKind := none) (index : Option String := none) : Manual.Inline where
  data := toJson ({ citations, style, kind, index } : CiteInlineData)

end Informal.Cite
