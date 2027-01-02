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
    .ofConstantKind ((ConstantInfo.originalKind env info).getD (ConstantKind.ofConstantInfo info))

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
deriving Repr, Inhabited, DecidableEq, Hashable, ToJson, FromJson, Quote

def ExternalDeclProvenance.moduleName? : ExternalDeclProvenance → Option Name
  | .inWorkspace moduleName _ => some moduleName
  | .outWorkspace moduleName _ => some moduleName
  | .unknown => none

def ExternalDeclProvenance.sourcePath? : ExternalDeclProvenance → Option String
  | .inWorkspace _ sourcePath => some sourcePath
  | .outWorkspace _ sourcePath? => sourcePath?
  | .unknown => none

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

/-- Facts that only a selected declaration can supply. Proof evidence and
rendering errors are optional because they may first be observed at capture. -/
structure DeclarationBinding where
  canonical : Name
  kind : DeclarationKind := .defn
  provedStatus : Option ProvedStatus := none
  provenance : ExternalDeclProvenance := .unknown
  range? : Option Lean.Lsp.Range := none
  selectionRange? : Option Lean.Lsp.Range := none
  sourceHref? : Option String := none
  renderError? : Option Informal.ExternalDeclRenderError := none
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

/-- A written request has a binding only when elaboration selected a declaration.
An unresolved spelling can label a missing request but cannot supply evidence. -/
structure ExternalRef where
  written : Name
  origin : ExternalOrigin := .directiveLean
  binding? : Option DeclarationBinding
deriving Repr, Inhabited, DecidableEq, ToJson, FromJson, Quote

namespace ExternalRef

def missing (written : Name) (origin : ExternalOrigin := .directiveLean) : ExternalRef :=
  { written, origin, binding? := none }

/-- Build a reference from an already selected declaration. -/
def ofName (name : Name) (origin : ExternalOrigin := .directiveLean) : ExternalRef :=
  { written := name, origin, binding? := some {
    canonical := name
    renderError? := some (.moduleUnavailable name) } }

def present (ref : ExternalRef) : Bool := ref.binding?.isSome
def boundName? (ref : ExternalRef) : Option Name := ref.binding?.map (·.canonical)

/-- Name for reporting requests. Use snapshotKey for identity and boundName? for declarations. Declaration
lookups must use the binding itself. -/
def requestName (ref : ExternalRef) : Name := ref.boundName?.getD ref.written

def provenance (ref : ExternalRef) := (ref.binding?.map (·.provenance)).getD .unknown
def range? (ref : ExternalRef) := ref.binding?.bind (·.range?)
def selectionRange? (ref : ExternalRef) := ref.binding?.bind (·.selectionRange?)
def sourceHref? (ref : ExternalRef) := ref.binding?.bind (·.sourceHref?)
def renderError? (ref : ExternalRef) := ref.binding?.bind (·.renderError?)
def provedStatus (ref : ExternalRef) := ref.binding?.bind (·.provedStatus)
def observedStatus (ref : ExternalRef) : Option ProvedStatus :=
  if ref.present then ref.provedStatus else some .missing

def mapBinding (ref : ExternalRef) (f : DeclarationBinding → DeclarationBinding) : ExternalRef :=
  { ref with binding? := ref.binding?.map f }

def withStatus (ref : ExternalRef) (status : Option ProvedStatus) : ExternalRef :=
  ref.mapBinding fun b => { b with provedStatus := status }

end ExternalRef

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

/-- Only the selected declaration can provide a link. -/
def ExternalRef.href? (ref : ExternalRef) (lookup : Name → Option String) : Option String :=
  ref.boundName?.bind lookup

/-- A reference awaiting capture contributes no evidence to a source-status merge. -/
def ExternalRef.mergeStatus (previous next : Option ProvedStatus) : Option ProvedStatus :=
  match previous, next with
  | some a, some b => some (a.mergeConservative b)
  | _, _ => previous <|> next

def pushUniqueNativeName (names : Array Name) (name : Name) : Array Name :=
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

/-- Unresolved spellings and selected declarations occupy separate namespaces.
The discriminator is derived from the binding and never stored. -/
def ExternalRef.snapshotKey (ref : ExternalRef) : Name × Bool :=
  (ref.requestName, ref.present)

private def snapshotStep
    (state : Std.HashMap (Name × Bool) Nat × Array ExternalRef) (ref : ExternalRef) :
    Std.HashMap (Name × Bool) Nat × Array ExternalRef :=
  let (positions, refs) := state
  match positions[ref.snapshotKey]? with
  | some i =>
    let previous := refs[i]!
    let status := ExternalRef.mergeStatus previous.provedStatus ref.provedStatus
    (positions, refs.set! i (previous.withStatus status))
  | none => (positions.insert ref.snapshotKey refs.size, refs.push ref)

/-- Stable union of requests. A declaration cannot satisfy a missing reference
just because it happens to have the same name. -/
def ExternalRef.mergeSnapshots (current incoming : Array ExternalRef) : Array ExternalRef :=
  ((current ++ incoming).foldl snapshotStep ({}, #[])).2

end Informal.Data
