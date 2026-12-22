# Migrating from v4.36 to v4.37 (Realizations)

This guide covers upgrading an existing Verso Blueprint project from the `v4.36.0` line to the `v4.37` realization model.

## Lean and the browser runtime

Use `leanprover/lean4:v4.37.1` for the v4.37.0 branch. Update your Lake
dependencies together, including any direct overrides of `lean_vir` and
`verso-cast`. Match the revisions in Blueprint's `lakefile.lean`. Regenerate
your site with `lake exe vbp build` to publish the matching VIR runtime and
program packs together. The new native readers use the existing chunk format.

## Generate each HTML layout in one invocation

`lake exe vbp build` already uses this workflow. If a script runs the
Blueprint generator directly, replace `--delay-html-single` and
`--resume-html-single` with one `--with-html-single` invocation. Likewise,
replace `--delay-html-multi` and `--resume-html-multi` with `--with-html-multi`.
Multi-page output is enabled by default. For single-page output alone use
`--with-html-single --without-html-multi`. Discard any saved traversal files.

For Lean callers, set `emitHtmlSingle` and `emitHtmlMulti` to `.immediately`
or `.no`. Blueprint rejects Verso's `.delay` and `.resumeFrom` modes.
`Informal.HtmlDocument.save` and `load` are gone. Use `HtmlDocument.traverse`
for in-memory rendering. To read a generated site in another process, use
`Informal.PreviewManifest.readFile` on its manifest. The site schema is
unchanged by this removal.

`Informal.PreviewManifest.parseRenderConfigOptions` now returns
`Except String RenderConfig`. Handle `.error` directly instead of running
the parser with extension implementations.

The preview generator now validates rendering options before reading a
Rosetta bundle. Unknown values of `--external-markup-render` used to disable
external previews silently. Use `none` to request that explicitly. An unknown
or missing value now exits with code 2 and leaves the published site intact.
Lean callers using `parseExternalMarkupRenderOptionsIO` can instead match on
the result of `parseExternalMarkupRenderOptions`. Pass flags to
`blueprintMainWithPreviewData` directly. It owns help and dump dispatch.

## Generated output directories

On your first rebuild after adopting generated directory markers, use a new
destination such as `lake exe vbp build --output _out/site-new`. Alternatively,
back up and move aside the existing `html-multi/`, `html-single/`, `tex/` and
`pdf/` folders you want to rebuild. For slides, move the entire old deck aside
and let the generator create its output directory. Remove any code that
pre-creates the deck folder. You can delete the old
`.vbp-owned-html-routes.json` receipt from the site root. It cannot authorize
replacement of a directory. The old `tex-cache/` under the output root is
also unused and can be removed.

Write generator assets and run post-render checks against the supplied
temporary destination. Move any loose files written by post-render steps into
the relevant format directory, for example `html-multi/`. Run dependent slide
builds after the site is published.
If you previously wrote to the root of a mounted volume, use a subdirectory
so the staging directory and destination share a writable filesystem.

Each new directory contains a `.vbp-generated.json` file listing generated
paths. Keep the marker in the build directory. Future successful builds
replace that directory, warning on standard error about any added paths
they removed. Edits to generated files are overwritten silently. Move custom
files into your document inputs or a separate deployment step before rebuilding.
For example, instead of placing `swatch.png` directly in `tex/`, set
`extraFilesTeX := [("assets/swatch.png", "swatch.png")]` in the renderer
configuration. Verso copies the image into the fresh TeX directory before PDF
compilation. Use `extraFilesHtml` for HTML-only assets.

## 1. Preflight on `v4.36.0`

Before changing your `lean-toolchain` or `verso-blueprint` pins, update to the latest `v4.36.0` revision and run a normal build and check:

```bash
lake exe vbp build --output _out/site-v436
lake exe vbp check --site _out/site-v436
```

`v4.36.0` emits default-on `[v4.37 migration]` warnings in two places:

- **Elaboration warnings** (controlled by `verso.blueprint.warnRealizationMigration`, default `true`):
  - missing or non-canonical `verso.blueprint.project` option (once per module; becomes fatal in `v4.37`),
  - explicit `proofUses` or proof-block `(lean := ...)` attachments on statement-only declarations (`def ... : Prop` or `Prop` axioms),
  - `@[inherit_doc]` on `@[blueprint]` declarations,
  - non-round-trippable Lean declaration names,
  - the forward-compatible `(leanDocstring := ...)` statement directive stub.
- **Whole-site advisory warnings** in `lake exe vbp check` (printed to `stderr` and listed under `"migrationWarnings"` in JSON without failing exit code):
  - missing attached Lean declarations,
  - unknown dependency labels (including typos and group-only `:::group` containers),
  - Lean-backed nodes depending on prose-only nodes (unconditional on statement dependencies and theorem-backed proof dependencies; conditional on legacy `def`-only proof dependencies),
  - `StatementStatus.mathlib` graph nodes.

If your CI builds with `-DwarningAsError=true` and you want to migrate incrementally, silence elaboration warnings temporarily with:

```lean
set_option verso.blueprint.warnRealizationMigration false
```

You can already set `weak.verso.blueprint.project` in `lakefile.lean` on `v4.36.0` to silence the missing-project warning before bumping toolchains.

## 2. Rehearse and Roll Back Safely

Keep the pre-upgrade output intact while testing the upgrade:

```bash
# 1. Capture baseline on v4.36.0
lake exe vbp build --output _out/site-v436
lake exe vbp check --site _out/site-v436
lake exe vbp query work-queue --site _out/site-v436 > _out/work-queue-v436.json
lake exe vbp query status thm:main --site _out/site-v436 > _out/status-main-v436.json

# 2. Switch pins (lean-toolchain, lakefile.lean, lake-manifest.json,
#    formalization submodule if any) and build into a separate directory
lake exe vbp build --output _out/site-v437
lake exe vbp query work-queue --site _out/site-v437 > _out/work-queue-v437.json
lake exe vbp query status thm:main --site _out/site-v437 > _out/status-main-v437.json
```

(Replace `thm:main` with a label from your blueprint, or enumerate all labels with `lake exe vbp query labels --site <dir>` to compare `query status <label>` across the whole site.) Compare the work-queue and status snapshots before switching production pins. Always deploy the regenerated HTML and `-verso-data/` together. To roll back, restore the previous `lean-toolchain`, `lakefile.lean`, and `lake-manifest.json` (plus any submodule pin) and redeploy `_out/site-v436`.

## 3. Required Setup Changes in `v4.37`

Most existing Blueprint projects need at most three setup edits to build on `v4.37`:

### A. Configure `verso.blueprint.project`

Every module that registers Blueprint sources or native associations requires a stable canonical logical project name. Without it, elaboration fails with:

```text
Blueprint sources require an explicit canonical 'verso.blueprint.project' option
```

Set it once for the package in `lakefile.lean` (as in [project_template/lakefile.lean](../project_template/lakefile.lean)):

```lean
package MyBlueprint where
  leanOptions := #[
    ⟨`experimental.module, true⟩,
    ⟨`weak.verso.blueprint.project, "MyBlueprint"⟩
  ]
```

Use the same canonical Lean identifier across all modules in the project (standalone scripts can use `set_option verso.blueprint.project "MyBlueprint"`).

### B. Scope `maxHeartbeats` on Large Generators (If Needed)

In `v4.37`, whole-project native assessment runs during site generation. Large Mathlib-heavy blueprints can hit Lean's default heartbeat budget in the generator entry point. If `def main` times out during capture, scope a finite heartbeat budget directly on `main`:

```lean
set_option maxHeartbeats 4000000 in
def main (args : List String) : IO UInt32 :=
  ...
```

(`4000000` is a tested setting for Sphere Packing.)

### C. Give Text Source Spans a `textRoot`

A source span's text range (`text := some { path, startLine, endLine }`) now
names a real file. Its `:::source_document` must set `textRoot`, the directory,
relative to the project root, that the paths are relative to. The build fails
when a text span's document has no `textRoot`, when the file does not exist
under it, or when the line range runs past the end of the file. Paths and
`textRoot` must be relative and may not leave their root with `..`.

```lean
:::source_document "grh-public-theorems"
%%%
title := "Public GRH theorems"
kind := .text
textRoot := "riemann-hypothesis"
%%%
:::
```

When `textRoot` is in a GitHub checkout, the source popup links each text span
to its lines at the checkout's current commit.

## 4. Migrating Dependency Axes (`uses` vs `:::proof` vs `bpref`)

In `v4.37`, every dependency selects a concrete target contract rather than just drawing a graph edge:

| Authoring form | When to use it | Selected contract on target |
|---|---|---|
| Statement `(uses := ...)` | Fact needed to state the declaration | Theorem statement, `def ... : Prop` statement, or data `def` implementation |
| Proof `:::proof (uses := ...)` / `proofUses` | Fact used only inside a theorem's proof or a data `def` implementation | Theorem proof, `def ... : Prop` statement, data `def` implementation, or proof-valued `def` |
| `{bpref "label"}[...]` | Expository cross-reference | Display link only (no completion dependency) |

Note the difference between **source** and **target** roles for proposition definitions (`def ... : Prop`): a theorem's proof may validly depend on a proposition definition (selecting its *statement* requirement), whereas a proposition definition itself has no proof or implementation role and therefore cannot be the *source* of `proofUses` or proof-block `(lean := ...)`.

**Worked example:** Suppose `thm:g1` lists two Fourier prerequisites in `:::theorem "thm:g1" (uses := "thm:fourier1,thm:fourier2")` even though they are only used in the proof. On `v4.37`, those statement-axis edges select the *statements* of `thm:fourier1` and `thm:fourier2`. Moving them to `:::proof "thm:g1" (uses := "thm:fourier1,thm:fourier2")` switches the selected contracts to their *proofs*—changing completion semantics even when the visual graph edges look similar. Keep statement prerequisites on the statement block, move proof-only prerequisites to `:::proof`, and use `{bpref}` for prose references.

## 5. Common Migration Diagnostics

- **Unknown target (`missing-node`):** Fix typos (for example `def: h` vs `def:h`) or references pointing at a `:::group` container rather than a statement node.
- **Prose-only prerequisite (`missing-realization`, `planned-realization`, or `unavailable-native-contract`):** A Lean-backed node depending on a prose-only node still renders, but its native assessment remains incomplete until the prerequisite gets a Lean declaration (or the edge is moved to `{bpref}` if it is purely expository). Intentional prose-only nodes remain supported.
- **Statement-only `proofUses` / proof `(lean := ...)`:** Proposition definitions (`def P : Prop := ...`) and `Prop` axioms have only a statement role in `v4.37`; move their dependencies to statement `uses` and attach them on the statement block.
- **Adopted docstrings (`leanDocstring`) and `@[inherit_doc]`:** In `v4.37`, `(leanDocstring := "Pkg.Decl")` tracks the compiled docstring of a present imported declaration listed in `(lean := ...)` under the `docstring` realization (and displays it as the statement when the directive body is empty; when a Verso body is also present, both `verso` and `docstring` realizations coexist). Bound prose requires the declaration's own direct docstring rather than `@[inherit_doc]`.

## 6. Understanding Work-Queue and Status Changes

After upgrading, `lake exe vbp query work-queue` can shrink even when the same theorems remain proved. Under the realization model, the native work queue reflects concrete actionable native work rather than counting every informal node equally:

- **Prose-only nodes** without an attached Lean declaration are omitted from the native work queue until a declaration is attached.
- **Blocked native nodes** whose prerequisites lack complete native contracts (for example, a prose-only prerequisite or an unfinished proof-axis dependency) are omitted from `query work-queue` when no sibling native check is ready. The blocker remains visible on the node's own status report.
- **Missing or unusable external declarations** appear in `frontier.sourceDiagnostics` and no longer create a ready queue step. Summary group health and coverage count these unfinished checks as blocked when the node has no other ready native work.

The current internal manifest schema is **43** and the finalized graph schema is **12**. Regenerate the site and deploy its HTML and generated data together. The graph, summary, and CLI derive actionability from captured frontier actions.

`vbp query frontier` review paths now reach the review requirement itself.
Use the action's requirement key for identity. Its subject supplies the relation. The
review's `label` names the endpoint traversed by a final `relation` step.
It is null when a prerequisite reaches the check directly. The label does
not assign responsibility for completion. Use `--full` for exact sources.

Status consumers should read `validation.standing` with nullable
`statement`, `implementation`, and `proof` roles, plus `validation.axiomLike`.
On manifest rows, the roles and `axiomLike` are directly under `assessment`.
A locally complete cycle or retired prerequisite reports `waiting`.
A failed authored `expectedProof` on the selected ordinary proof realization
reports `unfinished` and appears in `why-not-complete` with its exact diagnostic.

For actionable nodes, `lake exe vbp query work-queue --site _out/site-v437` exposes `entries[].nextStep`. Update clients to accept `"implementation"` alongside `"statement"` and `"proof"`. When a node has several ready checks, the queue prefers `statement`, then `implementation`, then `proof`. To inspect why any specific node (including one omitted from the work queue) is complete or blocked, run `lake exe vbp query status <label> --site _out/site-v437` alongside `lake exe vbp query why-not-complete <label> --site _out/site-v437`, `lake exe vbp query frontier <label> --site _out/site-v437`, and `lake exe vbp query diagnostics --site _out/site-v437`.


## 7. Custom Clients, Stylesheets, and Popup Scripts

The standalone JavaScript entry points `-verso-data/api/data.mjs` and
`-verso-data/api/preview.mjs` have been removed. Generated data and browser
modules are private to each build. Replace client imports with the appropriate
[Lean API](API.md) or CLI command.

- For inspection, use `lake exe vbp query`.
- For embedding in a Manual or slide deck, use [Lean grafts](reference/graph-and-graft.md#lean-graft-and-render-apis).
- For interactive previews, use the bundled [Lean/VIR runtime](VIR.md).
  Rebuild with `lake exe vbp build` and deploy the complete site together.

Projects with custom styles or popup scripts should also check these changes.

- **Declaration kinds.** `externalDecls[].kind` in the manifest, and the
  declaration kinds `vbp` reports, are now the declaration's own kind read from
  the Lean environment (`"theorem"`, `"definition"`, `"structure"`, `"class"`,
  `"instance"`, `"inductive"`, ...). They are no longer the role of the block the
  declaration is attached to. An `axiom` exported with its body hidden reports
  its original kind.
- **Lean declaration rows.** A row's first line is its signature, ending in a
  `.bp_external_decl_end` span with the status badge slot and a
  `.bp_code_origin` link. Code written in the Blueprint has the same link in
  `.bp_inline_code_end`, beside a `.bp_inline_code_body` that holds the code.
  These classes are gone: `bp_external_decl_kicker`,
  `bp_external_decl_kicker_main`, `bp_external_decl_kicker_status`,
  `bp_external_decl_kind`, `bp_external_decl_header_meta`,
  `bp_external_decl_source`, and `bp_external_decl_source_path`.
- **Popup headers.** Every popup has a one-line header of eyebrow and title.
  The shell has no label link and no footer, so `bp_preview_panel_label`,
  `bp_preview_panel_footer`, and the Lean code popup's `bp_code_summary_go`
  link are gone. A trigger's `data-bp-preview-header-label` becomes the title's
  tooltip, and its `data-bp-preview-header-href` becomes the title's link.
  `data-bp-preview-footer-html` and `data-bp-relation-href` are no longer read.
  Lean now owns the popup surface in `VersoBlueprintVir/PageUi/Surface.lean`.
  Remove custom footer hooks. A label slot exists only when the popup names
  one with `headerLabelSelector`. A template trigger with an empty
  `data-bp-preview-title` now opens a popup without a title, instead of falling
  back to its key.
- **Status marks.** A relation row's status is now `[symbol, classSuffix,
  meaning]`, and a trigger's `data-bp-preview-status-title` carries the
  meaning of its `data-bp-preview-status-symbol`. Both become the mark's
  tooltip. `Informal.statusKey` holds every mark's meaning, and
  `Informal.statusKeyHtml` renders it as the `.bp_status_key` legend that the
  summary page shows. The Lean code popup's `.bp_code_summary_status` line now
  starts with a `.bp_code_summary_status_mark` and appears for every assessed
  block, complete ones included. A declaration row's
  `.bp_external_decl_header_status` badge now holds that row's mark in a
  `.bp_code_status_symbol`, with a `bp_code_link_status_*` class and its
  meaning as the tooltip, instead of a word such as `contains sorry`.

### Graph data for custom clients

Replace `Informal.Graph.capturedUses snapshot label axis` with
`snapshot.defaultGraphUses label axis`. The latter now returns effective
references with manual priority. Remove any surrounding
`Data.UseRef.mergeByLabel #[]`. Use `snapshot.defaultVisibleUses label` for
the individual selected uses before grouping. The manifest and graph
formats are unchanged by this projection.

For the project graph, use Lean's `Informal.PreviewManifest.File.toGraphModel`.
The bundled browser runtime reads each rendered graph from its own block.
The private helpers `loadGraphs`, `loadManifestGraphs` and `graphsFromManifest`
have been removed. Rebuild and deploy the page and its runtime together.

## Realization binding v4

The v4 realization model changes every review binding from
`vbp-binding-sha256-v3:` to `vbp-binding-sha256-v4:`. Rebuild the project,
review the intended evidence against its new binding, and record a new judgment
for each approval you want to carry forward. The v3 judgments become stale.

Update consumers of realization and assessment JSON to read the structured
`key` fields `node`, `name`, and `role`. The display address can look like
`toggle_involutive/lean/proof`. Match selected dependencies through their
`owner` and `axis`. Read the optional formal checker from `context.system`
and the syntax from the selected document's `format`. Prose contexts have a
null system. Logical module document keys still select the Lean artifact provider.
Diagnostic and contribution records use `provenance`.

Each role's origin kind and source project participate in the binding.

Directive attachments (`lean := ...`) and their adopted docstrings
(`leanDocstring := ...`) use the attaching module's logical
`verso.blueprint.project` origin for unannotated Lean declarations regardless
of which Lake package compiled the declaration, while reusing the producer's
origin when reattaching an already-registered `@[blueprint]` or inline Lean
declaration. Adopted docstrings still record and verify the supplying Lake
package name, so renaming or vendoring a supplying package still invalidates
package-checked docstring adoptions. Because adopted docstrings now share the
project's logical origin, a label cannot hold both an own `@[blueprint]`
docstring and an adopted foreign docstring of the same format in the same
project. Any saved reviews, `policyOptOuts`, or `exact` targets that
previously referenced a foreign Lake package name for an unannotated directive
attachment should be updated to the attaching manual's logical project.

`Realization` JSON carries `origin` with `kind` and optional `sourceProject`.
Realization report documents carry `format` alongside `key`.

## Realization binding v5 and origin-aware keys

Rebuild generated artifacts for internal manifest schema 21 and reassess saved
reviews with `vbp-binding-sha256-v5:` bindings. The graph schema stays at 8.

Replace realization base names with an opaque `origin` and a `format`. Keys
now serialize as `node`, `origin`, `format`, and `role`. The display address can
look like `toggle_involutive/my_project/lean/proof`. Read the origin and format
from the key. Own, attached, and named docstrings are source payload modes.
The key formats `docstring` and `versodocstring` distinguish the two compiled
representations. Rebuild consumers of `UseOwner` and selected-use reports to
read the origin and format of a scoped owner, the captured `sourceOrigin`, and
any explicit `targetOrigin` in its reference.

Custom registration producers can use `introduces := true` for a new concept.
Data definitions now have a type-only statement and an implementation that
depends on it. Uses targeting a data definition require its implementation on
both axes because a dependent type can refer to its value.


## Validation bindings v6 and pending endpoints

Rebuild generated manifests for internal schema 23. A translation endpoint now
carries a `role` of `target` or `context`, and realization records carry a `stub`
flag. Reassess saved reviews against the new `vbp-binding-sha256-v6:` bindings.
Each side of a translation needs at least one semantic endpoint with role
`target`. A context endpoint contributes content to the review binding without
gating formal target completion. A `proves` relation requires materialized,
non-stub semantic endpoints.

Declare vocabulary on `Translations.Input` for intended endpoints that have yet
to be materialized (capture-level policy authoring follows in the next N1c step).
They block assessment and have no binding. An explicit planning stub has the
same restrictions and retains its exact key even when classification excludes
that role. A compatible contribution with documents or declarations at the
exact key fulfills the stub and retains its required validations. Adding only
an implementation leaves a proof stub unresolved.

Formalization without a required review or attached claim reports target
coverage. Each translation report row records this contract information in
`hasCorrespondenceContract`. The CLI uses it with the semantic endpoint kinds
and the assessment result to report verified prose-to-Lean correspondence.

## Realization records on manifest nodes

Rebuild generated manifests for internal schema 24. Node rows now carry
`realizations`: typed records of a node's realizations, the links that touch
them, and what open requirements wait on. Query these records with
`lake exe vbp query realizations <label>` and
`lake exe vbp query why-not-complete <label>`.

## Typed realization bodies, translation kinds, and native classifications

In Lean APIs, `Realization` now uses `body : RealizationBody` (`.planned` or
`.materialized declarations documents`, rejecting empty materialized bodies at
admission), `Translation.kind` is the closed `TranslationKind` enum
(`.correspondence`, `.proves`, `.formalization`, `.informalization`),
`EndpointRole.target` is renamed to `EndpointRole.semantic` (retaining the
`"target"` JSON and `vbp-binding-sha256-v6` wire tag), and native checking uses
the 4-constructor `DeclarationClassification` and closed `NativeRole`
(`.statement`, `.proof`, `.implementation`). Callers previously authoring a
custom `Translation.kind` should migrate to one of the four supported kinds
(using `tags` for classification) and reassess saved review judgments if a
relation's kind changes, since kind participates in content bindings. Existing
`vbp-binding-sha256-v6` bindings and internal manifest schema 24 are unchanged.

## Independent coverage and correspondence results

Rebuild generated manifests for internal schema 25. `RealizationDisplay.Link` now
carries `correspondenceComplete`, and `Report.TranslationReport` exports
`coverageResult` and `correspondenceResult` independently. Existing schema 24
sites receive the standard rebuild instruction from `lake exe vbp`.

## Requested work and native checks

Rebuild generated sites with the current generator.
Custom manifest producers publishing all captured nodes should compute
`let (index, frontier, realizationDocuments) := snapshot.completionWithFrontier`
once. Pass this `frontier` to `Completion.foldOutstandingM`. The earlier
`snapshot.frontier` returns `Frontier.Work` for navigation and cannot answer
this query. Save `index.progress` as `completion`, the matching per-node
counts, `frontier` and `realizationDocuments` on the manifest. The
reader verifies that each referenced body is present and matches its digest.
For a subset of pages use the site generator, which restricts both the
selections and the payload table to the published nodes.
Set the file's `completion` to `some index.progress` and each captured
row's `completion` to `index.byNode[label]?`. Leave both `assessment` and
`completion` absent for uncaptured rows. Rebuild any earlier schema 35
development snapshots that lack outstanding requests.

`labels --state` now returns a migration error, and the `validation.state` and
`stats.byState` fields are gone, so old readers fail instead of silently changing
meaning. Choose the axis explicitly.
Use `validation.completionState`, `labels --completion` and `stats.byCompletionState` for requested work.
Clients following Lean checks should switch to `validation.nativeState`,
`labels --native-state` and `stats.byNativeState`. This includes callers
filtering on `complete`, which is valid on both axes. Diagnostic fields
`sourceState` and `targetState` become `sourceNativeState` and `targetNativeState`.
The new `completion` in the manifest and in `stats` covers the whole blueprint.
[Query examples](reference/cli-query.md#completion-in-generated-sites) show how to combine filters.

## Independent proof targets

Manifest display rows now include `proofTargets`, empty when no proof is
requested without a witness. Consumers selecting the `expectedProof`
requirement should use the exact Lean proof realization as its subject.
The selected witness belongs to the checked expectation and evidence.
Rebuild dependent bindings that reference the previous declaration subject.

To request a proof before its declaration exists, register `expectNative`
against an existing node. Omit placeholder declaration references. No
separate planning contribution is needed.

## Retired `assessment.details` and unified `NodeAssessment`

Rebuild generated manifests for internal schema 32. The manifest node catalog
carries the four-field `Validation.NodeAssessment` / `BlueprintNodeAssessment`.
Finalized graph nodes carry projected statuses and a frontier-selected stage.
Per-node source and provider diagnostics live in
`manifest.frontier.sourceDiagnostics` and are available through
`vbp query diagnostics`, `vbp query stats`, and `validation.sourceDiagnostics`
in `vbp query status <label>`.

### Translation policies and source-owned dependencies

Captured use rows now carry
the exact source realization, authored selector, and selected destinations.

Set `weak.verso.blueprint.policies` to a JSON array in the package's Lean options.
For example, a project named `MyBook` can set
`[{"kind":"formalization","sourceOrigin":"MyBook","sourceFormat":"verso","targetOrigin":"MyBook","targetFormat":"lean"}]`.
An unset option uses the default Verso-to-Lean policy for a uniquely configured
project in the root Lake package and emits a warning. A module-local project
configuration takes precedence. Set `[]` to disable that fallback. Explicit
policies from imported authoring batches still apply. A node can opt out with `policyOptOuts`,
a JSON array of records with `kind` and optional `targetOrigin` and `targetFormat`.
Misspelled fields are rejected. An explicit translation overrides a generated
obligation only when it covers every current semantic target. Authored binding
inputs must use a namespace outside the provider-reserved `source`, `lean`, and
`blueprint` namespaces.

Dependencies now belong to exact source realizations. A prose citation works
within its source origin, and automatic Lean inference retains the exact base
reached through a declaration. A bodyless proof with an explicit project owns
a planning slot. Lean and Verso proof slots remain distinct, and a later
implementation cannot acquire a dependency authored on the Lean proof slot.

Admission requires prose realization formats to use a context with no system,
and Lean, Rocq, Isabelle, HOL, and Rust formats to use their matching system.
Custom formats retain their declared contexts.

### Typed frontier readiness

The manifest’s `frontier` carries exact dependencies, requirement edges,
semantic relation incidences, and ready actions, including dependencies with no
rendered row. Coverage and correspondence
results live on the existing per-node link rows. Query consumers should read `nextActions[*].action` for
the typed payload of `create-target`, `finish-native`, and
`review-correspondence`. Creation actions identify their exact target.
`path` steps identify realizations or requirements, and
`cycles[*].requirements` identifies exact validation contracts. A node's presentation status still describes native Lean completion.

## Replaying assessments

For lower-level Lean callers, `Capture.Raw.ofState` takes only resolved state.
Move additional policies from `Raw.optionPolicies` to
`Elaboration.evaluate facts policies`, with `facts` obtained from
`Capture.collect raw` or `Capture.replay plan observations`.
For configured builds import `VersoBlueprint.Realizations.Assessment` and
replace `Capture.capture` with `Assessment.run`. The admitted types
`Snapshot` and `SelectedUse` now live under `Assessment`. Replace
`Capture.evaluate` with `Assessment.evaluate` to replay an assessment
using authored policies alone. Native use selection lives at
`Elaboration.selectNativeTarget`. The ordinary native index helper is now
`Translations.ordinaryNativeByNode input.realizations`.

## Registry standing in realization displays

Rebuild generated manifests for internal schema 28. Realizations, links, claims,
views, and explanations now carry `standing`. Requirements retain `status`,
`localStatus`, and `reviewOutOfDate`. Links expose coverage and correspondence as
nullable status values. Use `.correspondenceResult == some .complete` in Lean
or `correspondenceResult === "complete"` in JavaScript to check correspondence.
Use `Translations.Registry` for exact results and evidence, and
`RealizationDisplay.Index` to build node display rows. The intermediate registry
report has been removed.

## Rendering DOT from Lean

Build a `GraphModel` from `NodeData` and call `model.toDotWith` in place of
constructing `GraphNode` values and calling `graphToDot`. Put node styling in
`NodeData.visual`, and use `statementUses` and `proofUses` for dependencies.
For a transparent editor graph, pass `(bgcolor := "transparent")` instead of
a `GraphDotStyle`. The `includeLinks` and `nodeClass?` arguments still control
navigation and CSS classes.

Read `node.actionableStage` directly. For the legends of a rendered graph,
use the `legends` field of the `GraphData` returned by `model.finish`.

## Structured declaration previews and schema 33

Run `lake exe vbp build` to regenerate the site. Schema 33 stores declaration
snippets in revisioned chunks. Deploy the complete
generated site together, including `-verso-data/snippets/`, the manifest,
the HTML cache and the browser assets.

Static pages render the captured declarations directly into HTML. Interactive
declaration popups use VersoCast with a lazily loaded React host and can fall
back to the HTML cache. Custom renderers that used `ExternalDeclRenderedHtml` should use
`Informal.DeclSnippet.renderDeclSnippetHtmlWithHovers` with the destination
hover state. Keep status badges and source links specific to each occurrence.

## Typed preview bodies and schema 36

Run `lake exe vbp build` and deploy `-verso-data/bodies/` with the rest of
the generated data. Inline popups for most prose now read the body chunks.

Every preview entry now has `typedBody`, a chunk locator into
`-verso-data/bodies/` or null. It is set when the entry's prose renders
faithfully in the browser. Prose references become the
`Informal.Inline.resolvedReference` extension, carrying the native link and
preview trigger attributes. Citations and resolved Verso section references
become ordinary links. Prose with any other extension, such as a project block,
a `tech` term or a remote reference, has no typed body. Its popup uses the
rendered fragment as before. Inline popups for an entry with a typed body read
only that body. If it cannot load, the popup shows a diagnostic.

Prose with a typed body has no rendered fragment in the HTML cache.
Relation, template and graph previews read typed bodies like inline
popups do. Custom native readers should get a prose body from
`Graft.RenderContext.bodyHtml?`, with a context from
`RenderContext.ofDataDirectory` or `RenderContext.ofFiles`, rather than
`HtmlCache.File.findHtml?`. `RenderContext.ofPreviewData?` takes the decoded
typed bodies before `logError`. Pass `logError` by name. Write generated data with
`PreviewManifest.Files.writeTo`, which also writes the chunk stores.
`PreviewArtifactIndex.hasCacheKey` has been removed; use `resolves`.
`PreviewManifest.PersistedFiles` and `PreviewArtifactIndex.ofPersistedFiles`
have been replaced by `PreviewArtifactIndex.ofArtifacts manifest htmlCache`.

`lake exe vbp check` has been removed. Generation now fails instead of writing
a preview reference that does not resolve, and each build replaces its output
folders, so there is nothing left for a separate audit to find. Drop `vbp check`
from scripts and CI; a successful `lake exe vbp build` is the check. Do not edit
generated files by hand: rebuild instead.

Slide decks copy `-verso-data/snippets/` and `-verso-data/bodies/` with the
manifest and HTML cache, so their popups find typed bodies and declaration rows.

Graph-style consumers of a preview surface call
`surface.showPreview({previewKey, heading, headingHref, headingTitle, anchor, onShown})`
instead of resolving HTML and calling `showContent`. The page preview API no
longer has `resolvePreviewHtml`. Inline and template popups whose content cannot
load now show a preview diagnostic instead of closing, as relation panels do.
Declaration popups (`entry.declPopupItems`) also show that diagnostic on host,
chunk, record, or row-decode failure and never fall back to the HTML cache.

`createPreviewSurface(options)` now wraps the same Lean surface the page's own
popups use, and keeps only what the graph needs. `options.panel` must be a
`createPreviewPanel` shell. The remaining options are `defaults`, `side`,
`margin`, `offset`, `boundary` (as for `placeAnchoredPanel`), `renderBody` and
`onHide`. The remaining members are `panel`, `behavior`, `setBehavior`,
`show(heading, content, anchor)`, `showPreview`, `hide`, `position(anchor)`,
`bindTriggers`, `bindDismissal` and `bindRepositioner`.

`show` passes `content` to `renderBody` when given and otherwise renders it as
HTML. It returns no value and opens the panel even for empty HTML. Call `hide()`
to dismiss it. `position` now takes only the anchor. The surface handles its own
Close button. Pass `closeButton` to `bindDismissal` only for a separate control.

Replace `showContent` and `replaceBody` with `show`, `onClose` with `onHide`,
and `positionPanel` with the placement options. Remove any remaining uses of
these APIs.

- The `titleSelector`, `bodySelector`, `eyebrowSelector`, `statusSelector`,
  `headerLabelSelector`, `closeSelector`, `eyebrow` and `clearBody` options
- The `source` field of `showPreview`
- The `title`, `body`, `eyebrow`, `headerLabel`, `closeButton`, `isOpen`,
  `setSource`, `clearChrome`, `hideContent`, `pointerWithin`, `shouldKeepOpen`
  and `*Lifecycle` members

Preview hydrators registered with `registerPreviewHydrator` now also run on
typed popups, after React commits them, with math rendering left to Cast.

Declaration snippet locators are now `VersoBlueprint.ChunkLocator`, with the same
JSON fields. The browser chunk cache is `createChunkCache` in
`preview-runtime-chunks.mjs`. It requires its store `directory`.

## Declaration popup rows and schema 34

Run `lake exe vbp build`. Schema 34 removes `entry.declSnippet`. The chunk
format is unchanged.

Read `entry.declPopupItems` in order. To find the locator for a single
`leanDecl` preview, check the first row's tag.

```ts
const row = entry.declPopupItems[0];
const locator = row?.kind === "snippet" ? row.fields.locator : undefined;
```

For groups, retain `missing` and `renderError` rows in display order. For schema 42 and later, follow the panel keys as described below. The [manifest API](API.md)
describes the tagged options, including the origin link's literal `href?` key.

## Rendering declaration panels

Regenerate the site with `lake exe vbp build` and deploy its HTML cache,
manifest and browser modules together. Custom grafts should use
`Graft.RenderContext.codeHtmlEntries` with the selected facet.

Replace `Informal.LeanCodePreview.renderWithState` with
`Graft.RenderContext.bodyHtml?` for a generated panel. To render a rich
inline extension during generation, call
`Informal.renderManualBlocksHtmlWithStateAndHovers` with the original traversal state.
Rename `ExternalCode.renderPreviewHtmlWithCacheHovers` to
`ExternalCode.renderPreviewHtmlWithHovers` and pass the destination hover state.
For a batch of declaration snippets, build `Informal.DeclSnippet.Lookup.ofChunks` once from the
name lookup and decoded chunks, and pass `lookup.snippet?`. For an existing
locator, use `lookup.resolve? loc` in place of `EmittedDeclChunk.locate?`.
It returns the export table together with the selected record after checking
the chunk name and revision. If you used `TraversalIndex.ExternalDeclSnippets.load`,
use `loadChunks` for ordered emission and `lookupLocator?` for individual names.
Sites and slide decks need no changes.

## Graph selections replace custom graph models

A graph block now selects nodes from the one captured project graph instead
of supplying its own topology. In Lean code that builds graph blocks directly,
replace `GraphBlockData.graphModel` with `GraphBlockData.selection`:

```lean
-- before: a custom topology
Informal.Commands.Block.graph { graphModel := some model }
-- after: project labels to show; omit `selection` for the whole project
Informal.Commands.Block.graph { selection := some #[`«thm:main», `«lem:helper»] }
```

`selection := some #[]` shows an empty graph. A label that the whole-project
graph does not show, including a captured node without a rendered occurrence,
is now an error. Nodes, dependencies and statuses always come from the
project, so a block can no longer add nodes, rename them or override their
statuses. `GraphApi.saveData` and `GraphApi.resolveModel` take the selection,
and `CachedGraphData.model` is now `selection`. `{blueprint_graph}` is
unchanged and still shows the whole project.

Graph-only catalog rows are gone: the manifest node catalog lists the site's
rendered occurrences, whatever graph blocks the site has. Regenerate sites
with `lake exe vbp build`.

## Site graph storage and manifest schema 38

Regenerate sites with `lake exe vbp build` and deploy the HTML and data
together. The manifest no longer contains `graphs`. Each rendered block
still embeds graph schema 12, including the selected nodes and layout variants.

- To read the project, call `Informal.PreviewManifest.readFile` followed by
  `File.toGraphModel`. This replaces `readFileWithoutGraphs` as well.
- During generation, use `PreviewManifest.Files.graphs` for the prepared
  occurrences. A saved manifest alone cannot tell you which subsets a page
  rendered. Use the embedded block data for that purpose.
- CLI integrations calling `Vbp.readManifestForQuery` should use
  `Vbp.readManifestForSite`. The two paths now share the same reader.

## Node metadata lookup

Lean clients that called `Informal.PreviewManifest.collectNodeRows` should
read `File.nodes` directly. Use `File.findPrimaryQueryableEntry?` for a label's
metadata resource. A preview list alone cannot represent bodyless nodes.

## Code-only previews and manifest schema 39

Regenerate the site with `lake exe vbp build` and deploy its HTML and generated
data together. Code-only blocks no longer emit a hidden span in the HTML cache.
Use `PreviewArtifactIndex.resolves` to decide whether a preview can open.
A code-only group requires its ordered Lean panels and has no body of its own.

## Policy identities and manifest schema 40

Regenerate sites and rebuild compiled document generators. Replace
`row.realizations` with `file.realizationIndex.node row.label`. Bind the index
once for repeated lookups. For an in-memory rendering model use
`Informal.RealizationDisplay.Index.ofRecords model.frontier.toRecords`. The CLI
still returns `realizations.views` in both modes.

`Frontier.records registry specifications policyOverrides` and
`Frontier.capture` return a pair of the requested records or work and their
document bodies. Drop any separately supplied document capture. For a live
assessment, `snapshot.frontier` returns navigation alone and
`snapshot.frontierWithDocuments` returns the matching pair. Use
`snapshot.completionWithFrontier` to export finalized counts and work.

Use `snapshot.policyFor? key` to look up the obligation implemented by an
active translation. Replace `snapshot.policyOwners.contains key` with
`(snapshot.policyFor? key).isSome`. For all active deliveries, iterate
`snapshot.registry.translations` and look up each key. An authored override
can displace a generated key.

Read the project records from `frontier`. Join direct `required` keys to
`requirements`, and use `blockedBy` for current causes. The former
`openReasons` field on a requirement becomes `openCodes` with causes on the
check itself. In relation records, read `coverageResult.status` and
`correspondenceResult.status` when applicable. Their optional `openReasons`
mark selected unfinished requests. Whole-translation requests use
`openTranslation`. Display links still expose nullable statuses directly.
Use the Lean projections `row.source` and `row.target` for ordered endpoints
and `row.delivery?` for policy ownership. Raw readers must distinguish
`spec.authored` from `spec.policy`. An authored relation keeps its endpoints
and any delivery. A generated relation stores its obligation and selected
target roles. Each endpoint pairs `realization` with `role`. Use
`Informal.Frontier.semanticKeys` for navigation. Replace `check.destination`
with `edge.citationDestination check.target`, including on full CLI selections.
Rebuild any development sites from earlier revisions of schema 40.

On partial sites,
`directUses?` and `reachableActions?` now recognize every recorded realization,
including off-site keys with no navigation edges. An isolated recorded key
returns `some #[]`. Use `file.findNodeRow?` to check whether the site includes
a page for the label. See [Realization records and node queries](reference/cli-query.md#realization-records-and-node-queries).

`BlockData` and `BlockRender.RenderedContent` carry only the assessment and
completion counts used by the heading. Drop the `realizations` argument
to `PreviewManifest.Entry.blockData`.

The default `vbp query realizations <label>` response omits document text.
Pass `--full` to read it. In a generated manifest, follow each selected
document's `digest` into `realizationDocuments`. Keep selections in authored
order even when they share a digest. A null digest denotes content rendered
separately. Existing saved sites need regeneration.

Rebuild the site and update Lean clients. For authored relations use
`TranslationKey.authored project name`. For named checks use
`RequirementKey.named subject name`. Generated identities are
`TranslationKey.policy obligation` and
`RequirementKey.policyReview owner criterion reviewer`. You can reference these
keys from evidence, selections and prerequisites. Only policy expansion can
define them. A name beginning with `blueprint.policy` has no special meaning.

Match `.reviewCorrespondence requirement` and read
`requirement.subject.translation?` for its owner. Consumers of generated sites
should follow the [CLI key contract](reference/completeness-and-realizations.md#keyed-source-and-realization-data) and replace any joins
on names with joins on the typed keys. In compact `frontier` output, read
`relations[].key` for every relation. In place of the separate `project`
field use `key.authored.project` or `key.policy.obligation.target.origin`
(`TranslationKey.project` in Lean). A retired policy check now reports
the source node in `node` and the relation kind in `subject`.

Preserve existing v6 review fingerprints.
Changing the content covered by the review still requires reassessment.

## Dependency panels in manifest schema 41

Rebuild with `lake exe vbp build` and deploy the generated files together.
The CLI selectors `uses`, `used-by`, `group`, `node` and `node-compact` keep
their response shapes. Direct readers of the old manifest should switch
to these queries or [the Lean panel API](reference/manifest-and-render.md#reading-dependencies-and-groups).

- Bind `let index := file.index` once. Change `plan.run file` to `plan.run index`
  and use `index.ownerValues` and `index.tagValues` for the catalog.
- Replace `entry.uses` and `entry.usedBy` with the corresponding fields of
  `index.panels entry.label`. This also works for a bodyless row.
- Read the full member list through `Index.findGroup?`. Replace
  `file.groupForEntry? entry` with `(index.panels entry.label).siblings? entry.label`.
- `Informal.Relation.GroupMetadata` is shared by the site catalog and the
  graph model. It replaces `Informal.Graph.GroupMetadata`. Finalized graph
  data still has its own child list and stays at schema 12.

## Code previews and source ranges in manifest schema 42

A code-only preview can mix inline Lean and external declarations. An
`inlineCode` row locates highlighted blocks in the body store. The popup
loads all rows in panel order and reports a failure for the whole group
if a required record is unavailable. Grafts and Slides now read those same
chunks. Use `Graft.RenderContext.ofDataDirectory` on disk or `ofFiles` in
memory. The HTML cache no longer stores typed panel fragments or overrides.
Every remaining `HtmlCache.Entry` requires `html : String`.
For a group, read `leanCodePreviewKeys` in order and use each panel's
`declPopupItems` row unless `panelOverrides` supplies a replacement.

A snippet row's optional badge carries the status of this occurrence. Native
HTML, Cast and the widget derive the mark, style and tooltip in Lean. The
declaration's proof evidence and source link stay on the occurrence. Regenerate
the site with `lake exe vbp build` and deploy its HTML and data together.

External declaration ranges and name selections now use Lean's `Lsp.Range`.
Lines and UTF-16 character offsets are zero-based. A declaration preview
keeps its full span in `sourceLocation` and omits an identical nested range.
A block's own location and the declarations it cites remain independent.
Source link templates keep one-based line numbers. Column placeholders
now count UTF-16 code units, which changes offsets after characters outside
the basic multilingual plane.

## Group titles in manifest schema 43

Rebuild with `lake exe vbp build`. Manifest entries and bodyless node rows no
longer store `parentTitle`; the group's title lives only in `file.groups`.
`vbp query` still reports `parentTitle`, read from the catalog.

- Replace `entry.parentTitle` or `node.parentTitle` with
  `index.parentTitle? node`. It reads the group catalog without building
  the dependency panels.
- Replace `node.matchesText query` with `index.nodeMatchesText node query`,
  which also searches the group title.
