import Verso
import VersoManual
import VersoBlueprint
import VersoBlueprint.Realizations.Authoring

open Verso.Genre
open Verso.Genre.Manual
open Informal
open Informal.Realizations Informal.Validation Informal.Translations

namespace VisualInspection.Realizations

private def project : Lean.Name := `VisualInspection
private def node : Lean.Name := Lean.Name.mkSimple "realization_sort_perm"
private def account (format role : Lean.Name) : RealizationKey := ⟨node, project, format, role⟩
private def rocqDocument : DocumentKey := ⟨⟨some `rocq, project⟩, "Rocq/Insertion.v"⟩
private def leanStatement := account `lean `statement
private def proseStatement := account `verso `statement
private def rocqStatement := account `rocq `statement
private def rocqProof := account `rocq `proof
private def proseClaim : ClaimKey := ⟨.authored project `proseStatement, `statement⟩
private def rocqClaim : ClaimKey := ⟨.authored project `rocqStatement, `statement⟩
private def proseReview : RequirementKey := .named (.claim proseClaim) `aliceReview
private def rocqReview : RequirementKey := .named (.claim rocqClaim) `bobReview

-- A node attaching an existing declaration, with a plain-text reader statement,
-- shaped like a downstream project's reader pilot. The reader text is prose: no formal
-- system, in its own `reader` format.
private def externalNode : Lean.Name := Lean.Name.mkSimple "realization_external"
private def readerDocument : DocumentKey := ⟨⟨none, project⟩, "Reader/realization_external.txt"⟩
private def readerStatement : RealizationKey := ⟨externalNode, project, `reader, `statement⟩
private def externalLean : RealizationKey := ⟨externalNode, project, `lean, `statement⟩
private def readerClaim : ClaimKey := ⟨.authored project `readerCorrespondence, `statement⟩
private def readerReview : RequirementKey := .named (.claim readerClaim) `carolReview

-- A string label with a dot, which is one name component, not a namespace.
private def dottedNode : Lean.Name := Lean.Name.mkSimple "realization.dotted"
private def dottedClaim : ClaimKey := ⟨.authored project `dottedProse, `statement⟩
private def dottedReview : RequirementKey := .named (.claim dottedClaim) `danReview
-- An authored Markdown statement beside the block's own Verso statement.
private def dottedMarkdownDocument : DocumentKey := ⟨⟨none, project⟩, "Reader/realization.dotted.md"⟩
private def dottedMarkdown : RealizationKey := ⟨dottedNode, project, `markdown, `statement⟩
private def dottedMarkdownClaim : ClaimKey := ⟨.authored project `dottedMarkdown, `statement⟩
private def dottedMarkdownReview : RequirementKey := .named (.claim dottedMarkdownClaim) `danMarkdownReview

-- A declaration attached to both the statement and the proof, which gives the card two
-- Lean panels, with Rocq beside it.
private def twiceNode : Lean.Name := Lean.Name.mkSimple "realization_attached_twice"
private def appendDocument : DocumentKey := ⟨⟨some `rocq, project⟩, "Rocq/Append.v"⟩
private def twiceRocq : RealizationKey := ⟨twiceNode, project, `rocq, `statement⟩
-- Lean attached only to the proof, so the proof's panel is the card's only one.
private def proofOnlyNode : Lean.Name := Lean.Name.mkSimple "realization_proof_only"
private def proofOnlyRocq : RealizationKey := ⟨proofOnlyNode, project, `rocq, `statement⟩
-- Native prose rewritten from a Markdown extraction the block keeps, linked to it.
private def rewriteNode : Lean.Name := Lean.Name.mkSimple "realization_rewrite"
-- An alternative Verso statement registered beside the block's own, linked to it,
-- and a planning stub for a docstring statement, which has no text yet.
private def alternativeNode : Lean.Name := Lean.Name.mkSimple "realization_alternative"

run_cmd Lean.Elab.Command.liftCoreM do
  let text := "An alternative statement."
  let body : Informal.Data.InformalBody := { sourceText := some text, blocks := #[.para #[.text text]] }
  let source ← Informal.Environment.sourceAt alternativeNode `alternative (some `statement) none `verso
    (.prose body) Lean.Syntax.missing
  let stub : RealizationKey := ⟨alternativeNode, project, `versodocstring, `statement⟩
  let some _ ← Informal.Environment.contribute alternativeNode
      { sources := #[source], planning := #[(stub, ⟨none, project⟩)] }
    | throwError "Could not register the alternative statement"

run_cmd Lean.Elab.Command.liftCoreM <| Authoring.configureProject project

-- MOCK links, claims and reviews: nobody reviewed anything here.
run_cmd Lean.Elab.Command.liftCoreM <| Authoring.stage `visualInspectionRealizations {
  sources := #[{ key := rocqDocument, format := `rocq }, { key := readerDocument, format := `reader },
    { key := dottedMarkdownDocument, format := `markdown }, { key := appendDocument, format := `rocq }]
  realizations := #[
    { key := readerStatement, context := readerDocument.context,
      body := .materialized #[] #[readerDocument] },
    { key := rocqStatement, context := rocqDocument.context,
      body := .materialized #[] #[rocqDocument] },
    { key := rocqProof, context := rocqDocument.context,
      body := .materialized #[] #[rocqDocument] },
    { key := dottedMarkdown, context := dottedMarkdownDocument.context,
      body := .materialized #[] #[dottedMarkdownDocument] },
    { key := twiceRocq, context := appendDocument.context,
      body := .materialized #[] #[appendDocument] },
    { key := proofOnlyRocq, context := appendDocument.context,
      body := .materialized #[] #[appendDocument] }]
  translations := #[
    { key := .authored project `rocqProof, kind := .proves,
      source := #[{ realization := rocqProof }], target := #[{ realization := rocqStatement }] },
    { key := proseClaim.translation, kind := .correspondence,
      source := #[{ realization := proseStatement }], target := #[{ realization := leanStatement }] },
    { key := rocqClaim.translation, kind := .correspondence,
      source := #[{ realization := rocqStatement }], target := #[{ realization := leanStatement }] },
    { key := readerClaim.translation, kind := .correspondence,
      source := #[{ realization := readerStatement }], target := #[{ realization := externalLean }] },
    { key := dottedClaim.translation, kind := .correspondence,
      source := #[{ realization := ⟨dottedNode, project, `verso, `statement⟩ }],
      target := #[{ realization := ⟨dottedNode, project, `lean, `statement⟩ }] },
    { key := dottedMarkdownClaim.translation, kind := .correspondence,
      source := #[{ realization := dottedMarkdown }],
      target := #[{ realization := ⟨dottedNode, project, `lean, `statement⟩ }] },
    { key := .authored project `rewriteExtraction, kind := .correspondence,
      source := #[{ realization := ⟨rewriteNode, project, `markdown, `statement⟩ }],
      target := #[{ realization := ⟨rewriteNode, project, `verso, `statement⟩ }] },
    { key := .authored project `alternativeStatement, kind := .correspondence,
      source := #[{ realization := ⟨alternativeNode, `alternative, `verso, `statement⟩ }],
      target := #[{ realization := ⟨alternativeNode, project, `verso, `statement⟩ }] }]
  claims := #[
    { key := proseClaim, required := #[proseReview]
      interpretation := "The prose statement says what the Lean statement says." },
    { key := rocqClaim, required := #[rocqReview]
      interpretation := "The Rocq statement is the Lean statement for lists of positive numbers, read through Pos.to_nat."
      assumptions := #["List elements are positive: Rocq uses positive, Lean uses Nat, which also contains 0."] },
    { key := readerClaim, required := #[readerReview]
      interpretation := "The reader statement restates the attached Lean theorem." },
    { key := dottedClaim, required := #[dottedReview]
      interpretation := "The prose statement says what the Lean statement says." },
    { key := dottedMarkdownClaim, required := #[dottedMarkdownReview]
      interpretation := "The Markdown statement says what the Lean statement says." }]
  requirements := #[
    { key := proseReview, expected := .review `mathematicalCorrespondence `AliceMock },
    { key := rocqReview, expected := .review `mathematicalCorrespondence `BobMock },
    { key := readerReview, expected := .review `mathematicalCorrespondence `CarolMock },
    { key := dottedReview, expected := .review `mathematicalCorrespondence `DanMock },
    { key := dottedMarkdownReview, expected := .review `mathematicalCorrespondence `DanMock }]
  -- Recorded for other content, so it shows as out of date.
  reviews := #[{
    id := `aliceMockReview, requirement := proseReview, binding := "vbp-binding-sha256-v6:0000"
    observation := {
      criterion := `mathematicalCorrespondence, reviewer := `AliceMock, outcome := .passed
      explanation := "MOCK judgment; not a human review" } }]
  reviewSelections := #[{ requirement := proseReview, judgment := some `aliceMockReview }] }

/-- Appending two lists adds their lengths. -/
theorem lengthAppendMock (l m : List Nat) : (l ++ m).length = l.length + m.length :=
  List.length_append

end VisualInspection.Realizations

#doc (Manual) "Realizations" =>

A node can have several realizations: its prose, Lean code, and code in other
languages, linked by claims that one corresponds to another.

The links, claims and reviews in this chapter are MOCK data staged through
`Informal.Realizations.Authoring`, since Blueprint documents cannot write them
yet. Nobody reviewed anything here. The Rocq code is shown, not checked.

What to check:

* The heading's Lean mark keeps meaning the Lean code's status; its "+1" says
  the card can show another language, which its preview shows on the card.
* The card's links are pills under the statement, open ones first: each says
  what it relates and whether its review is current, and opens in place.
* A node with only Lean code looks the same as in the other chapters.
* A node attaching an existing declaration compares its signature with a
  plain-text reader statement, which wraps.
* A node whose Lean code is split over two blocks shows its layers once, in the
  first block.
* A node whose label has a dot compares its prose statement with its Lean one, and
  a Markdown statement beside it with its own text.
* A node attaching one declaration to its statement and its proof shows its layers
  once, in the statement's panel; one attaching it to its proof alone shows them in
  the proof's.

:::definition "realization_insertion_sort"
Insertion sort inserts each element of a list into the sorted rest.
:::

```lean "realization_insertion_sort"
def orderedInsert (a : Nat) : List Nat → List Nat
  | [] => [a]
  | b :: l => if a ≤ b then a :: b :: l else b :: orderedInsert a l

def insertionSort : List Nat → List Nat
  | [] => []
  | b :: l => orderedInsert b (insertionSort l)
```

:::theorem "realization_sort_perm" (uses := "realization_insertion_sort")
For every list $`l`, insertion sort returns a permutation of $`l`.
:::

:::proof "realization_sort_perm"
Induct on $`l`; inserting one element into a list permutes it.
:::

```lean "realization_sort_perm"
theorem orderedInsert_perm (a : Nat) (l : List Nat) : (orderedInsert a l).Perm (a :: l) := by
  induction l with
  | nil => exact List.Perm.refl _
  | cons b l ih =>
    unfold orderedInsert
    split
    · exact List.Perm.refl _
    · exact (ih.cons b).trans (List.Perm.swap a b l)
```

```lean "realization_sort_perm"
theorem insertionSort_perm (l : List Nat) : (insertionSort l).Perm l := by
  induction l with
  | nil => exact List.Perm.refl _
  | cons b l ih => exact (orderedInsert_perm b _).trans (ih.cons b)
```

:::theorem "realization_external" (lean := "VisualInspection.Realizations.lengthAppendMock")
Appending two lists adds their lengths.
:::

:::lemma_ "realization.dotted"
Reversing a list twice gives the list back.
:::

```lean "realization.dotted"
theorem reverseReverseMock (l : List Nat) :
    l.reverse.reverse = l :=
  List.reverse_reverse l
```

:::lemma_ "realization_attached_twice" (lean := "VisualInspection.Realizations.lengthAppendMock")
Appending two lists adds their lengths, attached to the statement and the proof.
:::

:::proof "realization_attached_twice" (lean := "VisualInspection.Realizations.lengthAppendMock")
Induct on the first list.
:::

:::lemma_ "realization_proof_only"
Appending two lists adds their lengths, attached to the proof alone.
:::

:::proof "realization_proof_only" (lean := "VisualInspection.Realizations.lengthAppendMock")
Induct on the first list.
:::

:::lemma_ "realization_rewrite"
Reversing a list keeps its length, rewritten in Verso.
:::

```md "realization_rewrite" (slot := statement)
The original Markdown extraction: the length of a reversed list is unchanged.
```

:::lemma_ "realization_alternative"
Reversing a list keeps its elements, in the block's own words.
:::
