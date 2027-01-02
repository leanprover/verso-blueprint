# Blueprint Manual

This manual documents the authoring and rendering surface of Verso Blueprint.
For a copyable starter project and first-site walkthrough, start with
[project_template/README.md](../project_template/README.md) and
[Getting Started](GETTING_STARTED.md). For programmatic Lean APIs, `vbp query`
contracts, and site data formats, see [API.md](API.md).

## Guide Map

- **Core authoring** *(this page)*: labels, node identity, merge rules,
  `uses`/`bpref`, core block forms, groups/authors/metadata, and current limits.
- [Connecting Blueprints to Lean and Foreign Code](guides/lean-integration.md):
  inline Lean, `@[blueprint]` attributes, `{includeBlueprintModule}`,
  `{blueprint_node}` placement, `autoDeps` helper inference, `(lean := ...)`,
  proof requests, and foreign code / Rosetta analysis.
- [Math, External Markup, Source Provenance, and Citations](guides/math-and-provenance.md):
  Verso math, `tex_prelude`, KaTeX linting, raw `tex`/`md` porting blocks,
  `:::source_document` provenance, citations (`Informal.citep`,
  `Informal.citet`, `Informal.citehere`, `@[bib "key"]`), and bibliography.
- [Rendering, Dependency Graph, Grafts, and Slides](guides/rendering-and-reuse.md):
  statement cards, status marks, popups, interactive `{blueprint_graph}`,
  `{blueprint_summary}`, grafting (`{blueprint_node}`), and Slides decks.
- [Building, CLI, PDF Output, and Blueprint Options](guides/build-and-options.md):
  `lake exe vbp build`/`serve`/`discover`, generator flags, output ownership,
  PDF support matrix, and all 24 `verso.blueprint.*` options.
- [Editor Infoview Graph and Previews](guides/editor-infoview.md): live
  `BlueprintGraph`, statement preview, and document preview in VS Code.

## Labels and Node Identity

Blueprint nodes are identified by author-chosen labels:

- statement labels such as `addition_spec` and `addition_right_identity`
- group labels such as `addition_core`
- author ids such as `jason`

These identifiers drive `{uses "label"}[]` dependency references,
`{bpref "label"}[]` link-only references, labeled inline Lean and foreign code
blocks, `tex`/`md` external-markup blocks, `@[blueprint]` / `@[blueprint "label"]`
declarations, graph/summary nodes, and preview metadata. Pick stable labels
early.

### Splitting nodes across modules and merge rules

A statement and its proof may live in different modules: import the statement
module and reuse the same label in `:::proof` (or attach Lean code, foreign
code, or external markup). When imported together, Blueprint combines
contributions into one node while keeping statement and proof dependencies
separate. Include the relevant chapter modules in the top-level document to
render their content.

Two modules that independently author a statement, proof, or explicit
placeholder for the same label conflict. Bodyless attribute associations are
independent facts and compose across modules. Re-exporting a shared module does
not create a duplicate.

| Contributions | Result |
| --- | --- |
| Statement, proof, and attachments with a shared label origin | Combine into one node |
| Independent authored introductions of the same label | Error |
| Two statement bodies or two proof bodies | Error, even when identical |
| Dependencies without a body | Add edges without replacing the body or its authored kind |
| Duplicate dependency metadata | Deduplicate; manual metadata takes precedence over automatic metadata |
| Different intents at the same authority | Error, including automatic disagreements hidden by a manual override; neither import order nor spelling order selects the meaning |
| Repeated scalar metadata (`parent`, `owner`, `priority`, `effort`, `pr_url`, `issue_url`) | Accept equal values; reject unequal values |
| Tags | Unique union |
| External Lean associations | Union by selected declaration or unresolved spelling. A later selection never replaces a missing request. |
| Literate Lean code | Keep every distinct block, its declarations, and its code preview |
| Attribute docstrings | A first attribute may supply an initial statement from its declaration docstring; later attributes attach code and dependencies only |
| Foreign code (`rust`, `rocq`, `c`, `isabelle`, `foreign`) | At most one attachment per `(node, origin, format, role)` realization destination (duplicates fail with `duplicate-source`) |
| External markup (`tex`, `md`) | At most one attachment per language and slot |

A rejected directive rolls back Blueprint registrations, inferred dependencies,
code attachments, numbering, and provenance (including registrations made while
elaborating its body) and closes the directive scope so subsequent directives
still elaborate. Nested statement/proof directives are not supported.

A bodyless placeholder can later acquire an explicit statement or proof body;
when both are included, previews and links select the filled body regardless of
chapter order and use that occurrence's source location and provenance. Inline
references prefer a nonempty statement, then a nonempty proof, then a
code-backed facet, then external markup. Imported nodes without a document
occurrence display their authored label rather than a number. An explicit
statement kind belongs to the author (attaching a Lean theorem to a lemma keeps
it a lemma); for Lean-only nodes without an authored kind, theorem takes
precedence over definition.

Statements and proofs can include checked Lean terms such as
`` {InlineLean.lean}`Nat.pred 3` `` and fenced `InlineLean.lean` examples.
These examples illustrate the text. Use a labeled Lean code block to attach
a formalization to the node. Blueprint compiles each directive body separately
from its page, so page-level named Markdown links and footnotes are unavailable
inside it. Use a direct link such as `[Lean](https://lean-lang.org/)` or
`{bpref "addition_spec"}[]` for another Blueprint node.

A statement's Lean status covers both external associations and literate code
(an incomplete external declaration stays visible even when a literate block
is complete). It also covers Lean attached only to the proof: if the `:::proof`
block names a theorem whose proof contains `sorry`, the statement heading shows
⚠ while the declaration stays in the proof panel. Omitting a formalization chapter keeps its declarations and
status in headers and summaries while removing its code panels, local links,
and code previews from the rendered document.

Example three-module split:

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
later Lean attachment modules before defining the generator.

### References (`uses`, `bpref`, `ref`) and edge metadata

- **`{uses "label"}[]`** records a mathematical dependency edge and renders a
  cross-link; an empty payload auto-generates text such as `Theorem N`. Forward
  references work. Unknown labels are traversal errors; known nodes omitted
  from the document fall back to their authored label.
- **`{bpref "label"}[]`** renders a Blueprint link without adding a dependency
  edge (does not accept `intent` or `origin`).
- **`{ref "chapter-tag"}[Chapter title]`** links to ordinary Verso document
  targets declared via `tag := "chapter-tag"` in `%%%` metadata (requires
  visible link text; does not add a Blueprint graph node).
- **Metadata-only dependencies:** add `(uses := "label1, label2")` on any
  statement or proof directive. Statement and proof blocks render separate
  `uses` chips.

Dependency-bearing uses (`{uses ...}` and `(uses := ...)`) accept string-valued
metadata options:

- `intent` / `uses_intent`: `"regular"` (default), `"auxiliary"`, or
  `"technical"`
- `origin` / `uses_origin`: `"manual"` (default) or `"automatic"`

Conflicting intents within the same authority are errors (reordering never
resolves a conflict). Attribute `uses` and `proofUses` are manual with
`regular` intent; `autoDeps` edges are automatic and may coexist with a manual
prose edge, whose metadata takes precedence.

```lean
:::proof "addition_right_identity" (uses := "induction_setup, zero_simplifier") (uses_intent := "auxiliary")
Induct on `n`, then discharge the zero case with the simplifier.
:::
```

## Core Block Forms

Supported statement-like and proof directives:

- `:::definition`
- `:::lemma_`
- `:::proposition`
- `:::theorem`
- `:::corollary`
- `:::proof`

## Groups, Authors, and Metadata

Define reusable group and author metadata:

```md
:::group "group_1"
First chapter
:::

:::author "author_1" (name := "Jason Example") (url := "https://example.org/jason") (image_url := "https://example.org/jason.png")
:::

:::tag "starter"
Introductory entries included in the starter walkthrough.
:::
```

- `:::group` body is the group title shown in member headers (keep it short).
- `:::author` accepts `(name := ...)`, optional `(url := ...)` and
  `(image_url := ...)`, or falls back to its directive body for the display
  name when `name` is omitted.
- `:::tag` declares a tag ID (trimmed and lowercased; commas and empty IDs are
  rejected) with an optional plain-text description body shown as the hover
  title on rendered tag chips. Every tag referenced by `(tags := ...)` on a
  node must be declared earlier in the file or in an imported module. Each tag
  has a single project-wide declaration, so sibling chapters that share a tag
  should import one shared declarations module (for example
  `ProjectTemplate/Declarations.lean`).

Statement-like directives can carry:

- `(parent := "group_1")`
- `(owner := "author_1")`
- `(tags := "starter, arithmetic")` (every tag must be declared with `:::tag`)
- `(effort := "small" | "medium" | "large")`
- `(priority := "high" | "medium" | "low")`
- `(pr_url := "https://github.com/org/repo/pull/123")`
- `(issue_url := "https://github.com/org/repo/issues/109")`
- `(policyOptOuts := "[{\"kind\":\"formalization\"}]")` — JSON array of
  `PolicyOptOut` records (`"kind"`: `"formalization"` or `"informalization"`,
  plus optional `"targetOrigin"` and `"targetFormat"`) opting the node out of
  matching configured realization/correspondence policies

`pr_url` and `issue_url` accept any `http://` or `https://` URL after trimming
whitespace (blank values on statements are treated as absent; proof blocks
reject either option). Do not include credentials or private data — trimmed
URLs are published verbatim. Issue links display the trailing numeric segment
(`#109`, or `link` if none) and do not count toward linked-PR statistics.

## Current Limits

- Starting a new project uses copying `project_template/` (see
  [Getting Started](GETTING_STARTED.md)); a `lake exe vbp new` scaffolding
  command is not implemented yet.
- Standalone foreign code blocks without a Rosetta bundle use built-in syntax
  highlighting only; rich semantic highlighting, hovers, local links, and
  diagnostics require passing `--rosetta-bundle <file>` (see
  [Rosetta API](design/ROSETTA_API.md)).
- Automatic proof completeness checking validates Lean declarations; foreign
  languages participate as source or correspondence inputs rather than
  machine-checked proofs.
- Source provenance renders a lightweight source chip and span popup; full
  embedded PDF page viewers and crop overlays remain future UI work.
- For PDF vs HTML feature boundaries, see the
  [HTML and PDF feature support matrix](guides/build-and-options.md#html-and-pdf-feature-support).
