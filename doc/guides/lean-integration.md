# Connecting Blueprints to Lean and Foreign Code

Back to [Blueprint Manual](../MANUAL.md) · [Documentation Index](../README.md).

Statement-like blocks can connect to Lean in three main ways: inline Lean code,
compiled code tagged with `@[blueprint]`, or existing Lean declarations.

## Inline Lean code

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
work in the same project. Use an unlabeled ```` ```internal ```` code block
when a helper Lean snippet should be elaborated in the module without attaching
as public Blueprint code for a node.

## Compiled code tagged with `@[blueprint]`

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

When a macro applies `@[blueprint]`, take the declaration name from the
caller (for example, `name:ident` and `theorem $name` in the expansion).
Lean gives a name introduced inside the quotation a hidden macro scope.
Blueprint rejects the attribute on such a declaration, even with an explicit
string label or an ordinary declaration of the same spelling. A public
alias can also point to a hidden declaration. A `(lean := "...")` attachment
rejects that target even in permissive mode. Give the underlying declaration
an explicit name instead.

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

### Including an attribute module as a chapter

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

### Placing an attribute-owned node in a chapter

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

### Automatic dependency inference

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
declarations. Each inferred use gates only the declaration whose type or
body produced it. It selects the declaration reached at the associated origin.
For example, if proofs `p` and `q` share a label and only `p` uses `r`, an
unfinished `r` can block `p` while `q` remains complete. This also applies
when `r` shares their label. An explicit `proofUses` on that group still
applies to both proofs.

At an unassociated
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
exclusion such as `-helper` removes each associated Blueprint base on that
axis, including hits on other declarations at the same label and origin.
It has no effect if the declaration never receives a Blueprint association.
A positive identifier in `uses` or `proofUses` selects the attachments visible
when Lean elaborates the attribute. It requires an association at that point.
Adding another label to the declaration later does not expand that manual
selection. Use a quoted label to request one specific target, even when its
provider comes later.

These rules use the exact Lean declaration, including its macro scopes.
With helper expansion enabled, inference follows a hidden helper through its
type and body. A hidden `helper` cannot pick up the label of an ordinary
`helper`. In `uses` and `proofUses`, a positive reference to the hidden
helper is an error and `-helper` leaves the ordinary declaration untouched.

Lean associations are many-to-many. One Blueprint label may be associated with
several Lean code items, and one Lean declaration may be associated with several
Blueprint labels. Automatic dependency inference emits all associated labels and
deduplicates repeated references within each source realization and dependency axis.

Inferred edges carry origin `"automatic"`. When a theorem mentions the same
target theorem in its type and proof, both edges survive. Its statement requires the
target's statement and its proof requires the target's proof. The graph hides
arrows from a label to itself. Two declarations under that label can still
depend on one another. When the relationship panel combines references to the same label
on one axis, an explicit reference takes precedence over an inferred one.

Lean defines mutually inductive types together. Each type depends on the
external fields of the whole family. Recursive occurrences of the family in
its constructors do not create prerequisites, even across labels.

#### Dependencies through helpers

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

#### Manual additions and exclusions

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
with `-` to exclude the associated bases from the same axis. For example,
if `first` and `second` share a label and origin, `-first` also excludes
inferred references to `second` on that axis.

A tagged declaration can still receive a prose statement or proof block with the
same Blueprint label. If the attribute has only created dependency metadata for
that statement or proof, the later block fills in the rendered body and keeps
the inferred dependency edges.

### Attribute-first use-case matrix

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

## Existing Lean declarations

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
See [UPC-0022](../roadmap/cards/UPC-0022-expose-inherited-docstring-target/README.md).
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
- `(lean := "Nat.add, Nat.succ")` supports comma-separated declaration lists.
  Every comma separates entries, including inside guillemets. A list rejects
  repeated names, including an unresolved spelling paired with a qualified
  selection of that same name.
- unresolved or ambiguous `(lean := "...")` names fail elaboration by default
  (`verso.blueprint.externalCode.strictResolve` defaults to `true`); set
  `set_option verso.blueprint.externalCode.strictResolve false` (or add
  `⟨\`weak.verso.blueprint.externalCode.strictResolve, false⟩` to `leanOptions`)
  only if you intentionally stage forward or not-yet-declared names as warnings.
  A warning leaves the reference missing. Capture never retries the spelling,
  even if a candidate has that exact name. An unresolved proof stays missing
  when a later attribute attaches a proved theorem. Its checked statement
  remains available and the theorem stays in the index.
  Qualify an ambiguous name or make
  the declaration visible before elaborating the directive. Empty or malformed entries reject the
  whole list in both modes. Omit `lean` when there are no declarations.
- `@[blueprint "addition_assoc_compiled"]` registers a
  compiled-declaration-backed Blueprint node
- bare `@[blueprint]` uses the qualified declaration name as its Blueprint
  label
- `(autoDeps := true)` is accepted by `@[blueprint]`, labeled inline Lean blocks,
  and statement blocks with `(lean := "...")`
- Blueprint labels are Blueprint-owned metadata
- Blueprint label conventions do not rewrite external Lean names

## Request a proof before writing it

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

## Translation policies

The standard rule requests Lean counterparts for Verso statements of theorems,
lemmas, propositions, corollaries and definitions in the selected project.
For a theorem, it also requests proof coverage even without a Verso proof.
Imported and locally authored rules always apply. Matching requests share one
obligation, and each distinct reviewer still has a separate review.

| What you want | `standardPolicy` | Additional authoring |
| --- | --- | --- |
| Standard Lean counterparts | Leave on | None |
| Standard requests plus a review | Leave on | Import the review rule |
| Only the rules you author or import | Set to `false` | Import the desired rules |
| No policy-generated requests | Set to `false` | Omit authored and imported rules |
| Exempt a particular node | Leave on | Set its `policyOptOuts` |

Setting `standardPolicy` to `false` only removes the implicit rule. An imported
rule still applies even when it comes from a dependency package.

For example, to request formalization and review only for theorems, set
``⟨`weak.verso.blueprint.standardPolicy, false⟩`` in the package's `leanOptions`
and put this rule in `MyProject/Policy.lean`.

```lean
module

public meta import VersoBlueprint.Realizations.Authoring
open Informal.Realizations

run_cmd Lean.Elab.Command.liftCoreM do
  Authoring.configureProject `MyProject
  let rule := TranslationPolicy.standard `MyProject
  Authoring.stage `theorems { policies := #[{
    rule with nodeKinds := #[.theorem], requireReview := some (`faithful, `Alice) }] }
```

Import `MyProject.Policy` in a shared chapter prelude or in each chapter
that needs it. Importing it only in the book leaves separately compiled
chapter previews without the rule. Keep the switch on to add this review
while retaining the other standard requests.
For translation across logical projects, set `targetOrigin` on the rule to
the target realization's origin. Lake package names alone do not determine it.

`Authoring.configureProject` takes precedence over `verso.blueprint.project`
in that module. Without either, assessment uses the single project found in
the root package's registrations. Both default and custom site builds use the
package owning the selected module. Registrations in dependency packages do
not participate in this choice. If no local project is found, only authored
rules apply. With several, select one explicitly or disable
`verso.blueprint.standardPolicy`, even when rules are imported.

## Captured Assessments and Queries

When a site builds, Blueprint captures ordinary Lean registrations, authored proof requests, and configured policies into one admitted snapshot. See [CLI Query Reference](../reference/cli-query.md) for `lake exe vbp query` workflows and [Completeness and Realizations API](../reference/completeness-and-realizations.md) for the Lean capture and completion contracts.

## Attached Foreign Code and Rosetta Analysis

Blueprint supports labeled inline foreign-language code blocks (`rust`, `rocq`,
`c`, `isabelle`, and generic `foreign`) as well as the `:::foreign_source`
directive for referencing existing workspace or library declarations:

````md
:::definition "ffi_helper"
Helper routine mirrored in Rust.
:::

```rust "ffi_helper"
pub fn ffi_helper(x: i32) -> i32 {
    x + 1
}
```

:::foreign_source "ffi_helper" (language := "isabelle") (origin := "isabelle2025_2") (context := "isabelle") (definition := "HOL.if_True") (extraLines := 1)
Optional prose note displayed beneath the excerpted Isabelle/HOL theorem.
:::
````

Current behavior:

- every foreign code block and `:::foreign_source` directive attaches to the
  Blueprint node named by its label, joins the preceding node card when
  adjacent, and registers a 4-tuple `(node, origin, format, role)` realization
  source (defaulting `origin` to the enclosing Blueprint project, `format` to
  the language name, and `role` to `implementation` for inline code blocks or
  `statement` for `:::foreign_source`; override with `(origin := ...)` and
  `(role := ...)`; generic `foreign` blocks and `:::foreign_source` require
  `(language := ...)` and accept optional `(display := ...)`)
- `:::foreign_source` accepts exactly one Rosetta `SourceTarget` selector:
  - `(definition := "<ref>")` with optional `(extraLines := <n>)`
  - `(symbol := "<name>")` with optional `(container := "<container>")`
  - `(file := "<relative/path>")` with optional 1-based inclusive
    `(startLine := <n>)` and `(endLine := <m>)`
- without a Rosetta analysis bundle, inline foreign blocks render in the
  standard Blueprint code panel using built-in Rust highlighting or plain
  formatted text, and `:::foreign_source` renders its target summary and
  optional authored prose body. Prose notes inside `:::foreign_source` cannot
  declare `{uses ...}` (declare node dependencies on the enclosing or adjacent
  statement/proof directive). At elaboration, `:::foreign_source` records the
  external selector as its source location with uncaptured text, so review
  requirements on that realization stay blocked (`content-unavailable`) until
  external excerpt text capture is wired in
- adding `(context := "<ctx>")` (and optional `(key := "<key>")`) compiles a
  relocatable `VersoRosetta.PendingRequest` (for inline code) or
  `Rosetta.SourceExcerptRequest` (for `:::foreign_source`) with zero live
  server dependency; when `set_option rosetta.live true` is enabled in the Lean
  editor server (`Elab.inServer = true`) with a registered live profile for
  `<ctx>`, inline Blueprint foreign code blocks also project live diagnostics,
  hovers, and semantic tokens into the editor after verifying that the declared
  language matches the profile's `languageId`
- standalone `lspCode` blocks, inline `{lspRef}` references, and
  `Block.lspSource` external source excerpts from `VersoRosetta` also work
  directly inside Blueprint chapters alongside foreign code and foreign source
  panels (collected via `collectRosettaRequests` / `collectRosettaExcerpts` and
  replayed from `Bundle.requests` / `Bundle.excerpts`)
- live analysis runs out of band through the optional
  `VersoBlueprint.Rosetta.Analysis` module (`analyzeBlueprintWithRosetta`,
  `analyzeIsabelleBlueprint`, `saveRosettaBundle`) and Rosetta's
  `Rosetta.ProverProfiles.IsabelleSessionConfig`
- every Blueprint site built on `Informal.buildSite` natively
  supports offline replay via `lake exe vbp build --rosetta-bundle analysis.json`
  (or `--rosetta-bundle <file>`, repeatable `--rosetta-source-dir <dir>`, and
  repeatable `--rosetta-package-src-dir <pkg>=<dir>` on the generator directly),
  upgrading Rosetta-tagged blocks and references in place with semantic
  highlighting, hovers, local links, and path-sanitized diagnostics
- foreign attachments do not alter native Lean Blueprint proof status; see
  [doc/design/ROSETTA_API.md](../design/ROSETTA_API.md) for the full contract
