# Building, CLI, PDF Output, and Blueprint Options

Back to [Blueprint Manual](../MANUAL.md) · [Documentation Index](../README.md).

## The Site Module

Standard Blueprint projects that expose a Verso Manual document at
`<Lib>/Blueprint.lean` (`#doc (Manual) ...`) need **no** `Site.lean`: `lake exe vbp build`
discovers `<Lib>.Blueprint` directly and builds it with `Informal.buildSite`.

When a project customizes layout (`RenderConfig`), adds assets or
`BlueprintExtraStep` hooks, or uses a root document outside `<Lib>/Blueprint.lean`,
add an optional library module `<Lib>/Site.lean` exporting
`def <Lib>.site : Informal.SiteBuild` (`Informal.BlueprintCapture → List String → IO UInt32`).

For example, this site writes TeX sources alongside the HTML without compiling a PDF.

```lean
module

public import VersoBlueprint.Site
public import MyBlueprint.Blueprint

public section

def MyBlueprint.site : Informal.SiteBuild := fun capture args =>
  Informal.buildSite capture (%doc MyBlueprint.Blueprint) args
    (config := { emitTeX := true })

end
```

`Informal.buildSite` applies the Blueprint renderer, frontend assets, previews
and public cross-references to the captured project. Forward `capture` to
preserve Lake's source selection. If your hook changes the model, pass
`{ capture with model := updatedModel }` so prose previews keep their links.

The document and its custom site can belong to different Lean libraries in the
root package. Make sure exactly one library owns `MyBlueprint.Site`. For example,
if `Hooks` lists `MyBlueprint.Site` in its Lake `roots`, give the document library
the exact root `MyBlueprint.Blueprint` instead of the entire `MyBlueprint` namespace.

Capture uses the `leanOptions` of the library that owns the hook. Settings on
the document library alone do not carry over. Set shared Blueprint options
package-wide or repeat them on the hook library.

When choosing a default, discovery checks for `Site.lean` under the library
names and module prefixes it searched in the root package's source directories.
If a candidate exists but no library owns it, register it in Lake or rename it.
Run `lake exe vbp discover` to check the selected module and declaration.

For normal local and CI usage, prefer the project helper:

```bash
lake exe vbp build [--site <name>] [--output <dir>] [--pdf] [--verbose] [--serve] [--port <n>] [--rosetta-bundle <file>]
lake exe vbp serve [--site <dir>] [--port <n>]
lake exe vbp discover
lake exe vbp query [--site <dir>] <selector>
```

- `vbp discover` inspects how `vbp` locates the project site module and chapters
  without running a build.
- `vbp build --site <name>` selects a site when a package exposes multiple
  `<Lib>.Site` modules, multiple default `<Lib>.Blueprint` libraries, or
  alternate site declarations (`<Lib>` or `<Module>:<decl>`). Passing
  `--site <Lib>` uses `<Lib>.Site` if present and otherwise deliberately builds
  `<Lib>.Blueprint` (even if a harmless script in the repo imports
  `VersoBlueprint.PreviewManifest`).
- `vbp build --rosetta-bundle <file>` attaches offline Rosetta foreign-code
  analysis and automatically forwards `--rosetta-source-dir` and
  `--rosetta-package-target` from Lake metadata. When invoking
  `#blueprint_build` directly in a standalone non-module wrapper, pass
  `--rosetta-bundle <file>` alongside optional companion flags
  `--rosetta-source-dir`, `--rosetta-package-src-dir`, or
  `--rosetta-package-target <json>` (those companion flags require
  `--rosetta-bundle`), and pass `--external-markup-render markdown|source|none`
  to control source-backed external-markup rendering.
- Use `build --output <dir>` to choose a destination and `query --site <dir>`
  (or `serve --site <dir>`) to read one. Paths must be nonempty; prefix a path
  beginning with `-` with `./`. Argument errors exit with code 2 before loading
  the project or generated data.

`build` discovers `<Lib>.Site` / `<Lib>.site` or defaults to `<Lib>.Blueprint`
when no custom site or legacy Main file exists. Lake builds the imports and
prepares a disposable wrapper for `#blueprint_build`. The wrapper inherits
the selected module's package identity and library `leanOptions`.

The site builds in a fresh temporary directory. `vbp` publishes the result
only after the site exits successfully. A failed rebuild leaves the last
successful site available, including when a project check fails after
rendering. Only requested formats change. The site stages output in the
nearest existing parent directory and uses renames to publish it. That
directory must be writable and on the same filesystem as the destination,
with enough space for both copies. For a mounted volume, choose a
subdirectory of the volume as the output path.

The wrapper lives in a temporary directory. The project's ignore rules
still govern published output. If rollback
fails, use the recovery path in the error message to find the backup. Git may
hide it if an ancestor directory is ignored.

Use `vbp serve` to preview a site across rebuilds. A server started with its
working directory inside a replaced HTML directory may need restarting.

Site builders and post-render steps should write relative to the supplied output
directory. Its absolute path is temporary. Use relative links in published files.
An explicit word-count path or another write outside that directory is a
separate side effect.

The site renders each requested HTML layout in one invocation. To produce
both layouts, pass `--with-html-single --with-html-multi` to
`Informal.buildSite`. For single-page output alone use
`--with-html-single --without-html-multi`. To share a finished build, copy the
complete site directory.

Use `lake exe vbp build` for all normal builds so capture inherits the site
library's `leanOptions` and writes inside `vbp`'s output lock and transaction.
If you invoke `#blueprint_build` directly in a standalone non-module file with
`lake lean` for low-level debugging, note that `lake lean` applies only package
options (not library `leanOptions`), bypasses `vbp`'s output transaction, and
refuses to run inside the Lean language server (do not open a `#blueprint_build`
file in the editor expecting it to build).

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
follow the [one-time migration](../MIGRATION_v437.md#generated-output-directories).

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
`texlive-latex-extra`, `texlive-fonts-recommended`, `texlive-fonts-extra`,
and `texlive-plain-generic`. With `lake exe vbp build`,
`--pdf` implies TeX generation automatically; if you need TeX output under
`_out/site/tex/` without compiling a PDF, pass `"--with-tex"` (or set
`config := { emitTeX := true }`) in your `<Lib>/Site.lean` call to
`Informal.buildSite` (`vbp build` itself does not accept `--with-tex`).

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
| Attached foreign code (`rust`, `rocq`, `c`, `isabelle`, `foreign`) | Styled and foldable foreign code panels (with optional Rosetta semantic tokens, hovers, links, and diagnostics) | Static only | Static verbatim code block |
| External Markdown or TeX markup attachments | Stored in the manifest; headers show attachment badges; bodyless Markdown-backed nodes can render source-backed HTML cache fragments | Partial | Explicit external-markup blocks render only when shown with `(display := summary)` or `(display := source)`; source-backed HTML cache bodies are not converted into PDF bodies |
| Source provenance and source-PDF spans | Source chips, document ids and text/PDF spans | Not in PDF | Not shown as source chips or page overlays in the PDF |
| Dependency graph and progress summary pages | Interactive graph and summary views with runtime controls and previews | Notice only | Static notice pointing readers to the HTML output |
| Grafted Blueprint nodes, including `{includeBlueprintModule}` and attribute-owned `{blueprint_node}` placements | Rendered from current traversal preview data and emitted to the preview manifest and HTML cache | Partial | Inserted graft nodes render as a static notice |
| Browser preview runtime, relation panels, and interactive controls | Supported in generated HTML | Not in PDF | Not available in PDF |
| Private preview data and browser runtime | Emitted for pages and slides | Not in PDF | Not embedded in `main.pdf`; still emitted alongside HTML unless those outputs are disabled |
| Slides and other generator-side consumers | Supported through their own HTML/data render paths | Not in PDF | Not part of the `--pdf` output path |

## Metadata Export and Preview Data

Use `lake exe vbp query` to inspect the built site (the site writes a private
manifest and rendered fragments for previews, grafts, and slides under
`-verso-data/`). Regenerate them together when changing VBP revisions. See
[Generated Data Files](../reference/manifest-and-render.md#generated-data-files)
for implementation details.

To inspect the schema, run this in a separate Lean file in your project.

```lean
import VersoBlueprint.PreviewManifest
#eval IO.println Informal.PreviewManifest.schemaString
```

Use `Informal.PreviewManifest.schemaJson` for the parsed value. Keep inspection
separate from `Site.lean`. A site function that only prints a schema or a dump
can return success without writing a site.

## Blueprint Options

Set Blueprint options with ordinary Lean `set_option` commands in the module
that elaborates the Blueprint chapter or document:

```lean
set_option verso.blueprint.numbering "global"
set_option verso.blueprint.subNumberingPrefix "full"
set_option verso.blueprint.subNumberingCounter "prefix"
set_option verso.blueprint.foldProofBlocks true
set_option verso.blueprint.foldCodeBlocks false
```

Current options (all 24 registered `verso.blueprint.*` options; string-valued
options must be quoted in `set_option`):

- `verso.blueprint.project` (`String`, default `""`)
  - canonical logical project name recorded on authored and compiled Blueprint
    sources (normally set package-wide via `weak.verso.blueprint.project` in
    `lakefile.lean`)
- `verso.blueprint.standardPolicy` (`Bool`, default `true`)
  - Adds the project's standard Verso-to-Lean rule. Set it to `false` to use
    only authored rules, including imports. See
    [Translation policies](lean-integration.md#translation-policies).
- `verso.blueprint.autoDeps` (`Bool`, default `false`)
  - enables automatic dependency inference to associated Lean declarations for
    tagged declarations, inline Lean blocks, and `(lean := ...)` statements in
    scope (local `(autoDeps := false)` overrides)
- `verso.blueprint.autoDeps.expandUntagged` (`Bool`, default `true`)
  - expands `autoDeps` transitively through unassociated Lean helper
    declarations; set to `false` for direct references only
- `verso.blueprint.externalMarkup.display` (`String`, default `"hidden"`)
  - default inline display mode for labeled `tex`/`md` external-markup blocks
    (`"hidden"`, `"summary"`, or `"source"`)
- `verso.blueprint.numbering` (`String`, default `"sub"`)
  - `"sub"`: prefixed numbering such as `Theorem 1.3.2`; the prefix and counter
    are controlled by the sub-numbering options below
  - `"global"`: document-order numbering such as `Theorem 27`
  - `"local"`: unprefixed local numbering without a chapter prefix
- `verso.blueprint.subNumberingPrefix` (`String`, default `"full"`)
  - `"full"`: use the full numbered section path, such as `1.3`
  - `"first"`: use only the first numbered ancestor, such as `1`
- `verso.blueprint.subNumberingCounter` (`String`, default `"prefix"`)
  - `"prefix"`: reset the block counter for each rendered prefix, such as
    `Theorem 1.3.2`
  - `"document"`: use the document-order block count after the prefix, such as
    `Theorem 1.93`

Set `verso.blueprint.subNumberingPrefix "first"` together with
`verso.blueprint.subNumberingCounter "document"` to recover chapter-only
prefixes with document-order block counts.

- `verso.blueprint.foldProofs` (`Bool`, default `true`)
  - folds proof bodies in rendered Lean code panels after `by`
- `verso.blueprint.foldProofBlocks` (`Bool`, default `false`)
  - renders proof blocks as collapsed disclosure blocks
- `verso.blueprint.foldCodeBlocks` (`Bool`, default `false`)
  - renders Lean, foreign (`rust`, `rocq`, `c`, `isabelle`, `foreign`), and
    external code panels as collapsed disclosure blocks, including panels
    produced by attribute-owned `{blueprint_node}` placements and
    `{includeBlueprintModule}`
- `verso.blueprint.relationPanels.openOnHover` (`Bool`, default `false`)
  - opens each block's relation popups (uses, used by, group) on hover rather
    than on click; a click still keeps a popup open. Grafts, Slides, and
    `{blueprint_node}` placements follow the option in effect where the block,
    or the placement, is elaborated
- `verso.blueprint.trimTeXLabelPrefix` (`Bool`, default `false`)
  - trims TeX-style label prefixes when deriving Lean names
- `verso.blueprint.math.lint` (`Bool`, default `true`)
  - runs best-effort KaTeX validation during elaboration
  - uses a local `node` executable from `PATH`; the worker source and KaTeX
    runtime are embedded in imported Lean artifacts, and linting is silently
    skipped if Node cannot start or the worker protocol fails
  - set this option to `false` to disable elaboration-time math linting
- `verso.blueprint.externalCode.strictResolve` (`Bool`, default `false`)
  - upgrades unresolved or ambiguous external Lean names from warnings to errors
- `verso.blueprint.externalCode.sourceLinkTemplate` (`String`, default `""`,
  automatic links for checkouts with a GitHub `origin` remote)
  - Automatic file links for external declarations and inline Lean code require
    the local file to match the committed bytes at `HEAD`. New, modified or
    unreadable files keep their local source locations without a GitHub link.
    Edits to other files have no effect. This local check cannot tell whether
    the commit has been pushed.
  - An explicit template overrides this check for external declarations.
    It accepts `{path}`, `{relpath}`, `{repoRelpath}`, `{module}`, `{line}`, `{column}`,
    `{endLine}`, and `{endColumn}`.
  - Lines in links are one-based. Columns are zero-based UTF-16 offsets, as
    in the editor. The end position is exclusive.
  - `vbp build` uses the file selected by Lake for each project import and
    Lean's declaration range. Keep sources stable until rendering finishes.
    If the selected file is missing, a same-named file in another library
    cannot supply the link. Rebuild after edits. Source links are presentation
    metadata and have no effect on proof status.
  - `{relpath}` is relative to the Blueprint workspace when available.
    `{repoRelpath}` is relative to the source file's own Git checkout when
    available, and otherwise has the same value as `{relpath}`.
- `verso.blueprint.summary.debugDiagnostics` (`Bool`, default `false`)
  - keeps maintainer diagnostics hidden from `blueprint_summary` by default
  - set to `true` when debugging Blueprint rendering or external Lean
    declaration integration; the summary then includes diagnostics such as
    external declarations that resolved and checked but could not be rendered as
    HTML
- `verso.blueprint.graph.defaultDirection` (`String`, default `"TB"`)
  - sets the fallback graph direction for `blueprint_graph` when
    `(direction := ...)` is omitted (`"LR"`, `"RL"`, `"TB"`, or `"BT"`)
- `verso.blueprint.graph.defaultPack` (`Bool`, default `false`)
  - sets the fallback component-packing behavior in the bundled Graphviz layout
    engine for `blueprint_graph` when `(pack := ...)` is omitted
- `verso.blueprint.graph.defaultPreviewMode` (`String`, default `"pinned"`)
  - sets the fallback graph-node preview behavior for `blueprint_graph` when
    `(preview := ...)` is omitted; accepts `"pinned"` and `"hover"`
- `verso.blueprint.graph.defaultPreviewPlacement` (`String`, default `"docked"`)
  - sets the fallback graph-node preview placement for `blueprint_graph` when
    `(previewPlacement := ...)` is omitted; accepts `"docked"` and `"anchored"`
- `verso.blueprint.debug.commands` (`Bool`, default `false`)
  - emits debug info logs while elaborating Blueprint graph, summary, and
    bibliography commands
- `verso.blueprint.profile` (`Bool`, default `false`)
  - enables timing logs for Blueprint directive and code-block elaboration
- `verso.blueprint.widget` (`Bool`, default `true`)
  - enables or disables the Infoview graph, Statement Preview and Document Preview
