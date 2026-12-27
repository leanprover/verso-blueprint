# Adding a Blueprint to an Existing Mathlib Project

Back to [Getting Started](../GETTING_STARTED.md) · [Documentation Index](../README.md).

[`project_template/`](../../project_template/) shows a standalone Blueprint
repository. When you already have a Mathlib formalization repository, choose
between two clean layouts depending on whether your Blueprint shares the main
project's Lean toolchain.

## Choose a Layout

| Layout | When to choose it | Tradeoffs |
| --- | --- | --- |
| **Option A: Single workspace, secondary `lean_lib Blueprint`** *(recommended)* | Your project uses a Lean release supported by `verso-blueprint` and you want one `lakefile` and one `.lake/` tree. | Simple imports (`import MyProject.Foo`), zero duplicated Mathlib checkouts; keep `Blueprint` out of `@[default_target]` and disable Mathlib linters on `Blueprint`. |
| **Option B: Nested `blueprint/` subpackage** | You want to decouple Lean/Mathlib upgrades from `verso-blueprint`, isolate `doc-gen4`, or keep different package-level `leanOptions`. | Clean separation between library CI and Blueprint CI; share `packagesDir` or commit a separate `blueprint/lake-manifest.json`. |

## Option A: Single Workspace with a Secondary `lean_lib Blueprint`

### 1. Order dependencies with `require mathlib` last

Declare `VersoBlueprint` (pinned to a release branch or immutable release tag
matching your `lean-toolchain`) **before** `mathlib`:

```lean
import Lake
open Lake DSL

require VersoBlueprint from git
  "https://github.com/leanprover/verso-blueprint" @ "v4.37.0"

-- Keep `mathlib` last so Mathlib's ProofWidgets4 / Plausible pins win and
-- `lake exe cache get` stays valid.
require mathlib from git
  "https://github.com/leanprover-community/mathlib4" @ "v4.37.1"
```

Keeping `require mathlib` last ensures Lake resolves transitive overlaps
(such as `plausible` or `Cli` pulled via `verso`) in favor of Mathlib's
cached versions whenever possible. If you are on an older Lean release where
`proofwidgets` pins differ between `verso-blueprint` and `mathlib`, verify with
`lake update` and run `lake exe cache get` before building.

### 2. Keep `Blueprint` non-default and disable Mathlib linters on it

Mathlib projects typically enable strict package-wide options
(`linter.mathlibStandardSet`, `autoImplicit := false`, `pp.unicode.fun := true`)
that conflict with Verso Manual prose elaboration. Keep your main library as
`@[default_target]` and scope Blueprint-friendly options to `lean_lib Blueprint`:

```lean
package MyProject where
  leanOptions := #[
    ⟨`pp.unicode.fun, true⟩,
    ⟨`autoImplicit, false⟩,
    ⟨`weak.verso.blueprint.project, "MyProject"⟩,
    ⟨`weak.verso.blueprint.externalCode.strictResolve, true⟩,
    ⟨`weak.verso.blueprint.policies,
      "[{\"kind\":\"formalization\",\"sourceOrigin\":\"MyProject\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"MyProject\",\"targetFormat\":\"lean\"}]"⟩
  ]

@[default_target]
lean_lib MyProject where
  -- Your normal Mathlib formalization targets stay unaffected.

-- Not a `@[default_target]`: ordinary `lake build` skips Verso chapters.
lean_lib Blueprint where
  leanOptions := #[
    ⟨`linter.mathlibStandardSet, false⟩,
    ⟨`linter.unusedVariables, false⟩,
    ⟨`linter.style.longLine, false⟩,
    ⟨`linter.style.docString, false⟩
  ]
```

> [!TIP]
> Setting `weak.verso.blueprint.externalCode.strictResolve` to `true` turns
> unresolved or ambiguous `(lean := "...")` references into build errors instead
> of warnings, catching renamed Lean declarations automatically in CI.

### 3. Build with `vbp` (optional `Blueprint/Site.lean`)

If `lean_lib Blueprint` exposes its Verso Manual book at
`Blueprint/Blueprint.lean`, no `Site.lean` is required — warm Mathlib's cache
and build directly:

```bash
lake exe cache get
lake exe vbp build
```

`lake exe vbp build` discovers `Blueprint.Blueprint` automatically, builds
**only its imports**, and runs `#blueprint_build` in a disposable non-module
wrapper using `Blueprint`'s `leanOptions` — so it does not require
`lean_lib Blueprint` to have the same name as `package MyProject` and does not
rebuild unrelated targets.

If you need custom layout, assets, extra post-render steps, or a root document
at a different module name (for example `Blueprint.Contents`), add an optional
`Blueprint/Site.lean` inside `lean_lib Blueprint`:

```lean
import Blueprint.Blueprint
import VersoBlueprint.Site

def Blueprint.site : Informal.SiteBuild := fun capture args =>
  Informal.buildSite capture (%doc Blueprint.Blueprint) args
```

## Option B: Nested `blueprint/` Subpackage

Use a nested `blueprint/` directory when you want to keep `verso-blueprint`
completely out of your root `lakefile.lean` (for example, to isolate
`doc-gen4`, keep an independent `lean-toolchain`, or avoid adding Verso to
downstream consumers of your library):

```text
my-project/
  lakefile.lean           # Mathlib + MyProject only
  lean-toolchain
  MyProject/
  blueprint/
    lakefile.lean         # requires `..` + VersoBlueprint
    lean-toolchain        # matches root (or pinned independently)
    Blueprint/
      Blueprint.lean
      Chapters/
      # Optional: add Site.lean only for custom layout, assets, or hooks
```

In `blueprint/lakefile.lean`:

```lean
import Lake
open Lake DSL

require VersoBlueprint from git
  "https://github.com/leanprover/verso-blueprint" @ "v4.37.0"
require MyProject from ".."

package Blueprint where
  -- Optional: share `.lake/packages` with the root project when toolchains match
  -- so Mathlib is not downloaded twice:
  -- packagesDir := "../.lake/packages"
  leanOptions := #[
    ⟨`weak.verso.blueprint.project, "MyProject"⟩,
    ⟨`weak.verso.blueprint.externalCode.strictResolve, true⟩,
    ⟨`weak.verso.blueprint.policies,
      "[{\"kind\":\"formalization\",\"sourceOrigin\":\"MyProject\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"MyProject\",\"targetFormat\":\"lean\"}]"⟩
  ]

@[default_target]
lean_lib Blueprint where
```

Build from inside `blueprint/`:

```bash
cd blueprint
lake exe cache get
lake exe vbp build
```

## GitHub Pages CI Without 16 GB Runner OOMs

Copy
[`project_template/.github/workflows/pages.yml`](../../project_template/.github/workflows/pages.yml)
and
[`project_template/.github/workflows/blueprint-pages.yml`](../../project_template/.github/workflows/blueprint-pages.yml)
plus
[`project_template/scripts/ci-pages.sh`](../../project_template/scripts/ci-pages.sh).

Two built-in behaviors prevent the classic 16 GB GitHub Actions runner OOM:

1. **`warm_dependency_cache` defaults to `true`** in `blueprint-pages.yml` and
   automatically detects `mathlib` in `lake-manifest.json` / `lakefile.*`,
   running `lake exe cache get` before building (while skipping it on
   non-Mathlib repos).
2. **`scripts/ci-pages.sh` runs `lake exe vbp build`**, which builds only the
   site module's imports instead of compiling the entire root library tree.

If you use Option B (nested `blueprint/`), run `scripts/ci-pages.sh` from
`blueprint/` or adapt the working directory in `scripts/ci-pages.sh`.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `lake exe cache get` misses Mathlib oleans or rebuilds Mathlib in CI | Transitive pin clash (`ProofWidgets4` / `Plausible`) or cache step skipped | Put `require mathlib` last in `lakefile.lean`, re-run `lake update`, and ensure `warm_dependency_cache` is not set to `false` in `pages.yml`. |
| Mathlib linter errors inside Verso `.lean` chapters | Package-wide `linter.mathlibStandardSet` or style linters apply to `Blueprint` | Disable those linters on `lean_lib Blueprint` (Option A) or move the blueprint into `blueprint/` (Option B). |
| `doc-gen4` fails or indexes Verso chapter internals | `doc-gen4` and `VersoBlueprint` share the same root package | Keep `doc-gen4` in a separate `docbuild/` subpackage (standard Mathlib layout) or use Option B. |
| Renamed Lean theorem silently stays linked as a warning | `verso.blueprint.externalCode.strictResolve` defaults to `false` | Add `⟨\`weak.verso.blueprint.externalCode.strictResolve, true⟩` to `leanOptions` so unresolved/ambiguous `(lean := ...)` names fail the build. |
| `lake exe vbp build` cannot find the site or Blueprint document | Missing `<Lib>/Blueprint.lean` (and no `<Lib>/Site.lean`) in any root `lean_lib` | Add `<Lib>/Blueprint.lean` with a `#doc (Manual)` document, or add `<Lib>/Site.lean` exporting `def <Lib>.site : Informal.SiteBuild` (pass `--site <Lib>` / `--site <Module>:<decl>` if multiple sites exist). |
| `experimental.module` warnings when mixing module and non-module files | Different `module` settings across libraries | Keep `Blueprint` on matching `lean-toolchain` (`v4.37.0`+ has `VersoBlueprint` migrated to `module`), or isolate in Option B if your library cannot enable `experimental.module`. |
