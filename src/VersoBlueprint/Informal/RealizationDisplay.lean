/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Report

/-!
A node's realizations and the links between them, shaped for display: cards,
popups, the graph, and the comparison view.

This is a presentation projection of the registry's typed assessment report
(`Realizations.Report.ofRegistry`). It copies results the report already holds
and never evaluates anything itself. Each realization gets a provisional
readable slug (`lean.statement`), because realization keys from
`RealizationKey.forRole` are not readable; a slug from the realization model
will replace it.
-/

namespace Informal.RealizationDisplay

open Lean

/-- A realization's address: its node's label and its slug within that node. -/
structure Address where
  node : String
  slug : String
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A document a realization selects. -/
structure Document where
  /-- The file name, such as `Insertion.v`. The full path is left out: it can hold
  build directories. -/
  name : String
  /-- The captured text, for languages Blueprint has no rendered preview of: not
  Lean, whose code renders from its code blocks, nor prose, which is the block. -/
  text : String := ""
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Something that must hold for a realization to count, with its current result. -/
structure Requirement where
  name : String
  /-- `check`, `review`, `proof` or `proves`. -/
  kind : String
  /-- The declaration a requirement on one declaration concerns. -/
  declaration : String := ""
  /-- The checker of a `check`. -/
  validator : String := ""
  /-- The criterion and reviewer of a `review`. -/
  criterion : String := ""
  reviewer : String := ""
  /-- The declaration proving a `proof` or `proves` requirement. -/
  witness : String := ""
  status : String
  /-- The selected review was made for different content. -/
  reviewOutOfDate : Bool := false
  /-- Why the requirement is not met, as the registry explains it. -/
  problems : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- One realization of a node. -/
structure Realization where
  /-- Unique within the node: `<language>.<role>`, then `-2`, `-3`… for repeats,
  in realization-key order. -/
  slug : String
  language : String
  project : String
  role : String
  /-- Native names of the selected declarations. -/
  declarations : Array String := #[]
  documents : Array Document := #[]
  /-- `complete`, `pending`, `blocked` or `unassessed`, as the registry evaluated it. -/
  status : String
  /-- Local evidence passed, whatever the prerequisites' state. -/
  localComplete : Bool := false
  requirements : Array Requirement := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A named claim of a link, such as "the prose statement corresponds to the Lean one". -/
structure Claim where
  name : String
  interpretation : String
  assumptions : Array String := #[]
  status : String
  /-- A selected review no longer matches the current content. -/
  reviewOutOfDate : Bool := false
  /-- Reviewers named by the claim's required reviews. -/
  reviewers : Array String := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A directed relation between realizations, such as a proof proving a statement. -/
structure Link where
  name : String
  /-- The translation kind, such as `proves` or `correspondence`. -/
  kind : String
  source : Array Address := #[]
  target : Array Address := #[]
  status : String
  reviewOutOfDate : Bool := false
  /-- Reviewers named by the link's own required reviews. -/
  reviewers : Array String := #[]
  claims : Array Claim := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- Everything a node shows about its realizations. Empty when nothing was captured. -/
structure Node where
  realizations : Array Realization := #[]
  /-- Links with an endpoint among this node's realizations. -/
  links : Array Link := #[]
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

private def statusText : Validation.Status → String
  | .unassessed => "unassessed"
  | .pending => "pending"
  | .blocked => "blocked"
  | .complete => "complete"

/-- Lower-case ASCII letters, digits, `_` and `-`; every other run becomes one `-`. -/
private def slugPart (text : String) : String := Id.run do
  let mut out := ""
  for c in text.toList do
    let c := c.toLower
    if c.isAlphanum && c.toNat < 128 || c == '_' then
      out := out.push c
    else if !out.isEmpty && !out.endsWith "-" then
      out := out.push '-'
  return if out.endsWith "-" then (out.dropEnd 1).toString else out

/-- The registry's assessment report, indexed for display, built once per capture. -/
structure Index where
  /-- Document text only: the report exports document keys, not their contents. -/
  registry : Translations.Registry
  report : Realizations.Report.SnapshotReport
  slugs : Std.HashMap Realizations.RealizationKey String := {}
  requirements : Std.HashMap Realizations.RequirementKey Realizations.Report.RequirementReport := {}
  /-- Requirements whose selected review was made for different content. -/
  staleReviews : Std.HashSet Realizations.RequirementKey := {}

def Index.build (registry : Translations.Registry) : Index := Id.run do
  let report := Realizations.Report.ofRegistry registry
  let sorted := report.realizations.qsort (fun a b => compare a.value.key b.value.key == .lt)
  let mut slugs : Std.HashMap Realizations.RealizationKey String := {}
  let mut used : Std.HashMap (Name × String) Nat := {}
  for realization in sorted do
    let realization := realization.value
    let base := s!"{slugPart (realization.context.language.toString (escape := false))}.{slugPart (realization.role.toString (escape := false))}"
    let count := used.getD (realization.key.node, base) 0 + 1
    used := used.insert (realization.key.node, base) count
    slugs := slugs.insert realization.key (if count == 1 then base else s!"{base}-{count}")
  let requirements := report.requirements.foldl (fun map value => map.insert value.value.key value) {}
  let staleReviews := report.evidence.foldl (init := {}) fun stale evidence =>
    let mismatch := evidence.suitability.bind (·.mismatch)
    if evidence.selectedCurrentReview && mismatch == some Realizations.DiagnosticCode.staleContent then
      stale.insert evidence.requirement
    else stale
  return { registry, report, slugs, requirements, staleReviews }

private def Index.address (index : Index) (key : Realizations.RealizationKey) : Address :=
  { node := key.node.toString (escape := false), slug := index.slugs.getD key "" }

private def Index.reviewOutOfDate (index : Index) (required : Array Realizations.RequirementKey) : Bool :=
  required.any index.staleReviews.contains

/-- Reviewers named by required reviews. -/
private def Index.reviewers (index : Index) (required : Array Realizations.RequirementKey) :
    Array String :=
  required.filterMap fun key => do
    let report ← index.requirements[key]?
    match report.value.expected with
    | .review _ reviewer => some (reviewer.toString (escape := false))
    | _ => none

/-- The file name in a document path, before any `#` selection suffix. -/
private def documentName (path : String) : String :=
  let file := (path.splitOn "#").headD path
  (file.splitOn "/").getLastD file

/-- Languages whose content Blueprint renders itself, so their text is not copied. -/
private def rendersOwnContent (language : Name) : Bool :=
  language == `lean || language == `verso

private def Index.document (index : Index) (key : Realizations.DocumentKey) : Document :=
  let text := if rendersOwnContent key.context.language then "" else
    (index.registry.document? key).map (·.text) |>.getD ""
  { name := documentName key.path, text }

private def Index.requirement (index : Index) (key : Realizations.RequirementKey) : Requirement :=
  let name (n : Name) := n.toString (escape := false)
  let declaration := match key.subject with
    | .declaration _ object => object.native
    | _ => ""
  match index.requirements[key]? with
  | none => { name := name key.name, kind := "", declaration, status := statusText .unassessed }
  | some report =>
    let result := report.result
    let base : Requirement := {
      name := name key.name, kind := "", declaration
      status := statusText result.status
      reviewOutOfDate := index.staleReviews.contains key
      problems := if result.complete then #[] else result.diagnostics.map (·.message)
    }
    match report.value.expected with
    | .check validator => { base with kind := "check", validator := name validator }
    | .review criterion reviewer =>
      { base with kind := "review", criterion := name criterion, reviewer := name reviewer }
    | .proof _ witness => { base with kind := "proof", witness := witness.native }
    | .proves witness => { base with kind := "proves", witness := witness.native }

private def Index.realization (index : Index) (report : Realizations.Report.RealizationReport) :
    Realization :=
  let value := report.value
  {
    slug := index.slugs.getD value.key ""
    language := (value.context.language.toString (escape := false))
    project := (value.context.project.toString (escape := false))
    role := (value.role.toString (escape := false))
    declarations := value.declarations.map (·.object.native)
    documents := value.documents.map index.document
    status := statusText report.result.status
    localComplete := report.result.localComplete
    requirements := value.requirements.map index.requirement
  }

private def Index.link (index : Index) (assessed : Realizations.Report.Assessed Translations.Translation) :
    Link :=
  let value := assessed.value
  let claims := index.report.claims.filter (·.value.key.translation == value.key) |>.map fun claim =>
    {
      name := (claim.value.key.name.toString (escape := false))
      interpretation := claim.value.interpretation
      assumptions := claim.value.assumptions
      status := statusText claim.result.status
      reviewOutOfDate := index.reviewOutOfDate claim.value.required
      reviewers := index.reviewers claim.value.required
    }
  {
    name := (value.key.name.toString (escape := false))
    kind := (value.kind.toString (escape := false))
    source := value.source.map (index.address ·.realization)
    target := value.target.map (index.address ·.realization)
    status := statusText assessed.result.status
    reviewOutOfDate := index.reviewOutOfDate value.required
    reviewers := index.reviewers value.required
    claims
  }

/-- The display projection for one node label. -/
def Index.node (index : Index) (label : Name) : Node :=
  let own := index.report.realizations.filter (·.value.key.node == label)
    |>.qsort (fun a b => compare a.value.key b.value.key == .lt)
  let links := index.report.translations.filter fun translation =>
    (translation.value.source ++ translation.value.target).any (·.realization.node == label)
  { realizations := own.map index.realization, links := links.map index.link }

end Informal.RealizationDisplay
