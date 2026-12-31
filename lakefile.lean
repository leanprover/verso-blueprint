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
  leanOptions := #[⟨`experimental.module, true⟩]

input_dir embeddedBlueprintAssets where
  path := "src/VersoBlueprint"
  text := true
  filter := .extension <| .mem #["css", "js", "mjs", "txt"]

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

lean_exe «manifest-resolver-oracle» where
  srcDir := "tests"
  root := `ManifestResolverOracle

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
    `VersoBlueprintVir.GraphDot,
    `VersoBlueprintVir.PageUi.Dom,
    `VersoBlueprintVir.Manifest,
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
  needs := #[`+VersoBlueprintVir.Program:virResourcePack]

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
  needs := #[`+VersoBlueprintVir.Widget.Program:virResourcePack,
    `+VersoBlueprintVir.Widget.Preview:virResourcePack]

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
  needs := #[`+VersoBlueprintVirClientTests.Program:virResourcePack]

lean_exe «vir-client-example» where
  srcDir := "tests"
  root := `VirClientExampleMain
  needs := #[externalMarkupExampleAssets, externalMarkupSelectionCases]

-- Blueprint core library.
@[default_target]
lean_lib VersoBlueprint where
  srcDir := "src"
  roots := #[`VersoBlueprint]
  precompileModules := true
  needs := #[embeddedBlueprintAssets, blueprintMathJs, mathLintWorkerJs, lakeConfigReader]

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
    `VersoBlueprintRuntime.GraphDot,
    `VersoBlueprintRuntime.PreviewBody,
    `VersoBlueprintRuntime.ManifestDefaults,
    `VersoBlueprintRuntime.ManifestPolicy,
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
  roots := #[`VersoBlueprint.LakeWorkspace, `VersoBlueprint.VbpMain]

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
    `VersoBlueprintTests.BlueprintGraphDotParity,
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
