# Project Template

This folder is a copyable starter Blueprint project. Copy it into a new
repository and run the workflow below to build a site under
`_out/site/html-multi/`.

The template keeps only the essential moving parts:

- chapter files with Blueprint directives, code attachments, and grafted views
- a compiled Lean module with `@[blueprint]` declarations
- a Blueprint top-level file (`ProjectTemplate/Blueprint.lean`) with dependency
  graph and progress summary pages, discovered directly by `lake exe vbp build`
- a local check script (`scripts/ci-pages.sh`) and GitHub Pages workflows

## File Layout

```text
project_template/
  .github/
    workflows/
      blueprint-pages.yml
      pages.yml
  .gitignore
  lakefile.lean
  lake-manifest.json
  lean-toolchain
  ProjectTemplate.lean
  ProjectTemplate/
    Blueprint.lean
    Declarations.lean
    Chapters/
      Addition.lean
      Multiplication.lean
      Collatz.lean
    Formalization/
      Addition.lean
  source/
    addition-source.pdf
  scripts/
    ci-pages.sh
```

Key files:

- `lakefile.lean`: package definition (`package ProjectTemplate`,
  `lean_lib ProjectTemplate`) plus `weak.verso.blueprint.project`.
- `lake-manifest.json`: checked-in lockfile using a local `..` path pin for
  in-repo CI; run `lake update` once after copying this folder into a
  standalone repository.
- `ProjectTemplate/Declarations.lean`: shared `:::tag` declarations imported by
  sibling chapters so each tag has a single project-wide declaration.
- `ProjectTemplate/Chapters/Addition.lean`, `Multiplication.lean`,
  `Collatz.lean`: starter Verso Manual chapters.
- `ProjectTemplate/Formalization/Addition.lean`: ordinary Lean module whose
  `@[blueprint]` declarations become a generated chapter via
  `{includeBlueprintModule}`.
- `ProjectTemplate/Blueprint.lean`: Blueprint top-level file assembling
  chapters, `{blueprint_graph}`, and `{blueprint_summary}`. Every source file
  under `ProjectTemplate/` uses Lean's `module` system, and `lake exe vbp build`
  discovers `ProjectTemplate.Blueprint` directly with no `Site.lean` or
  standalone `*Main.lean` file required.
- `source/addition-source.pdf`: small committed source-document fixture for the
  addition chapter's source chip and preview.
- `scripts/ci-pages.sh` and `.github/workflows/{blueprint-pages,pages}.yml`:
  local build-and-verify script and GitHub Pages deployment workflows.

## What the template demonstrates

- author-chosen labels and `{uses ...}[]` dependency links
- `:::definition`, `:::theorem`, and `:::proof` blocks with basic math
- inline Lean and Rust code blocks attached to Blueprint labels
- linking statements to existing Lean declarations (`lean := "Nat.add_assoc"`)
- projecting `@[blueprint]` declarations from an imported Lean module via
  `{includeBlueprintModule}`
- grafting existing nodes and facets with `{blueprint_node ...}` in
  `Collatz.lean`
- `:::source_document` provenance metadata, groups, authors, and tags
- rendered dependency graph and progress summary pages (including an
  intentionally unfinished `sorry` theorem in `Collatz.lean`)

## Build, Serve, and Adapt

1. Copy this folder into a new repository.
2. Refresh dependencies so Lake fetches `VersoBlueprint` from Git instead of
   the in-repo `..` path, then build:

```bash
lake update
lake exe vbp build
```

`lake exe vbp build` discovers `ProjectTemplate.Blueprint`, builds its imports,
runs whole-project capture, and writes `_out/site/html-multi/` (no `Site.lean`,
standalone `*Main.lean`, or generator executable target is required; add an
optional `ProjectTemplate/Site.lean` only if you want custom layout, asset, or
post-render hooks).

Useful local commands:

```bash
lake exe vbp build --serve   # build and serve locally
lake exe vbp build --pdf     # also write _out/site/pdf/main.pdf (needs lualatex)
lake exe vbp query stats     # inspect generated progress counts
./scripts/ci-pages.sh        # run the same build + output check used by CI
```

3. Rename `ProjectTemplate` in `lakefile.lean` (including
   `weak.verso.blueprint.project`), the `ProjectTemplate/` directory,
   `ProjectTemplate.lean` and all module imports and references.
   Replace the starter chapters with your own content.

## GitHub Pages

The template includes `.github/workflows/pages.yml` calling the reusable
`.github/workflows/blueprint-pages.yml`:

- on pull requests, it builds the site and uploads a Pages preview artifact
- on pushes to the default branch (and manual dispatch from that branch), it
  deploys `_out/site/html-multi` to GitHub Pages after verifying the artifact
  matches the default-branch head
- manual runs on other branches or tags upload a preview artifact in their own
  concurrency group
- `warm_dependency_cache` defaults to `true` and automatically runs
  `lake exe cache get` whenever `mathlib` is present in `lake-manifest.json` or
  `lakefile.*` (skipped on non-Mathlib repos; pass `warm_dependency_cache: false`
  to opt out)

Before the first deployment, open **Settings → Pages**, select
**GitHub Actions** as the publishing source, and allow the default branch in
the `github-pages` environment's deployment rules.

## Next Step

Continue with the
[Getting Started guide](https://github.com/leanprover/verso-blueprint/blob/v4.37.0/doc/GETTING_STARTED.md)
(or `doc/GETTING_STARTED.md` if viewing this folder inside the `verso-blueprint`
repository). For adding a Blueprint to an existing Mathlib repository, see
[Adding a Blueprint to an Existing Mathlib Project](../doc/guides/existing-mathlib-project.md).
