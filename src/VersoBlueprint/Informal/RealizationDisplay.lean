/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Translations

/-!
A node's realizations and the links between them, shaped for display: cards,
popups, the graph, and the comparison view.

This is a presentation projection of the admitted registry. It copies results
the registry already computed and never evaluates anything itself. Each
realization gets a provisional readable slug (`lean.statement`), because
realization keys from `RealizationKey.forRole` are not readable; a slug from the
realization model will replace it.
-/

namespace Informal.RealizationDisplay

open Lean

/-- A realization's address: its node's label and its slug within that node. -/
structure Address where
  node : String
  slug : String
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- One realization of a node. -/
structure Realization where
  /-- Unique within the node: `<language>.<role>`, then `-2`, `-3`… for repeats,
  in realization-key order. -/
  slug : String
  language : String
  project : String
  role : String
  /-- Native names of the selected declarations. Document selections are left
  out: their keys hold build paths, and a prose realization is shown by its block. -/
  declarations : Array String := #[]
  /-- `complete`, `pending`, `blocked` or `unassessed`, as the registry evaluated it. -/
  status : String
  /-- Local evidence passed, whatever the prerequisites' state. -/
  localComplete : Bool := false
deriving Inhabited, Repr, BEq, ToJson, FromJson, Quote

/-- A named claim of a link, such as "the prose statement corresponds to the Lean one". -/
structure Claim where
  name : String
  interpretation : String
  assumptions : Array String := #[]
  status : String
  /-- A selected review no longer matches the current content. -/
  reviewOutOfDate : Bool := false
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

/-- Slugs for every realization in the registry, computed once per capture. -/
structure Index where
  registry : Translations.Registry
  slugs : Std.HashMap Realizations.RealizationKey String := {}

def Index.build (registry : Translations.Registry) : Index := Id.run do
  let sorted := registry.realizations.qsort (fun a b => compare a.key b.key == .lt)
  let mut slugs : Std.HashMap Realizations.RealizationKey String := {}
  let mut used : Std.HashMap (Name × String) Nat := {}
  for realization in sorted do
    let base := s!"{slugPart (realization.context.language.toString (escape := false))}.{slugPart (realization.role.toString (escape := false))}"
    let count := used.getD (realization.key.node, base) 0 + 1
    used := used.insert (realization.key.node, base) count
    slugs := slugs.insert realization.key (if count == 1 then base else s!"{base}-{count}")
  return { registry, slugs }

private def Index.address (index : Index) (key : Realizations.RealizationKey) : Address :=
  { node := key.node.toString (escape := false), slug := index.slugs.getD key "" }

/-- A required review whose selected judgment was made for different content. -/
private def Index.reviewOutOfDate (index : Index) (required : Array Realizations.RequirementKey) : Bool :=
  required.any fun key => Id.run do
    let some requirement := index.registry.requirement? key | return false
    let .ok (some judgment) := index.registry.selectedReview key | return false
    let some evidence := index.registry.evidence.find? (·.id == judgment) | return false
    let some binding := index.registry.bindingFor key | return false
    return evidence.mismatch? requirement binding == some "stale-content"

private def Index.realization (index : Index) (value : Realizations.Realization) : Realization :=
  let result := index.registry.resultFor (.realization value.key)
  {
    slug := index.slugs.getD value.key ""
    language := (value.context.language.toString (escape := false))
    project := (value.context.project.toString (escape := false))
    role := (value.role.toString (escape := false))
    declarations := value.declarations.map (·.object.native)
    status := statusText result.status
    localComplete := result.localComplete
  }

private def Index.link (index : Index) (value : Translations.Translation) : Link :=
  let claims := index.registry.claims.filter (·.key.translation == value.key) |>.map fun claim =>
    {
      name := (claim.key.name.toString (escape := false))
      interpretation := claim.interpretation
      assumptions := claim.assumptions
      status := statusText (index.registry.resultFor (.claim claim.key)).status
      reviewOutOfDate := index.reviewOutOfDate claim.required
    }
  {
    name := (value.key.name.toString (escape := false))
    kind := (value.kind.toString (escape := false))
    source := value.source.map (index.address ·.realization)
    target := value.target.map (index.address ·.realization)
    status := statusText (index.registry.resultFor (.translation value.key)).status
    reviewOutOfDate := index.reviewOutOfDate value.required
    claims
  }

/-- The display projection for one node label. -/
def Index.node (index : Index) (label : Name) : Node :=
  let own := index.registry.realizations.filter (·.key.node == label)
    |>.qsort (fun a b => compare a.key b.key == .lt)
  let links := index.registry.translations.filter fun translation =>
    (translation.source ++ translation.target).any (·.realization.node == label)
  { realizations := own.map index.realization, links := links.map index.link }

end Informal.RealizationDisplay
