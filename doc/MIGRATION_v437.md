# Migrating from v4.36 to v4.37 (Realizations)

This guide covers upgrading an existing Verso Blueprint project from `v4.36.0`
to the `v4.37.0` release line (Lean `v4.37.1`, validation binding
**`vbp-binding-sha256-v6`**).

## 1. Preflight on `v4.36.0` and Safe Rollback

Before bumping pins, build on the latest `v4.36.0` revision and capture
baseline query snapshots into a separate output directory:

```bash
# Baseline on v4.36.0
lake exe vbp build --output _out/site-v436
lake exe vbp check --site _out/site-v436
lake exe vbp query work-queue --site _out/site-v436 > _out/work-queue-v436.json
lake exe vbp query status <label> --site _out/site-v436 > _out/status-v436.json
```

`v4.36.0` emits default-on `[v4.37 migration]` warnings for missing
`verso.blueprint.project`, statement-only `proofUses`, `@[inherit_doc]` on
`@[blueprint]`, missing attached declarations, unknown dependency labels, and
prose-only prerequisites (silence temporarily under `-DwarningAsError=true`
with `set_option verso.blueprint.warnRealizationMigration false`).

After switching `lean-toolchain` to `leanprover/lean4:v4.37.1` and updating
Lake dependencies together (including any direct overrides of `lean_vir` and
`verso-cast` to match `verso-blueprint`'s `lakefile.lean`), build into a fresh
output folder and compare:

```bash
lake exe vbp build --output _out/site-v437
lake exe vbp query work-queue --site _out/site-v437 > _out/work-queue-v437.json
lake exe vbp query status <label> --site _out/site-v437 > _out/status-v437.json
```

Always deploy the whole regenerated site together, with everything under
`-verso-data/`: the manifest, the HTML cache, the VIR runtime, `bodies/`,
`snippets/` and `documents/`. Without `documents/`, pages and compact queries
still work, but `vbp query realizations --full` fails. To
roll back, restore the previous `lean-toolchain`, `lakefile.lean`, and
`lake-manifest.json` and redeploy `_out/site-v436`.

## 2. Required Project & CLI Changes

### A. Configure `verso.blueprint.project`

Every module registering Blueprint sources requires a canonical logical project
name (fatal in `v4.37`). Set the project once in `lakefile.lean` (as
in [project_template/lakefile.lean](../project_template/lakefile.lean)):

```lean
package MyBlueprint where
  leanOptions := #[
    ⟨`experimental.module, true⟩,
    ⟨`weak.verso.blueprint.project, "MyBlueprint"⟩
  ]
```

Remove the JSON option `verso.blueprint.policies`. Lean silently ignores
unrecognized `weak` options. `vbp build` rejects the retired option in the
selected site library's Lake settings.

| Previous setting | New configuration |
| --- | --- |
| Standard Verso-to-Lean JSON | Delete the option. The standard rule is on by default. |
| `"[]"` | Add ``⟨`weak.verso.blueprint.standardPolicy, false⟩`` to `leanOptions`. |
| Custom rules | [Stage them in Lean](guides/lean-integration.md#translation-policies). Disable the standard rule if the custom rules replace it. |

**Check imported rules.** Previously, with no JSON option, importing a rule
could suppress the project's default. Now both apply, so projects with a
narrower rule may see additional requests. Setting `standardPolicy` to `false`
keeps all authored rules. Per-node `policyOptOuts` still apply.

### B. Remove `lake exe vbp check` from Scripts and CI

`lake exe vbp check` has been **removed**. Generation now builds and validates
all preview references, typed bodies, and chunk locators atomically before
writing, and replaces output directories whole. A passing `lake exe vbp build`
is the check; remove `vbp check` invocations from scripts and CI workflows.

<a id="generated-output-directories"></a>
### C. Generated Output Directories

Each generated format directory (`html-multi/`, `html-single/`, `tex/`, `pdf/`,
or a Slides deck directory) now contains a `.vbp-generated.json` marker listing
generated paths.

- On the first rebuild after upgrading, target a new output path (e.g.
  `--output _out/site-new`) or move existing format folders aside; the
  generator refuses to replace even an empty directory lacking a valid marker.
  You can remove obsolete `.vbp-owned-html-routes.json` receipts and old
  `tex-cache/` directories under `_out/`.
- Keep custom files out of generated directories: rebuilds remove added files
  (warning on stderr) and overwrite listed files silently. Pass custom assets
  via `extraFilesHtml` / `extraFilesTeX` in the renderer config or copy them
  during deployment.
- Keep the output path inside a subdirectory of a writable volume (not a volume
  root) so staging and destination share a filesystem.

### D. Generate Each HTML Layout in One Invocation

`--delay-html-single` / `--resume-html-single` and `--delay-html-multi` /
`--resume-html-multi` are removed, along with `Informal.HtmlDocument.save` and
`load`. Replace delayed/resumed direct-generator calls with `--with-html-single`
and `--with-html-multi` (multi-page is enabled by default; pass
`--with-html-single --without-html-multi` for single-page only). In Lean,
`emitHtmlSingle` and `emitHtmlMulti` accept only `.immediately` or `.no`, and
`parseRenderConfigOptions` returns `Except String RenderConfig` (invalid flags
or unknown `--external-markup-render` values exit with code 2 before reading a
Rosetta bundle).

### E. Retire `*Main.lean` Generators (Default `<Lib>/Blueprint.lean` or Optional `<Lib>/Site.lean`)

`blueprint_render_model%`, `RenderModel.fromJsonString!`, `BlueprintDocument`,
and top-level `*Main.lean` generator discovery have been replaced by
`#blueprint_build` and library-based discovery:

1. **Standard projects (no `Site.lean` needed):** if your library `MyBlueprint`
   exposes its Verso Manual document at `MyBlueprint/Blueprint.lean`
   (`#doc (Manual) ...`) and uses the default multi-page site settings, simply
   delete the old `*Main.lean` file (and any generator-only `lean_exe` entry)
   and run `lake exe vbp build`. `vbp build` discovers `MyBlueprint.Blueprint`
   automatically and builds it with `Informal.buildSite`.
   - If the repository also keeps a harmless standalone Lean script importing
     `VersoBlueprint.PreviewManifest` (which triggers the legacy-Main safety
     check when no `<Lib>/Site.lean` is present), pass
     `lake exe vbp build --site MyBlueprint` to select `MyBlueprint.Blueprint`
     explicitly.
2. **Custom projects (optional `<Lib>/Site.lean`):** if your project customizes
   `RenderConfig` (depth, TOC, single-page, TeX), adds assets or
   `BlueprintExtraStep` hooks, or uses a root document outside
   `<Lib>/Blueprint.lean`, replace `<Lib>Main.lean` with a library module
   `<Lib>/Site.lean` importing `VersoBlueprint.Site` and exporting
   `def <Lib>.site : Informal.SiteBuild`:
   ```lean
   module
   public import VersoBlueprint.Site
   public import MyBlueprint.Blueprint

   public section

   def MyBlueprint.site : Informal.SiteBuild := fun capture args =>
     Informal.buildSite capture (%doc MyBlueprint.Blueprint) args
   end
   ```
   - Replace `blueprintMain` / `Informal.PreviewManifest.blueprintMainWithPreviewData`
     calls with `Informal.buildSite` (imported from `VersoBlueprint.Site`) and
     pass `capture : Informal.BlueprintCapture` as the required first argument
     (replacing the former `(model := ...)` keyword argument).
   - `import VersoBlueprint` now re-exports authoring (`VersoBlueprint.Authoring`)
     and the Infoview widget (`VersoBlueprint.Widget`) only; it no longer
     exports `VersoBlueprint.Site`, `VersoBlueprint.SiteBuild`,
     `VersoBlueprint.PreviewManifest`, `VersoBlueprint.GraphApi`,
     `VersoBlueprint.Rosetta`, `VersoBlueprint.Resolve`, or
     `VersoBlueprint.TraversalIndex`. Import `VersoBlueprint.Authoring` in
     widget-free chapters or tooling, `VersoBlueprint.Site` in custom
     `<Lib>/Site.lean` modules, `VersoBlueprint.SiteBuild` for `#blueprint_build`,
     `VersoBlueprint.PreviewManifest.Index` (or `Data`) for lightweight manifest
     readers, and `VersoBlueprint.Graft.Render` for custom graft rendering
     helpers.
   - If Lake lists individual module roots, include `<Lib>.Site` in its owning
     library. It can be a different library from the one that owns the document.
     Ensure exactly one library owns the hook. Put shared Blueprint options
     in the package's `leanOptions` or repeat them on the hook library, whose
     settings drive capture. Discovery checks for an unowned `Site.lean` under
     both the library name and the document prefix before choosing a default.
     An unowned hook or a missing or mistyped `<Lib>.site` stops the build.
3. Remove the old `*Main.lean` file (and any generator-only `lean_exe` entry).
   Projects with multiple `<Lib>.Site` modules (or multiple default
   `<Lib>.Blueprint` libraries) select one via `lake exe vbp build --site <Lib>`
   (or `--site <Module>:<decl>`). One custom `<Lib>.Site` wins automatically
   over default `<Other>.Blueprint` candidates in other libraries.
4. Move **every** `set_option` from the old `*Main.lean` that affects capture
   (not only `maxHeartbeats` — also `verso.blueprint.project`,
   `verso.blueprint.standardPolicy`, `maxRecDepth`, trace options, etc.) into the site
   library's `leanOptions` in `lakefile.lean` / `lakefile.toml`. Whole-project
   native assessment runs during `#blueprint_build` capture under the site
   library's `leanOptions`; rendering runs outside term elaboration and is not
   bounded by `maxHeartbeats`. Note that a limit placed in the library's
   `leanOptions` applies to every chapter in that library (triggering a one-time
   rebuild of those chapters when changed), and that library `moreLeanArgs` /
   `weakLeanArgs` do **not** reach the site build (only `leanOptions` are
   forwarded into `ModuleSetup.options`).
5. `lake exe vbp build` (via `#blueprint_build`) now exits with code `1`
   whenever a site returns any nonzero exit code (reporting the site's exit code
   in the diagnostic) or throws an exception.

### F. Add `textRoot` for Text Source Spans

Any `:::source_document` referenced by a span with a `text := some { path, startLine, endLine }`
range must declare a project-relative `textRoot` (no `..` escapes); the build
checks that each referenced file exists under `textRoot` and the line range is
in bounds.

### G. Adopting Lean's `module` System (Optional)

Existing non-module Blueprint projects continue to work without adding `module`.
Projects that opt into Lean's `module` system (`⟨`experimental.module, true⟩`)
can migrate **every** file — formalization modules, chapters, the book root, and
any optional `<Lib>/Site.lean` — to `module`. `lake exe vbp build` runs `#blueprint_build`
from a disposable non-module wrapper so whole-project capture inspects imported
proof bodies, docstrings, and declaration ranges without requiring any
non-module file in your repository:

- External declaration popups retain full signatures, docstrings, and hover
  docstrings at capture time.
- Inside a `module` chapter, labelled Lean blocks (```` ```lean "label" ````),
  plain Verso `lean` blocks, and `{lean}`/`{name}` roles retain type hovers,
  but do **not** show docstrings of imported names on hover (and tactic
  keywords such as `simp` and `sorry` lose their hover completely because their
  hover was only a docstring) until full module-system server hover support
  lands (the starter `project_template` has four such labelled blocks).

### H. Strict `(lean := "...")` Resolution by Default

`verso.blueprint.externalCode.strictResolve` now defaults to `true`, so
unresolved or ambiguous external Lean names in `(lean := "...")` fail chapter
elaboration instead of emitting a warning and keeping an unverified parsed name.
Fix misspelled or renamed declarations in your chapters, or set
`set_option verso.blueprint.externalCode.strictResolve false` locally where a
chapter intentionally references a planned or forward-declared Lean name. Even in permissive mode, an empty
or malformed name rejects the entire list. Remove empty entries and omit the
argument if the node has no Lean declarations.

## 3. Dependency Axes, Diagnostics, and `vbp query` Changes

### Dependency Axes (`uses` vs `:::proof` vs `bpref`)

Dependencies now select concrete target contracts rather than drawing untyped
edges:

| Authoring form | When to use it | Selected contract on target |
| --- | --- | --- |
| Statement `(uses := ...)` / `{uses ...}` | Fact needed to state the declaration | Theorem statement, `def ... : Prop` statement, or data `def` implementation |
| Proof `:::proof (uses := ...)` / `proofUses` | Fact used only inside a proof or data `def` body | Theorem proof, `def ... : Prop` statement, data `def` implementation, or proof-valued `def` |
| `{bpref "label"}[...]` | Expository cross-reference | Display link only (no completion edge) |

Proposition definitions (`def P : Prop`) and `Prop` axioms have only a
statement role and cannot own `proofUses` or proof-block `(lean := ...)`.
Move proof-only prerequisites from statement blocks onto `:::proof` blocks.

With `autoDeps`, rebuild the site to recompute prerequisites for each Lean
declaration. Explicit dependencies still apply across the declared group.
A saved review that includes changed prerequisites can become stale even
when the proof text is unchanged. Check the new selection before renewing
that review. A review of the unchanged proof alone stays current.

### Common Migration Diagnostics

- **`missing-node`:** fix typos or references pointing at `:::group` containers.
- **`missing-realization` / `planned-realization` / `unavailable-native-contract`:**
  a Lean-backed node depending on a prose-only node remains incomplete until
  formalized (or changed to `{bpref}` if expository).
- **Declared tags (`:::tag`):** tags referenced via `(tags := ...)` on nodes
  (or added via `Environment.contribute`) must now be declared first with
  `:::tag "<id>"` (with an optional plain-text description body shown on tag
  chip hover). Tag IDs are trimmed and lowercased, cannot be empty or contain
  commas, and follow the same single-declaration rule as `:::author`: sibling
  chapters sharing tags should import one shared declarations module (see
  `project_template/ProjectTemplate/Declarations.lean`). `vbp query tags` now
  lists all declared project tags from the manifest, including declared tags
  with zero entries.
- **Adopted docstrings (`leanDocstring`):** tracks a declaration's own direct
  compiled docstring under format `docstring` or `versodocstring` (not
  `@[inherit_doc]`) in the attaching module's logical `verso.blueprint.project`.
  A label cannot hold both an own `@[blueprint]` docstring and an adopted
  foreign docstring of the same format in the same project.

### Work-Queue, Status, and CLI Selector Changes

- **`labels --state` removed:** choose the axis explicitly — use
  `labels --completion` (`complete`, `incomplete`, `unassessed`, `uncaptured`),
  `validation.completionState`, and `stats.byCompletionState` for requested
  work, or `labels --native-state`, `validation.nativeState`, and
  `stats.byNativeState` for Lean checks. Diagnostic fields `sourceState` /
  `targetState` are now `sourceNativeState` / `targetNativeState`.
- **Work queue and stats (`vbp query work-queue`, `vbp query stats`):**
  `work-queue` is now a unified ready-action queue covering both ready native
  (`finish-native`, carrying each exact `requirement` key, `realization`, and
  `stage`) and ready prose (`create-target`, carrying each exact `target`)
  obligations by default, emitting one row per entry with an `actions` array
  and accepting `--action <finish-native|create-target>` alongside the shared
  node filter options (`--completion`, `--native-state`, `--owner`, `--group`,
  `--tag`, `--exclude-tag`, `--kind`, resolving `--owner` / `--group` by
  canonical ID first and unique alias only). Blocked nodes and missing external
  declarations are omitted (surfaced in `vbp query diagnostics`). `stats.ready`
  reports `{ nodes, finishNative, createTarget }` (with `nodes` matching the
  unfiltered `work-queue` length), and `stats.byTag`, `stats.byOwner` (keyed by
  canonical owner ID), and `stats.byKind` each map to uniform progress counts
  `{ total, complete, incomplete, unassessed, uncaptured, ready }`.
- **Status (`vbp query status <label>`):** read `validation.standing`
  (`statement`, `implementation`, `proof` nullable roles) and
  `validation.axiomLike`. Use `vbp query realizations <label>` (add `--full`
  for document text), `why-not-complete <label>`, and `frontier <label>`
  (`nextActions[*].kind`: `create-target`, `finish-native`,
  `review-correspondence`; typed `nextActions[*].action` payloads;
  `cycles[*].requirements` and `cycles[*].realizations`).

## 4. Lean API, Review Bindings, and Custom Styling Changes

### Validation Bindings (`vbp-binding-sha256-v6`)

All earlier review bindings (`v3`–`v5`) are stale — rebuild and reassess saved
reviews under `vbp-binding-sha256-v6`. Realization keys are 4-tuples
`(node, origin, format, role)` with `Realization.body : RealizationBody`
(`.planned` or `.materialized`), closed `TranslationKind` (`.correspondence`,
`.proves`, `.formalization`, `.informalization`), `EndpointRole.semantic` /
`.context`, and typed `TranslationKey` (`.authored` / `.policy`) and
`RequirementKey` (`.named` / `.policyReview`).

### Key Lean API Replacements

| Former API | Current `v4.37` Replacement |
| --- | --- |
| `Capture.capture` / `Capture.evaluate` | `Informal.Realizations.Assessment.run` / `Assessment.evaluate` (`VersoBlueprint.Realizations.Assessment`) |
| `Capture.Raw.ofState` with `optionPolicies` | `Capture.Raw.ofState` (resolved state only) + `Elaboration.evaluate facts policies` |
| `Informal.Graph.capturedUses` + `mergeByLabel` | `snapshot.defaultGraphUses label axis` / `snapshot.defaultVisibleUses label` |
| `GraphBlockData.graphModel` / `GraphNode` + `graphToDot` | `GraphBlockData.selection` (subset of project graph) / `GraphModel.toDotWith` |
| `Commands.MetadataEntryItem` and the `Commands.Summary` lists `linkedPrs`, `missingOwners`, `missingEffort` and `untaggedEntries` | Put each selected label in `definitionIndex` or `theoremLikeIndex` as a `Commands.IndexItem`. The [summary renderer](reference/manifest-and-render.md#graph-and-summary-selection) reads metadata from the captured nodes. |
| `Informal.Graph.GroupMetadata` | `Informal.Relation.GroupMetadata` |
| `PreviewManifest.readFileWithoutGraphs` / `manifest.graphs` | `PreviewManifest.readFile` + `File.toGraphModel` (`Files.graphs` during generation) |
| `Vbp.readManifestForQuery` | `Vbp.readManifestForSite` |
| Browser `resolveSourceMetadata` and `loadSourceDocument`, VIR `Manifest.inspectSource` | Use the generated source chip for display. For native queries, follow the entry's `sources` with `PreviewManifest.File.sourceDocument?`. |
| `PreviewManifest.collectNodeRows` | `File.nodes` + `File.findPrimaryQueryableEntry?` |
| `row.realizations` / `entry.uses` / `entry.usedBy` / `file.groupForEntry?` / `plan.run file` | Bind `let index := file.index` and `file.realizationIndex`: `file.realizationIndex.node row.label`, `index.panels entry.label`, `(index.panels entry.label).siblings? entry.label`, `index.findGroup?`, `index.ownerValues`, `index.tagValues`, `plan.run index loadDocuments` (or `plan.runOnSite site`) |
| `file.realizationDocumentIndex` / `realizationDocuments[*].text` | `Informal.RealizationDocuments.readTexts dataDir entries`; `realizationDocuments` is now the directory of `-verso-data/documents/` (locator and `byteCount` per digest). Copy `documents/` with the rest of `-verso-data/`. |
| `realizations.documents[*].digest = null` for Verso prose | Only Lean source has a null digest. Verso prose, including authored alternatives, now has a digest and text. |
| Link name as identity (`requirement.ref.subject`) | The link's `address` (12 hex digits of its typed key's SHA-256). Its display name is in `ref.link`. Generation rejects a site where two links share an address. |
| Link names in `checkedThrough` and `through`; `name` in `why-not-complete` explanations | Link addresses, to look up in the node's `links`; `subject`, a realization's slug or a link's address, with a link's display name in `link` |
| `VersoBlueprint.DeclSnippet.contentRevisionHex` / `PreviewBody.PackedChunk` | `VersoBlueprint.contentRevisionHex` / `VersoBlueprint.PackedChunk` |
| `entry.parentTitle` / `node.parentTitle` / `node.matchesText` | `index.parentTitle? node` / `index.nodeMatchesText resolved query`. Get `resolved` from `index.resolveNode? row`. |
| `index.canonicalHref? row` | `(index.nodeMetadata? row).bind (·.href)`. For both title and destination, read `resolved.node`. |
| `HtmlCache.File.findHtml?` / `LeanCodePreview.renderWithState` | `Graft.RenderContext.ofDataDirectory` or `ofFiles`, then `bodyHtml?` and `codeHtmlEntries` |
| `PreviewArtifactIndex.hasCacheKey` / `ofPersistedFiles` | `PreviewArtifactIndex.resolves` / `PreviewArtifactIndex.ofArtifacts manifest htmlCache` |
| `ExternalDeclRenderedHtml` / `EmittedDeclChunk.locate?` | `Informal.DeclSnippet.renderDeclSnippetHtmlWithHovers` / `DeclSnippet.Lookup.ofChunks` + `lookup.resolve?` |
| `snapshot.frontier` (for completion) / `snapshot.policyOwners.contains` | `snapshot.completionWithFrontier` / `(snapshot.policyFor? key).isSome` |
| `PreviewManifest.Entry.blockData` `realizations` arg | Dropped (`BlockData` carries only heading assessment & completion counts) |
| `toJson manifest` and direct JSON reads of requirement references | Use `PreviewManifest.File.encode` and rebuild for the current schema. The [manifest reader](reference/manifest-and-render.md) resolves prerequisite and selected-use indices against the complete requirement table. Lean queries and CLI clients keep using full keys. |
| Review bindings only computable in Lean (`Registry.bindingFor`) | Manifest schema 45 adds `Frontier.RequirementRow.binding?` (for `.review` contracts with available content only). `vbp query outstanding` and `why-not-complete` expose `reviewBindings` (including local `codes`) on open `correspondence`, `translation`, and `realization` items, and `vbp query frontier` exposes `binding` on `review-correspondence` actions so reviewers can paste literal bindings into `ReviewJudgment` + `ReviewSelection`. |

See [API.md](API.md#reference-guide-map) for current signatures and detailed
reference guides.

### Custom preview extensions

Rebuild compiled chapters to populate `BlockOccurrence.bodySource`. Lean callers
of `Informal.Environment.withDirective` now receive the optional authored prose
selection as the third component of a successful result. When registering
previews directly, pass the occurrence's `bodySource` as the final argument to
`Informal.registerBlockPreviewData`. Use `none` for synthetic placements.
Read `PreviewCache.Entry.isAuthoredStatement` as before and remove assignments
to it. The predicate now follows the occurrence role and the presence of blocks.
The generated site format is unchanged.

### Custom grafts

`Graft.RenderContext.codeHtmlEntries` now returns an `Except` inside `IO`.
Handle the error to show a diagnostic for an incomplete code-only group, or
use `let panels ← IO.ofExcept (← ctx.codeHtmlEntries facet)` to fail the build.
Prose entries still return their available panels. Replace
`index.codeEntryCount entry` with `(index.codeEntries entry).size` for the
count before display-level deduplication.

### Browser Runtime, Ranges, and Custom Stylesheets

- **Removed standalone JS modules:** `-verso-data/api/data.mjs` and
  `-verso-data/api/preview.mjs` are gone; pages and Slides ship a private
  Lean/VIR runtime (`VersoBlueprintVir/PageUi/Surface.lean`, see [VIR.md](VIR.md)).
  Typed prose bodies and standard declaration/inline-code rows read
  `-verso-data/snippets/` and `-verso-data/bodies/` and never fall back to the
  HTML cache (prose with extensions outside the Cast subset, such as margin
  notes and Lean code that links into the site, intentionally keeps rendered fragments in `blueprint-html-cache.json`).
- **External declarations and ranges.** Rebuild the site for manifest schema 48.
  Read the selected declaration's kind and ranges under `externalDecls[].binding`.
  Unresolved requests omit `binding`. External declaration ranges use zero-based
  `Lsp.Range` with UTF-16 column units. Source-link templates keep 1-based line numbers.
- **Updated CSS hooks:** declaration rows use `.bp_external_decl_end`,
  `.bp_external_decl_header_status`, `.bp_code_status_symbol`,
  `.bp_code_origin`, `.bp_inline_code_end`, and `.bp_inline_code_body` (old
  `bp_external_decl_kicker*`, `bp_external_decl_kind`, `bp_external_decl_source*`,
  `bp_preview_panel_label`, `bp_preview_panel_footer`, and `bp_code_summary_go`
  classes are removed). `Informal.StatusKeyEntry` defines the marks.
  `Informal.statusKeyHtml` displays them in `Informal.statusKey` order.
