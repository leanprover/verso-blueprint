# CLI Query and Frontier Reference

Back to [Lean APIs and Runtime Internals](../API.md) · [Documentation Index](../README.md).

## Captured Assessments and Site Queries

For Lean consumers, `Informal.Realizations.Assessment.run` collects ordinary
Blueprint registrations after the owning modules have been built. Capture uses
the loaded declarations and compiled registrations. It reads files only for
explicitly authored external documents with project-relative paths. Lean and
Verso document identities use the owning module and the selected content or
declaration. Moving a checkout leaves these identities stable. VBP elaborates
the captured facts under the configured policies before returning the admitted
registry, selected dependency edges and diagnostics in one snapshot.
A checked native declaration, an independently specified proposition and correspondence with prose are separate
requirements. Missing source or unresolved dependencies remain explicit. The normal
`#blueprint_build` capture supplies the same admitted snapshot to the graph,
summary, headings and query manifest. A structural/import conflict rejects the
whole capture; it does not publish a partial project.

The summary shows how many requested obligations are met and how many nodes
have met all their obligations. Nodes with no requests are unassessed and
excluded from the second denominator. Each requested result counts once in
the blueprint total and toward at most one node. A relation without a policy
owner, such as a translation review between two nodes, counts only toward the
blueprint, so it can remain open even if every assessed node is complete.

The counts describe the current requests, not a history of effort. Attaching
a proof adds a judgment for the new proof realization, so a node can move from
1/2 to 1/3 when the theorem does not match the requested statement, or to 3/3
when it does.

Use `lake exe vbp query outstanding` to find the remaining requests across
the blueprint. Follow `nextOffset` with `--offset` until it is null. Use
`lake exe vbp query why-not-complete <label>` for work attributed to one node.
A single proof can satisfy several requests, so their count alone cannot
estimate the effort left. Check the exact candidate's `readyToCreate` before
choosing work from `prose-backlog --ready-only`.

`lake exe vbp query status <label>` reports `validation.completionState` for requested
work and `validation.nativeState` for the Lean checks. For example, an author
can attach a checked statement and request a proof that nobody has supplied.
Find such cases with `lake exe vbp query labels --native-state complete --completion incomplete`.
Use `--completion` with `complete`, `incomplete`, `unassessed` or `uncaptured`.
The last value means the site has no completion data for the node.
Graph colors continue to describe native checks.

The same query reports `validation.standing` for the
`statement`, `implementation`, and `proof` roles, alongside an `axiomLike` flag.
Each slot summarizes the ordinary Lean realizations of that role. A null slot
indicates that no realization applies. A `waiting` standing indicates that local
checks passed and prerequisites are open. Proof-valued Lean definitions
contribute to the proof role. A node with a complete mathematical proof and
unfinished computation can show both standings.

An expected proposition attached to the ordinary proof realization contributes
to its standing. Use `lake exe vbp query realizations <label>` or
`why-not-complete <label>` for the detailed contract results. Captured edges and
source diagnostics live in `manifest.frontier`. Source-only previews say
validation is unavailable until captured. Declaration panels show the
observations for their own declarations.

The generated manifest (`manifest.nodes`) records one node per included label. A bodyless node can still have an actionable proof. A second rendered view of a label does not increase its count.

Use `statementStatus`, `proofStatus`, and `actionableStage` from the graph
payload for graph readiness. Captured assessments live in
`manifest.nodes`. In `vbp query status`, `validation` reports the current
assessment while `sourceDeclarationSnapshots` is display inventory rather than
current validation evidence.

## Frontier, Backlog, and Diagnostics Wire Contract

The manifest's `frontier` contains exact-key `uses`, the direct requirement
graph (`key`, `prerequisites`, `status`, and `ordinaryNative`), relation
records, and typed `actions` with exact anchors. Each relation owns its
independent `coverageResult` and `correspondenceResult` judgments, and display
links project their statuses from that record.
`vbp query frontier <label> [--full]` follows these identities across rendered and
off-site nodes. From each reached target it also follows the pending, visible
citation checks owned by that exact target, so a chain of prose citations reaches
its last link. A citation from a prose source outside the walk that holds a
reached target is reported among `unresolvedPrerequisites`, without opening the
source's other policy targets. `nextActions` shows reachable work, including
[optional reviews and reviews waiting on prerequisites](#navigating-from-one-realization).
A row with open citation checks carries `blocksRoot`. It is true when a target
held by the row is one of the root's own targets or a destination their pending
checks wait on, transitively. Rows without citation checks carry no `blocksRoot`,
because the snapshot does not record which work a failed or off-site selection holds.

The `path` for `finish-native` or `review-correspondence` ends at the exact
requirement. A review's `label` names the source of the final `relation`
step, or is null if a prerequisite led directly to the check. A
`create-target` path reaches a recorded anchor or the target itself, either
directly or through a requirement on that realization. An empty path means
the root already holds the creation action. Identify work by its typed
`action` independently of the order in which the walk discovered it.

A `reviewCorrespondence` action carries one `requirement`. In Lean,
`requirement.subject.translation?` identifies the active relation. On the
wire, `policyReview.owner` is the relation for a generated review. A named
review refers to `subject.translation.key` or `subject.claim.key.translation`.
The relation may be an authored override in either case. Generated review
criteria and reviewers use arrays of name components. Strings keep their
exact spelling and `{"num":"9007199254740993"}` represents a numeric component.
Join on the structural key even when two display names coincide.

By default, the query returns the **open frontier**. The walk traverses
all reachable prerequisites internally so `nextActions`, `unresolvedPrerequisites`,
and `cycles` stay exact, while settled/completed ancestor realizations and
completed relations are omitted from `dependencies` and `relations` and summarized
in `counts.omittedCompletedAncestors` and `counts.omittedCompletedRelations`.
The frontier consults each ancestor's captured realization even if its page
is absent. An off-site dependency carries `rendered: false`. When the
realization is recorded, read its `standing` on the compact dependency or
under `realization` in full mode. A passing optional check alone cannot
settle an unassessed realization.
A relation's captured standing determines whether to omit it, including
when none of its endpoints has a rendered card. Reaching an endpoint's
check through a prerequisite also reaches its incident relations.
Emitted `dependencies` record compact `[origin, format, role]` realization tuples
with `depth`, `via` vertex tuples, and `edgePurpose`; `nextActions` and `cycles`
`path` steps expose `to` (vertex tuple) and `edgePurpose`, collapsing contiguous
runs of `>= 2` settled intermediate hops into `{skippedCompleted, to, edgePurpose}`;
`target.assessment.proseCorrespondence` summarizes completed root links in
`omittedCompletedTranslations` / `omittedCompletedOtherTranslations`; `relations`
and `unresolvedPrerequisites` emit compact summaries. Every relation carries
the same structural `key` in compact and full output, whether or not it has a
card. Use that key to join relations. Two policies can share a project,
display name and target while selecting different sources. A translation or
claim requirement in a compact path
uses `["req", requirementKey]`. Pass `--full` to include the
complete transitive cone (including settled ancestors and completed relations)
with full typed `PathStep` records (identifying both `source` and `target` by
realization or requirement key, including hops through translation and claim
reviews), full `UseEdge` `selection` objects, and full relation records
(`RealizationDisplay.Link` for rendered relations, and a summary with
`key`, `kind`, semantic `source` and `target` keys, `standing` and any
`openRequests` for relations without a displayed endpoint).

List queries (`labels`, `work-queue`, `prose-backlog`, `metadata`, `search` and
`code`) omit unset triage fields, a redundant `authoredLabel`, `key` and
`leanCodePreviewKeys`. The compact `prose-backlog` uses
`[node, origin, format, role]` target tuples. As with `diagnostics`, pass
`--full` for the full node summary, `RealizationKey`, citations and selections.

`vbp query stats` exposes `ready` (`{nodes, finishNative, createTarget}`, where
`ready.nodes` matches `work-queue`, `ready.finishNative` matches
`work-queue --action finish-native`, and `ready.createTarget` matches
`work-queue --action create-target` and `prose-backlog.readyCount`), and maps
each key in `byTag`, `byOwner` (keyed by canonical owner ID), and `byKind` to
the same `{total, complete, incomplete, unassessed, uncaptured, ready}` progress
record.

`vbp query work-queue` and `vbp query labels` share the same node filter flags:
`[--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]`,
with case-normalized tag matching validated against declared `:::tag` entries in
`manifest.tags` (unknown tags fail for both `--tag` and `--exclude-tag`; a
declared tag with zero nodes matches zero entries and excludes nothing).
`--owner` and `--group` resolve once per query against canonical IDs first and accept a
display-name or group-title alias only when it identifies a single ID, failing
on unknown or ambiguous names (use canonical IDs as the portable spelling).
Because the manifest does not store a separate table of unused project authors,
CLI `--owner` resolves only against owners that appear on at least one
site-included entry (whereas live prose directives also accept declared authors
with zero entries). By default `work-queue` lists every site-included node with
ready native (`finish-native`) or prose creation (`create-target`) work as one
row carrying entry-level `statementStatus` / `proofStatus` (when native actions
are present) and an `actions` array; each `finish-native` item carries its exact
`requirement` key, `realization`, and `stage` without collapsing multiple
actionable requirements on the same node, and each `create-target` item carries
its exact `target`. Pass `--action finish-native` or `--action create-target` to
filter by action kind. `prose-backlog` remains the dedicated report on
formalization candidates, citation deadlocks, and unresolved references.

`title` and `href` describe the ordinary link to a node throughout these lists,
`node`, `node-compact` and the `frontier` target. Search matches this title.
`key` and `facet`, when present, describe the primary preview resource. For
example, a theorem with a blank statement may link to **Theorem 3** while
its only preview is a proof. The explicit `node.proof` keeps the title
**Proof of Theorem 3** and links directly to that proof.

Pass `--ready-only` to `prose-backlog` to return only ready entries with an empty
`unresolvedReferences` array while preserving site-wide `totalCount`,
`readyCount`, `cyclicCount`, and `unresolvedReferenceCount`.
A `create-target` action carries its exact `target`. A missing policy
destination is `pending` for an on-site citation and `unassessed` for an
off-site citation without evidence. A citation check's `outstanding` lists the
exact destination roles that still need to complete.
Pending citation checks also form deadlocks: a target waits on a destination
whose own checks wait, transitively, on the first target. `vbp query frontier`
reports these among `cycles` with their `realizations` (and empty
`requirements`) and gives the citations inside them the reason
`policy-citation-cycle`. Requirement cycles stay separate, since requirements
wait only on requirements. `vbp query prose-backlog` marks cyclic candidates
and entries with `inCycle: true`; `cyclicCount` is the number of nodes with at
least one target in a cycle.

```lean
import VersoBlueprint.PreviewManifest.Index

def nodeTitle?
    (manifest : Informal.PreviewManifest.File)
    (label : String) : Option String := do
  let index := manifest.index
  let row ← index.findNodeRow? label
  let meta ← index.nodeMetadata? row
  return meta.title

def workQueueNextSteps
    (manifest : Informal.PreviewManifest.File) : Array (String × String) :=
  let stageMap := manifest.frontier.actionableStageMap
  manifest.nodes.filterMap fun row => do
    let _ ← row.assessment
    let stage ← stageMap.get? row.label
    return (Informal.PreviewManifest.labelString row.label, stage)
```

## Navigating from one realization

Prepare one index per loaded site. Pass full realization keys to distinguish
a statement from its proof, a definition from its implementation, or different
projects and formats attached to the same node.

```lean
import VersoBlueprint.Vbp.Frontier

open VersoBlueprint.Vbp.Navigation

def inspectGoals (site : Informal.PreviewManifest.File)
    (goals : Array Informal.Realizations.RealizationKey) :=
  let query := prepare site
  goals.map fun goal => (goal, query.directUses? goal, query.reachableActions? goal)
```

- `directUses?` returns the exact source's default-visible `UseEdge` rows in
  captured order, including unresolved references. Inspect their selectors,
  selected targets, diagnostics and citation checks. This lookup skips the walk.
- `reachableActions?` gives one shortest navigation path per captured action.
  A creation request at the root may have an empty path. A path to an
  unwritten proof can end at the requirement requesting it, even before a
  proof realization exists. Native and review paths end at the exact
  requirement. For a review reached through a semantic endpoint, read
  the endpoint key from the final `relation` step with `ActionPath.reviewAnchor?`.
  A review reached directly as a prerequisite ends in a `validation` step and
  has no such anchor.
- Both methods return `none` for keys absent from the navigation index.
  The index includes every realization in the project snapshot, even when
  only a subset of pages is published. It also includes keys introduced by
  uses, checks, action anchors and semantic endpoints. A known key can
  yield `some #[]` even with a failed check. For example, a context-only
  realization on an omitted page is known, but context alone offers no
  route to a review. Use `file.findNodeRow?` to check page membership.

The node-wide `vbp query frontier` starts from all the node's keys and keeps
one path to shared work. Filtering that path by role can lose other routes.
Group shared work by the typed `Action` and retain each goal's path.

Both `reachableActions?` and `nextActions` follow incidental citations and
blueprint-wide relations.
Check separately whether the goal requires it and whether it can start.
An optional review can appear even when the blueprint is complete.
A correspondence between A and B can await review locally while a missing
proof of A blocks the check. Starting at B can reveal both actions even
when B has met all its own obligations.

Use the assessment's selected requests for completion. For a review, look up
its `requirement` key in `manifest.frontier.requirements` and inspect the
row's `status` and `prerequisites`. Apply project holds separately.

## Node Label Addressing and CLI Exit Contract

All node selectors and the Lean lookups `Index.findNodeRow?`,
`File.findNodeRow?` and `File.findPrimaryQueryableEntry?` accept both the
readable public label and the canonical serialized Lean `Name`. For example,
a flat label `def:showcase.base` also resolves as `«def:showcase.base»`.
You can pass a structural `node` from a frontier action, path or use edge
directly to a selector. Structural keys keep their lossless encoding.
Node responses use the readable public spelling in `label`. Non-canonical
quoting such as `«plain»` for `plain` is rejected.

Option parsing happens first. Use `«--site»` to address a node named
`--site` with any selector. Both `frontier` and `realizations` also accept
a literal label after `--`, as in `vbp query realizations --full -- --site`.

In Lean, bind `let index := file.index` once per loaded site. For each
`VersoBlueprint.Vbp.QueryPlan`, `plan.run index loadDocuments` returns
`Except MissingLabel Json` in `IO`. Pass
`Informal.RealizationDocuments.readTexts dataDir` as the loader. Only
`realizations --full` calls it, and other plans can omit it. An unknown label is a
result, and a document that cannot be read is an `IO` error. For a single query,
`plan.runOnSite site` reads the manifest and supplies the loader.
The first panel query computes the forward, reverse and group views. Later
queries on that index share the result.
For CLI callers, check the exit status and the output stream together.

| Query result | Exit status | Output |
| --- | ---: | --- |
| Success, including an empty result | 0 | JSON on stdout |
| Unknown label, including a dependency absent from the site catalog | 1 | JSON on stdout with `"error":"unknown-label"` and the supplied `label` |
| Missing, unreadable or invalid site manifest | 1 | Diagnostic on stderr |
| Invalid selector or option syntax | 2 | Diagnostic on stderr |

## Completion in generated sites

`manifest.completion` covers the admitted blueprint. A site may include only
some of its nodes. Each captured row carries both `assessment` and `completion`.
A captured row with no requested work has zero `satisfied` and `total` and is
unassessed. A source-only row has null values for both fields. The CLI exposes
the counts as `validation.completion` and derives `validation.completionState` from them.

Each request counts toward at most one node, and some requests belong to the
blueprint alone.
The manifest is a trusted build artifact: readers decode its typed fields but
do not cross-check the stored counts against the outstanding rows. Rebuild the
project to evaluate the original evidence and policies.

Use these queries to distinguish a node with all its obligations met from
one that has passed its native checks and still has work outstanding.

```sh
lake exe vbp query labels --completion complete
lake exe vbp query labels --native-state complete --completion incomplete
lake exe vbp query stats
```

In `stats`, `completion` gives project totals. The histograms `byCompletionState` and
`byNativeState` count labels in the site. Native graph colors, role standings
and readiness use the same validation results as before. Use the site summary
for obligations met and nodes complete.

## Outstanding requests

```sh
lake exe vbp query outstanding
lake exe vbp query outstanding --offset 50 --limit 25
lake exe vbp query why-not-complete myTheorem
```

`outstanding` covers the admitted blueprint, including nodes outside the site
and judgments assigned to no node. The response has `scope` set to `blueprint`,
`asOf`, `completion`, `outstandingCount`, `outstanding`, `offset` and `nextOffset`.
The count is the difference between total and satisfied before pagination.
It and `completion` are null if there was no capture. Offsets start at zero.
The default page has up to 50 entries. Supply a positive limit and use
`nextOffset` on the same captured site until it is null.

Each item identifies a selected judgment by `kind` and its typed `key`. Kinds
are `realization`, `requirement`, `translation` (a proves relation), `coverage`
and `correspondence`. Two judgments on one relation can share a key. The
`status` belongs to the judgment. Diagnostic `codes` and direct `blockedBy`
requirement keys appear when present. A policy delivery includes `policySlot`
and `policyTarget`. Relation items add `relationKind`, `standing`, `sources`
and `targets`. Only `node` indicates attribution. A missing `node` means that
the request counts solely toward the blueprint, even if a target names a node.

When an open `correspondence`, `translation`, or `realization` item has
locally unfinished review requirements whose reviewed content is available,
`outstanding` (and `why-not-complete`) includes `reviewBindings`: an array of
`{ requirement, criterion, reviewer, binding, codes? }` entries carrying the
exact `RequirementKey`, literal `ContentBinding` digest exported on
`Frontier.RequirementRow.binding?`, and the requirement's local issue codes
(such as `no-current-review`, `stale-content`, or `review-not-accepted`, so an
agent can distinguish an unreviewed item from a rejected review). Reviews that
are already locally complete (merely waiting on prerequisites) or whose content
is unavailable are omitted. `frontier <label>` exposes the same `binding`
directly on `review-correspondence` actions.

To record and select a review, stage both `reviews` and `reviewSelections`
using the `RequirementKey` Lean term and the literal `binding` string copied
from `vbp query outstanding`:

```lean
open Informal.Realizations Informal.Validation Informal.Translations in
def aliceReviewReq : RequirementKey :=
  .policyReview
    (.policy {
      kind := .formalization
      source := ⟨`my_theorem, `Book, `verso, `statement⟩
      target := ⟨`my_theorem, `Book, `lean⟩
      slot := .statement
    })
    `faithful `Alice

run_cmd Lean.Elab.Command.liftCoreM <|
  Informal.Realizations.Authoring.stage `alice_reviews {
    reviews := #[{
      id := `alice_review_my_theorem
      requirement := aliceReviewReq
      binding := "vbp-binding-sha256-v6:..." -- literal string copied from `vbp query outstanding`
      observation := { criterion := `faithful, reviewer := `Alice, outcome := .passed }
    }]
    reviewSelections := #[{
      requirement := aliceReviewReq
      judgment := some `alice_review_my_theorem
    }]
  }
```

Never compute `binding` dynamically inside the Lean file from the current
environment or registry: a dynamically computed binding silently approves
itself after statement or prose edits, defeating freshness checks and binding
version reassessments.

For example, one missing proof may leave an explicit proof request and a
formalization delivery outstanding. Both count. A single creation action
may address both. Use `frontier <label>` to inspect available actions. In
`prose-backlog`, each candidate has `readyToCreate` in compact and full output.
The node flag `readyForFormalization` is true if any candidate is ready.
`--ready-only` keeps all candidates of those nodes, including blocked ones.
An unwitnessed proof target remains a candidate even when its policy has
yet to evaluate citations. Only a matching creation action makes it ready.
The backlog covers Lean creation actions, citation checks and unwitnessed
proof targets. Use `outstanding` for the full set of open judgments.
In `stats`, `ready.createTarget` counts nodes with a ready candidate, including
a node with a Lean statement ready for a proof. `proseOnlyCount` instead
counts nodes with prose and no native role. Neither count bounds the other.

The generator uses `snapshot.completionWithFrontier` to produce the completion
index, frontier and the matching realization document texts together. For
completion it records only unfinished judgments, attached to their existing
requirement and relation rows or listed in `openRealizations`.
For coverage and correspondence, a relation stores `null` when the judgment
does not apply. Otherwise it stores `status` and, for a selected unfinished
request, `openReasons` with `codes` and `blockedBy`. The presence of
`openReasons` matters even when both arrays are empty. `openTranslation`
records a selected unfinished request for a whole translation. The full
frontier query derives `openRequests` for relations without a displayed
endpoint. A requirement counts as unfinished when its `openCodes` field is
present, including an empty array. Its current causes are in `blockedBy`.

Lean callers can build `Frontier.Records` for display or use `snapshot.frontier`
(`Frontier.Work`) for navigation. Only the `Frontier.Snapshot` returned by
`completionWithFrontier` or loaded from a captured site supports
`Completion.foldOutstandingM`. Check `file.completion` for capture before
interpreting an empty result.

`Outstanding.concerns` gives the nodes that a request is about: the node of its
realization, or the semantic ends of its relation and the node that its policy
delivers to. `Completion.outstandingByNode` groups requests this way for the
cards, and `Completion.outstandingWithoutCard` returns the rest. A request can
concern two nodes, or a node other than the one in `node`, which only says
where it counts. `why-not-complete` still selects by `node`.

`RealizationDisplay.Index.openItems` words the requests of one list for readers
and adds the project or address to titles that would otherwise be the same.
When an attached declaration has another type than the expected proposition, its
`Reason` has the requested proposition in `expected` and the declared type in
`actual`. Neither says that anything was proved. The check records them in its
explanation as JSON, with `verdict` set to `wrong-proposition`. Both are empty
if they cannot be printed differently.

Reasons quote only what a checker reported about the current content. The text of
a review stays on its evidence, in `note`, and is never read as a result.
A dependency that could not be selected is recorded with its label in `node`,
which a `Reason` carries too. Use it instead of parsing an address.

On generation and load, the site checks that each outstanding request is
unique and unfinished. Satisfied plus outstanding must equal the total for
the blueprint and each published node with counts. The number of distinct
nodes with outstanding work must agree with the assessed node totals.
All project requests participate, including work outside the published pages
and relations with no counting node. The producer owns policy selection and
delivery. The reader uses the recorded delivery without inferring ownership
from endpoints. The browser runtime leaves completion and frontier queries
to `vbp query` and the Lean API.

## Realization records and node queries

The project snapshot stores `realizations`, `requirements`, `relations` and
`proofTargets` once. A node row identifies a published page. Excluding a
page restricts the realization documents published for it. Project records
can still disclose declaration names, claims, evidence and diagnostics for
that node. Do not use page selection as a confidentiality boundary.

To read the same node view as the CLI, build one index for the site and reuse it.

```lean
def readNode (file : Informal.PreviewManifest.File) (label : String) :
    Option Informal.RealizationDisplay.Node := do
  let row ← file.findNodeRow? label
  return file.realizationIndex.node row.label
```

For repeated Lean lookups, bind `let index := file.realizationIndex` outside
the loop and call `index.node` for each label. Running a separate CLI query
plan per label rebuilds the index. For a live registry, use
`Informal.RealizationDisplay.Index.build registry`.
Both paths derive slugs, link membership, views and explanations from the
same records. The CLI fields described below belong to the resulting view.

* `required` lists the ordered checks selected by a realization, relation
  or claim. A separate audit may have the same subject.
* `prerequisites` on a check records its contract. `blockedBy` records its
  current causes. A cause can name a retired check with no live row.
  A reference to a retired policy check keeps the exact key and names the
  source node. Its `subject` is the link's address, as for any link, and
  `link` is the relation kind. The reference does not imply that the page or
  relation still exists.
* For an active translation, `snapshot.policyFor? key` gives its policy
  obligation, if any. It returns `none` for a displaced generated key.
* A relation's `spec.authored` records its project, name, kind and ordered
  endpoints. A non-null `delivery` identifies an explicit policy override.
  A generated `spec.policy` stores the obligation and ordered `roles`.
  The obligation supplies the semantic source, direction and target base.
  Admission checks that it and the ordered roles reproduce the supplied
  kind and endpoints. The slot alone cannot tell whether the target includes
  an implementation.
* Lean projections `row.key`, `row.kind`, `row.delivery?`, `row.source` and
  `row.target` work for both cases. Each endpoint has
  a `realization` key and a `role`. Both `target` and `context` place the
  link on cards. Only `target` participates in navigation. Keep the
  project relation order when grouping by node.
* A citation check names the target whose creation it gates. For its
  destination use `edge.citationDestination check.target`. The citation
  supplies the node and the gated target supplies the origin and format.
* A generated policy link with a missing or planned target is visible if it
  selects a check or carries a claim, including a claim without checks.
  Excluding a page leaves its endpoint identities available. The published
  site omits off-site document selections and unreferenced text.

The registry's standing values, in order, are `missing`, `stub`,
`unfinished`, `unassessed`, `review-out-of-date`, `awaiting-review`, `waiting`,
`linked`, and `complete`. A displayed link carries `coverageResult` and
`correspondenceResult` as independent statuses, with `null` for an inapplicable
projection. Claims have their own standing.

The ordered `documents` array on a realization keeps each selection's `format`,
basename (`name`), opaque `selection` and `digest`. Inline sources may have an
empty basename. The selection identifies the document key, including its
context and any fragment. A fragment can include a digest of the text, so an
edit may change the selection too.
Neither a basename nor a digest identifies a realization or a review subject.

Treat `selection` as an opaque token within a site. It hashes the document
key using `Validation.BindingEncoding.documentKey`, so a change to that
encoding can change the token. The full path is omitted, but someone who
knows the context can check a guessed path against the hash.

The manifest's `realizationDocuments` array is the directory of the site's
document store. Each entry locates one text in a chunk of
`-verso-data/documents/`. Its `recordKey` is the text's digest and `byteCount`
its size in UTF-8 bytes. Each digest is the lowercase SHA-256 of the exact
UTF-8 text, which the generator checks when it writes the store. Equal text
shares one entry, even across distinct selections.

A selection of Lean source has `digest: null`, because Lean renders
separately. Its response has neither `byteCount` nor `text`. Every other
selection, including Verso prose and empty text, has a digest. Its response
has `byteCount` in both modes and `text` only with `--full`. The compact
response opens no document chunk. A copied site needs no original files.

Load a saved manifest with `Informal.PreviewManifest.readFile` before running
a query plan. The reader checks that the directory locates every selected
document exactly once. If a chunk lacks a text that `--full` shows, the query
fails instead of returning an empty text.

`realizations.proofTargets` lists independent Lean proof requirements awaiting
witnesses. Each entry carries a requirement, including its exact `ref.key`,
and `specifications`, the names of the checked proposition definitions.
The requirement key uses the Lean proof role as its subject and `expectedProof`
as its name. After attachment, the same key appears on the actual proof.
A pending request has no evidence binding and adds no realization row.
`why-not-complete` reports a `proof-target` explanation. When targets are
present the CLI assessment also includes `proofTargets` with the key, names
and status. Native standing continues to describe available native content.

`realizations.prerequisites` holds the requirements elsewhere that the node's open
requirements wait on, directly or through others, so every chain can be followed
from a single query response. Each requirement carries its `ref` (the node, subject
and name to look it up by; a link's subject is its stable `address`, the first 12
hex digits of the SHA-256 of its typed key, unique within the site, with its display
name in `link`), its `status` with prerequisites and `localStatus` on
its own evidence, `reviewOutOfDate` for a stale selected review, its `reasons`,
the `waitsOn` references it is blocked by,
`inCycle`, and its `evidence`: what was recorded for
it, each with its `kind` (`check`, `proof` or `review`), `outcome`, and whether it
is `current` for the requirement's content and contract, with the registry's
`mismatch` code when it is not. A review names its `reviewer`, carries the
reviewer's `note`, and marks the `selected` one; a native check or proof lists the
`assumptions` (axioms) the checked declaration relies on, as Lean reports them,
without judging them.

Each reason has a stable diagnostic `code` and a `message`. `node` names the node
it concerns when that is another one, such as a dependency without Lean code. For
a declaration of the wrong type, `expected` is the requested proposition and
`actual` the declared type. These three fields are otherwise empty.

`lake exe vbp query realizations <label> [--full]` returns the node's
realizations, links, checks and explanations. The default omits document
bodies. Each selection with a digest includes `byteCount`. Use `--full` to
include its exact `text`, including `""` for an empty document. For a label
starting with `--` use `realizations --full -- <label>`. Both queries report
`asOf` as `captured-build` when the row has a captured assessment and
`uncaptured` otherwise.

## Why not complete?

`lake exe vbp query why-not-complete <label>` returns the node's `tags` and
the `captured`, `completionState`, `completion`, `nativeState` and `actionableStage` fields of `validation`
alongside `scope` set to `node` and the complete `outstanding` subset attributed
to this label. Use that array to account for the difference between requested
and satisfied work. Read `validation.completionState` before interpreting the separate
facet-level `explanations` list. An optional prose facet can report `no-requirements` even when
the node has met all requested obligations.

The CLI computes the facet list with
`Informal.RealizationDisplay.Node.explanations` on the derived view. A card
lists requests instead (`Index.openItems`), so the two lists differ, but both
take their reasons from the same records. Each explanation has the subject (`kind`, `subject`), its
`standing`, its own `reasons`, the requirements still open in
`blocking`, and in `causes` the requirements where the chains of what they wait
on end: requirements whose own evidence fails or that sit in a cycle, possibly
on other nodes. `start` is the reference to act on first: an open requirement
whose own evidence fails, else the first cause, else the first open
requirement. `note` is `no-requirements` when nothing checks the subject, or
`unchecked-content` when some selected content has no check. Reasons a checker
reports inside its explanation (dependencies it could not select, a Lean verdict)
are read back into separate reasons, with the `node` they concern. This reading
is temporary: once checkers record these details as data, the reasons come from
that data instead.

`subject` is a realization's slug, or a link's `address`. For a link, `link` is its
display name, which another link of the node can share.

### Language Views (`RealizationDisplay.Node.views`)

Use `Informal.RealizationDisplay.Node.views` to derive the available languages
from the node's realizations and exact link endpoints. The CLI includes this
result in `realizations.views`, Lean first. The saved site omits it. Informal text is a
view when a link touches it, and a node with only Lean code and unlinked prose
has no view switch. A view gives the slugs of its realizations, the minimum of
their standings in registry order, and the role of that realization when they
disagree. A realization with `linked` standing lists the addresses of its
witnessing links in `checkedThrough`. Find each one, and its name, by `address`
in the node's `links`. Each witness has complete correspondence and an independently
complete semantic peer on the opposite side at the same node. Target coverage
can still be open. Linked views list the same addresses in `through`.

## Status Queries (`vbp query status <label>`)

`lake exe vbp query status <label>` returns `validation` separately from
`sourceDeclarationSnapshots`. `validation.captured` distinguishes a captured
assessment from unavailable validation. The captured response includes
`standing.statement`, `standing.implementation`, `standing.proof`, `axiomLike`,
`completionState`, `nativeState`, the graph status fields, `actionableStage`, `proseCorrespondence`,
`sourceDiagnostics`, and `externalDeclarationChecks` (each captured external
check alongside its facet and canonical name). An unresolved request has
`present: false`, a null kind and a missing verdict in `sourceDeclarationSnapshots`.
It has no declaration to check. A selected declaration with the same spelling
retains its own check and cannot satisfy the missing request. Realization
cards list only selected declarations in `declarations`. For an unresolved
request, find its spelling in `validation.sourceDiagnostics` under the
`missing-declaration` code and its placement in `sourceDeclarationSnapshots`.

Declaration names in `status`, `node-compact` and `frontier` retain Lean's
structural spelling. For example, `«X.Y»` is one name component and `X.Y`
is two. Keep the quotes when matching the inventory to a check. Readable
Blueprint labels follow the separate label-addressing rules.

Use the three `standing` fields to describe individual roles and
`actionableStage` to choose the next action. The graph labels
`statementStatus` and `proofStatus` group roles for display. In particular,
a definition's statement cell covers both its signature and its implementation.
If `standing.statement` is `complete` and `standing.implementation` is
`unfinished`, show “Signature checked, implementation unfinished”. The
graph cell can say “ready to formalize” while the signature is already checked.
When `actionableStage` is `implementation`, offer “Finish implementation”.
The corresponding `work-queue` entry carries that action in `actions` with
`kind: "finish-native"` and `stage`.
Use `status <label>` for the individual standings.

Use `lake exe vbp query realizations <label>` and `why-not-complete <label>` for
realization/link requirement results, and `lake exe vbp query diagnostics` for
site-wide failed selections and source diagnostics.
`asOf: "captured-build"` means the answer describes the last generation;
`"uncaptured"` means no assessment was supplied. Query does not recheck sources.
Rebuild current sources before treating a persisted capture as current.
The graph runtime consumes the graph's exported `actionableStage` rather
than reconstructing readiness from status colors.

### Declaration Inventory and `ProvedStatus` JSON Notes

- **Lean `ProvedStatus` predicates:** use `status.isProved`, `hasKnownSorry`,
  and `hasUnverifiedCoverage` for decisions; `status.reportJson` exposes
  `verdict` (`complete`, `incomplete`, `unverified`, `missing`, `axiom-like`),
  `complete`, `knownSorry`, and `unverified` (see
  [Completeness Evidence](completeness-and-realizations.md#lean-completeness-evidence)).
  Source counts are obtained only after semantic analysis via
  `withDirectRefCounts`.
- **Declaration display inventory:** the Lean resolver matches canonical and
  authored labels, and a statement lookup can fall back to external markup if
  it has no block statement. In manifest `codeData`, an entry in
  `externalDecls` has a `binding` only when elaboration selected a declaration.
  The binding records its kind and has `provedStatus: null` while awaiting
  capture. `externalChecks` pairs selected names with captured statuses
  (null when uncheckable). Inline declarations carry their own kind under
  `literateDeclarations.definedTheorems` and `literateDeclarations.definedDefs`.
  In CLI snapshots a missing request has `present: false`. Use the captured
  assessment for completion.
