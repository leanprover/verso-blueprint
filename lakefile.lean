import Lake
open Lake DSL

-- Use the published VIR runtime for Lean 4.37.1 and the Verso 4.37 release.
require verso from git "https://github.com/leanprover/verso"@"v4.37.0"
require «verso-slides» from git "https://github.com/leanprover/verso-slides"@"v4.37.0"
require subverso from git "https://github.com/leanprover/subverso"@"verso-v4.37.0"
require proofwidgets from git "https://github.com/leanprover-community/ProofWidgets4"@"v0.0.123"
require lean_vir from git "https://github.com/leanprover/lean-vir"@"7d3e04ca4797ccbe4f8e8b8f7163cdb0847593a3"
require «verso-cast» from git "https://github.com/ejgallego/verso-cast"@"744de1d77835e30470d288eb7811bfd866fd174b"
require rosetta from git "https://github.com/ejgallego/rosetta"@"dd5ef57d3e07938c8d90d50a5a23cf4ffab733bf"
require «verso-rosetta» from git "https://github.com/ejgallego/rosetta"@"dd5ef57d3e07938c8d90d50a5a23cf4ffab733bf" / "verso"

package VersoBlueprint where
  -- C compilation is a large part of a clean build. `-O1` is cheaper than Lake's default
  -- `-O3` and costs elaboration and site generation less than 1%. `-O0` slows both.
  moreLeancArgs := #["-O1"]
  leanOptions := #[⟨`experimental.module, true⟩]

input_file widgetHostJs where
  path := "src/VersoBlueprint/blueprint-widget-host.mjs"
  text := true

input_dir embeddedBlueprintAssets where
  path := "src/VersoBlueprint"
  text := true
  filter := .all #[
    PathPat.extension (.mem #["css", "js", "mjs", "txt"]),
    .not (PathPat.fileName "blueprint-widget-host.mjs")
  ]

-- Run this reader with the toolchain's Lake library loaded before Lean starts.
input_file lakeConfigReader where
  path := "src/VersoBlueprint/LakeWorkspace/ReadConfig.lean"
  text := true

input_file blueprintMathJs where
  path := "static-web/math.js"
  text := true

input_file mathLintWorkerJs where
  path := "static-web/katex-lint.mjs"
  text := true

-- Current source/config for the three-way example, never a foreign artifact.
input_file realizationFlagRocqSource where
  path := "tests/fixtures/realizations/rocq/Flag.v"
  text := true

input_file realizationFlagRocqProject where
  path := "tests/fixtures/realizations/rocq/_RocqProject"
  text := true

input_dir externalMarkupExampleAssets where
  path := "examples/external-markup"
  text := true
  filter := .extension <| .mem #["html", "mjs"]

input_file externalMarkupSelectionCases where
  path := "tests/external_markup_selection_cases.json"
  text := true

-- Workaround for Lake 4.37.1 unlocked `BuildStoreRef.fetchOrCreate` race on
-- cold `lean_vir` builds: `lean_vir`'s `virProgram` facet calls
-- `(← mod.transImports.fetch).bindM ...`, spawning a background FetchM worker
-- thread that can race against sibling `:virResourcePack` facets or concurrent
-- `vir_resource_program` / `vir_resource_pack` fetches (`permission denied`,
-- error code 13 on `.ilean` / exe outputs).
--
-- Reproducer (without this workaround):
--   rm -rf .lake/packages/lean_vir/.lake/build &&
--   LAKE_ARTIFACT_CACHE=false lake build VersoBlueprint vbp
--
-- Removal criteria: delete `virResourceTools`, `fetchVirResourcePackSerial`,
-- and `*VirResourcePack*`, keeping only the direct `+...:virResourcePack`
-- entries in `needs`, once upstream Lake locks `BuildStoreRef.fetchOrCreate`
-- or `lean_vir` removes async `bindM` `.fetch` races in `virProgram`.
--
-- Each resource library keeps its direct `+...:virResourcePack` entries in
-- `needs` AFTER the serialized warm-up target so upstream `lean_vir`'s
-- `needsResourcePack` cycle detector still observes every pack dependency
-- directly while the direct fetches hit `BuildStore` in 0ms with zero races.
target virResourceTools (_pkg) : Unit := do
  let some virPkg ← findPackageByName? `lean_vir
    | error "missing required package `lean_vir`"
  let some packExe := virPkg.findLeanExe? `vir_resource_pack
    | error "missing `vir_resource_pack` executable in `lean_vir`"
  let some progExe := virPkg.findLeanExe? `vir_resource_program
    | error "missing `vir_resource_program` executable in `lean_vir`"
  let some virProgExe := virPkg.findLeanExe? `vir_program
    | error "missing `vir_program` executable in `lean_vir`"
  let packJob ← packExe.fetch
  let progJob ← progExe.fetch
  let virProgJob ← virProgExe.fetch
  packJob.bindM (sync := true) fun _ =>
    progJob.bindM (sync := true) fun _ =>
      virProgJob.mapM (sync := true) fun _ => pure ()

private def fetchVirResourcePackSerial (modName : Lean.Name) : FetchM (Job Unit) := do
  let some mod ← findModule? modName
    | error s!"missing VIR resource pack module `{modName}`"
  let toolsJob ← virResourceTools.fetch
  discard toolsJob.await
  let packJob ← (mod.facet `virResourcePack).fetch
  discard packJob.await
  return packJob.map (sync := true) fun _ => ()

target pageVirResourcePack (_pkg) : Unit :=
  fetchVirResourcePackSerial `VersoBlueprintVir.Program

target widgetVirResourcePacks (_pkg) : Unit := do
  let programPack ← fetchVirResourcePackSerial `VersoBlueprintVir.Widget.Program
  let previewPack ← fetchVirResourcePackSerial `VersoBlueprintVir.Widget.Preview
  programPack.bindM (sync := true) fun _ =>
    previewPack.mapM (sync := true) fun _ => pure ()

target clientTestsVirResourcePack (_pkg) : Unit :=
  fetchVirResourcePackSerial `VersoBlueprintVirClientTests.Program

-- Public VIR API and the document-independent client program.
lean_lib VersoBlueprintVir where
  srcDir := "src"
  roots := #[`VersoBlueprintVir, `VersoBlueprintVir.ExternalMarkup]

-- Browser host bindings must never be C-compiled into the native generator.
-- Declare after the facade library so this overlapping root has its own owner.
lean_lib VersoBlueprintVirProgram where
  srcDir := "src"
  roots := #[
    `VersoBlueprintVir.Manual,
    `VersoBlueprintVir.DeclSnippet,
    `VersoBlueprintVir.Manifest,
    `VersoBlueprintVir.PageUi.Dom,
    `VersoBlueprintVir.PageUi.Placement,
    `VersoBlueprintVir.PageUi.Surface,
    `VersoBlueprintVir.PageUi.TypedPopup,
    `VersoBlueprintVir.PageUi.InlinePreview,
    `VersoBlueprintVir.PageUi.RelationPanel,
    `VersoBlueprintVir.PageUi.Template,
    `VersoBlueprintVir.PageUi,
    `VersoBlueprintVir.Program
  ]

lean_lib VersoBlueprintVirResources where
  srcDir := "src"
  roots := #[`VersoBlueprintVir.Resources]
  needs := #[pageVirResourcePack, `+VersoBlueprintVir.Program:virResourcePack]

lean_lib VersoBlueprintVirWidgetProgram where
  srcDir := "src"
  roots := #[
    `VersoBlueprintVir.Widget.GraphPanel,
    `VersoBlueprintVir.Widget.Preview,
    `VersoBlueprintVir.Widget.Program
  ]

lean_lib VersoBlueprintVirWidgetResources where
  srcDir := "src"
  roots := #[`VersoBlueprintVir.Widget.Resources]
  needs := #[
    widgetVirResourcePacks,
    `+VersoBlueprintVir.Widget.Program:virResourcePack,
    `+VersoBlueprintVir.Widget.Preview:virResourcePack
  ]

lean_lib VersoBlueprintVirClientTests where
  srcDir := "tests"
  roots := #[
    `VersoBlueprintVirClientTests.Program,
    `VersoBlueprintVirClientTests.Site,
    `VersoBlueprintVirClientTests.DeclSnippet
  ]

lean_lib VersoBlueprintVirClientResources where
  srcDir := "tests"
  roots := #[`VersoBlueprintVirClientTests.Resources]
  needs := #[clientTestsVirResourcePack, `+VersoBlueprintVirClientTests.Program:virResourcePack]

lean_exe «vir-client-example» where
  srcDir := "tests"
  root := `VirClientExampleMain
  needs := #[externalMarkupExampleAssets, externalMarkupSelectionCases]

-- Settings shared by the precompiled libraries below:
-- * `precompileLibrary` loads one native library per Lake library outside it.
--   `precompileModules` would also add the shared object of every imported module
--   of the same library to each rebuild key, so any body edit rebuilds all importers.
-- * `platformIndependent` keeps native libraries out of rebuild keys. Lean artifacts
--   and the IR of `meta` imports still track every change that elaboration can see.

-- Default user chapter facade (`import VersoBlueprint` = Authoring + Widget).
-- Declared before the split libraries so Lake's reverse-order lookup assigns
-- every `VersoBlueprint.*` submodule to its owning library while `VersoBlueprint`
-- stays a single-root plugin owning only `src/VersoBlueprint.lean`.
@[default_target]
lean_lib VersoBlueprint where
  srcDir := "src"
  roots := #[`VersoBlueprint]
  globs := #[.one `VersoBlueprint]
  precompileLibrary := true
  platformIndependent := some true

-- Blueprint authoring and shared-data library (directives, attributes, AST
-- constructors, expanders, Lean code blocks, macros, math linting, and
-- read-only manifest/data models). Zero page CSS/JS `needs` and zero `Widget`
-- or `Site` imports so site/asset edits never rebuild authoring, `vbp`, or
-- user chapters. Single root + matching `libName` makes it a Lean plugin so
-- Lake topologically orders it after upstream `Verso` plugins.
@[default_target]
lean_lib VersoBlueprintAuthoring where
  srcDir := "src"
  libName := "VersoBlueprint_VersoBlueprint_Authoring"
  roots := #[`VersoBlueprint.Authoring]
  globs := #[
    .one `VersoBlueprint.Authoring,
    .andSubmodules `VersoBlueprint.Attribute,
    .one `VersoBlueprint.ChunkStore,
    .one `VersoBlueprint.Cite,
    .one `VersoBlueprint.Cite.Data,
    .one `VersoBlueprint.Commands.Bibliography,
    .one `VersoBlueprint.Commands.Common,
    .one `VersoBlueprint.Commands.Graph,
    .one `VersoBlueprint.Commands.Graph.Data,
    .one `VersoBlueprint.Commands.SerializedExtension,
    .one `VersoBlueprint.Commands.Summary,
    .one `VersoBlueprint.Commands.Summary.Data,
    .one `VersoBlueprint.ConceptMetadata,
    .one `VersoBlueprint.Contributions,
    .one `VersoBlueprint.Data,
    .one `VersoBlueprint.DeclSnippet,
    .one `VersoBlueprint.DeclSnippet.Data,
    .one `VersoBlueprint.DeclarationRoles,
    .andSubmodules `VersoBlueprint.DependencyAnalysis,
    .one `VersoBlueprint.DirectiveArgParsing,
    .one `VersoBlueprint.Docstring.Canonical,
    .one `VersoBlueprint.Docstring.Compiled,
    .one `VersoBlueprint.Docstring.Manual,
    .one `VersoBlueprint.Docstring.References,
    .one `VersoBlueprint.Environment,
    .one `VersoBlueprint.ExternalDeclRender,
    .one `VersoBlueprint.ExternalModuleSource,
    .andSubmodules `VersoBlueprint.ExternalRefSnapshot,
    .one `VersoBlueprint.ForeignCode,
    .one `VersoBlueprint.Git,
    .one `VersoBlueprint.Graft,
    .one `VersoBlueprint.Graft.Node,
    .one `VersoBlueprint.Graph,
    .one `VersoBlueprint.Html,
    .one `VersoBlueprint.Informal.Author,
    .one `VersoBlueprint.Informal.Block,
    .one `VersoBlueprint.Informal.Block.Common,
    .one `VersoBlueprint.Informal.Block.Config,
    .one `VersoBlueprint.Informal.Block.Model,
    .one `VersoBlueprint.Informal.Code,
    .one `VersoBlueprint.Informal.Code.Data,
    .one `VersoBlueprint.Informal.DirectiveText,
    .one `VersoBlueprint.Informal.ExternalCode,
    .one `VersoBlueprint.Informal.ExternalCode.Data,
    .one `VersoBlueprint.Informal.ExternalMarkupView,
    .one `VersoBlueprint.Informal.ForeignCodeBlock,
    .one `VersoBlueprint.Informal.Group,
    .one `VersoBlueprint.Informal.GroupData,
    .one `VersoBlueprint.Informal.LabelArg,
    .one `VersoBlueprint.Informal.LeanCodePreviewKey,
    .one `VersoBlueprint.Informal.MetadataView,
    .one `VersoBlueprint.Informal.RealizationDisplay,
    .andSubmodules `VersoBlueprint.Informal.RealizationDocuments,
    .one `VersoBlueprint.Informal.Reference,
    .one `VersoBlueprint.Informal.UseConfig,
    .one `VersoBlueprint.Informal.Uses,
    .one `VersoBlueprint.LabelNameParsing,
    .one `VersoBlueprint.LakeLayout,
    .one `VersoBlueprint.Lean,
    .one `VersoBlueprint.LeanNameParsing,
    .one `VersoBlueprint.Lib.ExtensionDecode,
    .one `VersoBlueprint.Lib.PreviewKey,
    .one `VersoBlueprint.Lib.PreviewMode,
    .one `VersoBlueprint.Lib.PreviewSource.Env,
    .one `VersoBlueprint.Lib.VersoCast,
    .one `VersoBlueprint.Macros,
    .one `VersoBlueprint.Macros.Data,
    .one `VersoBlueprint.Math,
    .one `VersoBlueprint.Math.Data,
    .one `VersoBlueprint.MathLint,
    .one `VersoBlueprint.ModuleInclude,
    .one `VersoBlueprint.NodeAssembly,
    .one `VersoBlueprint.PreviewCache,
    .one `VersoBlueprint.PreviewManifest.Data,
    .one `VersoBlueprint.PreviewManifest.Index,
    .one `VersoBlueprint.Process,
    .one `VersoBlueprint.Profiling,
    .one `VersoBlueprint.ProvedStatus,
    .one `VersoBlueprint.Realizations,
    .one `VersoBlueprint.Realizations.Assessment,
    .one `VersoBlueprint.Realizations.Authoring,
    .one `VersoBlueprint.Realizations.Capture,
    .one `VersoBlueprint.Realizations.Completion,
    .one `VersoBlueprint.Realizations.Elaboration,
    .one `VersoBlueprint.Realizations.Frontier,
    .one `VersoBlueprint.Realizations.NativeSource,
    .one `VersoBlueprint.Realizations.Policy,
    .one `VersoBlueprint.Realizations.PreparedBlocks,
    .one `VersoBlueprint.Realizations.Progress,
    .one `VersoBlueprint.Realizations.Records,
    .one `VersoBlueprint.Realizations.Snapshot,
    .one `VersoBlueprint.Relation,
    .one `VersoBlueprint.RenderModel.Data,
    .one `VersoBlueprint.RuntimeCache,
    .andSubmodules `VersoBlueprint.Slides.Node,
    .one `VersoBlueprint.Slides.VersoBridge,
    .one `VersoBlueprint.SorryAnalysis,
    .one `VersoBlueprint.Source,
    .one `VersoBlueprint.Source.Data,
    .one `VersoBlueprint.Source.Metadata,
    .one `VersoBlueprint.Source.Path,
    .one `VersoBlueprint.Source.Resolution,
    .one `VersoBlueprint.SourceData,
    .one `VersoBlueprint.SourcePayload,
    .one `VersoBlueprint.Stylesheet,
    .one `VersoBlueprint.Translations,
    .one `VersoBlueprint.Util.Merkle,
    .one `VersoBlueprint.Util.SHA256,
    .one `VersoBlueprint.Validation,
    .one `VersoBlueprint.Validation.BindingEncoding,
    .one `VersoBlueprint.Validation.Lean,
    .one `VersoBlueprint.Validation.Semantic
  ]
  precompileLibrary := true
  platformIndependent := some true
  needs := #[mathLintWorkerJs, lakeConfigReader]

-- Proof-only law modules: kept outside all `@[default_target]` production
-- plugins so production builds (`lake build VersoBlueprint VersoBlueprintSite vbp`)
-- compile and link zero law modules while law verification targets and
-- `VersoBlueprintTests` can still import them directly.
lean_lib VersoBlueprintLaws where
  srcDir := "src"
  roots := #[]
  globs := #[
    .one `VersoBlueprint.Contributions.Laws,
    .one `VersoBlueprint.ExternalRef.FoldLaws,
    .one `VersoBlueprint.ExternalRef.Laws,
    .one `VersoBlueprint.Node.MembershipLaws,
    .one `VersoBlueprint.NodeAssembly.Laws,
    .one `VersoBlueprint.NodeAssembly.MembershipLaws,
    .one `VersoBlueprint.Realizations.DeclarationSelectionLaws,
    .one `VersoBlueprint.Realizations.Laws,
    .one `VersoBlueprint.Util.NameMapLaws,
    .one `VersoBlueprint.Util.QSortLaws,
    .one `VersoBlueprint.Validation.Laws,
    .one `VersoBlueprint.Validation.NativeLaws
  ]

-- Infoview widget library: depends only on `widgetHostJs`, not page assets.
@[default_target]
lean_lib VersoBlueprintWidget where
  srcDir := "src"
  libName := "VersoBlueprint_VersoBlueprint_Widget"
  roots := #[`VersoBlueprint.Widget]
  globs := #[.andSubmodules `VersoBlueprint.Widget]
  precompileLibrary := true
  platformIndependent := some true
  needs := #[widgetHostJs]

-- Shared CLI, output-transaction, and package-target helpers used by
-- `VersoBlueprintSite` and `vbp`, kept outside `VersoBlueprintAuthoring` so
-- CLI/transaction edits never rebuild authoring, widgets, or user chapters.
@[default_target]
lean_lib VersoBlueprintCliSupport where
  srcDir := "src"
  libName := "VersoBlueprint_VersoBlueprint_CliSupport"
  roots := #[`VersoBlueprint.CliSupport]
  globs := #[
    .one `VersoBlueprint.CliSupport,
    .andSubmodules `VersoBlueprint.OutputTransaction,
    .one `VersoBlueprint.PreviewManifest.Cli,
    .one `VersoBlueprint.Rosetta.PackageTarget,
    .one `VersoBlueprint.Informal.ExternalMarkupRender.Config
  ]
  precompileLibrary := true
  platformIndependent := some true

-- Site generation library: HTML/TeX extension descriptors, manifest/cache
-- emission, inline site JS/CSS renderers, and `#blueprint_build`. Imported only
-- by custom `<Lib>/Site.lean` and the `#blueprint_build default` wrapper.
-- Embedded page/slide `.mjs`/`.css`/`.txt` assets live in the narrower
-- `VersoBlueprintSiteAssets` carrier declared below so asset edits do not
-- invalidate unrelated site modules.
@[default_target]
lean_lib VersoBlueprintSite where
  srcDir := "src"
  libName := "VersoBlueprint_VersoBlueprint_Site"
  roots := #[`VersoBlueprint.Site]
  globs := #[
    .one `VersoBlueprint.Site,
    .one `VersoBlueprint.SiteBuild,
    .one `VersoBlueprint.PreviewManifest,
    .one `VersoBlueprint.PreviewManifest.BlockRender,
    .one `VersoBlueprint.PreviewManifest.ExternalMarkupRender,
    .one `VersoBlueprint.PreviewManifest.RelatedPanel,
    .one `VersoBlueprint.PreviewBody,
    .one `VersoBlueprint.PreviewRender,
    .one `VersoBlueprint.HtmlDocument,
    .one `VersoBlueprint.PageBehavior,
    .one `VersoBlueprint.RenderModel,
    .one `VersoBlueprint.RenderModel.Install,
    .one `VersoBlueprint.RenderingResolution,
    .one `VersoBlueprint.TraversalIndex,
    .one `VersoBlueprint.Resolve,
    .one `VersoBlueprint.Rust,
    .one `VersoBlueprint.ForeignCode.Render,
    .one `VersoBlueprint.GraphApi,
    .andSubmodules `VersoBlueprint.TeX,
    .one `VersoBlueprint.Graft.Assets,
    .one `VersoBlueprint.Graft.Render,
    .one `VersoBlueprint.Graft.Extension,
    .one `VersoBlueprint.Slides,
    .one `VersoBlueprint.Slides.Assets,
    .one `VersoBlueprint.Slides.Render,
    .one `VersoBlueprint.Cite.Render,
    .one `VersoBlueprint.Source.Render,
    .one `VersoBlueprint.Macros.Render,
    .one `VersoBlueprint.Math.Render,
    .one `VersoBlueprint.Docstring.Render,
    .one `VersoBlueprint.ExternalDeclRender.Render,
    .one `VersoBlueprint.DeclSnippet.Render,
    .one `VersoBlueprint.Commands.Assets,
    .one `VersoBlueprint.Commands.Bibliography.Render,
    .one `VersoBlueprint.Commands.Graph.Render,
    .one `VersoBlueprint.Commands.Summary.Collect,
    .one `VersoBlueprint.Commands.Summary.Html,
    .one `VersoBlueprint.Commands.Summary.Order,
    .one `VersoBlueprint.Commands.Summary.Sections,
    .one `VersoBlueprint.Informal.Block.Assets,
    .one `VersoBlueprint.Informal.Block.RelatedPanel,
    .one `VersoBlueprint.Informal.Block.Render,
    .one `VersoBlueprint.Informal.Block.SiteRender,
    .one `VersoBlueprint.Informal.Block.Splice,
    .one `VersoBlueprint.Informal.Block.Store,
    .one `VersoBlueprint.Informal.Block.Traversal,
    .one `VersoBlueprint.Informal.CardLinks,
    .one `VersoBlueprint.Informal.Code.Render,
    .one `VersoBlueprint.Informal.CodeSummary,
    .one `VersoBlueprint.Informal.ExternalCode.Render,
    .one `VersoBlueprint.Informal.ExternalMarkupRender,
    .one `VersoBlueprint.Informal.ForeignCodeBlock.Render,
    .one `VersoBlueprint.Informal.Group.Render,
    .one `VersoBlueprint.Informal.LeanCodeLink,
    .one `VersoBlueprint.Informal.LeanCodePreview,
    .one `VersoBlueprint.Informal.OpenWork,
    .one `VersoBlueprint.Informal.Uses.Render,
    .one `VersoBlueprint.Lib.HoverRender,
    .one `VersoBlueprint.Lib.PreviewResources,
    .one `VersoBlueprint.Lib.PreviewSource,
    .one `VersoBlueprint.Rosetta
  ]
  precompileLibrary := true
  platformIndependent := some true

-- Narrow embedded-asset carrier for page/slide `.mjs`/`.css`/`.txt` files and
-- `static-web/math.js`. Declared after `VersoBlueprintSite` so Lake's
-- reverse-order lookup assigns `VersoBlueprint.Site.{Assets,BrowserAssets,
-- EmbeddedAssets}` here rather than to `VersoBlueprintSite`.
@[default_target]
lean_lib VersoBlueprintSiteAssets where
  srcDir := "src"
  libName := "VersoBlueprint_VersoBlueprint_Site_Assets"
  roots := #[`VersoBlueprint.Site.Assets]
  globs := #[
    .one `VersoBlueprint.Site.Assets,
    .one `VersoBlueprint.Site.BrowserAssets,
    .one `VersoBlueprint.Site.EmbeddedAssets,
    .one `VersoBlueprint.Commands.GraphvizBundle
  ]
  precompileLibrary := true
  platformIndependent := some true
  needs := #[embeddedBlueprintAssets, blueprintMathJs]

-- Lake resolves overlapping module roots in reverse declaration order. Keep
-- this pure owner after the main library so VIR never imports its shared binary.
lean_lib VersoBlueprintHtmlId where
  srcDir := "src"
  roots := #[`VersoBlueprint.Lib.HtmlId]

-- Keep shared whitespace and ordering helpers in the runtime library so
-- browser imports do not depend on the generator's precompiled library.
lean_lib VersoBlueprintRuntime where
  srcDir := "src"
  roots := #[
    `VersoBlueprintRuntime.BlockHeading,
    `VersoBlueprintRuntime.Chunk,
    `VersoBlueprintRuntime.CodeGroup,
    `VersoBlueprintRuntime.DeclSnippet,
    `VersoBlueprintRuntime.DeclLayout,
    `VersoBlueprintRuntime.InlinePreview,
    `VersoBlueprintRuntime.PreviewBody,
    `VersoBlueprintRuntime.ManifestDefaults,
    `VersoBlueprintRuntime.PopupPlacement,
    `VersoBlueprintRuntime.PopupState,
    `VersoBlueprintRuntime.RealizationDocument,
    `VersoBlueprintRuntime.Relation,
    `VersoBlueprintRuntime.Statement,
    `VersoBlueprintRuntime.Widget,
    `VersoBlueprint.Lib.BrowserString,
    `VersoBlueprint.Util.Array
  ]

-- Non-core Lake workspace helper and `vbp` CLI main; kept after `VersoBlueprint`
-- so Lake assigns them outside the precompiled core library.
lean_lib VersoBlueprintLakeWorkspace where
  srcDir := "src"
  roots := #[`VersoBlueprint.LakeWorkspace, `VersoBlueprint.Vbp, `VersoBlueprint.VbpMain]

-- Optional live Rosetta analysis runner; kept after `VersoBlueprint` so Lake
-- assigns it outside the core library and neither core chapters nor offline replay import it.
lean_lib VersoBlueprintRosettaAnalysis where
  srcDir := "src"
  roots := #[`VersoBlueprint.Rosetta.Analysis]

@[default_target]
lean_exe «vbp» where
  root := `VersoBlueprint.VbpMain
  srcDir := "src"
  supportInterpreter := true

@[test_driver]
lean_lib VersoBlueprintTests where
  srcDir := "tests"
  leanOptions := #[⟨`weak.verso.blueprint.project, "blueprintFixtures"⟩, ⟨`weak.verso.blueprint.standardPolicy, false⟩]
  -- Coarse test-library wiring keeps both non-Lean fixture inputs content tracked.
  needs := #[realizationFlagRocqSource, realizationFlagRocqProject]
  roots := #[
    `VersoBlueprintTests.BlueprintValidationLaws.AxiomPolicy,
    `VersoBlueprintTests.BlueprintValidationLaws.AxiomPolicyFixtures,
    `VersoBlueprintTests.BlueprintValidationLaws.AxiomPolicySorryFixture,
    `VersoBlueprintTests.BlueprintSHA256,
    `VersoBlueprintTests.BlueprintMerkle,
    `VersoBlueprintTests.BlueprintSemanticFingerprint,
    `VersoBlueprintTests.BlueprintNativeFixture,
    `VersoBlueprintTests.ReferenceNameAdmission,
    `VersoBlueprintTests.BlueprintCanonicalNativePersistence,
    `VersoBlueprintTests.BlueprintCanonicalSourcePersistence,
    `VersoBlueprintTests.BlueprintRealizationCapture,
    `VersoBlueprintTests.BlueprintRealizationFlag,
    `VersoBlueprintTests.BlueprintCanonicalSourcePersistence.Conflict,
    `VersoBlueprintTests.BlueprintCanonicalNativePersistence.Conflict,
    `VersoBlueprintTests.BlueprintRealizations,
    `VersoBlueprintTests.BlueprintTranslationPolicy,
    `VersoBlueprintTests.FrontierFixture,
    `VersoBlueprintTests.BlueprintCompletion,
    `VersoBlueprintTests.BlueprintFrontierExcerpt,
    `VersoBlueprintTests.BlueprintOpenWork,
    `VersoBlueprintTests.BlueprintCardLinks,
    `VersoBlueprintTests.BlueprintTranslations,
    `VersoBlueprintTests.BlueprintRealizationAdapter,
    `VersoBlueprintTests.BlueprintExternalDocstring,
    `VersoBlueprintTests.BlueprintRealizationThreeWay,
    `VersoBlueprintTests.BlueprintRealizationDependencies,
    `VersoBlueprintTests.BlueprintRealizationAuthoring,
    `VersoBlueprintTests.BlueprintAssessmentSnapshot,
    `VersoBlueprintTests.BlueprintRealizationDisplay,
    `VersoBlueprintTests.BlueprintRealizationSemantics,
    `VersoBlueprintTests.BlueprintCanonicalSources,
    `VersoBlueprintTests.BlueprintRealizationKernelGraph,
    `VersoBlueprintTests.Blueprint.Support,
    `VersoBlueprintTests.Blueprint.RelationRows,
    `VersoBlueprintTests.BlueprintAssets,
    `VersoBlueprintTests.BlueprintSiteExtensions,
    `VersoBlueprintTests.BlueprintContributions,
    `VersoBlueprintTests.BlueprintImportedContributions,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingProofs,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingProofsReverse,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingStatements,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingMetadata,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingMarkup,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingRust,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingIntents,
    `VersoBlueprintTests.BlueprintImportedContributions.ConflictingIntentsReverse,
    `VersoBlueprintTests.BlueprintImportedContributions.AuthorityForward,
    `VersoBlueprintTests.BlueprintImportedContributions.AuthorityReverse,
    `VersoBlueprintTests.BlueprintAutoDeps,
    `VersoBlueprintTests.BlueprintAttribute,
    `VersoBlueprintTests.BlueprintAttribute.OrderRoundtrip,
    `VersoBlueprintTests.BlueprintAttributeRendering,
    `VersoBlueprintTests.BlueprintPlacementContracts,
    `VersoBlueprintTests.BlueprintAttributeLateRendering,
    `VersoBlueprintTests.BlueprintBlockFolding,
    `VersoBlueprintTests.BlueprintCodeRenderMatrix,
    `VersoBlueprintTests.BlueprintDocstringReferences,
    `VersoBlueprintTests.BlueprintImportedDuplicates.Direct,
    `VersoBlueprintTests.BlueprintImportedDuplicates.ProviderA,
    `VersoBlueprintTests.BlueprintImportedDuplicates.ProviderB,
    `VersoBlueprintTests.BlueprintImportedDuplicates.Reexport,
    `VersoBlueprintTests.BlueprintImportedDuplicates.Transitive,
    `VersoBlueprintTests.BlueprintExternalHeadingStatus,
    `VersoBlueprintTests.BlueprintGraft,
    `VersoBlueprintTests.BlueprintGraph,
    `VersoBlueprintTests.BlueprintHeaderExtras,
    `VersoBlueprintTests.BlueprintInformal,
    `VersoBlueprintTests.BlueprintProofLeanRefs,
    `VersoBlueprintTests.BlueprintProofLeanRefs.Roundtrip,
    `VersoBlueprintTests.BlueprintInlinePrecision,
    `VersoBlueprintTests.BlueprintLinkHover,
    `VersoBlueprintTests.BlueprintPreviewBody,
    `VersoBlueprintTests.BlueprintMainWrapper,
    `VersoBlueprintTests.BlueprintPreviewResources,
    `VersoBlueprintTests.BlueprintMathLint,
    `VersoBlueprintTests.BlueprintMetadataPanel,
    `VersoBlueprintTests.BlueprintIssueUrl,
    `VersoBlueprintTests.BlueprintNumbering,
    `VersoBlueprintTests.BlueprintSlides,
    `VersoBlueprintTests.BlueprintPageUiCore,
    `VersoBlueprintTests.BlueprintPreviewPanels,
    `VersoBlueprintTests.BlueprintPreviewSchema,
    `VersoBlueprintTests.BlueprintPreviewSource,
    `VersoBlueprintTests.BlueprintWidget,
    `VersoBlueprintTests.BlueprintWidgetDocument,
    `VersoBlueprintTests.BlueprintPreviewWiring,
    `VersoBlueprintTests.BlueprintSource,
    `VersoBlueprintTests.SorryImport.Provider,
    `VersoBlueprintTests.SorryImport.Consumer,
    `VersoBlueprintTests.SorryImport.Classification,
    `VersoBlueprintTests.SorryImport.PrivateBoundary,
    `VersoBlueprintTests.SorryImport.PrivateProvider,
    `VersoBlueprintTests.SorryImport.Captured,
    `VersoBlueprintTests.SorryImport.CapturedConsumer,
    `VersoBlueprintTests.ModuleUserBlueprint.Formalization,
    `VersoBlueprintTests.ModuleUserBlueprint.Chapter,
    `VersoBlueprintTests.ModuleUserBlueprint.PlainSiblingChapter,
    `VersoBlueprintTests.ModuleUserBlueprint.Capture,
    `VersoBlueprintTests.ModuleUserBlueprint.ModuleGeneratorSoundness,
    `VersoBlueprintTests.BlueprintSourceIdentity,
    `VersoBlueprintTests.BlueprintRustCode,
    `VersoBlueprintTests.BlueprintForeignCodeLarge,
    `VersoBlueprintTests.BlueprintIsabelleRosetta,
    `VersoBlueprintTests.BlueprintSummaryLinks,
    `VersoBlueprintTests.BlueprintSummaryStatus,
    `VersoBlueprintTests.BlueprintTeXCleanup,
    `VersoBlueprintTests.BlueprintTexMacros,
    `VersoBlueprintTests.BlueprintExternalMarkup,
    `VersoBlueprintTests.ExternalDeclRender,
    `VersoBlueprintTests.DeclSnippet,
    `VersoBlueprintTests.RuntimeCache,
    `VersoBlueprintTests.SerializedExtension,
    `VersoBlueprintTests.TestBlueprintRegistry,
    `VersoBlueprintTests.TestBlueprintRegistryMeta,
    `VersoBlueprintTests.TestBlueprintRegistryChecks,
    `VersoBlueprintTests.TestBlueprintRegistryCoverage,
    `VersoBlueprintTests.Vbp
  ]

-- Optional native scaling probe; not part of normal builds or the test driver.
lean_exe «blueprint-contribution-bench» where
  root := `BlueprintContributionBench
  srcDir := "tests"
  moreLeancArgs := #["-O3"]

-- Rosetta integration examples and checks (not default targets).
lean_lib RosettaDocs where
  srcDir := "tests"
  roots := #[`RosettaDocs.Plain, `RosettaDocs.Blueprint, `RosettaDocs.ForeignPanels,
    `RosettaDocs.ForeignOnly, `RosettaDocs.Site, `RosettaDocs.ForeignPanelsSite,
    `RosettaDocs.ForeignOnlySite]

lean_exe «rosetta-docs» where
  root := `RosettaDocsMain
  srcDir := "tests"

lean_lib IsabelleBlueprint where
  srcDir := "tests"
  roots := #[`IsabelleBlueprint.Document, `IsabelleBlueprint.Site]

lean_exe «isabelle-blueprint-docs» where
  root := `IsabelleBlueprintMain
  srcDir := "tests"
  supportInterpreter := true
