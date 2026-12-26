# Documentation

Start with the copyable [project template](../project_template/README.md) and
[Getting Started](GETTING_STARTED.md) to build your first Blueprint site, then
use the [Blueprint Manual](MANUAL.md) for the full authoring surface or
[Contributing](CONTRIBUTING.md) and the [Maintainer Guide](MAINTAINER_GUIDE.md)
to work on `verso-blueprint` itself.

## Start and Authoring

- [Project template](../project_template/README.md): copyable starter project,
  file layout, and GitHub Pages workflow.
- [Getting Started](GETTING_STARTED.md): shortest path from copying the starter
  template to building, serving, and querying your first Blueprint site.
- [Adding a Blueprint to an Existing Mathlib Project](guides/existing-mathlib-project.md):
  single-workspace and nested-subpackage recipes, `require mathlib` ordering,
  Mathlib linter suppression, `strictResolve`, and GitHub Pages cache warming.
- [Blueprint Manual](MANUAL.md): core authoring (labels, merge rules,
  `uses`/`bpref`, block forms, groups/authors/metadata, current limits) and
  topic guide hub:
  - [Connecting Blueprints to Lean and Foreign Code](guides/lean-integration.md)
  - [Math, External Markup, Source Provenance, and Citations](guides/math-and-provenance.md)
  - [Rendering, Dependency Graph, Grafts, and Slides](guides/rendering-and-reuse.md)
  - [Building, CLI, PDF Output, and Blueprint Options](guides/build-and-options.md)
  - [Editor Infoview Graph and Previews](guides/editor-infoview.md)
- [Migration guide (`v4.36` to `v4.37`)](MIGRATION_v437.md): upgrading an
  existing Blueprint project to the `v4.37` release line.
- [Changelog](../CHANGES.md): released user-visible changes by release line
  (unreleased entries are staged under
  [doc/changelog/](changelog/README.md)).

## Integration, APIs, and Runtime

- [Lean APIs and runtime internals](API.md): API selector and reference hub:
  - [CLI Query and Frontier Reference](reference/cli-query.md)
  - [Completeness Evidence and Realizations API](reference/completeness-and-realizations.md)
  - [Generated Data Files, Manifest, and Rendering API](reference/manifest-and-render.md)
  - [Graph Data and Lean Graft APIs](reference/graph-and-graft.md)
- [VIR runtime and client guide](VIR.md): VIR resource embedding, browser and
  widget hosts, manifest resolution, and client examples.
- [Rosetta foreign-code API](design/ROSETTA_API.md): offline analysis replay
  for Rust, Rocq, C, Isabelle, and custom foreign code blocks (see also the
  [LSP/Rosetta test guide](../tests/lsp/README.md)).

## Architecture and Design

- [Design rationale](DESIGN_RATIONALE.md): architecture boundaries,
  [workflow sources of truth](DESIGN_RATIONALE.md#workflow-sources-of-truth),
  and rendering/manifest invariants.
- [Realization model](design/REALIZATION_MODEL.md): semantic contract,
  pipeline boundaries, three-way dependency model, use cases, and regression
  controls.
- [Realizations and translations](design/REALIZATIONS_AND_TRANSLATIONS.md):
  implemented capture/elaboration model, `vbp-binding-sha256-v6` bindings,
  completion selection, and pilot contracts.
- [Helper dependency inference](HELPER_DEPENDENCY_INFERENCE.md): design record
  for transitive `autoDeps` inference through unassociated Lean helpers.

## Contributing, Maintenance, and Roadmap

- [Contributing](CONTRIBUTING.md): branch policy, commit/PR conventions,
  backport rules, and upstream backlog workflow.
- [Maintainer guide](MAINTAINER_GUIDE.md): local worktrees, reference and test
  blueprints, shared Lake artifact cache, CI workflows, and release-line
  maintenance.
- [Scripts guide](../scripts/README.md): map of repository scripts and
  maintainer harness entry points.
- [Roadmap](ROADMAP.md): active cleanup and follow-up work.
- [Upstream and planning cards](roadmap/README.md): index of `UPC-*` upstream
  asks, [card template](roadmap/TEMPLATE.md), and the
  [verification plan](roadmap/verification.md).
