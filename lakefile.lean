import Lake
open Lake DSL

-- Pin the matching Lean 4.37-rc1 dependency stack.
-- Rosetta owns the protocol client and Verso bridge in its standalone repository.
def rosettaRepository := "https://github.com/ejgallego/rosetta.git"
def rosettaRevision := "097c0f5ada4e955e80c5140e166f0c00c4e44333"
-- Pin the core directly: inherited workspace-relative path entries are not
-- portable when VBP itself is consumed as a path dependency in another project.
require rosetta from git rosettaRepository @ rosettaRevision
require «verso-rosetta» from git rosettaRepository @ rosettaRevision / "verso"

require verso from git "https://github.com/leanprover/verso"@"v4.37.0-rc1"
require «verso-slides» from git "https://github.com/leanprover/verso-slides"@"v4.37.0-rc1"
require subverso from git "https://github.com/leanprover/subverso"@"verso-v4.37.0-rc1"
require proofwidgets from git "https://github.com/leanprover-community/ProofWidgets4"@"v0.0.121"
require lean_vir from git "https://github.com/ejgallego/lean-vir"@"v4.37.0-rc1"

package VersoBlueprint where
  leanOptions := #[⟨`experimental.module, true⟩]

lean_lib RosettaDocs where
  srcDir := "tests"
  roots := #[`RosettaDocs.Plain, `RosettaDocs.Blueprint]

lean_exe «rosetta-docs» where
  srcDir := "tests"
  root := `RosettaDocsMain

input_dir embeddedBlueprintAssets where
  path := "src/VersoBlueprint"
  text := true
  filter := .extension <| .mem #["css", "js", "mjs"]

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

-- Optional VIR resource API; neither the core library nor generator imports it.
lean_lib VersoBlueprintVir where
  srcDir := "src"
  roots := #[`VersoBlueprintVir]

lean_lib VersoBlueprintVirClientTests where
  srcDir := "tests"
  roots := #[`VersoBlueprintVirClientTests.Program]

lean_lib VersoBlueprintVirClientResources where
  srcDir := "tests"
  roots := #[`VersoBlueprintVirClientTests.Resources]
  needs := #[`+VersoBlueprintVirClientTests.Program:virResourcePack]

lean_exe «vir-client-example» where
  srcDir := "tests"
  root := `VirClientExampleMain

-- Opt-in generator integration for saved Rosetta analysis.
lean_lib VersoBlueprintRosetta where
  srcDir := "src"
  roots := #[`VersoBlueprintRosetta]

-- Blueprint core library.
@[default_target]
lean_lib VersoBlueprint where
  srcDir := "src"
  roots := #[`VersoBlueprint]
  precompileModules := true
  needs := #[embeddedBlueprintAssets, blueprintMathJs, mathLintWorkerJs]

@[default_target]
lean_exe «vbp» where
  root := `VersoBlueprint.VbpMain
  srcDir := "src"
  supportInterpreter := true

@[default_target, test_driver]
lean_lib VersoBlueprintTests where
  srcDir := "tests"
  leanOptions := #[⟨`weak.verso.blueprint.project, "blueprintFixtures"⟩]
  -- Coarse test-library wiring keeps both non-Lean fixture inputs content tracked.
  needs := #[realizationFlagRocqSource, realizationFlagRocqProject]
  roots := #[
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
    `VersoBlueprintTests.BlueprintTranslations,
    `VersoBlueprintTests.BlueprintRealizationAdapter,
    `VersoBlueprintTests.BlueprintExternalDocstring,
    `VersoBlueprintTests.BlueprintRealizationThreeWay,
    `VersoBlueprintTests.BlueprintRealizationDependencies,
    `VersoBlueprintTests.BlueprintRealizationAuthoring,
    `VersoBlueprintTests.BlueprintAssessmentSnapshot,
    `VersoBlueprintTests.BlueprintRealizationSemantics,
    `VersoBlueprintTests.BlueprintCanonicalSources,
    `VersoBlueprintTests.BlueprintRealizationKernelGraph,
    `VersoBlueprintTests.Blueprint.Support,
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
    `VersoBlueprintTests.BlueprintHeaderExtras,
    `VersoBlueprintTests.BlueprintInformal,
    `VersoBlueprintTests.BlueprintProofLeanRefs,
    `VersoBlueprintTests.BlueprintProofLeanRefs.Roundtrip,
    `VersoBlueprintTests.BlueprintInlinePrecision,
    `VersoBlueprintTests.BlueprintLinkHover,
    `VersoBlueprintTests.BlueprintMainWrapper,
    `VersoBlueprintTests.BlueprintPreviewResources,
    `VersoBlueprintTests.BlueprintMathLint,
    `VersoBlueprintTests.BlueprintMetadataPanel,
    `VersoBlueprintTests.BlueprintIssueUrl,
    `VersoBlueprintTests.BlueprintNumbering,
    `VersoBlueprintTests.BlueprintSlides,
    `VersoBlueprintTests.BlueprintPreviewPanels,
    `VersoBlueprintTests.BlueprintPreviewSchema,
    `VersoBlueprintTests.BlueprintPreviewSource,
    `VersoBlueprintTests.BlueprintPreviewWiring,
    `VersoBlueprintTests.BlueprintSource,
    `VersoBlueprintTests.SorryImport.Provider,
    `VersoBlueprintTests.SorryImport.Consumer,
    `VersoBlueprintTests.SorryImport.Classification,
    `VersoBlueprintTests.SorryImport.PrivateBoundary,
    `VersoBlueprintTests.SorryImport.PrivateProvider,
    `VersoBlueprintTests.SorryImport.Captured,
    `VersoBlueprintTests.SorryImport.CapturedConsumer,
    `VersoBlueprintTests.BlueprintSourceIdentity,
    `VersoBlueprintTests.BlueprintRustCode,
    `VersoBlueprintTests.BlueprintSummaryLinks,
    `VersoBlueprintTests.BlueprintSummaryStatus,
    `VersoBlueprintTests.BlueprintTeXCleanup,
    `VersoBlueprintTests.BlueprintTexMacros,
    `VersoBlueprintTests.BlueprintExternalMarkup,
    `VersoBlueprintTests.ExternalDeclRender,
    `VersoBlueprintTests.RuntimeCache,
    `VersoBlueprintTests.SerializedExtension,
    `VersoBlueprintTests.TestBlueprintRegistryMeta,
    `VersoBlueprintTests.TestBlueprintRegistryChecks,
    `VersoBlueprintTests.TestBlueprintRegistryCoverage,
    `VersoBlueprintTests.Vbp
  ]

lean_lib VersoBlueprintTestDocs where
  srcDir := "tests"
  roots := #[`VersoBlueprintTests.TestBlueprintRegistry]

lean_exe «blueprint-test-docs» where
  root := `BlueprintTestDocsMain
  srcDir := "tests"
  supportInterpreter := true

-- Optional native scaling probe; not part of normal builds or the test driver.
lean_exe «blueprint-contribution-bench» where
  root := `BlueprintContributionBench
  srcDir := "tests"
  moreLeancArgs := #["-O3"]
