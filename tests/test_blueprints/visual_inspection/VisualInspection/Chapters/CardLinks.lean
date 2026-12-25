import Verso
import VersoManual
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring

open Verso.Genre
open Verso.Genre.Manual
open Informal
open Informal.Realizations Informal.Validation Informal.Translations

namespace VisualInspection.CardLinks

private def project : Lean.Name := `VisualInspection
private def part (node format role : Lean.Name) : RealizationKey := ⟨node, project, format, role⟩
private def sorted (format role : Lean.Name) : RealizationKey := part `links_sort format role
private def rocqDocument : DocumentKey := ⟨⟨some `rocq, project⟩, "Rocq/Insertion.v"⟩
private def claimOf (link : Lean.Name) : ClaimKey := ⟨.authored project link, `statement⟩
private def reviewOf (link : Lean.Name) : RequirementKey := .named (.claim (claimOf link)) `review

run_cmd Lean.Elab.Command.liftCoreM <| Authoring.configureProject project

-- MOCK links, claims and reviews: nobody reviewed anything here.
run_cmd Lean.Elab.Command.liftCoreM <| Authoring.stage `visualInspectionLinks {
  sources := #[{ key := rocqDocument, format := `rocq }]
  realizations := #[`statement, `proof].map fun role =>
    { key := sorted `rocq role, context := rocqDocument.context, body := .materialized #[] #[rocqDocument] }
  translations := #[
    { key := (claimOf `prose).translation, kind := .correspondence,
      source := #[{ realization := sorted `verso `statement }], target := #[{ realization := sorted `lean `statement }] },
    { key := (claimOf `rocq).translation, kind := .correspondence,
      source := #[{ realization := sorted `rocq `statement }], target := #[{ realization := sorted `lean `statement }] },
    { key := .authored project `rocqProof, kind := .proves,
      source := #[{ realization := sorted `rocq `proof }], target := #[{ realization := sorted `rocq `statement }] },
    { key := .authored project `special_case, kind := .correspondence,
      source := #[{ realization := sorted `verso `statement }],
      target := #[{ realization := part `links_general `verso `statement }] }]
  claims := #[
    { key := claimOf `prose, required := #[reviewOf `prose]
      interpretation := "The prose statement says what the Lean statement says." },
    { key := claimOf `rocq, required := #[reviewOf `rocq]
      interpretation := "The Rocq statement is the Lean statement for lists of positive numbers, read through Pos.to_nat."
      assumptions := #["List elements are positive: Rocq uses positive, Lean uses Nat, which also contains 0."] }]
  requirements := #[
    { key := reviewOf `prose, expected := .review `mathematicalCorrespondence `AliceMock },
    { key := reviewOf `rocq, expected := .review `mathematicalCorrespondence `BobMock }]
  -- Recorded for other content, so it shows as out of date.
  reviews := #[{
    id := `aliceMockReview, requirement := reviewOf `prose, binding := "vbp-binding-sha256-v6:0000"
    observation := {
      criterion := `mathematicalCorrespondence, reviewer := `AliceMock, outcome := .passed
      explanation := "MOCK judgment; not a human review" } }]
  reviewSelections := #[{ requirement := reviewOf `prose, judgment := some `aliceMockReview }] }

end VisualInspection.CardLinks

#doc (Manual) "Card Links" =>

A node can exist in several forms, such as prose, Lean and Rocq, and links say how
they relate. The links, claims and reviews in this chapter are MOCK data staged
through `Informal.Realizations.Authoring`. Nobody reviewed anything here, and the
Rocq code is not checked.

What to check:

* Each link is one line under the statement, with its state.
* A link that claims something opens in place, with or without JavaScript.
* A link between two nodes is on both cards.
* "Open work" gives the reason for each unfinished link, under the same name.
* A card without links looks the same as in the other chapters.

:::theorem "links_sort"
For every list $`l`, insertion sort returns a permutation of $`l`.
:::

```lean "links_sort"
theorem linksSort (l : List Nat) : l.reverse.Perm l :=
  List.reverse_perm l
```

:::theorem "links_general"
Every sorting function returns a permutation of its input.
:::

:::definition "links_none"
A node without links.
:::

{blueprint_node "links_sort"}
