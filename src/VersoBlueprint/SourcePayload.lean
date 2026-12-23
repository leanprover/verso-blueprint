/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.ConceptMetadata
public import VersoManual
public import VersoBlueprint.ExternalDeclRender

public section

/-! Provider/source/render primitives. This module installs no Blueprint state
and contains no node representation or completion evaluator. -/

namespace Informal.Data

open Lean
set_option doc.verso true

/-- Where an incompleteness marker appears in a declaration. -/
inductive SorryWhere where
  | statement
  | proof
  /-- A combined footprint proves a gap but cannot attribute it to an axis. -/
  | unknown
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

inductive SorryOrigin where
  | direct
  | dependency
  /-- The available evidence does not distinguish a local hole from a dependency. -/
  | unknown
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/--
One observed axis/origin of incompleteness. Unknowns are evidence limits,
not assertions that either axis contains a direct hole.
{lit}`refs?` stores the number of local source references when known.
-/
structure SorryInfo where
  location : SorryWhere
  refs? : Option Nat := none
  origin : SorryOrigin := .direct
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/-- Why absence of holes could not be verified from the checked environment. -/
inductive VerificationReason where
  | bodyUnavailable
  | declarationUnavailable
  | uncheckedExpression
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/-- Missing verification information, distinct from an observed sorry term. -/
structure VerificationGap where
  location : SorryWhere := .unknown
  declaration : Name := .anonymous
  reason : VerificationReason := .declarationUnavailable
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/-- Known holes and missing verification can coexist on independent axes. -/
structure IncompletenessInfo where
  knownSorry : Array SorryInfo := #[]
  unverified : Array VerificationGap := #[]
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/--
Formalization/proof status for a declaration.
-/
inductive ProvedStatus where
  | proved
  /-- Declaration reference could not be resolved/present at snapshot time. -/
  | missing
  | axiomLike
  /-- A known gap or insufficient coverage to certify absence of gaps. -/
  | incomplete : IncompletenessInfo → ProvedStatus
deriving Repr, DecidableEq, ToJson, FromJson, Quote

instance : Inhabited ProvedStatus := ⟨.incomplete {}⟩

/-- Merge duplicate observations by axis *and* origin. Counts are lower bounds
from overlapping snapshots, so take their maximum instead of adding them. -/
def SorryInfo.mergeEvidence (items : Array SorryInfo) : Array SorryInfo :=
  items.foldl (init := #[]) fun acc item =>
    match acc.findIdx? (fun old => old.location == item.location && old.origin == item.origin) with
    | none => acc.push item
    | some index => acc.modify index fun old =>
      { old with refs? := max old.refs? item.refs? }

/-- Preserve unknown coverage before combining incomplete snapshots. -/
def IncompletenessInfo.withCoverageFallback (info : IncompletenessInfo) : IncompletenessInfo :=
  if info.knownSorry.isEmpty && info.unverified.isEmpty then { info with unverified := #[{}] }
  else info

/-- Conservative union. Verified snapshots are neutral; known evidence and
verification gaps survive merging, including an empty incomplete payload. -/
def ProvedStatus.mergeConservative : ProvedStatus → ProvedStatus → ProvedStatus
  | .missing, _ | _, .missing => .missing
  | .axiomLike, _ | _, .axiomLike => .axiomLike
  | .proved, b => b
  | a, .proved => a
  | .incomplete a, .incomplete b =>
    let a := a.withCoverageFallback
    let b := b.withCoverageFallback
    .incomplete {
      knownSorry := SorryInfo.mergeEvidence (a.knownSorry ++ b.knownSorry),
      unverified := (a.unverified ++ b.unverified).foldl (fun acc gap =>
        if acc.contains gap then acc else acc.push gap) #[] }

@[simp] theorem ProvedStatus.mergeConservative_proved_left (status : ProvedStatus) :
    ProvedStatus.mergeConservative .proved status = status := by
  cases status <;> rfl

@[simp] theorem ProvedStatus.mergeConservative_proved_right (status : ProvedStatus) :
    ProvedStatus.mergeConservative status .proved = status := by
  cases status <;> rfl

theorem ProvedStatus.mergeConservative_eq_proved_iff (a b : ProvedStatus) :
    a.mergeConservative b = .proved ↔ a = .proved ∧ b = .proved := by
  cases a <;> cases b <;> simp [mergeConservative]

/-- Canonical declaration status union, independent of the selected display source. -/
def ProvedStatus.indexByName (observations : Array (Name × ProvedStatus)) : NameMap ProvedStatus :=
  observations.foldl (init := {}) fun statuses (name, status) =>
    let name := name.eraseMacroScopes
    statuses.insert name ((statuses.getD name .proved).mergeConservative status)

/--
A declaration's kind as readers name it: the kind Lean's kernel gave it, with
structures, classes and instances named as such. The kernel alone calls a structure
an inductive type and an instance a definition.
-/
inductive DeclarationKind where
  | defn | thm | axiom | opaque | quot | induct | ctor | recursor
  | «structure» | «class» | «instance»
deriving Repr, Inhabited, BEq, DecidableEq

def DeclarationKind.all : List DeclarationKind :=
  [.defn, .thm, .axiom, .opaque, .quot, .induct, .ctor, .recursor, .structure, .class, .instance]

def DeclarationKind.ofConstantKind : ConstantKind → DeclarationKind
  | .defn => .defn
  | .thm => .thm
  | .axiom => .axiom
  | .opaque => .opaque
  | .quot => .quot
  | .induct => .induct
  | .ctor => .ctor
  | .recursor => .recursor

/-- The kind of `info` in `env`: an instance, class or structure first, else its kernel kind.
An exported module shows a body-hidden theorem or definition as an axiom; its original kind
is used instead. -/
def DeclarationKind.ofConstantInfo (env : Environment) (info : ConstantInfo) : DeclarationKind :=
  if Meta.isInstanceCore env info.name then .instance
  else if isClass env info.name then .class
  else if isStructure env info.name then .structure
  else
    let kernel := ConstantKind.ofConstantInfo info
    .ofConstantKind (if info.isAxiom then (getOriginalConstKind? env info.name).getD kernel else kernel)

def DeclarationKind.text : DeclarationKind → String
  | .defn => "definition"
  | .thm => "theorem"
  | .axiom => "axiom"
  | .opaque => "opaque"
  | .quot => "quotient"
  | .induct => "inductive"
  | .ctor => "constructor"
  | .recursor => "recursor"
  | .structure => "structure"
  | .class => "class"
  | .instance => "instance"

def DeclarationKind.ofText? (text : String) : Option DeclarationKind :=
  DeclarationKind.all.find? (·.text == text)

/-- Generated data names declaration kinds as readers do: `"definition"`, `"theorem"`,
`"structure"` and so on. -/
instance : ToJson DeclarationKind := ⟨fun kind => toJson kind.text⟩

instance : FromJson DeclarationKind where
  fromJson? json := do
    let text ← json.getStr?
    match DeclarationKind.ofText? text with
    | some kind => pure kind
    | none => throw s!"unknown declaration kind '{text}'"

instance : Quote DeclarationKind where
  quote kind := mkCIdent <| match kind with
    | .defn => ``DeclarationKind.defn
    | .thm => ``DeclarationKind.thm
    | .axiom => ``DeclarationKind.axiom
    | .opaque => ``DeclarationKind.opaque
    | .quot => ``DeclarationKind.quot
    | .induct => ``DeclarationKind.induct
    | .ctor => ``DeclarationKind.ctor
    | .recursor => ``DeclarationKind.recursor
    | .structure => ``DeclarationKind.structure
    | .class => ``DeclarationKind.class
    | .instance => ``DeclarationKind.instance

/-- Information about a code block, including Lean-level analysis -/
structure LiterateDef where
  name : Name
  /-- What the declaration is: a definition, theorem, structure, instance and so on. -/
  kind : DeclarationKind
  sourceLocation : SourceLocationResult := .unavailable "Inline Lean declaration source location unavailable"
  commandIndex : Nat := 0
  commandLines : Nat := 1
  provedStatus : ProvedStatus := .incomplete {}
deriving Repr, Inhabited

structure LiterateThm extends LiterateDef
deriving Repr, Inhabited

def ConstantKind.blueprintNodeKind? : ConstantKind → Option NodeKind
  | .defn => some .definition
  | .thm => some .theorem
  | .induct => some .definition
  | .axiom | .opaque | .quot | .ctor | .recursor => none

def ConstantKind.blueprintKindText (kind : ConstantKind) : String :=
  (DeclarationKind.ofConstantKind kind).text

def ConstantInfo.blueprintNodeKind? (info : ConstantInfo) : Option NodeKind :=
  ConstantKind.blueprintNodeKind? (ConstantKind.ofConstantInfo info)

def ConstantInfo.blueprintKindText (info : ConstantInfo) : String :=
  ConstantKind.blueprintKindText (ConstantKind.ofConstantInfo info)

/-- Resolve the stored {name}`NodeKind` for an external Lean reference,
recovering the original declaration kind for exported module axiom views via
{name}`ConstantInfo.originalKind` while preserving {name}`authoredKind` for
axioms, opaques, and unrecovered axiom views. Returns {name}`none` for
unsupported declaration kinds (quotients, constructors, recursors). -/
def ConstantInfo.externalBlueprintNodeKind? (env : Environment) (info : ConstantInfo)
    (authoredKind : NodeKind) : Option NodeKind :=
  match ConstantInfo.blueprintNodeKind? info with
  | some kind => some kind
  | none =>
    match info with
    | .axiomInfo _ =>
      some <| ((ConstantInfo.originalKind env info).bind ConstantKind.blueprintNodeKind?).getD authoredKind
    | .opaqueInfo _ => some authoredKind
    | _ => none

structure Code where
  /-- Module that compiled the declarations in this fence. -/
  moduleName : Name := .anonymous
  definedDefs : Array LiterateDef := #[]
  definedTheorems : Array LiterateThm := #[]
deriving Repr, Inhabited

/-- External markup languages that can be attached to a Blueprint label. -/
inductive ExternalMarkupLanguage where
  | tex
  | markdown
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

def ExternalMarkupLanguage.displayName : ExternalMarkupLanguage → String
  | .tex => "TeX"
  | .markdown => "Markdown"

def ExternalMarkupLanguage.key : ExternalMarkupLanguage → String
  | .tex => "tex"
  | .markdown => "markdown"

instance : ToString ExternalMarkupLanguage where
  toString := ExternalMarkupLanguage.key

/-- Project-relative source location for imported external markup. -/
structure ExternalMarkupLocation where
  path : String
  range : Lean.Lsp.Range
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/-- Key for external markup attached to a Blueprint label. -/
structure ExternalMarkupKey where
  language : ExternalMarkupLanguage
  slot : String
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

def ExternalMarkupKey.compare (a b : ExternalMarkupKey) : Ordering :=
  Ord.compare a.language.key b.language.key |>.then <| Ord.compare a.slot b.slot

instance : Ord ExternalMarkupKey where
  compare := ExternalMarkupKey.compare

/-- External markup payload associated with one language/slot key. -/
structure ExternalMarkupValue where
  raw : String
  location : Option ExternalMarkupLocation := none
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/-- Manifest/display record for one external markup attachment. -/
structure ExternalMarkup where
  language : ExternalMarkupLanguage
  slot : String
  raw : String
  location : Option ExternalMarkupLocation := none
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/-- Default slot for labeled external-markup witness blocks that omit `(slot := ...)`. -/
def defaultExternalMarkupSlot : String := "default"

/-- Ordered, unique external markup attachments keyed by language and slot. -/
structure ExternalMarkupSet where
  entries : Std.TreeMap ExternalMarkupKey ExternalMarkupValue := {}
deriving Repr, Inhabited

def ExternalMarkup.key (markup : ExternalMarkup) : ExternalMarkupKey := {
  language := markup.language
  slot := markup.slot
}

def ExternalMarkup.value (markup : ExternalMarkup) : ExternalMarkupValue := {
  raw := markup.raw
  location := markup.location
}

def ExternalMarkupSet.isEmpty (markup : ExternalMarkupSet) : Bool :=
  markup.entries.isEmpty

def ExternalMarkupSet.find? (markup : ExternalMarkupSet)
    (language : ExternalMarkupLanguage) (slot : String) : Option ExternalMarkupValue :=
  markup.entries.get? { language, slot }

def ExternalMarkupSet.contains (markup : ExternalMarkupSet) (key : ExternalMarkupKey) : Bool :=
  markup.entries.contains key

def ExternalMarkupSet.insert (markup : ExternalMarkupSet) (entry : ExternalMarkup) :
    ExternalMarkupSet :=
  { entries := markup.entries.insert entry.key entry.value }

def ExternalMarkupSet.toArray (markup : ExternalMarkupSet) : Array ExternalMarkup :=
  Id.run do
    let mut out := #[]
    for (key, value) in markup.entries do
      out := out.push {
        language := key.language
        slot := key.slot
        raw := value.raw
        location := value.location
      }
    out

instance : ToJson ExternalMarkupSet where
  toJson markup := toJson markup.toArray

instance : FromJson ExternalMarkupSet where
  fromJson? json := do
    let entries ← fromJson? (α := Array ExternalMarkup) json
    let mut markup : ExternalMarkupSet := {}
    for entry in entries do
      let key := entry.key
      if markup.contains key then
        throw s!"duplicate external markup entry for language '{key.language}' and slot '{key.slot}'"
      markup := markup.insert entry
    pure markup

/-- Traversal payload for all external markup associated with one Blueprint label. -/
structure ExternalMarkupData where
  label : Label
  markup : ExternalMarkupSet := {}
deriving Repr, Inhabited, ToJson, FromJson

inductive ExternalOrigin where
  | directiveLean
  | blueprintAttr
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

inductive ExternalDeclProvenance where
  | inWorkspace (moduleName : Name) (sourcePath : String)
  | outWorkspace (moduleName : Name) (sourcePath? : Option String := none)
  | unknown
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

def ExternalDeclProvenance.moduleName? : ExternalDeclProvenance → Option Name
  | .inWorkspace moduleName _ => some moduleName
  | .outWorkspace moduleName _ => some moduleName
  | .unknown => none

def ExternalDeclProvenance.sourcePath? : ExternalDeclProvenance → Option String
  | .inWorkspace _ sourcePath => some sourcePath
  | .outWorkspace _ sourcePath? => sourcePath?
  | .unknown => none

inductive ExternalDeclLookupError where
  | notPresentAtRegistration
  | notFoundInEnvironment
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

def ExternalDeclLookupError.message : ExternalDeclLookupError → String
  | .notPresentAtRegistration => "name was not present during directive/code-block registration"
  | .notFoundInEnvironment => "name is not present in current environment"

instance {ε α : Type} [ToJson ε] [ToJson α] : ToJson (Except ε α) where
  toJson
    | .ok value => Json.mkObj [("ok", toJson value)]
    | .error err => Json.mkObj [("error", toJson err)]

instance {ε α : Type} [FromJson ε] [FromJson α] : FromJson (Except ε α) where
  fromJson? json := do
    match json.getTag? with
    | some "ok" => return .ok (← fromJson? (← json.getObjVal? "ok"))
    | some "error" => return .error (← fromJson? (← json.getObjVal? "error"))
    | some tag => throw s!"expected `ok` or `error` field in Except JSON, got: {tag}"
    | none => throw s!"expected single-field `ok` or `error` object in Except JSON, got: {json.compress}"

instance [Quote ε] [Quote α] : Quote (Except ε α) where
  quote
    | .ok value => Syntax.mkApp (mkCIdent ``Except.ok) #[quote value]
    | .error error => Syntax.mkApp (mkCIdent ``Except.error) #[quote error]

/--
Reference to an external declaration mentioned by a blueprint node.
{lit}`written` preserves the user spelling, while {lit}`canonical` is scope-erased for
environment lookup and duplicate detection. Declaration names are Lean-owned;
Blueprint label policies must not rewrite them. Rendered HTML fragments live in the
canonical `RenderExternalDeclSnippets` store keyed by `canonical`, not on this record.
-/
structure ExternalRef where
  written : Name
  canonical : Name
  origin : ExternalOrigin := .directiveLean
  /--
  Whether this declaration was present in the Lean environment at the time the
  reference was registered from blueprint markup.
  -/
  present : Bool := true
  /--
  Proof/completeness status observed at registration, if checked then.
  Ordinary chapter references leave checking to project capture.
  -/
  provedStatus : Option ProvedStatus := none
  /--
  Snapshot of declaration provenance metadata.
  -/
  provenance : ExternalDeclProvenance := .unknown
  /--
  Declaration and name spans in zero-based UTF-16 coordinates, when known.
  -/
  range? : Option Lean.Lsp.Range := none
  selectionRange? : Option Lean.Lsp.Range := none
  /--
  What the declaration is, read from the environment at registration: the same kind
  that inline declarations record.
  -/
  kind : DeclarationKind := .defn
  sourceHref? : Option String := none
  /--
  Snapshot of any external declaration rendering error observed at registration.
  `none` means rendering succeeded (or has not failed); the rendered fragment
  itself lives in the canonical `RenderExternalDeclSnippets` store keyed by `canonical`.
  -/
  renderError? : Option Informal.ExternalDeclRenderError := none
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

def ExternalRef.ofName (name : Name) (origin : ExternalOrigin := .directiveLean) : ExternalRef :=
  { written := name, canonical := name.eraseMacroScopes, origin
    renderError? := some (.moduleUnavailable name.eraseMacroScopes) }

/-- Absence at registration is known even when no proof check was performed. -/
def ExternalRef.observedStatus (ref : ExternalRef) : Option ProvedStatus :=
  if ref.present then ref.provedStatus else some .missing

/-- Preserve direct sorry evidence (and syntax-counted reference counts) from
{lit}`original` when refreshing a chapter-elaborated status with a
{name}`ProvedStatus.proved` or {name}`ProvedStatus.incomplete` capture-time
status. Blocking {name}`ProvedStatus.missing` and
{name}`ProvedStatus.axiomLike` capture statuses take precedence over prior
inline evidence. -/
def ProvedStatus.preserveDirectRefCounts (captured original : ProvedStatus) : ProvedStatus :=
  let origDirect : Array SorryInfo := match original with
    | .incomplete orig => orig.knownSorry.filter (·.origin == .direct)
    | _ => #[]
  match captured with
  | .incomplete info =>
    .incomplete { info with knownSorry := SorryInfo.mergeEvidence (info.knownSorry ++ origDirect) }
  | .proved =>
    if origDirect.isEmpty then .proved
    else .incomplete { knownSorry := SorryInfo.mergeEvidence origDirect }
  | other => other

/-- Prefer the resolved declaration's link, then try the authored spelling. -/
def ExternalRef.href? (ref : ExternalRef) (lookup : Name → Option String) : Option String :=
  if ref.present then lookup ref.canonical <|> lookup ref.written else lookup ref.written

/-- A reference awaiting capture contributes no evidence to a source-status merge. -/
def ExternalRef.mergeStatus (previous next : Option ProvedStatus) : Option ProvedStatus :=
  match previous, next with
  | some a, some b => some (a.mergeConservative b)
  | _, _ => previous <|> next

def pushUniqueNativeName (names : Array Name) (name : Name) : Array Name :=
  let name := name.eraseMacroScopes
  pushUnique names name

def Code.definedDeclNames (code : Code) : Array Name :=
  (code.definedDefs.map (·.name) ++ code.definedTheorems.map (·.name)).foldl
    pushUniqueNativeName #[]

structure InformalBody where
  sourceText : Option String := none
  blocks : Array (Verso.Doc.Block Verso.Genre.Manual) := #[]
deriving Repr, Inhabited

def InformalBody.hasBody (data : InformalBody) : Bool :=
  !data.blocks.isEmpty

/-- Stable canonical union; build an ephemeral index once for this incoming group. -/
def ExternalRef.mergeSnapshots (current incoming : Array ExternalRef) : Array ExternalRef := Id.run do
  let mut positions : NameMap Nat := {}
  let mut refs := #[]
  for ref in current ++ incoming do
    let ref := { ref with canonical := ref.canonical.eraseMacroScopes }
    match positions.get? ref.canonical with
    | some i =>
      let previous := refs[i]!
      let selected := if !previous.present && ref.present then ref else previous
      refs := refs.set! i { selected with
        provedStatus := mergeStatus previous.provedStatus ref.provedStatus }
    | none =>
      positions := positions.insert ref.canonical refs.size
      refs := refs.push ref
  return refs

end Informal.Data
