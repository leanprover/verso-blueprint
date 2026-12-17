# Blueprint Manual

This document is the current reference for Blueprint authoring and rendering.
For documented Lean, generated-data, and browser integration APIs, see
[`API.md`](./API.md).

If you are starting a first project, read
[project_template/README.md](../project_template/README.md) and
[GETTING_STARTED.md](./GETTING_STARTED.md) before this manual.

## Contents

- [Mental Model](#mental-model)
- [Labels and Node Identity](#labels-and-node-identity)
- [Minimal Project Shape](#minimal-project-shape)
- [The Blueprint Top-Level File](#the-blueprint-top-level-file)
- [A First Chapter](#a-first-chapter)
- [Core Block Forms](#core-block-forms)
- [Connecting Blocks to Lean](#connecting-blocks-to-lean)
- [Attached Foreign Code and Rosetta Analysis](#attached-foreign-code-and-rosetta-analysis)
- [Math, TeX, and external markup](#math-tex-and-external-markup)
- [Groups, Authors, and Metadata](#groups-authors-and-metadata)
- [Rendering Surface](#rendering-surface)
- [Metadata Export and Preview Data](#metadata-export-and-preview-data)
- [Reusing Blueprint Nodes and Previews](#reusing-blueprint-nodes-and-previews)
- [Blueprint APIs](#blueprint-apis)
- [The Generator Entry Point](#the-generator-entry-point)
- [Blueprint Options](#blueprint-options)
- [Editor Infoview Graph](#editor-infoview-graph)
- [Statement Preview](#statement-preview)
- [Document Preview](#document-preview)
- [Current Limits](#current-limits)

## Mental Model

A Blueprint project usually owns three things:

- chapter modules containing the mathematical content
- a Blueprint top-level file that assembles the document
- a generator entry point that renders the site

The Blueprint top-level file is often called `Contents.lean` in existing
projects, but the filename is not special. What matters is that one module
assembles the chapters and chooses the rendered overview pages.

## Labels and Node Identity

Blueprint nodes are identified by labels chosen by the author.

Examples:

- statement labels such as `addition_spec` and `addition_right_identity`
- group labels such as `addition_core`
- author ids such as `jason`

These identifiers are used by:

- `{uses "addition_spec"}[]` dependency references
- `{bpref "addition_spec"}[]` link-only references
- labeled inline Lean code blocks
- labeled inline Rust code blocks
- `tex` and `md` code blocks carrying external markup source
- `@[blueprint]` or `@[blueprint "label"]` on compiled Lean declarations
- summary and graph nodes
- preview lookup and exported metadata

Choose labels early and treat them as stable project identifiers.

A statement and its proof may live in different modules. The proof module must
import the statement module and use the same label in `:::proof`. A later module
can also import the statement and attach Lean code, Rust code, or external markup
to its label. When those modules are imported together, Blueprint combines their
contributions into one node, preserving statement and proof dependencies
separately. Include the relevant chapter modules in the top-level document to
render their content.

Two modules that independently author a statement, proof, or explicit
placeholder for the same label are still duplicates. Bodyless attribute
associations are independent facts: several modules may associate declarations
with one label and those facts compose. Likewise, two sibling modules that each
supply a proof body for the same imported statement conflict, even if their
proof text is identical. Re-exporting a shared module does not create a duplicate.

The merge rules are:

| Contributions | Result |
| --- | --- |
| Statement, proof, and attachments with a shared label origin | Combine into one node |
| Independent authored introductions of the same label | Error |
| Two statement bodies or two proof bodies | Error, even when their text is identical |
| Dependencies without a body | Add edges without replacing the body or its authored kind |
| Duplicate dependency metadata | Deduplicate; manual metadata takes precedence over automatic metadata |
| Different intents at the same authority | Error, including automatic disagreements hidden by a manual override; neither import order nor spelling order selects the meaning |
| Repeated scalar metadata (`parent`, `owner`, `priority`, `effort`, `pr_url`, `issue_url`) | Accept equal values; reject unequal values |
| Tags | Unique union |
| External Lean associations | Union by canonical declaration, preferring resolved information |
| Literate Lean code | Keep every distinct block, its declarations, and its code preview |
| Attribute docstrings | A first attribute may supply an initial statement from its declaration docstring; later attributes attach code and dependencies only |
| Rust code | At most one attachment |
| External markup | At most one attachment per language and slot |

A rejected directive leaves Blueprint registrations, inferred dependencies, code
attachments, numbering, and provenance unchanged, including registrations made
while elaborating its body. Errors also close the directive scope, so a valid
following directive can still elaborate. Nested statement/proof directives are
not supported. Lean declarations elaborated inside a failed directive and the
reported diagnostics remain available to Lean's normal error recovery.

A bodyless placeholder can later acquire an explicit statement or proof body.
When both the placeholder and filled chapter are included, previews and links
select the filled body regardless of chapter order. The selected occurrence
also supplies that facet's source location and original-source provenance.
Inline references prefer a nonempty statement, then a nonempty proof, then a
code-backed facet, then external markup when available. Code-only declarations
use their standard statement preview key even when an external witness is blank
or external-markup rendering is disabled. A placeholder can
still be a link target without offering a hover preview. Imported nodes that
have no document occurrence display their authored label rather than a number.
This numbering rule also applies to dependency panels, code headings, and previews.
The mathematical kind is independent of which chapters are rendered: including
only a theorem's proof still gives it a caption such as `Proof of Theorem 1`.
Custom reference text is preserved in both HTML and TeX.

On a page, a node's statement, proof, and Lean code panel that directly follow
one another render as one card: the proof is then titled `Proof.` and the code
panel `Lean`. A proof or code panel placed elsewhere keeps its own card and its
full title, such as `Proof of Theorem 1.` or `Lean code for Theorem 1`.

Inside a code panel, each declaration's first line is its code: the signature
for a declaration from the Lean environment, or the source for code written in
the Blueprint. The signature's own keyword gives the kind, so no label line
repeats it. The end of that line says where the code comes from: `source ↗` for
this project, linked to the pinned lines when the checkout has a GitHub remote,
the package name for a dependency in `.lake/packages`, or `Lean core`. The path
is in the tooltip. The panel header carries one status for the whole panel. A
row repeats a status only in a panel with several declarations, and only when
that declaration is not complete. It does so with the declaration's status mark,
whose tooltip says what it means and where a `sorry` sits. Code written in the Blueprint has a single
origin link for the whole block, and Lean's own `sorry` warning marks an
unfinished declaration in it. An open panel's header gives the number of
declarations instead of repeating their names.

Every popup has a one-line header that names what it shows: `Lean code` for a
heading's Lean status, `Used by · 6` or `Statement uses · 2` for relations,
`Group · Public results · 4 blocks` for a group, `Source · Lecture Notes` for
source provenance, and the target's title, such as `Theorem 1.1.4`, for a
reference. A popup names the block it belongs to only when it opens away from
that block. A popup header keeps labels such as `anatomy_hub` in its tooltip. Relation popups fit
their rows and first preview, and keep that height while open. The Lean code
popup ends with the block's mark and what it means.

One set of Lean status marks appears on headings, relation rows, popup headers,
and declaration rows:

| Mark | Meaning |
| --- | --- |
| ✓ | complete: the Lean code checks, and so does everything it relies on |
| ◐ | the Lean code checks, but something it relies on is unfinished |
| ⚠ | the Lean code is unfinished |
| A | relies on an axiom-like declaration, so it is assumed rather than proved |
| ! | a declaration named here was not found |
| ? | the Lean code has not been assessed |
| … | a declaration that awaits capture |
| ○ | no Lean code yet |

A node's mark, on its heading and wherever its relations show it, is one of ✓,
◐, ⚠, A, ? and ○. `!` and `…` mark single declarations: on code panel rows, and
on a collapsed panel's header, which counts them (`! 1 of 3 missing`). A node
whose Lean code names a declaration that was not found shows ⚠, and its preview
says so; the row naming it keeps `!`.

Hovering any mark shows its meaning, and the summary page's overview lists them
all. `Informal.statusKey` is the one source of this wording.

The heading's mark keeps meaning the Lean code's status. A node can also make
claims beyond its Lean code: a realization in another language, or a link
between realizations such as a correspondence. The card's links are always on it,
as pills under the statement, such as
`Prose statement ↔ Lean statement ↻ review out of date`: each names what it
relates, as read on this card (`↔` for a correspondence, `proves` for a proof),
and its status, as captured: `◐ waiting on prerequisites`, `⚠ unfinished`,
`◐ awaiting review by …`, or a review made for content that has since changed
(`↻ review out of date`). Open links come first and always show; past the first
few, settled ones fold under "N more". A pill opens in place, one at a time: the
link's claims, what they assume, its review state said once, and the reviews,
such as who approved; then a button comparing its realizations side by side in
the link's popup. A link to `#bp-review=<node>/<slug>` opens its pill. The mark and
the pills say what each covers: the card does not define when a node as a whole is
complete.

Only claims show. A realization that nothing checks and no link names, such as
prose or code shown for reading, makes no claim. The mark checks the node's own
Lean code, the declarations its blocks capture. A link whose every end is that
code, such as its Lean proof proving its Lean statement, is part of the mark
unless it requires a review. An authored Lean alternative is not the node's own
code, so it and its links show. `RealizationDisplay.Node.cardLinks` is the one
definition of the links a card shows. A graft renders no links, so beside its mark
it counts the open ones (`2 open`); `RealizationDisplay.Node.openClaimCount` is
that count. Documents cannot write links yet; they come from
`Informal.Realizations.Authoring`.

Realizations and links open popups beside themselves. A realization's popup shows
its content (rendered prose, the Lean code block defining its declarations, or
the captured file of another language), its requirements, and the links touching
it. A link's popup is a comparison: its claims, what they assume and their review
state, why it is not complete, then the realizations it relates side by side.
The page loads that content when a popup first opens: previews from the preview
cache, and each other file from its own file under `-verso-data/documents/`,
which a site must deploy with its pages. A link to
`#bp-realization=<node>/<slug>` or `#bp-compare=<node>/<slug>` opens the popup it
names beside its card and moves focus into it; going back closes it. A link's slug
is its name with each run of characters other than ASCII letters, digits and `_`
made one `-`, and no `-` at either end, such as `formalization-statement` for a
generated `formalization (statement)` link. A name with none of those characters
gets `link`, and slugs two links share are numbered `-2`, `-3`….

When a node has realizations in another language, such as Rocq code or a captured
reader's statement, the heading's Lean mark counts them (`✓ L∃∀N +1`). The mark is
the card's menu: hovering or focusing it shows its preview, and a click, tap, Enter
or Space pins it, even when the mark links to the card's code; a modified click,
such as Ctrl-click, opens the link. Its preview names the Lean parts, each opening its
popup, then says what the "+1" is under "Also on this card": each other language
with its status and three buttons. "Show" shows that language in place of the Lean
code; "Side by side" keeps Lean in a first column and shows it in a second, on a
card wide enough for two columns (a narrower card shows the chosen one); "Review"
opens its link to Lean on the card. Each closes the preview, opens a folded code
panel, and brings what it changed into view. The code panel has no switch of its
own: Lean shows by default, and another layer's heading names its realizations
and status and ends with "Back to Lean"; while it shows alone, the panel's header
steps back. A node with several Lean code panels shows its layers in one: its
first inline Lean block, where its Lean mark points, else its statement's panel,
else its proof's. Realizations sharing one file and one status, such as a Rocq
statement and proof, share one heading. A layer's files load the first time it
shows, each from its own file under `-verso-data/documents/`. The address names the
layer shown, as `#bp-view=<node>/<language>`, with the page's path, without adding
history entries, and opening such an address shows that layer. Informal text is the
card itself, so it is no layer. Today a non-Lean layer shows whole captured files:
realizations outside Lean cannot yet select part of a document.

A statement's Lean mark preview says why its Lean realizations are not complete
("Why not complete?"). It lists the requirements still open, with the place to
act first marked "Start here": an open requirement whose own evidence fails,
else where the chain of what they wait on ends, possibly on another node, such
as a dependency without Lean code. Each requirement gives its reasons in words,
what was recorded for it, what it waits on, and whether it sits in a cycle of
requirements that require one another. A reason's stable registry code
(`check-not-passed`, `no-current-review`, `missing-native-contract`, …) is its
tooltip and its `data-bp-reason-code` attribute. Agents read
the same records with `lake exe vbp query why-not-complete <label>`; see
[API](API.md#why-not-complete).

A statement's Lean status and declaration tooltip cover both external associations
and literate code. An incomplete external declaration therefore remains visible
in the status even when an associated literate block is complete. Each code
panel also reports the declarations it contains. When both sources name the same
canonical declaration, the heading summary uses its literate declaration facts once.
Omitting a formalization chapter keeps its declarations and status in statement
headings and summaries, including any `sorry`. It removes that chapter's code
panels, local links, and code previews from the generated document.

An explicit statement kind belongs to the author: attaching a Lean theorem to an informal
lemma keeps the informal node a lemma. For a Lean-only node without an authored
kind, a theorem association takes precedence over a definition association, whether
the declarations come from attributes or literate Lean blocks. Dependencies alone
do not count as an informal statement or proof in coverage summaries.

For conflicting dependency intents, make the manual declarations agree or remove
the redundant declaration. Attribute `uses` and `proofUses` entries are manual
with `regular` intent. An inferred edge from `autoDeps` can coexist with an
explicit prose edge, whose metadata takes precedence.

Precedence chooses the metadata to display; it does not suppress conflicts within
an authority. For example, automatic `regular` and automatic `technical` declarations
for one dependency conflict even if a manual `auxiliary` declaration is also present.
Reordering these declarations never repairs the conflict.
This also applies within a single Verso docstring and between its `{uses}`
roles and the attribute's `uses` entries. Repeating a dependency with a
different intent is an error, not a first-declaration-wins override.

For example, split the source into these three modules:

```lean
-- Project/Statements.lean
import VersoBlueprint
open Verso.Genre Informal

#doc (Manual) "Statements" =>

:::theorem "main_result"
The statement of the main result.
:::
```

```lean
-- Project/Proofs.lean
import Project.Statements
open Verso.Genre Informal

#doc (Manual) "Proofs" =>

:::proof "main_result"
The proof of the main result.
:::
```

```lean
-- Project/Blueprint.lean
import Project.Statements
import Project.Proofs
open Verso.Genre

#doc (Manual) "Blueprint" =>

{include 0 Project.Statements}
{include 0 Project.Proofs}

{blueprint_summary}
```

Imports supply semantic visibility; `include` renders chapter content. Import
later Lean attachment modules before defining the generator. The standard
Blueprint generator captures the final semantic data and resolves chapter labels
against it during rendering, so later dependencies and metadata appear in headers,
previews, and overview pages, including documents without a graph.

Use `uses` when the current node depends on the target and should add an edge to
the graph and dependency summaries. Use `bpref` when prose should link to a
Blueprint node without registering that relationship as a dependency.
References are checked during traversal against the captured project, so forward
references work. A known node omitted from the document falls back to its authored
label; an unknown label is an error. Reference-only documents also require the
project's rendering model. In preview-enabled pages, a rendered node whose preview
body is unavailable still has its ordinary link and title, but no hover trigger.
This also applies to references and relation panels inside cached preview bodies.
Dependency metadata can still describe unresolved graph edges, which appear in
graph diagnostics; it does not create a prose link.

Chapter and section tags are document targets, not Blueprint node labels. Declare
`tag := "chapter-tag"` in the destination's `%%%` metadata and link with
`{ref "chapter-tag"}[Chapter title]`. Ordinary Verso `ref` requires visible link
text; an empty `[]` does not generate a title. Other document targets use their
own reference domain, rather than adding nodes to the Blueprint graph.

For dependencies that do not have a natural sentence-level reference, use the
block option `(uses := "label1, label2")`. Inline uses can carry
`(intent := "auxiliary")` or `(intent := "technical")`; metadata-only uses use
the parallel `(uses_intent := "...")` option.

Dependency use metadata options are string-valued:

- `intent` / `uses_intent`: one of `"regular"`, `"auxiliary"`, or
  `"technical"`; omitted values default to `"regular"`
- `origin` / `uses_origin`: one of `"manual"` or `"automatic"`; omitted values
  default to `"manual"`

These metadata options are accepted only by dependency-bearing uses: inline
`uses` roles and block-level `(uses := ...)` entries. `bpref` is link-only and
does not accept `origin` or `intent`.

Rendered statement and proof headers include separate `uses` chips that preview
their own declared dependencies. Statement-level `(uses := ...)` options and
inline statement uses stay on the statement chip; proof-level options and inline
proof uses stay on the proof chip for the same label. Non-default dependency
metadata such as `automatic`, `auxiliary`, and `technical` is shown in those
previews.

Proof directives accept the same dependency options, so proof-only
prerequisites can stay attached to the proof header:

```lean
:::proof "addition_right_identity" (uses := "induction_setup, zero_simplifier") (uses_intent := "auxiliary")
Induct on `n`, then discharge the zero case with the simplifier.
:::
```

If a role such as `{uses "addition_spec"}[]`, `{bpref "addition_spec"}[]`, or a
citation has an empty payload, Blueprint can generate the visible text
automatically, for example `Theorem N`.

## Minimal Project Shape

The starter template in [project_template/](../project_template/) uses this
layout:

```text
ProjectTemplate/
  Blueprint.lean
  Chapters/
    Addition.lean
    Multiplication.lean
    Collatz.lean
  Formalization/
    Addition.lean
ProjectTemplate.lean
ProjectTemplateMain.lean
lakefile.lean
```

The role of each file is:

- `ProjectTemplate/Chapters/Addition.lean`: a chapter with Blueprint blocks
- `ProjectTemplate/Formalization/Addition.lean`: ordinary Lean declarations
  tagged with `@[blueprint]` and included as a generated module chapter
- `ProjectTemplate/Chapters/Multiplication.lean`: another chapter with the same
  pattern
- `ProjectTemplate/Chapters/Collatz.lean`: a separate chapter for an
  intentionally unfinished open problem
- `ProjectTemplate/Blueprint.lean`: the Blueprint top-level file
- `ProjectTemplateMain.lean`: the renderer entry point
- `lakefile.lean`: the package definition

## The Blueprint Top-Level File

The Blueprint top-level file assembles the rendered document.

Example:

```lean
import Verso
import VersoManual
import VersoBlueprint
import VersoBlueprint.Commands.Graph
import VersoBlueprint.Commands.Summary
import ProjectTemplate.Chapters.Addition
import ProjectTemplate.Chapters.Collatz
import ProjectTemplate.Chapters.Multiplication
import ProjectTemplate.Formalization.Addition

open Verso.Genre
open Verso.Genre.Manual
open Informal

#doc (Manual) "Starter Blueprint" =>

This small Blueprint tracks a few basic arithmetic facts on natural numbers,
then ends with a separate Collatz chapter that is intentionally unfinished.

{include 0 ProjectTemplate.Chapters.Addition}
{includeBlueprintModule 0 ProjectTemplate.Formalization.Addition (title := "Compiled Addition Results")}
{include 0 ProjectTemplate.Chapters.Multiplication}
{include 0 ProjectTemplate.Chapters.Collatz}

{blueprint_graph}
{blueprint_summary}
```

This file decides:

- which chapter modules are included
- whether the dependency graph is rendered
- whether the summary page is rendered
- whether other global pages such as the bibliography are rendered

## A First Chapter

The following chapter example uses descriptive labels and a real mathematical
story about addition.

````lean
import Verso
import VersoManual
import VersoBlueprint

open Verso.Genre
open Verso.Genre.Manual
open Informal

#doc (Manual) "Addition" =>

:::group "addition_core"
Addition basics
:::

:::author "project_author" (name := "Project Author")
:::

:::definition "addition_spec" (parent := "addition_core")
We write $`a + b` for the result of adding $`b` to $`a`.
This Blueprint starts with the most basic sanity checks around that operation.
:::

:::theorem "addition_right_identity" (parent := "addition_core") (owner := "project_author") (tags := "starter, arithmetic") (effort := "small") (priority := "high")
For every natural number $`n`, adding zero on the right leaves it unchanged:
$`n + 0 = n`.
This is the first sanity check for {uses "addition_spec"}[].
:::

:::proof "addition_right_identity"
Induct on $`n`. The base case is immediate and the inductive step unfolds one
successor on each side.
:::

```lean "addition_right_identity"
theorem nat_add_zero_right (n : Nat) : n + 0 = n := by
  simp
```

:::theorem "addition_assoc" (parent := "addition_core") (lean := "Nat.add_assoc")
For all natural numbers $`a`, $`b`, and $`c`, addition is associative:
$`(a + b) + c = a + (b + c)`.
This is another consequence of {uses "addition_spec"}[].
:::

:::proof "addition_assoc"
Lean already provides this theorem as `Nat.add_assoc`, so this Blueprint entry
links to an existing declaration instead of restating the code locally.
:::
````

This example shows the core pattern:

- define an informal mathematical object
- attach later statements to it with `uses`
- point to related entries without adding dependencies with `bpref`
- keep informal proofs close to the statement
- connect to Lean either locally or through an existing declaration

## Core Block Forms

Blueprint chapters commonly use:

- `:::definition "label_1"`
- `:::proposition "label_2"`
- `:::lemma_ "label_3"`
- `:::theorem "label_4"`
- `:::corollary "label_5"`
- `:::proof "label_4"`

`:::proof "label_4"` attaches to the earlier statement with the same label.

## Connecting Blocks to Lean

Statement-like blocks can connect to Lean in three main ways.

### Inline Lean code

Attach a labeled Lean code block to the same Blueprint label:

````md
:::theorem "addition_right_identity"
For every natural number $`n`, $`n + 0 = n`.
:::

```lean "addition_right_identity"
theorem nat_add_zero_right (n : Nat) : n + 0 = n := by
  simp
```
````

This is the clearest way to connect a Blueprint entry to local formalization
work in the same project.

### Compiled code tagged with `@[blueprint]`

Configure the logical source project in each producing module, after its
Blueprint import:

```lean
import VersoBlueprint
set_option verso.blueprint.project "MyProject"
```

Use a nonempty canonical Lean name as the project string. You can instead
share it through your package's existing `leanOptions` in `lakefile.lean`:

```lean
package MyProject where
  leanOptions := #[⟨`weak.verso.blueprint.project, "MyProject"⟩]
```

Lean's `weak` prefix applies this setting where Blueprint is loaded and lets
independent Lean-only modules ignore the unregistered option. Ordinary Blueprint
attributes, prose directives, inline code and labeled markup enroll their source
automatically; they need a logical project context so the recorded identity is
stable. Changing options in an importing query does not relabel an existing
source. Metadata-only registrations need no source context.

`Informal.Realizations.Authoring.configureProject` configures the exact module
that calls the authoring API; it does not enroll importers. Use it when that
module calls `Authoring.stage` or `Authoring.expectNative` to attach source-authored
realizations, translation claims, requirements, or an independently written
expected proposition. It is not required as a separate opt-in for ordinary
Blueprint attributes or directives.

### Request a proof before writing it

Suppose the project `Probe` already has a theorem node labeled `preservation`.
To request a Lean proof, define the proposition in the module making the
request and register it with the authoring API. Import
`VersoBlueprint.Realizations.Authoring` in that module.

```lean
open Lean Elab Command Informal

def Preserves : Prop := ∀ n : Nat, n + 1 = Nat.succ n

run_cmd liftCoreM do
  Realizations.Authoring.configureProject `Probe
  Realizations.Authoring.expectNative `goal `preservation ``Preserves
```

The first argument identifies this authoring site. Use a distinct identifier
for each call. The definition must be a closed, checked proposition with
concrete universes. Leave future Lean attachments out of the document and
keep strict resolution enabled for names you actually supply.

Build with `lake exe vbp build`. Look for the request in
`lake exe vbp query why-not-complete preservation` and available work in
`lake exe vbp query frontier preservation`. The requirement can be pending
even if a citation blocks starting work. A formalization policy by itself
can also request work without an independently specified proposition.

Later, attach a theorem such as
`theorem correctPreservation : Preserves := fun _ => rfl` to the node's
Lean proof in `Probe`. Keep the request in place. VBP checks the selected
proof against the proposition on each capture. An unrelated theorem can
pass its own native check and still fail this requirement. Removing the
attachment leaves the request pending again. A misspelled attachment, an
unknown node or multiple competing proof declarations is an error.

### Captured assessments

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
`BlueprintDocument` capture supplies the same admitted snapshot to the graph,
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

The graph payload uses schema version 12. Use `statementStatus`, `proofStatus`,
and `actionableStage` for graph readiness. Captured assessments live in
`manifest.nodes`. The status query's `complete` and `declarations` are
replaced by `validation` and `sourceDeclarationSnapshots`; the latter
is display inventory, not current validation evidence. Rebuild existing generated
sites and update API clients together.

Use the `@[blueprint]` attribute when a compiled definition-like
declaration or theorem should appear as a compiled-declaration-backed Blueprint
node. With no string argument, its Blueprint label is the declaration's
qualified Lean name:

```lean
/-- Associativity of addition under its qualified declaration name. -/
@[blueprint]
theorem MyProject.addition_assoc (a b c : Nat) :
    (a + b) + c = a + (b + c) := by
  simpa [Nat.add_assoc]
```

Use `@[blueprint "label"]` when the document should own a shorter or otherwise
independent label:

```lean
/--
Associativity of addition, exposed as a compiled-declaration-backed Blueprint
node.
-/
@[blueprint "addition_assoc_compiled"]
theorem addition_assoc_compiled (a b c : Nat) : (a + b) + c = a + (b + c) := by
  simpa [Nat.add_assoc]
```

This mode is useful when the formal declaration already exists as ordinary Lean
code and you want to register it as a Blueprint node.

An attribute may also contribute its declaration's docstring as the node's
`docstring` statement realization, coexisting with any authored `verso`
statement directive in either registration order (where authored `verso` prose
takes default display precedence). A bodyless attribute association alone is an
independent fact, not an authored introduction. When attaching multiple
declarations to the same label, pass `(docstring := false)` on declarations
whose docstrings should not be captured; duplicate attribute docstrings for one
label are rejected regardless of import or source order. Use an explicit
statement directive when you want authored Verso prose on a shared placeholder.
This rule also applies when attachments come from sibling modules.

For example, after importing a chapter that declares `addition_right_identity`,
this attribute attaches compiled code while preserving the chapter's prose:

```lean
@[blueprint "addition_right_identity"]
theorem attached_add_zero (n : Nat) : n + 0 = n := Nat.add_zero n
```

If that chapter instead declares an empty `:::theorem "addition_right_identity"`,
fill it explicitly in a later chapter that imports it:

```lean
#doc (Manual) "Addition details" =>

:::theorem "addition_right_identity"
For every natural number $`n`, adding zero on the right leaves it unchanged.
:::
```

Include the later chapter to render the completed statement. Attaching the Lean
code and supplying this body can happen in separate sibling modules importing
the same placeholder.

Plain docstrings are parsed
through the Manual Markdown path when possible. With the `doc.verso` option
enabled, standard structural content such as paragraphs, emphasis, lists,
links, code, math, quotations, and section content is converted into Manual
blocks. The same structural content is rendered inside the attached “Lean code
for…” declaration panel. If no docstring is available, the node is still
registered, but there is no imported informal statement body. Capture selects the declaration's direct
compiled documentation. Markdown uses Lean's stored string. Verso uses a
structural encoding of the elaborated document, including supported extension
payloads such as Lean name links. Unknown extensions produce a diagnostic and
leave the native declaration available. Rebuild the owning module to update the
selected comment, including when the declaration occurs inside a Lean fence.

For realization endpoints, use format `docstring` with role `statement` for a
Markdown comment and format `versodocstring` with role `statement` for a comment
compiled with `set_option doc.verso true`. Changing the format changes the
realization key. Update claims to use the new key and review the new binding.
Use `verso` with role `statement` for an authored `:::theorem` / `:::definition`
body and `verso` with role `proof` for a `:::proof` body. Pass
`(docstring := false)` to `@[blueprint]` to omit a declaration's docstring from
Blueprint capture.

Importing `VersoBlueprint` registers Lean docstring handlers for the same
`Informal.uses` and `Informal.bpref` names used in Manual prose. Enable
`doc.verso` in the module containing the declaration and open `Informal` (or use
the qualified role names):

```lean
import VersoBlueprint
open Informal
set_option doc.verso true

/--
An interpolation space based on {uses "normed-space" (intent := "technical")}[].
See also {bpref "interpolation-example"}[the motivating example].
-/
@[blueprint "k-interpolation-space" (proofUses := ["completeness-lemma"])]
def interpolationSpace : Nat := 0
```

Lean elaborates the docstring once into its own docstring tree. The Blueprint
handlers preserve typed references in that tree. When `@[blueprint]` selects
the docstring as its statement, it records the declaration reference and its
`{uses}` dependencies. Capture verifies and converts the compiled docstring
into Manual prose and links. The `origin` and
`intent` options have the same defaults and validation as the Manual role;
`{bpref}` accepts neither option and never adds an edge. Labels can refer to
nodes declared later or in the consuming Blueprint. Duplicate edges use the
normal metadata merge rules, and the attribute's negative `uses` entries and
self-edge suppression apply to docstring dependencies too. Proof dependencies
remain on `(proofUses := [...])`.

Links, automatic reference text, numbering, and hover previews are resolved
when the nodes are placed and traversed. Editor hovers and attached “Lean code
for…” panels use readable fallback text: authored content, or the label for an
empty reference. They do not add dependencies or require a generated site.
Untagged declarations can use these roles as documentation without creating
Blueprint nodes. Importing the handlers only in a later consumer does not
change docstrings already compiled in another module.

Other successfully elaborated Lean docstring extensions retain their fallback
children; their custom semantics are not converted to Manual. Arbitrary Manual
roles and directives do not become Lean docstring extensions. The adapter does
not reparse the docstring or run a synthetic `DocElabM` context.

#### Including an attribute module as a chapter

When a regular Lean module is the primary Blueprint source, import it in the
document module's Lean header and include all of its directly tagged
declarations as one Verso part:

```lean
import MyProject.Formalization.Interpolation

open Verso.Genre
open Verso.Genre.Manual
open Informal

#doc (Manual) "Project Blueprint" =>

{includeBlueprintModule 0 MyProject.Formalization.Interpolation (title := "Interpolation Spaces")}
```

The generated Manual part contains one materialized Blueprint node for each
distinct label with an `@[blueprint]` application in the named module, in first
attribute-application order. This selects contributions, not exclusive ownership:
if sibling modules contribute declarations to one shared label, including either
contributor renders the complete merged node available through the document's
imports. If several declarations in the named module use the same label, the
part contains that node only once, with all of its Lean panels.
Dependencies and declarations accumulate in source order. At most one
declaration per label may contribute an attribute docstring (pass
`(docstring := false)` on additional documented declarations targeting the same
label); any authored Verso statement directive coexists with it and takes
default display precedence. Re-exported or
otherwise transitive modules are not folded into the part: include each desired
module explicitly. Every node follows the same docstring/code-only, numbering,
relation, preview, manifest, and cache path as an individual placement. Its
local display number is allocated in the consuming source's traversal order;
the generated placement does not retain a display number from the provider
module.

Local numbering preserves ordinary elaboration-assigned counts in independently
authored sources. A generated placement adds an offset only to later authored
counts in the same consuming source; it does not renumber sibling chapters.
If reordered authored content makes a shifted count collide with an already
assigned number, that occurrence receives the next number above all assignments
in its source. Reordering authored content without generated placements keeps
its original local numbers.
Use `set_option verso.blueprint.numbering "global"`
when numbers should instead follow the order of the whole assembled document.

Repeated placements share node identity and numbering, but honor their own
explicit code/proof folding options. Without an explicit override, reuse takes
the selected statement or proof occurrence's presentation defaults. A compact
placement does not advertise a declaration-code destination; declaration links
prefer the selected statement's visible code, or another placement that actually
renders it. Adding Markdown or TeX witnesses does not change a placed node's
statement preview key. Disabling external-markup rendering still allows its Lean
code to be reused.

This is Blueprint's current Verso-native counterpart to
[LeanArchitect's `\inputleanmodule`](https://github.com/hanwenzhu/LeanArchitect#extracting-entire-lean-file-to-latex):
it turns tagged declarations from a regular imported Lean module into document
content. The current command includes declaration-backed nodes only. It does
not yet have LeanArchitect's ordered `blueprint_comment` equivalent for prose
interleaved among declarations; put compact prose in declaration docstrings, or
use individual `{blueprint_node "label"}` placements inside an ordinary Verso
chapter when the prose needs its own position.

Module inclusion currently materializes the statement facet only. A separate
informal `:::proof` body persisted in the defining module is not automatically
registered in the consuming document. Proof prose written and traversed in the
consuming document remains available through the ordinary proof facet. This is
separate from the compiled Lean proof: Blueprint's external-declaration panel
does not reproduce the original `:= by ...` source text.

The first positional number has the same structural role as in Verso's regular
`{include 0 Some.Document}` command. It is optional; without it, the generated
part is a child of the current part. The optional `(title := "...")` overrides
the generated title, whose default is the final component of the module name:

```lean
{includeBlueprintModule MyProject.Formalization.Interpolation}
```

The command is available only in Manual documents. It reads Blueprint metadata
from the imported `.olean`; it does not perform a Lean import from inside the
document body. If the exact named module is not available through the Lean
module's import graph, or if it directly owns no `@[blueprint]` declarations,
the command reports an error. A module include is best when declaration
docstrings are the chapter prose. To interleave longer prose between selected
declarations, use individual `{blueprint_node "label"}` placements instead.

#### Placing an attribute-owned node in a chapter

Import the module containing the tagged declaration, then write
`{blueprint_node "label"}` at the exact place where the node should appear:

```lean
import MyProject.Formalization.Interpolation

open Verso.Genre
open Verso.Genre.Manual
open Informal

#doc (Manual) "Interpolation spaces" =>

The next result packages the formal definition used throughout this chapter.

{blueprint_node "k-interpolation-space"}

The surrounding chapter can continue with examples, motivation, or links to
later Blueprint nodes.
```

For an imported `@[blueprint]` node, this command does two jobs. It projects the
persistent Lean-side node into the current document traversal, which gives it a
number, page destination, relation metadata, and generated preview entries; it
then renders that entry through the ordinary Blueprint graft path. A docstring
becomes the statement body. A declaration without a docstring renders as a
code-only node instead of failing with “Blueprint node not found”.

This placement behavior is specific to attribute-owned nodes in Manual
documents. For ordinary `:::theorem` and related blocks, `{blueprint_node}`
continues to mean “render another view of a node already traversed in this
document”. In Slides, grafts continue to read the Blueprint site manifest/cache
passed to the Slides generator.

The usual graft options apply at the placement site, including `+compact`,
`-header`, `(displayLabel := "...")`, and `(facet := "proof")`. Compact mode
intentionally hides the attached Lean panel. For an imported attribute-owned
node, the initial placement currently materializes only its statement facet; a
proof facet is available after a matching `:::proof` has been traversed in the
consuming document. A persisted provider-module proof is not automatically
materialized, and a compiled theorem proof does not automatically become
informal proof prose.

Additional prose can simply surround the placement command. If the tagged
declaration has no docstring and the prose should live inside the numbered
statement shell, write a matching statement block instead; it fills the
attribute-created node and keeps the Lean association and dependency metadata:

```lean
:::theorem "k-interpolation-space"
An interpolation space satisfying the conditions used in this chapter.
:::

:::proof "k-interpolation-space"
The informal proof outline can be maintained separately from the Lean proof.
:::
```

Do not also use `{blueprint_node "k-interpolation-space"}` merely to create the
first occurrence in that case: the statement block is already the canonical
placement. Later `{blueprint_node}` commands may reuse it elsewhere.

#### Automatic dependency inference

`autoDeps` infers dependencies on Lean declarations with Blueprint associations.
By default it follows unassociated helpers until it reaches associated
declarations. Those first associated declarations form the dependency frontier:
the walk stops there rather than flattening their own Blueprint dependencies
into the current node. An empty
inferred dependency list does not establish mathematical independence.

Inference is opt-in and disabled by default. Enable it locally with
`(autoDeps := true)`, or set the file/section default with:

```lean
set_option verso.blueprint.autoDeps true
```

The local argument wins over the option, so `(autoDeps := false)` disables
inference for one node even when the file default is enabled.

Traversal through untagged Lean declarations is controlled independently by a
Boolean Lean option. Here, "untagged" means a declaration without any Blueprint
association, including associations made by external or inline Lean attachments:

```lean
set_option verso.blueprint.autoDeps.expandUntagged true   -- default: follow helpers
set_option verso.blueprint.autoDeps.expandUntagged false  -- direct references only
```

The option has normal Lean scoping: it affects subsequent commands in the
current file/section/namespace, and `set_option verso.blueprint.autoDeps.expandUntagged false in`
limits it to the following command, including a `#docs` command. Nested settings
override the outer value and restore it when the scope ends. Settings are not
exported to importing modules. This option does not enable `autoDeps`; both
controls apply equally to attributes, external-Lean statements, and inline Lean.

For `result → helper₁ → helper₂ → tagged`, the default finds the tagged
dependency through both helpers. With expansion disabled, neither helper is
expanded, but a direct reference to `tagged` still produces an edge. Use
`autoDeps := false` to disable inference altogether, or explicit additions and
exclusions to curate the resulting edges. There is no selective helper list.

For example, the following records an automatic proof dependency from
`"prop9.6.direct"` to `"prop9.5"`. The small propositions illustrate dependency
inference, rather than the contents of any particular paper:

```lean
import VersoBlueprint

@[blueprint "prop9.5"]
theorem prop95 : True := True.intro

@[blueprint "prop9.6.direct" (autoDeps := true)]
theorem prop96Direct : True := prop95
```

The same local option is accepted on labeled inline Lean blocks and on informal
statement blocks that use `(lean := "...")`:

````md
:::theorem "prop9.6.external" (lean := "prop96Direct") (autoDeps := true)
This result follows from Proposition 9.5.
:::

```lean "prop9.6.inline" (autoDeps := true)
theorem prop96Inline : True := prop95
```
````

When inference is enabled, Blueprint starts separate walks from the constants in
the declaration's type and compiled body. A theorem's type contributes statement
dependencies and its proof contributes proof dependencies. The value of a
proposition definition such as `def Derived : Prop := S ∧ True` supplies its
statement, so a reference to `S` contributes a statement dependency. A data
definition contributes type dependencies to its statement and body
dependencies to its implementation. Blueprint classifies each checked
declaration's dependencies by role, including in blocks that contain several
declarations. Each inferred use gates the checked declarations in its source
origin and role and selects the origin of the reached declaration. At an unassociated
definition, theorem, or opaque declaration, when helper expansion is enabled,
each walk follows both its type and body, keeping the axis of the walk that
reached it. For example, a helper's type can introduce a proof dependency when
that helper is used only in the root proof. A Lean declaration is associated with
a Blueprint label by `@[blueprint]` or `@[blueprint "..."]`, by a labeled inline Lean code
block, or by an informal statement block with `(lean := "...")`.

The scan uses elaborated Lean expressions, not names appearing in source text or
tactic scripts. Implicit arguments and instance arguments can therefore
contribute references too. Structures and inductives are followed through their
constructors and constructor types. Constructor and recursor types are inspected
when expansion is enabled and no association stops the walk. The constructor
types of a root inductive are its own body and are inspected even with expansion
disabled. Unassociated axioms, quotient primitives, and missing declarations are
terminal: they do not create synthetic Blueprint nodes.
Visited names prevent cycles and repeated helper expansion within each walk.
There is no fixed hop limit; Lean's normal heartbeat/cancellation checks still
apply. This is expression inspection, not reduction or execution of helper code.

Each attribute, document block or inline Lean fence records its own `autoDeps`
setting, helper expansion policy and exclusions. The environment resolves these
inputs after all imports, using the complete set of associations. Moving a provider
later in a file or into another imported module preserves the final dependencies.
Individual inventory reads use the associations available at the time of the
read. A conflict involving an inferred edge is reported when resolving the
inventory or capturing the project.

Enabling inference in an importing chapter, placing an imported node with
`{blueprint_node}`, or including its module with `{includeBlueprintModule}`
leaves an existing site's `autoDeps := false` setting intact. A declaration
exclusion such as `-helper` has no effect if that declaration never receives
a Blueprint association. Positive declaration references still require an
association when authored.

Lean associations are many-to-many. One Blueprint label may be associated with
several Lean code items, and one Lean declaration may be associated with several
Blueprint labels. Automatic dependency inference emits all associated labels and
deduplicates repeated references within each source realization and dependency axis.

Inferred edges carry origin `"automatic"`. When a theorem mentions the same
target theorem in its type and proof, both edges survive. Its statement requires the
target's statement and its proof requires the target's proof. Self-edges are
suppressed. When the relationship panel combines references to the same label
on one axis, an explicit reference takes precedence over an inferred one.

##### Dependencies through helpers

Continuing the example above:

```lean
theorem helper : True := prop95

@[blueprint "prop9.6.helper" (autoDeps := true)]
theorem prop96Helper : True := helper
```

Here the proof refers to `helper`, which has no Blueprint association. The walk
inspects its type and proof by default, reaches `prop95`, and records an
automatic proof dependency on `"prop9.5"`. Chains of helpers work the same way,
including across imported modules, when helper expansion is enabled. An
unassociated type alias in the root's type likewise exposes its associated
dependencies on the statement axis.

If `helper` is itself associated with a Blueprint label (whether before or
after `prop9.6.helper` is authored), the dependency is on that helper's label
instead. The walk does not continue to `prop95` through that boundary. An
attribute exclusion removes the resulting edge; it does not reopen the excluded
declaration and walk through it.

You can still explicitly curate the same edge:

```lean
@[blueprint "prop9.6.curated" (autoDeps := true)
  (proofUses := ["prop9.5"])]
theorem prop96Curated : True := helper
```

This records a manual proof dependency regardless of the expansion policy.
Use `proofUses` for a result needed to prove a proposition; attribute
`uses` and `{uses ...}[]` in the declaration docstring add statement dependencies.
No prose mention is required for an explicit attribute dependency.

When several Lean declarations genuinely formalize the same informal result,
they can share a Blueprint label. However, helpers need not become separate
Blueprint nodes merely to expose their dependencies. Review inferred edges
against the mathematical argument: elaborated terms can expose implicit
dependencies and still omit mathematical motivation absent from the Lean terms.

This traversal follows LeanArchitect's helper expansion. Status checking
remains separate. Definitions retain body dependencies on the proof axis even
when they have no informal proof body.

Migration from direct-only inference: existing `autoDeps := true` sites may gain
helper-mediated edges. Review those edges and use attribute exclusions to curate
them. Set `verso.blueprint.autoDeps.expandUntagged` to `false` to retain direct-only
inference, or use `autoDeps := false` for fully manual dependencies.

##### Manual additions and exclusions

Manual attribute dependencies can be merged with or excluded from the inferred
set:

```lean
@[blueprint "addition_assoc_compiled"
  (autoDeps := true)
  (uses := ["addition_right_identity", -"addition_zero"])
  (proofUses := [nat_add_zero_right])]
theorem addition_assoc_compiled (a b c : Nat) : (a + b) + c = a + (b + c) := by
  simpa [Nat.add_assoc]
```

`uses` affects statement dependencies and `proofUses` affects proof
dependencies. Each list accepts Lean declaration names or Blueprint label
strings. Use string labels for ordinary Blueprint-only nodes. Prefix an entry
with `-` to remove that inferred or explicit edge from the same axis after
inference and manual entries have been resolved.

A tagged declaration can still receive a prose statement or proof block with the
same Blueprint label. If the attribute has only created dependency metadata for
that statement or proof, the later block fills in the rendered body and keeps
the inferred dependency edges.

#### Attribute-first use-case matrix

| Use case | Current behavior |
| --- | --- |
| Definitions, theorems, structures, and inductives | Supported. They become definition- or theorem-shaped Blueprint nodes. Constructors, recursors, axioms, and declarations introduced with `opaque` are not accepted as direct attribute targets. |
| Omit an explicit Blueprint label | Supported with bare `@[blueprint]`; the label defaults to the declaration's qualified Lean name. Attribute options such as `uses`, `proofUses`, `autoDeps`, and `docstring` remain available. |
| Direct and transitive imports | Supported. Attribute nodes, Lean associations, docstring selections, and dependency metadata persist through imported `.olean` files. Capture reads the bodies from Lean’s compiled docstring metadata. Independent bodyless attribute facts for one label compose; conflicting authored introductions, groups, and authors are diagnosed. |
| Include a regular Lean module as a Blueprint chapter | Supported in Manual documents with `{includeBlueprintModule 0 Some.Module}` after importing the module. Distinct directly owned labels are emitted in first attribute-application order; transitive modules must be named and included explicitly. |
| Place a tagged declaration on a specific Manual page | Supported with `{blueprint_node "label"}` after importing its module. The placement participates in numbering, links, relations, previews, the manifest, and the rendered-fragment cache. |
| Add chapter prose around the declaration | Supported with ordinary prose before and after the placement command. A matching statement directive can also supply authored `verso` statement prose inside the node shell (taking display precedence while keeping any declaration docstring addressable under `docstring`). |
| Reuse the same node in several places | Supported. The node keeps one semantic identity; later `{blueprint_node}` occurrences are presentation views and may use compact/header/display-label options. |
| Use the declaration docstring as the statement | Supported for plain Markdown, standard structural `doc.verso` content, and Blueprint `{uses}` / `{bpref}` references. Structural markup and math also survive in the attached external-declaration panel, where references use readable fallback text. Other custom extensions use their fallback children. An absent docstring produces a code-only placement. |
| Infer formal dependencies | Supported with `(autoDeps := true)` or `set_option verso.blueprint.autoDeps true`. Follows unassociated helpers by default; `set_option verso.blueprint.autoDeps.expandUntagged false` selects direct-only inference. Type/body walks produce statement/proof dependencies respectively. |
| Curate dependencies manually | Supported with attribute options `uses` and `proofUses`, using either Blueprint label strings or tagged Lean declaration names. Prefixing an entry with `-` excludes it on that axis. With `doc.verso` enabled, `{uses ...}[]` inside the adopted docstring adds statement dependencies; `{bpref ...}[]` adds links only. |
| Attach several labels to one Lean declaration, or several Lean declarations to one label | Supported. Associations are many-to-many and are deduplicated by canonical Lean name or Blueprint label as appropriate. |
| Add a separate informal proof | Supported with `:::proof "label"` once the node has a statement payload. For an undocumented, dependency-free attribute node, first add a matching statement directive. A proof body persisted in an imported provider module is not yet materialized by `{includeBlueprintModule}` or an initial `{blueprint_node}` placement. |
| Show the formal declaration | Supported as a highlighted external-declaration panel with its signature, kind-specific structure information, docstring, proof/completeness status, and source link when available. |
| Show the original definition body or `:= by ...` proof text | Not currently supported by the compiled-declaration renderer. The panel renders the declaration interface, not the original source body. Use the source link, or a labeled inline Lean block when the exact authored proof text must be embedded in the page. |
| Put `parent`, `owner`, `tags`, `effort`, `priority`, `pr_url`, or `issue_url` directly on `@[blueprint]` | Not currently supported. These remain Blueprint statement-block metadata. A separate attribute-side metadata surface needs an ownership and validation design before it is added. |
| Use an unplaced attribute node in global views | The persistent node can contribute semantic graph/summary facts, but it has no page destination or rendered preview until it is placed in a Manual document. |

### Existing Lean declarations

Use `(lean := "Nat.add_assoc")` when Lean already owns the declaration and you
want an informal Blueprint node to point at it:

```md
:::theorem "addition_assoc" (lean := "Nat.add_assoc")
For all natural numbers $`a`, $`b`, and $`c`, addition is associative.
:::
```

This links the Blueprint entry to an existing Lean declaration without copying
the declaration body into the chapter.

To track an imported declaration’s own docstring alongside a Blueprint node (or
use it as the displayed informal statement when the directive body is empty), set
`leanDocstring` to one canonical name from `lean`:

```md
:::theorem "public_half_plane" (lean := "LFunction_ne_zero_of_half_lt_re") (leanDocstring := "LFunction_ne_zero_of_half_lt_re")
:::
```

The chapter owns this selection under its `verso.blueprint.project`. The declaration
and its source ranges belong to the upstream package. The direct comment supplies
a statement realization with format `docstring` for Markdown or `versodocstring`
for Verso, also recorded in `Document.format`. Switching formats changes the
realization key and stales existing approvals. If the directive also includes a Verso body,
the Verso body supplies the `verso` statement realization and takes display
precedence while both realizations remain independently addressable for
correspondence claims and reviews. Add a normal `:::proof` to supply
independently authored proof prose. A declaration list still selects exactly one
docstring. Dependencies from the displayed adopted comment apply to its own
Lean edition. If competing comments have no unique default, the node reports a
presentation ambiguity and each exact realization remains available for claims.

The statement's Lean panel does not repeat the adopted docstring: that
declaration's row shows its signature and a note pointing to the statement.
Lean-code previews in generated preview data are shared by every block that
attaches the declaration, so they keep the docstring.

Capture selects the direct docstring from the loaded declaration's compiled
metadata, including server metadata in module-system imports. Rebuild the owner
and consuming chapter after a docstring edit. Missing, empty, inherited, or
ambiguous comments leave the native declaration available and produce a source
diagnostic. A verified comment with unsupported review content can still display
fallback prose, while a review requiring that content remains incomplete.
When a declaration's own comment is identical to its `inherit_doc` target in the
same module, Lean's `.olean` compaction can deduplicate the comment content.
In that case, adoption can mistake the inherited comment for the declaration's own.
See [UPC-0022](roadmap/cards/UPC-0022-expose-inherited-docstring-target/README.md).
Module introductions remain ordinary chapter content. Adopting prose supplies
no review judgment or proof of correspondence.

Proof blocks can attach Lean declarations to the same Blueprint node:

```md
:::proof "addition_assoc" (lean := "Nat.add_comm, Nat.add_left_comm")
The proof is associated with the referenced Lean declarations.
:::
```

These declarations appear in a **Lean declarations attached to this proof** panel,
with their own signatures, status, source links, and hover previews. The proof
facet retains them in generated data; `lake exe vbp query node addition_assoc`
returns that facet under `proof`.

Statement and proof attachments both contribute to the node's associated
declarations, declaration lookup, summaries, and progress. A declaration mentioned
on both facets is counted once in inventory. Capture checks every selected native
declaration independently against its own current source and contracts. An
incomplete or missing proof attachment cannot borrow a sibling's successful check.
Custom native bases on the same label are conjoined. A dependency selects one
owner per declaration and role, so custom bases must avoid duplicating a
declaration under the same role.

With `autoDeps := true`, dependencies inferred from declarations attached to a
proof contribute to the proof-side dependency track. Authored dependencies can
also be supplied with proof-side `uses`. `lake exe vbp query code <decl>` finds
nodes associated through either facet.

Each facet retains its own declaration panels and source provenance. A proof
with no attachments does not borrow its statement's declarations or code panels.
An association is the author's asserted correspondence with the informal node;
the status check does not prove that its Lean type captures the intended
mathematics.

If the same Blueprint label also has a labeled inline Lean block, Blueprint
keeps both Lean associations. External declaration references render with the
informal statement block, while inline Lean blocks render at their source
location.

Notes:

- `(lean := "Nat.add_assoc")` points at Lean-owned declaration names
- `(lean := "Nat.add, Nat.succ")` supports comma-separated declaration lists
- `@[blueprint "addition_assoc_compiled"]` registers a
  compiled-declaration-backed Blueprint node
- bare `@[blueprint]` uses the qualified declaration name as its Blueprint
  label
- `(autoDeps := true)` is accepted by `@[blueprint]`, labeled inline Lean blocks,
  and statement blocks with `(lean := "...")`
- Blueprint labels are Blueprint-owned metadata
- Blueprint label conventions do not rewrite external Lean names

## Attached Foreign Code and Rosetta Analysis

Blueprint supports labeled inline foreign-language code blocks (`rust`, `rocq`,
`c`, `isabelle`, and generic `foreign`):

````md
:::definition "ffi_helper"
Helper routine mirrored in Rust.
:::

```rust "ffi_helper"
pub fn ffi_helper(x: i32) -> i32 {
    x + 1
}
```
````

Current behavior:

- every foreign code block attaches to the Blueprint node named by its label
  and registers a 4-tuple `(node, origin, format, role)` realization source
  (defaulting `origin` to the enclosing Blueprint project, `format` to the
  language name, and `role` to `implementation`)
- without a Rosetta analysis bundle, foreign blocks render in the standard
  Blueprint code panel using built-in Rust highlighting or plain formatted text
- adding `(context := "<ctx>")` (and optional `(key := "<key>")`) compiles a
  relocatable `VersoRosetta.PendingRequest` with zero live server dependency
- standalone `lspCode` blocks, inline `{lspRef}` references, and
  `Block.lspSource` external source excerpts from `VersoRosetta` work directly
  inside Blueprint chapters alongside foreign code panels (collected via
  `collectRosettaRequests` / `collectRosettaExcerpts` and replayed from
  `Bundle.excerpts`)
- live analysis runs out of band through the optional
  `VersoBlueprint.Rosetta.Analysis` module (`analyzeBlueprintWithRosetta`,
  `analyzeIsabelleBlueprint`, `saveRosettaBundle`) and Rosetta's
  `Rosetta.ProverProfiles.IsabelleSessionConfig`
- every Blueprint generator built on `blueprintMainWithPreviewData` natively
  supports offline replay via `lake exe vbp build --rosetta-bundle analysis.json`
  (or `--rosetta-bundle <file>`, repeatable `--rosetta-source-dir <dir>`, and
  repeatable `--rosetta-package-src-dir <pkg>=<dir>` on the generator directly),
  upgrading Rosetta-tagged blocks and references in place with semantic
  highlighting, hovers, local links, and path-sanitized diagnostics
- foreign attachments do not alter native Lean Blueprint proof status; see
  [doc/design/ROSETTA_API.md](design/ROSETTA_API.md) for the full contract

## Math, TeX, and external markup

Blueprint supports ordinary Verso math syntax inside the informal text.

Examples:

```md
Inline math: $`n + 0 = n`

Display math:
$$`\sum_{i=0}^{n} i = \frac{n(n+1)}{2}`
```

Projects can also define reusable TeX macros:

```lean
tex_prelude r#"\newcommand{\NatAdd}{\mathbin{+}}"#
```

After that, Blueprint math can use the macro in rendered pages:

```md
We write $`a \NatAdd b` for addition on natural numbers.
```

Authored Blueprint math and math converted from compiled docstrings share the
project's `tex_prelude` chunks in import order. `tex_prelude` is for math macro
definitions shared between HTML (KaTeX/MathJax) and TeX; custom TeX package
loads and options belong in the document's TeX preamble before the Blueprint
prelude, where Blueprint checks runtime availability of `amsmath`, `amssymb`,
and `mathtools` using LaTeX2e's `\IfPackageLoadedTF` (TeX Live 2022 or
later) before emitting the chunks verbatim. With the shared import order, a
later `\def` can redefine a macro used by an earlier chapter.

Blueprint nodes can also store raw external markup through `tex` and `md`
code blocks:

````md
:::theorem "addition_right_identity"
For every natural number $`n`, $`n + 0 = n`.
:::

```tex "addition_right_identity"
\begin{theorem}\label{thm:addition-right-identity}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```

```md "addition_right_identity" (slot := proof)
Imported Markdown proof sketch.
```
````

External markup attachments are intended for faithful import and comparison
workflows. They are stored on the associated Blueprint node, exported in the
Blueprint manifest, and do not replace an authored Verso body. Rendered node
headers show a small `MD` and/or `TeX` badge when external markup is attached;
the badge is only an attachment signal and does not display the raw source.

To keep an external markup witness without attaching it to a Blueprint node,
omit the label:

````md
```tex
\begin{theorem}
Unlabeled TeX witness kept in the source file while porting.
\end{theorem}
```
````

To start a port before writing the Verso statement, use a labeled standalone
witness block:

````md
```tex "raw_addition_right_identity"
\begin{theorem}\label{thm:addition-right-identity}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```
````

A bodyless Markdown-backed node can still keep Lean links by pairing a bodyless
Blueprint directive with a labeled Markdown witness. The directive contributes
the semantic Blueprint node and `(lean := ...)` declarations; the Markdown block
contributes the source-backed preview body:

````md
:::theorem "raw_addition_right_identity" (lean := "Nat.add_zero")
:::

```md "raw_addition_right_identity" (slot := statement)
# Addition right identity

For every natural number `n`, adding zero on the right leaves it unchanged.
```
````

The generated manifest entry is `targetKind: "externalMarkup"` with key
`externalMarkup:raw_addition_right_identity`. Its external-markup data records
the Markdown source, and its Lean preview keys and `codeData` still refer to
`Nat.add_zero`. Because the directive has no authored Verso body, rendered pages
and the HTML cache use a source-backed Markdown fragment for the visible body;
HTML-cache generation can disable that fragment with
`--external-markup-render none`.

If a label needs more than one external span, give each block a separate slot.
Common slots are `statement` and `proof`; importer-specific slots are also
allowed when they are stable and documented by the project.

````md
```tex "raw_addition_right_identity" (slot := statement)
\begin{theorem}\label{thm:addition-right-identity}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```

```tex "raw_addition_right_identity" (slot := "proof")
\begin{proof}
Raw proof witness kept near the imported source.
\end{proof}
```
````

External markup can also carry a project-relative file location. Locations use
LSP-compatible ranges: zero-based `line` and `character`, inclusive `start`,
exclusive `end`, and a non-empty range. The manifest stores the range using
Lean's standard `Lean.Lsp.Range` JSON shape.

````md
```md "raw_addition_right_identity" (slot := statement) (path := "imported/addition.md") (start_line := 12) (start_character := 0) (end_line := 17) (end_character := 0)
Imported Markdown statement.
```
````

Current behavior:

- unlabeled `tex` and `md` blocks are accepted as hidden source witnesses and do not
  create Blueprint nodes
- labeled external-markup block labels are parsed like labeled `lean` blocks
- a labeled block stores raw source on the associated Blueprint node
  under slot `"default"` unless `(slot := ...)` is provided
- a labeled standalone external-markup block is exported to the semantic
  manifest as `targetKind: "externalMarkup"` with key `externalMarkup:<label>`;
  by default the generated HTML cache also gets a source-backed rendered
  fragment for that key
- a bodyless statement directive with external markup uses the same
  source-backed rendering path for the ordinary generated page body
- manifest entries include `authoredLabel` alongside the canonical `label` so
  clients can display and round-trip punctuation-heavy authored labels without
  parsing Lean pretty-name quoting
- source-backed rendered fragments choose Markdown `statement`, Markdown
  `default`, TeX `statement`, then TeX `default` when multiple source slots are
  available; Markdown is rendered by MD4Lean with raw HTML disabled and falls
  back to escaped source if MD4Lean cannot render the fragment, while TeX
  sources are escaped
- if a bodyless directive for the same label carried `(lean := ...)`, the
  external-markup manifest entry keeps the corresponding Lean preview keys and
  `codeData`
- generation emits a non-fatal warning if traversal recorded Lean preview
  metadata for a bodyless/source-backed node but the exported manifest entry no
  longer carries it
- pass `--external-markup-render source` during manifest/cache generation to
  render the selected source as escaped source text, or
  `--external-markup-render none` to keep source-backed entries manifest-only with
  no HTML cache body
- if the same label also has a rendered statement or proof, the external markup
  is attached to that block's manifest entry instead of creating a separate
  external-markup entry
- uniqueness is by label, language, and slot, so `tex`/`statement` and
  `md`/`statement` can coexist
- repeating the same label/language/slot key is an error
- locations are all-or-nothing: provide `path`, `start_line`,
  `start_character`, `end_line`, and `end_character`, or omit the location
- the block is not displayed in the rendered output unless `(display := summary)`
  or `(display := source)` is provided, or the file sets
  `set_option verso.blueprint.externalMarkup.display "summary"` or `"source"`
- display and source-backed cache rendering are intentionally a preview path:
  Markdown cache fragments use MD4Lean with escaped-source fallback, while
  richer converters can still replace this path when projects need TeX or
  native Blueprint structure

### Original Source Provenance

Blueprint can record a three-level source provenance chain for audit tooling:
original source document, Verso Blueprint node, and associated Lean material.
This phase stores the source-document catalog and source spans for each
statement/proof facet.
Generated Blueprint node shells show a compact source chip when a node has
source provenance. The chip opens a lightweight source preview whose header
names the document (`Source · Lecture Notes`, or `Sources · 2` for several),
followed by the recorded span details. Fuller source review interfaces such as
PDF page viewers, crop overlays, and side-by-side text review remain interface
work for clients or later Blueprint UI.

Declare source documents with `:::source_document`. The directive body must
contain exactly one Verso metadata block:

````md
:::source_document "paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
pageRoot := "source/pages"
imageRoot := "source/pages/images"
%%%
:::
````

A span may give a text range: a file path and its lines. Such spans require
their document to set `textRoot`, the directory, relative to the project root,
that the paths are relative to, for example a checkout of the source's
repository:

````md
:::source_document "grh-public-theorems"
%%%
title := "Public GRH theorems"
kind := .text
textRoot := "riemann-hypothesis"
%%%
:::
````

Paths and `textRoot` must be relative and may not leave their root with `..`.
The build checks that each file exists under `textRoot` and that its line
range lies within it. When `textRoot` is inside a GitHub checkout, the source
popup links each text span to its lines at the checkout's current commit,
using GitHub's `#L<start>-L<end>` fragment; otherwise the span is shown
without a link.

Attach source provenance to a Blueprint node with a leading metadata block
inside the node directive. The metadata block must be the first block in the
directive body; a later metadata block is rejected so that provenance is easy to
find and strip before rendering the visible statement.

A statement and its proof can cite different pages or different source
documents. Each facet's generated preview retains its own provenance. When
several facets share a Lean-code preview, that preview lists their combined
source references.

````md
:::lemma_ "addition_right_identity"
%%%
source := {
  document := "paper"
  spans := #[
    {
      page := "12"
      anchor := "lem:addition-right-identity"
      citation := "Lemma 2.1(1)"
      text := some {
        path := "source/pages/page-12.md"
        startLine := 41
        endLine := 45
      }
      pdf := some {
        path := "source/pages/page-12.pdf"
        image := "source/pages/images/page-12.png"
      }
    }
  ]
}
%%%

For every natural number $`n`, $`n + 0 = n`.
:::
````

The generated manifest exports declared documents in `sourceDocuments` and each
manifest entry's original-source refs in `entry.sources`. Normal generated node
shells also show a compact source chip when source provenance is present; open
it to inspect the source document id, source-native anchor and citation, page
summary, and recorded text/PDF span details.

When an entry has exactly one source ref and every span has the same nonempty
citation, the chip displays that citation as `source: ...`. Repeating a citation
across several pages is supported. A single ref with uncited spans or differing
citations uses `source 1`; entries that aggregate several refs use `sources N`
so the compact label does not hide additional provenance. The expanded panel preserves
every span in its recorded order, regardless of the compact label.

`anchor` is a stable identifier in the original source, such as a TeX
`\label`; `citation` is the corresponding human-readable source identity, such
as `Lemma 2.1(1)` or `Equation (2.4)`. These fields do not replace the
Blueprint node's label or generated heading number. A node may therefore remain
`Lemma 2.2` in the Blueprint while its source chip explicitly reads
`source: Lemma 2.1(1)`. Keeping the identities separate avoids silently
changing graph keys, Blueprint references, or site-local numbering to imitate
the source document.

Source-native identity is qualified by the source-document id: the same anchor
in two documents denotes two different origins. Citations are display text,
not join keys. Several regions may legitimately share one anchor or citation.

Provenance is not a promise of a renderable original excerpt. An anchor-only
reference remains useful without a published asset or an anchor-to-location
mapping. Keep that metadata visible; an informal Markdown/TeX attachment is not
an original-source excerpt merely because it can be rendered. `sourceLocation`
locates authored Blueprint or Lean code, whereas `sources` records its
original-source provenance.

Each source span must supply at least one location: a page, source anchor, text
range, or PDF location. Any one of these is sufficient; a `citation` alone is
not a location. Supplied `page`, `anchor`, and `citation` strings must be
nonblank (not empty or whitespace-only). Omit optional fields instead of using
blank strings; supplied text ranges and PDF locations must also be valid.

For a text source such as the TeX input itself, omit `page` and use a source
anchor, a text line range, or both:

````md
:::source_document "paper-tex"
%%%
title := "Representation Theory (TeX source)"
kind := .text
%%%
:::

:::lemma_ "addition_right_identity"
%%%
source := {
  document := "paper-tex"
  spans := #[{
    anchor := "itm:addition-right-identity"
    citation := "Lemma 2.1(1)"
    text := some {
      path := "paper.tex"
      startLine := 439
      endLine := 440
    }
  }]
}
%%%

For every natural number $`n`, $`n + 0 = n`.
:::
````

Manifest clients should read `entry.sources`; there is no singular
`entry.source` field. Lean code preview entries may contain multiple refs when
several sourced Blueprint nodes share the same rendered Lean preview. External
declaration previews are keyed by canonical declaration, while inline code
previews are keyed by the source code-block identity and use
`targetKind: "inlineLeanCode"`. Declaration-specific inline identity is the
source code-block identity plus the declaration's position in the owning block
entry's ordered inline code metadata (`definedDefs` followed by
`definedTheorems`).
Manifest entries also include `sourceLocation`, a lookup result for the authored
Blueprint label/facet location or Lean declaration source. A module name and
declaration range alone do not identify a source file. If an imported package's
source is missing, a same-named local declaration cannot supply its location.
In that case `sourceLocation.ok` is false and the declaration has no source
link. Verified Lean toolchain files use module-relative paths.

The generated site resolves labels and declarations through Lean running in
VIR. Code-only previews show the associated Lean fragments in source order.
Use `lake exe vbp query` to inspect the generated data offline.
The built-in source preview is intentionally lightweight; richer PDF page
viewers and crop overlays remain Blueprint/Verso interface work.

Blueprint also supports best-effort KaTeX linting during elaboration. KaTeX is
the renderer used by the generated HTML, so this helps catch math problems
before the final site render.

## Groups, Authors, and Metadata

Use `:::group` to define reusable group metadata:

```md
:::group "group_1"
First chapter
:::
```

The body is the group's title. Keep it short: the group chip in each member's
header shows it.

Use `:::author` to define author metadata:

```md
:::author "author_1" (name := "Jason Example")
:::
```

Statement-like directives can carry:

- `(parent := "group_1")`
- `(owner := "author_1")`
- `(tags := "starter, arithmetic")`
- `(effort := "small" | "medium" | "large")`
- `(priority := "high" | "medium" | "low")`
- `(pr_url := "https://github.com/org/repo/pull/123")`
- `(issue_url := "https://github.com/org/repo/issues/109")`

These fields are primarily used by rendered overview pages and project triage
views.

`pr_url` and `issue_url` accept any `http://` or `https://` URL after trimming
surrounding whitespace; on a statement block a blank value is treated as
absent, while a proof block rejects either option whatever its value. The
trimmed URL is published as written into the
rendered pages and the generated manifest, so do not put credentials or other
private data in it. The metadata panel captions the issue link with the
trailing numeric path segment of the URL (`#109` for `…/issues/109`, also
`…/-/issues/109#note`), or with `link` when the path does not end in a number.
The manifest entry carries `issueUrl` as written and a derived `issueNumber`,
which is `null` when no number can be read. Issue links do not count toward
the summary's linked-PR statistics.

## Rendering Surface

### Rendered statement blocks

Rendered statement headers show related metadata chips in this order: group,
uses, used by, external-markup badge, then Lean status. The statement `uses`
chip shows statement-side dependencies; proof headers show their own `uses`
chip for proof-side dependencies on the same label. This keeps prerequisites
for the statement and prerequisites used only by the proof visually distinct.
The group chip shows the title of a declared `:::group`, cut short when it is
long; its tooltip and popup give the whole title.
When local or external Lean material is available, the rendered page links or
previews the associated content. A uses popup covers one facet, so its rows
show only non-default dependency origin or intent badges; used-by rows also
show whether the dependency is declared in the statement or the proof.
A proof's dependency badges describe only the proof contribution, even when the
same target has different statement metadata. Manifest-backed blocks, including
grafts, use the same rule. Statement headers retain empty dependency chips and a
missing Lean association indicator; proof headers show their own dependencies
without repeating statement-only group, used-by, markup, or Lean status controls.

Relation chips open a popup on click. A document that sets
`verso.blueprint.relationPanels.openOnHover` opens them when the pointer rests on
the chip instead, and closes them when it leaves; a click then keeps the popup
open. Custom renderers choose with `PanelConfig.openMode`, or take the block's
choice with `PanelConfig.forBlock`. The popup closes
with Escape, its close button, or a click outside it. Opened from the keyboard,
it takes focus to its first row, and closing it with focus inside returns focus
to the chip. The popup header names the relation and its count (`Statement uses
· 3`, `Used by · 2`, `Group · Public results · 4 blocks`); the block it belongs
to is in the popup's accessible name and its label in the header's tooltip. Its rows
show each related block's heading status mark, title and badges, beside a
preview of the selected row whose heading links to that block. A group popup
lists every member, the block itself marked "this block", even when it has only
one other member. A popup with one row shows only the preview, and its heading carries the row's status mark and
badges. A row without a rendered body shows an unavailable-preview message and
makes no cache request.

Inline preview triggers require manifest-backed rendered fragments. A missing
or stale preview key renders the shared preview diagnostic instead of inventing
label-only fallback HTML.

When labeled inline Rust code is attached to a node, the rendered page also
shows an associated Rust code panel below the statement body.

### Dependency graph

`blueprint_graph` renders a dependency-oriented view of the current Blueprint
document.

Use it as either:

```lean
{blueprint_graph}
```

or with explicit graph layout options:

```lean
{blueprint_graph (direction := LR)}
{blueprint_graph (direction := LR) (pack := true)}
{blueprint_graph (preview := hover)}
{blueprint_graph (preview := hover) (previewPlacement := anchored)}
```

Supported directions are `LR`, `RL`, `TB`, and `BT`. When `(direction := ...)`
is omitted, the command falls back to the
`verso.blueprint.graph.defaultDirection` option.
The `(pack := true | false)` option controls Graphviz component packing for
disconnected graph components. It defaults to
`verso.blueprint.graph.defaultPack`, which is `false`.
The `(preview := pinned | hover)` option chooses the initial graph-node preview
behavior. The default is `pinned`: clicking a node opens a persistent preview
panel that stays open until closed. `hover` opens a transient preview that
disappears after the pointer leaves the node and preview panel.
The `(previewPlacement := docked | anchored)` option chooses where the preview
panel appears. The default is `docked`, so both pinned and hover previews
open in the graph corner unless `anchored` is selected to place the panel near
the active node.

The rendered graph page is interactive:

- a `View` selector switches between the full graph and any derived grouped
  views
- a `Legend` button opens the current graph legend in a popover
- a `Graph options` button exposes runtime graph options such as direction and
  component packing, plus the graph-node preview behavior and placement
- when grouped metadata produces multiple children for the same parent, the
  selector includes a synthetic group overview plus one subgraph view per group

The command-side options and the runtime graph controls are compatible:

- `(direction := ...)` chooses the initial graph direction when the page first
  loads
- the rendered `Graph options` control lets readers switch among the supported
  directions, toggle component packing, and choose between pinned and
  hover previews and docked or anchored placement without regenerating the site

Group metadata may be used to organize the presentation, but grouping does not
change dependency edges.

Lean callers build a semantic `GraphModel` before traversal and finalize it
into an immutable `GraphData` record after traversal. The bundled graph
renderer uses the same projection. See [Graph Data APIs](./API.md#graph-data-apis).

The graph uses two orthogonal status tracks:

- statement border:
  `Unassessed`, `Blocked`, `Ready to formalize`, `Formalized`
- proof fill:
  `Unassessed`, `No proof status`, `Lean code incomplete`,
  `Locally formalized`, `Locally formalized + dependencies complete`

For theorem-like nodes, the statement can be formalized while the proof remains
unfinished. These labels summarize the node's selected native Lean checks and
dependency axes. `manifest.nodes[].realizations` (and
`lake exe vbp query realizations <label>` / `why-not-complete <label>`) carry
the results of other realizations, correspondence relations, and reviews.

Read the proof fill states as:

- `Unassessed`: the node has no ordinary Lean declaration
- `No proof status`: the fill is neutral, for example for a statement-only
  proposition definition
- `Lean code incomplete`: an associated native theorem proof has a gap such as
  `sorry` or has unfinished verification
- `Locally formalized`: the local native proof or implementation passes while a
  selected Blueprint prerequisite remains unfinished
- `Locally formalized + dependencies complete`: the local native proof or
  implementation and its selected Blueprint prerequisite closure pass

`actionableStage` reports the next ready native check from the captured frontier.
If several declaration checks on a node are ready, the order is `statement`,
`implementation`, then `proof`. A theorem with `sorry` keeps its
`Lean code incomplete` fill when its prerequisites pass and the next step becomes
`proof`. A computational definition with an unfinished body can have an
`implementation` step. Prose-only nodes have no native work item. Missing or
unusable external declarations appear in diagnostics and do not create work items.

Each dependency on a label with Lean declarations requires Lean checks of that
target. All ordinary Lean declarations associated with the target label form one
development, and the dependency requires every one of them. The dependency's
axis decides which check of each declaration it requires:

| Target declaration | Statement dependency (`uses`) | Proof dependency (`proofUses`) |
| --- | --- | --- |
| Theorem | Its statement | Its proof |
| Data definition | Its implementation (body) | Its implementation (body) |
| Proposition definition | Its statement | Its statement |

A statement that mentions a theorem is meaningful once that theorem is stated,
so a statement dependency on an admitted (`sorry`) theorem does not block the
statement, while a proof dependency on it blocks the proof. A statement whose
Lean type really contains the admitted proof is still caught by its own
dependency-closure check. A definition's body is part of its meaning, so it
gates both axes when the definition is the target of a dependency. For a
data definition as a source, `uses` gate its statement and `proofUses` gate its
implementation. The implementation also requires its own statement. An authored
`proofUses` can belong to a Verso proof added later. If collection finds no
proof or implementation to own it, the edge reports `missing-use-owner` in
`manifest.frontier.uses` (surfaced by `lake exe vbp query diagnostics`). A proposition definition on its own has no native
proof work item. A target with
no ordinary Lean declaration, or an unresolved label, leaves the dependency
selection unfinished, which blocks the dependent. A bare label selects the
consuming origin. Inferred uses and declaration references retain the target's
origin, including when both realizations share a concept.

Lean completion independently inspects the full transitive dependency closure of
associated checked declarations: their types, available values (including opaque
values), inductive constructor types, and recursor reduction rules and links.
A theorem using an unassociated admitted helper is incomplete even when its own
source has no `sorry` and the Blueprint graph has no edge for that helper.

The guarantee is conservative: **complete implies no reachable `sorryAx` in the
checked declaration closure**. Completion requires a closed inspection with
neither observed holes nor missing, hidden, or unchecked information. Lean's
cached positive axiom footprints remain useful observations. Cached absence
never certifies completion: recursive constructor traversal can leave an empty
cached footprint even when a transitive hole exists.

Blocked analysis stops after an observed witness on each axis rather than
exhaustively enumerating every reachable blocker. Breadth-first search finds
nearby admitted helpers without first unfolding large unrelated proof closures.
An axis with no observed blocker must still close its inspected graph; whole
completion always requires the full declaration certificate. Reported evidence
and verification gaps are observations, not an exhaustive hole inventory.

This assumes ordinary kernel-checked Lean artifacts and faithful checked
constant views, rather than deliberate kernel/environment manipulation.
Completion means absence of admitted `sorryAx` holes, not freedom from other
axioms, nor correctness of the intended mathematical statement. Genuine axioms
are allowed as dependencies; directly associated axiom declarations retain the
separate `axiomLike` blocking policy. Ordinary hypotheses are hypotheses.

Body access uses Lean's original declaration kind to distinguish a genuine
axiom from a hidden theorem or definition. An own-name entry in an axiom
footprint is not kind evidence: without initialized imported extension state,
the collector can synthesize that entry from a hidden axiom view. Programmatic
exported imports with `loadExts := false` therefore retain unavailable-body
coverage gaps for hidden declarations; they do not turn exposed consumers into
complete declarations. Loading the bodies with `importAll` permits ordinary
checked inspection. Original-kind lookup shares Lean's assumption that
declarations were added through its normal `Lean.addDecl` pipeline.

Known holes and verification gaps are separate facts and may coexist. Hidden
proofs remain unverified even if their cached footprint is empty. A positive
footprint proves that some hole exists, but does not reveal its origin. It can
be localized to the proof only after independently verifying the visible
statement closure; otherwise its location remains unknown. Unknown locations
block both completion tracks. Verification gaps identify the declaration, axis,
and reason (`bodyUnavailable`, `declarationUnavailable`, or
`uncheckedExpression`); they never assert that a hole was observed.

For visible bodies, identical outer lambda binder types repeating the
statement telescope belong to statement evidence. Other annotations in the body
remain proof evidence. Constructor fields belong to statement evidence. Direct
terms and inherited dependency observations retain distinct origins and both
can occur on an axis; inherited holes carry no local source-reference count.
An inherited hole or a verification failure blocks completion without proving a
local proof-writing task. Frontier advice remains tracked in
[#476](https://github.com/leanprover/verso-blueprint/issues/476).

| Inspected declaration | Known evidence | Verification | Completion |
| --- | --- | --- | --- |
| Visible clean type/body and closed clean dependencies | None | Verified | Complete |
| Visible direct `sorry` | Direct, on its observed axis | Verified or partial | Incomplete |
| Clean local body using admitted helper | Dependency, on consuming axis | Verified or partial | Incomplete |
| Constructor or nested field depending on admitted type | Statement dependency | Verified or partial | Incomplete |
| Hidden body with empty cached footprint | None unless visible evidence exists | Body unverified | Blocked |
| Hidden body with positive footprint, verified clean statement | Proof, unknown origin | Body unverified | Incomplete |
| Hidden body whose statement already explains positive footprint | Statement plus unknown-location evidence | Body unverified | Incomplete |
| Exposed body using a hidden helper with empty cache | None unless other evidence exists | Helper unverified | Blocked |
| Missing checked declaration or open dependency boundary | None unless other evidence exists | Unverified | Blocked |
| Directly associated genuine axiom | Axiom-like policy | Body intentionally absent | Blocked |
| No associated declarations | None | No declaration certificate | Unassessed |

The statement track for theorem-like nodes requires verified statement coverage
and no statement or unlocalized hole. A proof-only verification gap can leave
that statement track complete; the proof track remains blocked. Definitions
require both axes for statement completion. Whole-declaration `isProved`
describes native closure. A captured role can be `waiting` when its local
checks pass and `complete` when its selected Blueprint prerequisites also
pass. Authored contracts retain their detailed results.

`ProvedStatus.incomplete` carries `IncompletenessInfo` with `knownSorry` and
`unverified` arrays. Empty incomplete payloads and default declaration statuses
are unverified, never complete and never invented sorry evidence. `SorryWhere`
and `SorryOrigin` both include `unknown`. `hasTypeGap`/`hasProofGap` describe
observed axis blockers; `hasUnverifiedType`/`hasUnverifiedProof` describe coverage.
Use completion predicates for decisions instead of testing zero source counts.

Duplicate snapshots retain each axis/origin pair and the maximum known source
count, plus every verification gap. `proved` remains a neutral merge element;
missing and axiom-like declarations retain their blocking dominance in display
inventory. Summary completion and headings use fresh captured realization
assessments. Summary API fields are `incompleteDecls`,
`incompleteDetails`, and `withIncompleteCode`, since blockers include uncertainty.

Lean callers use `Informal.Data.analyzeDeclaration name` in the environment
monad; the classifier fetches the canonical checked declaration itself.
Direct callers of `ConstantInfo.blueprintBodyAccess` now pass `env` and its
checked `info`, replacing the former declaration-name and axiom-footprint
arguments. The environment supplies the original-kind evidence.
`ProvedStatus.ofInspection_not_reachable` connects the standalone production
completion constructor to the closure certificate theorem, and
`certifiedNoSorryModulo_not_reachable` covers session/batch incremental deltas
against an environment-pinned `CertifiedSorryRegion`. The expression extraction
and checked-environment API form the trusted boundary of those theorems.
For agents, use `lake exe vbp query status <label>` after building the current
sources; see [API](API.md#lean-completeness-evidence).

Red graph warning markers identify unresolved Blueprint references. Missing native
declarations and unavailable sources remain detailed assessment diagnostics.
Missing informal coverage is informational; it does not create a prose
proofreading requirement.

### Progress summary

`blueprint_summary` renders a summary page for the current Blueprint document.

The default view is an overview: it highlights overall progress, current
blockers, and the next ready work items first, while keeping deeper audit and
structural sections collapsed until needed.

That page uses dependency data, metadata, and Lean status to present:

- automatic progress counts
- blockers and incomplete declarations
- next ready work and project triage information
- grouped rollups by parent, owner, and tags

For routine project work, read the summary from top to bottom:

1. Start with **Current blockers**. Missing external declarations and incomplete
   Lean declarations usually explain why apparently small tasks are not ready.
2. Use **Actionable priorities** for work that can start now and already
   unlocks downstream entries.
3. Check **Quick wins** when you want small high-priority tasks.
4. Use **Dependency insights** and **Structure and coverage** when planning a
   larger batch of work or reviewing the shape of a Blueprint.
5. Use **Metadata audit** to keep ownership, effort, tags, and linked PRs useful
   for collaborators.

Some summary sections use deliberately practical project-management terms:

- **Actionable** entries have an unfinished native statement or body check whose
  selected prerequisites allow work to start now.
- **Actionable priorities** are the actionable entries that also unlock
  downstream work. The broader **Ready now** count, quick wins, and owner/tag
  rollups still include actionable leaf entries with no dependents.
- **Quick wins** are actionable entries marked with high priority and small
  effort metadata.
- **Lean requirements complete** counts entries whose generated native checks and
  selected Blueprint prerequisites pass. Local native checks can pass while
  selected prerequisites remain unfinished.
- **Direct uses** count immediate statement or proof dependency edges into an
  entry. **Downstream unlocks** count entries that depend on it transitively,
  with cycles ignored.
- **Group health** rolls progress, blockers, Lean gaps, and unlock counts up by
  parent or group, and points at the next ready child when one exists.
- **Proof debt** groups incomplete or missing Lean declaration snapshots by
  parent or group.
- **Metadata audit** lists entries that have PR links and entries missing owner,
  effort, or tag metadata.

Maintainer-oriented diagnostics such as external declaration render failures are
available through an explicit summary debug option so they do not appear in the
default end-user view.

### Bibliography page

`blueprint_bibliography` renders the bibliography entries
registered in the document.

Projects that do not use citations can omit this page entirely.

### Math-enabled previews

Blueprint pages support shared previews in generated HTML, including math
rendering through KaTeX.

## Metadata Export and Preview Data

Use `lake exe vbp query` to inspect the site and `lake exe vbp check` to
validate it. The generator currently writes a private manifest and rendered
fragments for previews, grafts and slides. Regenerate them together when
changing VBP revisions. See [Generated Data Files](./API.md#generated-data-files)
for implementation details.

After building the relevant Lean targets, useful inspection flags on a
Blueprint generator are:

```bash
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --dump-schema
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --dump-manifest
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --dump-html-cache
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --help
```

- `--dump-schema` prints the JSON Schema for the manifest
- `--dump-manifest` prints the generated manifest JSON instead of writing the
  site and then reading the file
- `--dump-html-cache` prints the rendered-fragment cache JSON
- `--help` includes these manifest-related flags alongside the usual rendering
  options

## Reusing Blueprint Nodes and Previews

Blueprint has one reusable preview data model. Manual pages can graft from the
current traversal state, Slides and generated audit pages can graft from the
manifest/cache files emitted by a Blueprint site, and browser-side UI can
resolve and insert previews after the page loads. See
[`API.md#generated-data-files`](./API.md#generated-data-files) for the data
contract shared by those workflows.

### Grafting a Node

Use `{blueprint_node "label"}` when an overview, introduction, roadmap, or slide
needs to feature an existing Blueprint entry without rewriting it.

In Manual documents, an ordinary informal node resolves from the current
traversal state:

```lean
import VersoBlueprint

open Verso
open Verso.Genre.Manual
open Informal

#docs (Genre.Manual) doc "Overview" :=
:::::::
:::theorem "thm:key"
The statement to feature.
:::

{blueprint_node "thm:key" -header +compact}
:::::::
```

An imported node owned by bare `@[blueprint]` or `@[blueprint "label"]` is the
other Manual case. If the label is not yet in the traversal, the command first
materializes the persistent attribute node at that source position, then
renders the same graft shell. See [Placing an attribute-owned node in a
chapter](#placing-an-attribute-owned-node-in-a-chapter) for the attribute-first
workflow and its current code/proof limitations.

In Slides decks, the same source command is available after importing
`VersoBlueprint.Slides`, but the rendered node comes from the manifest/cache
files passed to the deck generator:

```lean
import VersoBlueprint.Slides

open VersoSlides

#docs (Slides) deck "Talk" :=
:::::::
# Key statement

{blueprint_node "addition_assoc" (siteBase := "blueprint")}
:::::::
```

The first positional argument is the Blueprint label to graft. Available options
are:

- `(facet := "statement")` or `(facet := "proof")`; statement is the default
- `(displayLabel := "...")`, which overrides the displayed label/number in the
  grafted shell without changing the semantic manifest entry
- `+compact`, which omits attached Lean-code panels
- `+header` or `-header`; headers are shown by default
- `(siteBase := "...")`, for Slides decks whose manifest links should open
  against a Blueprint site hosted next to, or below, the deck

Presentation options such as `-header` and `+compact` do not create new nodes,
dependencies, groups, or manifest entries.

### Side-by-side Slides

In Slides decks, use `blueprint_side_by_side` to place grafts next to each
other on one slide. Add `+boxed` when each side should be visually framed:

```lean
:::blueprint_side_by_side +boxed
{blueprint_node "thm:key" -header +compact}

{blueprint_node "thm:key" (facet := "proof") -header +compact}
:::
```

The directive is presentation-only. Each child remains an ordinary
`{blueprint_node ...}` command with its own label and options; the directive does
not create dependencies, groups, or new manifest entries. Manual documents
reject it: place the `{blueprint_node}` commands one after another instead.

### Slides Generator Setup

A Slides deck that contains `{blueprint_node}` must use the Blueprint slide
wrapper. The wrapper adds the Blueprint slide CSS/JS assets, reads the manifest
and rendered-fragment cache, renders node grafts into static slide HTML, and
copies preview data into the deck output when requested.

```lean
import VersoBlueprint.Slides
import MyTalk.Deck

def main : IO UInt32 :=
  Informal.Slides.slidesMainWithBlueprintPreviews
    { outputDir := "_out/slides" }
    (previewManifest? := some "_out/site/html-multi/-verso-data/blueprint-manifest.json")
    (%doc MyTalk.Deck.deck)
```

Choose a dedicated slide output path. The generator creates the directory and
replaces the whole deck on a successful rebuild. Keep the source site outside
the deck directory. See [Generated output ownership](#generated-output-ownership).

Build a deck that uses a generated site **after the site build finishes**.
A nested build tries its output lock once. If the lock is busy, the build
reports a conflict immediately so it cannot wait on its own caller. This can
happen even with separate directories when either path contains non-ASCII
characters, because the lock also protects against Unicode path aliases.
The same rule applies to another task that requests output while a writer
is active in its process. Independent top-level processes wait their turn.

A direct Lean generator cannot tell a subprocess launched by your own code
that it holds a lock. Start that subprocess after the generator returns.
Waiting for it inside a rendering step can deadlock if the locks conflict.

When `previewHtmlCache?` is omitted, the wrapper looks for
`blueprint-html-cache.json` next to the provided manifest. Pass
`previewHtmlCache?` explicitly if the cache lives elsewhere.

The slide generator also seeds the deck's Verso hover table from the cache, so
cached Lean fragments keep the usual `data-verso-hover` markup instead of
embedding duplicate hover payloads into each code token.

### Generator-side Consumers

Custom generators should follow the same manifest/cache path as Slides. This is
the right layer for audit reports, dashboards, comparison pages, and other
interfaces that create their own wrappers around Blueprint nodes.

See [`API.md#lean-graft-and-render-apis`](./API.md#lean-graft-and-render-apis)
for the reusable `Informal.Graft` data shapes, manifest/cache lookup helpers,
and lower-level block-shell rendering APIs.

### Browser runtime

Manual pages and slides load their bundled preview and graph features
automatically. Keep the generated assets together when deploying a site.
They use a private format shared by the Lean generator and its runtime.

### Troubleshooting Grafts

- `Blueprint node not found` means the label/facet pair did not match a
  rendered Blueprint preview. Check the label spelling and use
  `(facet := "proof")` when grafting a proof block instead of the statement.
  The diagnostic includes the requested label, facet, and normalized manifest
  key.
- `Preview manifest unavailable` in Slides means the deck generator did not pass
  `previewManifest?` to `slidesMainWithBlueprintPreviews`.
- `Blueprint HTML cache entry not found` means the manifest entry was found, but
  the matching rendered-fragment body was not in `blueprint-html-cache.json`.
  Keep the manifest and cache from the same Blueprint render. For source-backed
  external-markup entries generated with `--external-markup-render none`, a
  semantic manifest entry without a cache body is expected; custom renderers
  should treat those entries as metadata-only.
- `siteBase` only affects Slides link rewriting. Manual grafts resolve from the
  current document traversal state and do not need it.
- `-header`, `+compact`, and `+boxed` are presentation options only. They do not
  create new nodes, dependencies, groups, or manifest entries.

## Blueprint APIs

See [Choosing an API](./API.md#choosing-an-api) for the CLI and Lean interfaces,
[graph data](./API.md#graph-data-apis) for the Lean graph model, and
[grafts](./API.md#lean-graft-and-render-apis) for rendering in another document.

## The Generator Entry Point

Blueprint projects normally expose a small generator `main` function.

In the commands below, `<GeneratorMain>.lean` stands for the Lean file that
defines the generator `main`, such as `ProjectTemplateMain.lean`.

Minimal example:

```lean
import VersoManual
import VersoBlueprint.PreviewManifest
import ProjectTemplate.Blueprint

open Verso Doc
open Verso.Genre Manual

def main (args : List String) : IO UInt32 :=
  Informal.PreviewManifest.blueprintMainWithPreviewData
    (%doc ProjectTemplate.Blueprint)
    args
    (extensionImpls := by exact extension_impls%)
```

This Blueprint-provided main wrapper owns the Blueprint-specific generation
layer around Verso's renderer. It injects the frontend assets required by
Blueprint-specific rendered surfaces, applies Blueprint's preview-data and
public-xref emission policy, and keeps downstream projects from needing to
remember those dependencies manually.

Blueprint does not keep compatibility layers for renamed helpers, documented
public entry points, read-through aliases, command aliases, or old rendering
paths. When an interface changes, update the in-repository callers, tests,
examples, and documentation together; downstream projects can migrate when
they update their pinned Blueprint revision. New generators should call
`Informal.PreviewManifest.blueprintMainWithPreviewData` directly.

For normal local and CI usage, prefer the project helper:

```bash
lake exe vbp build
lake exe vbp build --serve
```

Use `build --output <dir>` to choose a destination and `query --site <dir>` or
`check --site <dir>` to read one. Paths must be nonempty; prefix a path beginning
with `-` with `./`. Argument errors exit with code 2 before loading the project
or generated data. `check` accepts only `--site <dir>` and rejects extra arguments.

`build` discovers the generator and uses Lake to build its imports. It gives the
generator a fresh output directory and publishes the result only after the
generator exits successfully. A failed rebuild leaves the last successful site
available, including when a project check fails after rendering. Only requested
formats change. The generator stages output beside the destination and uses
renames to publish it. Use a writable parent on the same filesystem with
enough space for both copies. For a mounted volume, choose a subdirectory of
the volume as the output path.
Use `vbp serve` to preview a site across rebuilds. A server started with its
working directory inside a replaced HTML directory may need restarting.

Generators and post-render steps should write relative to the supplied output
directory. Its absolute path is temporary. Use relative links in published files.
Explicit checkpoint and word-count paths and other writes outside that directory
are separate side effects.

For a direct generator invocation, the transaction ends when the Blueprint entry
point returns. Put checks in its `extraSteps` or use `vbp build` to include later
project checks. For example, a maintainer can run the generator directly with

```bash
lake lean <GeneratorMain>.lean -- --run <GeneratorMain>.lean --output _out/site
```

### Generated output ownership

The generator owns each site format directory (`html-multi/`, `html-single/`,
`tex/`, `pdf/`) and the entire output directory of a slide deck. A successful
build replaces each requested directory as a unit. Other formats and sibling
files in the site root remain in place. Put files from post-render steps
inside the relevant format directory. The build rejects loose files at the
site root because they have no ownership marker.

**Keep edits and custom assets outside generated directories.** Each directory
has a `.vbp-generated.json` marker listing the files and directories from the
last build. The marker travels with the generated site and contains only
relative paths. A rebuild removes added files and lists them on standard error.
Edits to listed files disappear without a warning because the marker records
paths only. Include assets in the document or copy them during deployment.

Choose a path that does not yet exist for a new deck. The generator refuses to
replace even an empty directory without a valid marker. For existing builds,
follow the [one-time migration](MIGRATION_v437.md#generated-output-directories).

### PDF generation

The project helper can emit TeX and compile a PDF in the same run:

```bash
lake exe vbp build --pdf
```

The PDF is written to `_out/site/pdf/main.pdf`. TeX caches live under
`.lake/build/verso-blueprint/tex-cache/` and are reused across builds of the
same destination. Direct runs outside a Lake workspace use a temporary cache.
The default engine is
`lualatex`, run with `-shell-escape` because Verso TeX output may include
assets that require it. Use `--pdf-engine <cmd>` for another
lualatex-compatible command and `--pdf-runs <n>` to change the number of LaTeX
passes. The generated prelude uses standard TeX Live packages plus the Source
font packages; on Ubuntu CI, install `python3-pygments`, `texlive-luatex`,
`texlive-latex-extra`, `texlive-fonts-recommended`, and
`texlive-fonts-extra`, and `texlive-plain-generic`. `--pdf` implies
`--with-tex`; `--with-tex` alone still only writes the TeX tree under
`_out/site/tex/`.

### HTML and PDF Feature Support

PDF generation is a static TeX/PDF output path. It is useful for reading,
archiving, and print-oriented review, but it is not a replacement for the
interactive HTML site. Unless a generator disables the HTML modes explicitly,
`--pdf` still writes the usual HTML and preview-data artifacts in addition to
the TeX tree and `main.pdf`.

The table below describes the current built-in rendering behavior. The PDF
column refers to what appears in `_out/site/pdf/main.pdf`, not to data files
that may still be emitted alongside the HTML site. PDF status values mean:
`Supported` renders directly in PDF, `Static only` renders without HTML
interaction, `Partial` renders only selected static pieces, `Notice only`
renders a pointer to the HTML output, and `Not in PDF` is absent from
`main.pdf`.

| Feature | HTML site | PDF status | PDF output |
| --- | --- | --- | --- |
| Ordinary Manual prose, headings, lists, and structure | Full generated HTML pages | Supported | Static TeX/PDF via Verso's TeX renderer |
| Blueprint statement and proof blocks | Numbered headers, metadata chips, folding, relation panels, Lean status, previews, and authored body content | Static only | Static title and authored body content; no folding, chips, panels, or hover UI |
| Math and project TeX macros | KaTeX-rendered math, with best-effort KaTeX linting during elaboration | Supported | LaTeX math in the generated TeX/PDF; Blueprint inserts project TeX preludes into the generated TeX |
| Citations and bibliography | Linked citation and bibliography UI | Supported | Static citations and bibliography entries |
| `{uses ...}` and `{bpref ...}` inline references | Links, preview triggers, and dependency metadata | Static only | Static inline text, or the resolved target title when no inline text is provided |
| Attached Lean code | Code panels, Lean declaration summaries, hovers, and preview data | Static only | Static code content when present; no hovers, status widgets, or runtime previews |
| Attached Rust code | Styled and foldable Rust code panels | Static only | Static verbatim Rust code block |
| External Markdown or TeX markup attachments | Stored in the manifest; headers show attachment badges; bodyless Markdown-backed nodes can render source-backed HTML cache fragments | Partial | Explicit external-markup blocks render only when shown with `(display := summary)` or `(display := source)`; source-backed HTML cache bodies are not converted into PDF bodies |
| Source provenance and source-PDF spans | Source chips, document ids and text/PDF spans | Not in PDF | Not shown as source chips or page overlays in the PDF |
| Dependency graph and progress summary pages | Interactive graph and summary views with runtime controls and previews | Notice only | Static notice pointing readers to the HTML output |
| Grafted Blueprint nodes, including `{includeBlueprintModule}` and attribute-owned `{blueprint_node}` placements | Rendered from current traversal preview data and emitted to the preview manifest and HTML cache | Partial | Inserted graft nodes render as a static notice |
| Browser preview runtime, relation panels, and interactive controls | Supported in generated HTML | Not in PDF | Not available in PDF |
| Private preview data and browser runtime | Emitted for pages and slides | Not in PDF | Not embedded in `main.pdf`; still emitted alongside HTML unless those outputs are disabled |
| Slides and other generator-side consumers | Supported through their own HTML/data render paths | Not in PDF | Not part of the `--pdf` output path |

## Blueprint Options

Set Blueprint options with ordinary Lean `set_option` commands in the module
that elaborates the Blueprint chapter or document:

```lean
set_option verso.blueprint.numbering global
set_option verso.blueprint.subNumberingPrefix full
set_option verso.blueprint.subNumberingCounter prefix
set_option verso.blueprint.foldProofBlocks true
set_option verso.blueprint.foldCodeBlocks false
```

Current options:

- `verso.blueprint.numbering`
  - default: `sub`
  - `sub`: prefixed numbering such as `Theorem 1.3.2`; the prefix and counter
    are controlled by the sub-numbering options below
  - `global`: document-order numbering such as `Theorem 27`
  - `local`: unprefixed local numbering without a chapter prefix
- `verso.blueprint.subNumberingPrefix`
  - default: `full`
  - `full`: use the full numbered section path, such as `1.3`
  - `first`: use only the first numbered ancestor, such as `1`
- `verso.blueprint.subNumberingCounter`
  - default: `prefix`
  - `prefix`: reset the block counter for each rendered prefix, such as
    `Theorem 1.3.2`
  - `document`: use the document-order block count after the prefix, such as
    `Theorem 1.93`

Set `verso.blueprint.subNumberingPrefix first` together with
`verso.blueprint.subNumberingCounter document` to recover chapter-only
prefixes with document-order block counts.

- `verso.blueprint.foldProofs`
  - default: `true`
  - folds proof bodies in rendered Lean code panels after `by`
- `verso.blueprint.foldProofBlocks`
  - default: `false`
  - renders proof blocks as collapsed disclosure blocks
- `verso.blueprint.foldCodeBlocks`
  - default: `false`
  - renders Lean, Rust, and external code panels as collapsed disclosure blocks,
    including panels produced by attribute-owned `{blueprint_node}` placements
    and `{includeBlueprintModule}`
- `verso.blueprint.relationPanels.openOnHover`
  - default: `false`
  - opens each block's relation popups (uses, used by, group) on hover rather
    than on click; a click still keeps a popup open. Grafts, Slides, and
    `{blueprint_node}` placements follow the option in effect where the block,
    or the placement, is elaborated
- `verso.blueprint.trimTeXLabelPrefix`
  - default: `false`
  - trims TeX-style label prefixes when deriving Lean names
- `verso.blueprint.math.lint`
  - default: `true`
  - runs best-effort KaTeX validation during elaboration
  - uses a local `node` executable from `PATH`; the worker source and KaTeX
    runtime are embedded in imported Lean artifacts, and linting is silently
    skipped if Node cannot start or the worker protocol fails
  - set this option to `false` to disable elaboration-time math linting
- `verso.blueprint.externalCode.strictResolve`
  - default: `false`
  - upgrades unresolved or ambiguous external Lean names from warnings to errors
- `verso.blueprint.externalCode.sourceLinkTemplate`
  - default: `""` (automatic GitHub links when the source file belongs to a
    Git checkout with a GitHub `origin` remote)
  - builds source links for external declarations using `{path}`, `{relpath}`,
    `{repoRelpath}`, `{module}`, `{line}`, `{column}`, `{endLine}`, and `{endColumn}`
  - Imported source links are resolved from the Lean source search path or the
    workspace. They use compiled declaration ranges and serve as presentation metadata.
  - `{relpath}` is relative to the Blueprint workspace when available.
    `{repoRelpath}` is relative to the source file's own Git checkout when
    available, and otherwise has the same value as `{relpath}`.
- `verso.blueprint.summary.debugDiagnostics`
  - default: `false`
  - keeps maintainer diagnostics hidden from `blueprint_summary` by default
  - set to `true` when debugging Blueprint rendering or external Lean
    declaration integration; the summary then includes diagnostics such as
    external declarations that resolved and checked but could not be rendered as
    HTML
- `verso.blueprint.graph.defaultDirection`
  - default: `TB`
  - sets the fallback graph direction for `blueprint_graph` when
    `(direction := ...)` is omitted
- `verso.blueprint.graph.defaultPack`
  - default: `false`
  - sets the fallback Graphviz component packing behavior for
    `blueprint_graph` when `(pack := ...)` is omitted
- `verso.blueprint.graph.defaultPreviewMode`
  - default: `pinned`
  - sets the fallback graph-node preview behavior for `blueprint_graph` when
    `(preview := ...)` is omitted; accepts `pinned` and `hover`
- `verso.blueprint.graph.defaultPreviewPlacement`
  - default: `docked`
  - sets the fallback graph-node preview placement for `blueprint_graph` when
    `(previewPlacement := ...)` is omitted; accepts `docked` and `anchored`
- `verso.blueprint.debug.commands`
  - default: `false`
  - emits debug info logs while elaborating Blueprint graph, summary, and
    bibliography commands
- `verso.blueprint.profile`
  - default: `false`
  - enables timing logs for Blueprint directive and code-block elaboration
- `verso.blueprint.widget`
  - default: `true`
  - enables or disables the Infoview graph, Statement Preview and Document Preview

## Editor Infoview Graph

Importing `VersoBlueprint` registers a single collapsible Blueprint panel
in the Lean Infoview. A `#doc (Manual)` chapter opens in **Preview**. When
there are graph nodes, notes or warnings, you can also choose **Graph** to
explore dependencies or **Split** to keep both views visible. Split puts the
graph below the chapter in a narrow Infoview and beside it in a wide one.

The Infoview remembers the selected view and whether you collapsed the panel
across file switches. With the selector focused, use ← or → to change views,
Home to select Preview, or End to select Graph. In ordinary Lean files a
statement and its graph appear together.

Moving the cursor inside an informal Blueprint
block or a declaration marked with `@[blueprint]` highlights the corresponding
node. Small graphs fit the whole neighborhood in the panel. Larger graphs
center on the focused node. Click a node with a live or generated source
location to reveal its source in the editor. If the node belongs to this file
and its block is in the current chapter, the panel also focuses the block.
Graph switches to Preview for this jump. Split keeps both views visible.
You can maximize the graph or collapse the panel to release the graph
display. A collapsed panel hides the node
count and skips graph rendering. In ordinary Lean files it checks for graph
content after edits so the panel can appear or disappear without reopening
the file. A chapter without graph content shows just the preview.

The graph follows the VS Code color theme, including both high-contrast
themes. Switching themes recolors the current view without requesting a new
graph or resetting the zoom. The Infoview colors nodes by their Blueprint
status even when the generated site uses custom node colors. Expand **Legend**
below the graph to read the shapes, statement borders, proof fills and dependency arrows. Dotted arrows
indicate proof-only dependencies. Dashed arrows indicate a statement dependency
from a definition, and heavier lines indicate both statement and proof uses.

The Lean/VIR panel ships with the package. The Infoview loads it on demand
from the Lean server, without a separate frontend build. Set
`set_option verso.blueprint.widget false` (or configure it in `leanOptions`) to
disable the panel and skip graph capture and widget resource loading.

By default the panel shows the directed 2-hop neighborhood of the focused node.
Moving into whitespace keeps the last focus. If that node disappears, the panel
falls back to the current file's nodes, just as it does before the first focus.
Choose a radius (`1`, `2`, or `3`) and a direction (`Both`, `Uses ↑` for
prerequisites, or `Used by ↓` for dependents). Following a prerequisite does
not bring in its unrelated dependents. Choose `All` to see the entire graph,
including disconnected components.

Moving the cursor calls a lightweight local lookup (`BlueprintGraph.cursorInfo`).
The panel reuses a completed or pending graph request while the document version,
neighborhood and controls stay the same. During verification the previous graph
can remain visible, with source navigation paused. After a fatal Lean error,
fix the file or choose `Retry` to check the cursor again.

The document-level request (`BlueprintGraph.graphView`) checks the generated
manifest and caches the merged graph model. After running `lake exe vbp build`,
choose `↻` to check for new site data immediately. Reload is also available
when the panel shows a warning without a graph.

The panel uses live elaboration capture for the current module and its imports,
preferring live source locations for navigation, then supplements the graph
with generated data from `_out/site/html-multi/-verso-data/blueprint-manifest.json`
(falling back to `html-single` when present) for nodes outside the current
import closure. Run `lake exe vbp build` to refresh the generated site data
after changing the Blueprint. When the generated site contains zero or multiple
`blueprint_graph` blocks, the panel reconstructs the project-wide graph directly
from the manifest's `nodes`, `groups`, and `frontier.uses` catalog. If the
manifest is missing, a note explains how to supplement the live nodes.
Unreadable data produces a warning and leaves the live graph available.
In ordinary Lean files the panel stays hidden when there are no nodes,
notes, warnings or statement to show.

## Statement Preview

Place the cursor on a declaration marked with `@[blueprint]` or inside its
proof. The Infoview shows the statement above the dependency graph. For
example, move the cursor onto `evenZero` in this file.

```lean
import VersoBlueprint

open Informal

set_option verso.blueprint.project "Example"
set_option verso.blueprint.policies "[]"
set_option doc.verso true

/-- Zero is twice a natural number. -/
@[blueprint "even_zero"]
theorem evenZero : ∃ n : Nat, 0 = n + n := ⟨0, rfl⟩
```

The preview uses the selected authored statement from the current file or
its imports. A verified adopted or own docstring can supply the statement
when no authored body takes precedence. An ambiguous choice stays unresolved.
A proof alone never supplies a statement. If only a generated statement
location is available, choose **Open statement** to visit it.

The heading shows the Blueprint label and the declarations attached to the
statement. Select a declaration with a known location to jump to its source.
While Lean checks an edit, the previous preview can stay visible with its
navigation disabled. Moving off the declaration clears the preview and leaves
the graph focused.

## Document Preview

Move into a `#doc (Manual)` chapter to read the whole page in the Lean
Infoview. The preview follows the cursor through headings and blocks.
Switching between Preview, Split and Graph keeps expanded proofs open.
Double-click a paragraph or heading to jump back to its source. With keyboard
focus in the preview, use the up and down arrow keys to select a block and
press Enter to jump. For nested content the jump selects the enclosing
top-level block. Double-clicking an included chapter's heading or body
jumps to the local `{include}` directive. Select a declaration name to
visit its Lean definition when available.

The preview shows live labels, proof headings, formulas, and Lean code.
It respects `verso.blueprint.foldProofBlocks`. An adjacent proof is headed
**Proof**. A detached proof names its target. The site build supplies final
numbering and expands build-time content such as summaries and bibliographies.

The previous page stays in place while Lean checks edits. Longer checks show
a status in the panel heading. Source navigation
resumes once the page and cursor refer to the same version of the file.
If Lean recovers a partial page,
the Infoview warns that content may be incomplete. Moving back to a marked
declaration before the chapter switches to Statement Preview. A local
`#docs` value does not take over the Infoview. Use
`set_option verso.blueprint.widget false` to disable the graph and both previews.

## Current Limits

- parent/group metadata is structural only; it does not change proof status or
  dependency edges
- group labels are metadata, not first-class reference targets
- unresolved Blueprint references currently degrade locally at the call site;
  they are not accumulated into a global diagnostics report
- Rust support currently covers only labeled inline Rust blocks with basic
  built-in syntax coloring
- Rust attachments currently do not provide diagnostics, hover data, or
  external Rust symbol references
- some rendering details and summary ranking policies are still expected to
  evolve
