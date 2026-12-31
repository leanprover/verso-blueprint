# Rendering, Dependency Graph, Grafts, and Slides

Back to [Blueprint Manual](../MANUAL.md) · [Documentation Index](../README.md).

## Rendered statement blocks

Rendered statement headers show related metadata chips in this order: source
provenance (when present), group, uses, used by, external-markup badge, then
Lean status. The statement `uses`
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

When labeled inline foreign code (`rust`, `rocq`, `c`, `isabelle`, or
`foreign`) is attached to a node, the rendered page also shows an associated
code panel below the statement body.

### Card anatomy, status marks, and popups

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

To read a Lean token's documentation in the main inline preview or its child,
hover over the token or focus it and press Enter. Press Escape to return to the token.
Links in the tooltip show their labels as text. Use the declaration body
for navigation. If Cast cannot render a Markdown block, the tooltip shows
the original text.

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
| ! | a Lean declaration named here was not found |
| ? | the Lean code has not been assessed |
| … | the declaration awaits capture |
| ○ | no Lean code yet |

Hovering a mark shows its meaning. Relation popups also expose that meaning
to screen readers. The summary page’s overview lists all the marks.
`Informal.StatusKeyEntry.meaning` supplies the wording.

A node can exist in several forms, such as prose, Lean and Rocq, and links relate
them to each other or to other nodes. The card lists its node's links under the
statement (or under the proof when the document shows only the proof), open ones
first, then unassessed, then complete, each with its state: "Correspondence (Rocq →
Lean) ◐ awaits review by Bob". A link that makes a claim opens to show the claim and
what it assumes, also without JavaScript. The card has the links an author
wrote, and those of a policy that requires a review or makes a claim. A policy that
only asks for Lean code adds no link. A link between two nodes is on both cards. Its
address ends in `#…--link-` and the link's own address, which `vbp query` prints too.

Each statement card ends with the open work that concerns its node, under
"Open work" and the number of requests. The list is one line until a reader opens
it, which works without JavaScript. If the document shows only the proof,
the list is on the proof's card. Requests that are
open for the same reason share a line, such as "Lean proof, Formalization (Lean
proof): Lean found sorry in its proof." A declaration of the wrong type shows
the requested proposition and the declared type, and a blocked request names the
nodes it waits on. An unfinished link has the same name here as on its own line.
If two links would read alike, the card adds the project or the link address,
with a number if needed. Finishing one review leaves the other link's name intact.

The mark, the completion count and the list answer different questions. The
mark reports the Lean status of the node's own code. The count covers the
requests attributed to the node. The list has every unfinished request that
concerns the node. A review or translation between two nodes is on both cards
and counts once. A node can therefore have a ✓ and a full count, and still list
an open translation. A node has no list when no unfinished request concerns it.

The mark's popup links to the list. That link, or a page address that ends in
the list's `#…--open-work`, scrolls to the list and opens it. Without JavaScript
there are no popups, and such an address leads to the closed line, which opens
with a click or Enter. From the keyboard, focus the mark and press Down to enter
the popup, then Enter on the link. Escape returns to the mark.

If the document has a `blueprint_summary`, that page lists the work on nodes
without a card, under "Open work without a card". `vbp query work-queue` and
`why-not-complete` cover the project with or without a summary.

Blueprint pages support shared previews in generated HTML, including math
rendering through KaTeX. Tab to a reference to see its preview. Enter follows
a link. A reference with a preview and no destination is a button. Press
Enter or Space to move into its preview, then Escape to return. When a
preview opens inside another, Escape closes the inner one first.

## Dependency graph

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
The `(pack := true | false)` option controls component packing in the bundled
Graphviz layout engine for disconnected graph components. It defaults to
`verso.blueprint.graph.defaultPack`, which is `false`.
The `(preview := pinned | hover)` option chooses the initial graph-node preview
behavior. The default is `pinned`: clicking a node opens a persistent preview
panel that stays open until closed. `hover` opens a transient preview that
disappears after the pointer leaves the node and preview panel.
The `(previewPlacement := docked | anchored)` option chooses where previews
appear for both individual nodes and groups. By default, `docked` puts the
panel in the graph corner. With `anchored`, the panel opens near the active
node. Readers can change this setting with **Graph options → Position**.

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
renderer uses the same projection. See [Graph Data APIs](../reference/graph-and-graft.md#graph-data-apis).

The graph uses two orthogonal status tracks:

- statement border:
  `Unassessed`, `Blocked`, `Ready to formalize`, `Formalized`
- proof fill:
  `Unassessed`, `No proof status`, `Lean code incomplete`,
  `Locally formalized`, `Locally formalized + dependencies complete`

For theorem-like nodes, the statement can be formalized while the proof remains
unfinished. These labels summarize the node's selected native Lean checks and
dependency axes. Use `lake exe vbp query realizations <label>` to inspect
other realizations, correspondence relations and reviews. Use
`lake exe vbp query why-not-complete <label>` to follow open checks to their causes.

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

An explicit dependency on a label requires every ordinary Lean declaration
at the selected origin. An automatic dependency requires only the declarations
reached by the [Lean expression walk](lean-integration.md#automatic-dependency-inference).
The graph groups these uses by label and hides internal arrows. A drawn cycle
can therefore connect independent declarations even when their checks have no
cycle. The dependency's axis decides which check each selected declaration needs.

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
proof or implementation to own it, the edge reports `missing-use-realization` in
`manifest.frontier.uses` (surfaced by `lake exe vbp query diagnostics`). A proposition definition on its own has no native
proof work item. A target with
no ordinary Lean declaration, or an unresolved label, leaves the dependency
selection unfinished, which blocks the dependent. A bare label selects the
consuming origin. Inferred uses and declaration references retain the target's
origin, including when both realizations share a concept.

Lean completion inspects the full transitive dependency closure of associated checked declarations conservatively: **complete implies no reachable `sorryAx`** and no unverified coverage gaps. See [Lean completeness evidence](../reference/completeness-and-realizations.md#lean-completeness-evidence) for the full semantics matrix, hidden-body rules, and kernel theorem boundaries.

Red graph warning markers identify unresolved Blueprint references. Missing
native declarations and unavailable sources remain detailed assessment
diagnostics. Missing informal coverage is informational; it does not create a
prose proofreading requirement.

## Progress summary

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

### Live Progress Queries in Prose (`blueprint_count` and `blueprint_list`)

Use the inline `{blueprint_count ...}[]` role and `{blueprint_list ...}` block
command inside any Manual chapter (such as an overview or roadmap page) to
embed live counts and linked entry lists derived from the assessed Blueprint
site at build time, sharing the exact same filter and rollup rules as
`vbp query labels`, `vbp query work-queue`, `vbp query stats`, and
`blueprint_summary`:

```lean
Open steps: {blueprint_count (tag := "count-1-steps") (exclude_tag := "refuted") (completion := "incomplete")}[]
of {blueprint_count (tag := "count-1-steps") (exclude_tag := "refuted")}[]
({blueprint_count (tag := "count-1-steps") (exclude_tag := "refuted") (ready := true)}[] ready).

{blueprint_list (tag := "count-1-steps") (exclude_tag := "refuted") (ready := true) (title := "Ready step obligations")}
```

Both commands accept the shared node filter options:

- `tag` / `exclude_tag`: comma-separated declared `:::tag` IDs
  (case-normalized to match directive authoring; declared tags with zero
  entries are valid and evaluate to `0` or exclude nothing, while unknown tags
  fail)
- `completion`: `"complete"`, `"incomplete"`, `"unassessed"`, or `"uncaptured"`
- `native_state`: `"complete"`, `"locally-complete-blocked"`,
  `"native-actionable"`, `"native-blocked"`, `"prose-only"`, or `"uncaptured"`
- `owner`: canonical author ID (preferred) or unique display name; declared
  authors with zero entries are valid and evaluate to `0`
- `group`: canonical parent group ID (preferred) or unique title
- `kind`: `"definition"`, `"proposition"`, `"lemma"`, `"theorem"`,
  `"corollary"`, or `"unknown"`
- `ready`: boolean (`true` restricts to entries in the unified work queue)
- `action`: `"finish-native"` or `"create-target"` (implies `ready := true`
  and restricts ready actions to that kind)

`{blueprint_list}` also accepts optional `title` and `empty_text`. Both
directives count site-included entries (matching `vbp query stats`), fail with
an error on unknown tags or unknown/ambiguous owner or group names instead of
silently rendering `0`, and work in both HTML and TeX. `{blueprint_count}`
renders the inline site-included count, while `{blueprint_list}` also prints an
explicit note when matching captured entries lie outside the rendered site.

## Reusing Blueprint Nodes and Previews

Blueprint has one reusable preview data model. Manual pages can graft from the
current traversal state, Slides and generated audit pages can graft from the
manifest/cache files emitted by a Blueprint site, and browser-side UI can
resolve and insert previews after the page loads. See
[`reference/manifest-and-render.md#generated-data-files`](../reference/manifest-and-render.md#generated-data-files) for the data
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
chapter](lean-integration.md#placing-an-attribute-owned-node-in-a-chapter) for the attribute-first
workflow and its current code/proof limitations.

In Slides decks, `{blueprint_node}` and `:::blueprint_side_by_side` are
available after importing both `VersoBlueprint` (or `VersoBlueprint.Graft`) and
`VersoBlueprint.Slides`; the rendered node comes from the manifest/cache files
passed to the deck generator:

```lean
import VersoBlueprint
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
    MyTalk.Deck.deck.toPart
```

(If your deck file uses a module-level `#doc (Slides) "Talk" =>` instead of
`#docs (Slides) deck ...`, pass `(%doc MyTalk.Deck)`.)

Choose a dedicated slide output path. The generator creates the directory and
replaces the whole deck on a successful rebuild. Keep the source site outside
the deck directory. See [Generated output ownership](build-and-options.md#generated-output-ownership).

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

See [`reference/graph-and-graft.md#lean-graft-and-render-apis`](../reference/graph-and-graft.md#lean-graft-and-render-apis)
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
- `Blueprint preview unavailable` identifies a missing or blank typed body
  or HTML fragment. Keep the manifest, body chunks and HTML cache from the
  same Blueprint render together. For source-backed external markup generated
  with `--external-markup-render none`, custom renderers should treat entries
  without a rendered body as metadata only.
- `siteBase` only affects Slides link rewriting. Manual grafts resolve from the
  current document traversal state and do not need it.
- `-header`, `+compact`, and `+boxed` are presentation options only. They do not
  create new nodes, dependencies, groups, or manifest entries.
