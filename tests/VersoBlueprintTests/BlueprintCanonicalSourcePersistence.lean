/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintCanonicalSourcePersistence.Owner
import VersoBlueprintTests.BlueprintCanonicalSourcePersistence.Attachment
import VersoBlueprintTests.BlueprintCanonicalNativePersistence.Harness

open Lean Informal SourceData

-- Old source/dependency constructor slots really are gone; these are not aliases.
#check_failure (fun (input : Data.NodeContribution) => input.statementBody)
#check_failure (fun (input : Data.NodeContribution) => input.literateCodes)
#check_failure (fun (input : Registration) => input.proofUses)
#check_failure (fun (input : Registration) => input.rustCode)

run_cmd Lean.Elab.Command.liftCoreM do
  let label := Name.mkSimple "storage.source"
  let state := Environment.informalExt.getState (← getEnv)
  let registrations := (state.nodeRegistrations.getD label {}).registrations
  let sources := registrations.flatMap (·.sources)
  let uses := registrations.flatMap (·.uses)
  let autoDeps := registrations.flatMap (·.autoDeps)
  let some resolvedNode ← Environment.getNodeInventory? label | throwError "Missing resolved storage.source node"
  let resolvedUses := resolvedNode.uses
  unless sources.size == 8 && state.importedConflicts.isEmpty &&
      state.nodeRegistrations.all (fun _ pending => pending.localRegistrations.isEmpty) do
    throwError "Diamond import duplicated a source or re-exported imported registrations"
  unless sources.all (fun source => source.context.project == `blueprintFixtures &&
      source.destination.realization.node == label &&
      source.source.ok && source.source.location.any (·.path.endsWith ".lean") &&
      source.document.path.startsWith "module:") do
    throwError "Owning document, project, destination or UTF-16 source location was lost"
  let ownerPath := SourceData.modulePath `VersoBlueprintTests.BlueprintCanonicalSourcePersistence.Owner
  let attachmentPath := SourceData.modulePath `VersoBlueprintTests.BlueprintCanonicalSourcePersistence.Attachment
  unless sources.all (fun source => source.document.path == ownerPath || source.document.path == attachmentPath) do
    throwError "Consumer module replaced the owning source path"
  unless sources.any (fun source => source.destination == ⟨⟨label, `blueprintFixtures, `verso⟩, some `statement⟩) &&
      sources.any (fun source => source.destination == ⟨⟨label, `blueprintFixtures, `verso⟩, some `proof⟩) &&
      sources.any (fun source => source.destination == ⟨⟨label, `blueprintFixtures, `lean⟩, none⟩) do
    throwError "Realization and facet identities were flattened"
  unless sources.any (fun source =>
      source.destination == ⟨⟨label, `rocqTranslation, `rocq⟩, some `implementation⟩ &&
      source.context.system == some `rocq && source.document.path == attachmentPath &&
      (match source.payload with
      | .text raw _ => raw == "Definition flag_identity (b : bool) := b."
      | _ => false)) do
    throwError "Imported Rocq source bytes or their named destination were lost"
  unless uses.any (fun use => use.reference.label == Name.mkSimple "storage.forward" &&
      use.sourceAxis == `statement && use.source.format == `verso && use.reference.origin == .manual) &&
      autoDeps.any (fun spec => spec.base.node == label && spec.base.format == `lean &&
        spec.decls.any (fun decl => decl.name == `storedInline && decl.bodyRole == `implementation)) &&
      resolvedUses.any (fun use => use.reference.label == Name.mkSimple "storage.native" &&
      use.sourceAxis == `proof && use.source.role == `implementation && use.source.format == `lean && use.reference.origin == .automatic) &&
      uses.any (fun use => use.reference.label == Name.mkSimple "storage.native" &&
      use.sourceAxis == `proof && use.source.format == `verso && use.reference.intent == .technical) &&
      uses.any (fun use => use.reference.label == Name.mkSimple "storage.tagged" &&
      use.source.format == `verso && use.reference.origin == .automatic && use.reference.intent == .auxiliary) do
    throwError "Shared forward references, scoped inference or proof intent were lost"
  let inline := nativeNames #[] sources
  unless inline == #[`storedInline] && (← Environment.attachmentsForLeanDecl `storedInline).map (·.node) == #[label] do
    throwError "Inline declaration membership/index was lost"
  let rust := sources.filterMap fun source =>
    if source.context.system != some `rust then none
    else match source.payload with | .text raw _ => some raw | _ => none
  unless rust == #["fn example() -> &'static str { \"𝒫::bad»name\" }\n"] do
    throwError "Original Rust text changed: {repr rust}"
  let markup := sources.filterMap fun source => match source.payload with | .markup value _ => some value | _ => none
  unless markup.size == 3 && markup[0]!.raw == "\\forall x,\\;𝒫(x)\n" &&
      markup[1]!.raw == "**𝒫** and `foreign::name.with.dot»tail`\n" &&
      markup[0]!.slot == "body.with.dot" && markup[1]!.slot == "body.with.dot" &&
      markup[2]!.slot == "indented" && markup[2]!.raw == "A second TeX source in the same file.\n" &&
      markup[0]!.location == some { path := "paper.tex", range := {
        start := ⟨2, 3⟩, «end» := ⟨2, 12⟩ } } && markup[1]!.location.isNone do
    throwError "Raw markup or authored external location changed: {repr markup}"
  let oldEnv ← getEnv
  try
    withOptions (fun opts => opts.set `verso.blueprint.project "differentQueryProject") do
      unless reprStr state == reprStr (Environment.informalExt.getState (← getEnv)) do
        throwError "Query-site project option relabeled stored sources"
    let source := sources[0]!

    -- Distinct language realizations/facets coexist without collapsing into
    -- old Rust/Lean slots. Keep both source documents and the scoped use, and
    -- ensure adding them does not drop the existing Lean index.
    let beforeForeignSource ← getEnv
    try
      let rustContext : Realizations.Context := ⟨some `rust, `blueprintFixtures⟩
      let rustKey : Realizations.RealizationBase := ⟨label, `rustTranslation, `rust⟩
      let rustSource : SourceData.SourceSelection := {
        destination := ⟨rustKey, some `implementation⟩
        document := ⟨rustContext, "src/lib.rs"⟩
        source := .unavailable "Foreign fixture bytes are present without a provider range"
        payload := .text "pub fn value() -> u8 { 1 }" }
      let rocqContext : Realizations.Context := ⟨some `rocq, `blueprintFixtures⟩
      let rocqKey : Realizations.RealizationBase := ⟨label, `rocqTranslation, `rocq⟩
      let rocqSource : SourceData.SourceSelection := {
        destination := ⟨rocqKey, some `proof⟩
        document := ⟨rocqContext, "theories/Flag.v"⟩
        source := .unavailable "Foreign fixture bytes are present without a provider range"
        payload := .text "Theorem flag_involutive : forall x, flag (flag x) = x." }
      let scopedUse : Realizations.AuthoredUse := {
        source := rustKey.keyFor `implementation
        target := .exact ⟨`storage.native, `blueprintFixtures, `lean, `statement⟩
        origin := .automatic, intent := .technical }
      let some foreignNode ← Environment.contribute label {
        sources := #[rustSource, rocqSource]
        uses := #[scopedUse] }
          | throwError "Distinct language realization/facet sources were rejected"
      let retainedSources := foreignNode.sources.filterMap fun stored =>
        match stored.payload with
        | .text raw _ => some (stored.destination, stored.document, raw)
        | _ => none
      unless retainedSources.contains (rustSource.destination, rustSource.document, "pub fn value() -> u8 { 1 }") &&
          retainedSources.contains (rocqSource.destination, rocqSource.document, "Theorem flag_involutive : forall x, flag (flag x) = x.") &&
          foreignNode.uses.contains scopedUse && foreignNode.leanDecls.contains `storedInline &&
          (← Environment.attachmentsForLeanDecl `storedInline).map (·.node) == #[label] do
        throwError "A keyed foreign source or scoped use was lost, or the existing Lean declaration index changed"
    finally
      setEnv beforeForeignSource

    CanonicalNativePersistence.rejected "source-destination-mismatch" <|
      Environment.contribute label { sources := #[{ source with
        destination := ⟨⟨`sibling, `blueprintFixtures, `verso⟩, some `statement⟩ }] }
    -- Empty source payload avoids a duplicate-body failure, reaching context validation.
    CanonicalNativePersistence.rejected "source-context-mismatch" <|
      Environment.contribute label { sources := #[{ source with
        document := ⟨⟨none, `otherProject⟩, source.document.path⟩
        payload := .prose default }] }
    CanonicalNativePersistence.rejected "source-document-context" <|
      Environment.contribute label { sources := #[{ source with
        document := ⟨⟨none, .anonymous⟩, source.document.path⟩
        payload := .prose default }] }
    CanonicalNativePersistence.rejected "invalid-use-destination" <|
      Environment.contribute label { uses := #[{
        source := ⟨`sibling, `blueprintFixtures, `verso, `proof⟩, target := .bare `target .complete }] }
    -- Public registration rejects docstrings targeting a proof role.
    let freshLabel := Name.mkSimple "storage.docstring.destination.control"
    CanonicalNativePersistence.rejected "invalid-docstring-adoption" <|
      Environment.contribute freshLabel { sources := #[{ source with
        destination := ⟨⟨freshLabel, `blueprintFixtures, `docstring⟩, some `proof⟩
        document := ⟨⟨none, `blueprintFixtures⟩, source.document.path⟩
        payload := .attachedDocstring {
          consumerModule := ← getMainModule, canonical := `storedInline, moduleName := `Owner, package := none } }] }
    CanonicalNativePersistence.rejected "invalid-own-docstring" <|
      Environment.contribute freshLabel { sources := #[{ source with
        destination := ⟨⟨freshLabel, `blueprintFixtures, `docstring⟩, some `proof⟩
        document := ⟨⟨none, `blueprintFixtures⟩, source.document.path⟩
        payload := .ownDocstring { moduleName := ← getMainModule, canonical := `storedInline } }] }
    -- A source/native context mismatch also rejects when each group is valid alone.
    let leanSource := (sources.find? (·.context.system == some `lean)).get!
    CanonicalNativePersistence.rejected "source-context-mismatch" <|
      Environment.contributeRecord {
        id := ⟨← getMainModule, `test, label, 1, 0⟩, label, priority := none, source := none
        nativeAssociations := #[{
          realization := ⟨label, `blueprintFixtures, `lean⟩, context := ⟨some `lean, `otherProject⟩, placement := `statement
          reference := Data.ExternalRef.ofName `storedInline }] } {}
    unless leanSource.destination.role == none do throwError "Control missed inline input"
  finally
    setEnv oldEnv

-- Pure `State.exportEntries` is total (no panic when `inventory` is empty),
-- uses `NodeRegistrations.resolvedOwnerModule`, and round-trips the authored owner module via
-- `State.collectImportedEntry` without a stored `authored` flag on `Entry.node`.
run_cmd Lean.Elab.Command.liftCoreM do
  let label := Name.mkSimple "export.totality"
  let authoredReg : SourceData.Registration := { introduces := true, kind := some .theorem }
  let pending : Environment.NodeRegistrations := {
    registrations := #[authoredReg]
    localRegistrations := #[authoredReg]
    ownerModule := `ImportedMod
    contributors := #[`ImportedMod, `AuthorMod]
    conceptIntroducer? := some `AuthorMod }
  let handCrafted : Environment.State := {
    nodeRegistrations := ({} : NameMap _).insert label pending }
  let entries := handCrafted.exportEntries `AuthorMod
  unless entries.size == 1 do
    throwError "Expected one exported node entry, got {entries.size}"
  let imported := (entries.foldl (init := ({} : Environment.State))
    (fun st e => st.collectImportedEntry e)).reassembleImported
  let some importedNode := imported.inventory.get? label
    | throwError "Reassembled export dropped node '{label}'"
  let importedPending := imported.nodeRegistrations.getD label {}
  unless importedNode.ownerModule == `AuthorMod && importedPending.conceptIntroducer? == some `AuthorMod &&
      importedPending.localRegistrations.isEmpty do
    throwError "Export/import round-trip lost the resolved owner module or leaked localRegistrations"
