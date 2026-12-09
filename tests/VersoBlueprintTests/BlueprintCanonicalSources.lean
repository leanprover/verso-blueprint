/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Data
import VersoBlueprint.SourceData
import VersoBlueprint.Realizations.Capture
import VersoBlueprint.Realizations.NativeSource
import VersoBlueprintTests.BlueprintRealizationAdapter.Provider

/-! Structural raw-input controls, not provider/checker success. Native snapshots
below are explicit synthetic metadata. No proof, test or review is certified by
these constructors or diagnostics; the complete registration/capture boundary
still owns producer collision/import/admission and current native checking. -/

open Lean Informal Realizations SourceData

-- Canonical nodes have keyed inventories rather than fixed language slots or a
-- completion setter. Realizations.Node is the language-independent concept.
#check_failure (fun (node : Data.NodeInventory) => node.statement)
#check_failure (fun (node : Data.NodeInventory) => node.proof)
#check_failure (fun (node : Data.NodeInventory) => node.externalRefs)
#check_failure (fun (node : Data.NodeInventory) => node.proofExternalRefs)
#check_failure (fun (node : Data.NodeInventory) => node.literateCodes)
#check_failure (fun (node : Data.NodeInventory) => node.rustCode)
#check_failure (fun (node : Data.NodeInventory) => node.externalMarkup)
#check_failure (fun (node : Data.NodeInventory) => node.blueprintAttributeAttachments)
#check_failure (fun (node : Realizations.Node) => node.complete)

namespace VersoBlueprintTests.BlueprintCanonicalSources

private def ensure (condition : Bool) (message : String) : IO Unit :=
  unless condition do throw <| IO.userError message

private def has (issues : Array Diagnostic) (code : String) : Bool := issues.any (·.code == code)

private def node := `canonicalExample
private def context : Context := ⟨some `lean, `canonicalProject⟩
private def key : RealizationBase := ⟨node, `implementation, `lean⟩
private def statementKey : RealizationKey := key.keyFor `statement
private def proofKey : RealizationKey := key.keyFor `proof
private def document : DocumentKey := ⟨context, "Canonical.lean"⟩
private def model : Realization := {
  key := statementKey, context, body := .materialized #[] #[document] }
private def proofModel : Realization := {
  key := proofKey, context, body := .materialized #[] #[document] }

#eval show IO Unit from do
  let metadata : Data.NodeMetadata := {
    kind := .theorem, kindIsExplicit := true, count := 7
    parent := some `home, priority := some "high", owner := some `author
    tags := #["first", "second"], effort := some "small"
    prUrl := some "https://example.invalid/pr", issueUrl := some "https://example.invalid/issue" }
  let registered : Data.NodeInventory := { toNodeMetadata := metadata }
  let concept := registered.toConcept node "Canonical concept"
  ensure (concept.toNodeMetadata == metadata && concept.label == node && concept.title == "Canonical concept")
    "The pure node must retain the same accepted metadata projection, including every shared field"

#eval show IO Unit from do
  let source : SourceSelection := {
    destination := ⟨key, some `statement⟩, document
    source := Data.SourceLocationResult.unavailable "Structural fixture has no source lookup"
    payload := .text "Structural source fixture" }
  let model := { model with body := .materialized model.declarations #[source.selectedDocumentKey] }
  ensure ((source.issues node model).isEmpty) "An explicitly unavailable location is retained, not fabricated"
  ensure (has (({ source with document := { document with context := ⟨some `lean, `otherProject⟩ } } : SourceSelection).issues node model)
    "source-context-mismatch") "A same-spelled declaration from another project is not this source"
  ensure (has (({ source with document := { document with context := ⟨some `lean, .anonymous⟩ } } : SourceSelection).issues node model)
    "source-document-context") "The single source context must identify an explicit project"
  ensure (has (({ source with destination := ⟨⟨`otherNode, key.origin, `lean⟩, some `statement⟩ } : SourceSelection).issues node model)
    "source-destination-mismatch") "Source selections cannot leak across concept identity"
  ensure (has (({ source with destination := ⟨key, some `missing⟩ } : SourceSelection).issues node model)
    "source-role-mismatch") "A raw source slot without a direct realization role remains unavailable"
  ensure (has (source.issues node { model with body := .materialized model.declarations #[] })
    "source-document-membership") "Composed definitions cannot discard a source document"
  ensure (has (({ source with source := { ok := true } } : SourceSelection).issues node model)
    "invalid-source-location") "Source presence without a location is not a valid source result"
  let rocq : Context := ⟨some `rocq, context.project⟩
  let rocqDocument : DocumentKey := ⟨rocq, "Flag.v"⟩
  let foreign : SourceSelection := { source with
    document := rocqDocument
    payload := .text "Module::symbol.with-dot»name is original foreign text" }
  let foreignModel : Realization := {
    key := foreign.destination.keyFor `statement
    context := rocq
    body := .materialized #[] #[foreign.selectedDocumentKey]
  }
  ensure ((foreign.issues node foreignModel).isEmpty) "Foreign spelling requires no Lean name interpretation"
  let .text raw := foreign.payload | throw <| IO.userError "Foreign payload changed kind"
  ensure (raw == "Module::symbol.with-dot»name is original foreign text") "Original foreign bytes must remain intact"
  ensure (has (({ foreign with payload := .leanInline default } : SourceSelection).issues node foreignModel)
    "source-payload-context") "Compiled Lean payload cannot be relabeled as foreign code"

#eval show IO Unit from do
  let association : NativeAssociation := {
    realization := key, context, placement := `statement
    reference := { Data.ExternalRef.ofName `SyntheticNative with present := false } }
  ensure ((association.rawIssues node).isEmpty && !association.reference.present)
    "Raw missing native associations remain discoverable; this is no successful declaration lookup"
  ensure (has (({ association with placement := .anonymous } : NativeAssociation).rawIssues node) "unknown-native-placement")
    "A native association needs an explicit presentation placement"
  -- Roles come from the checked declaration; placement is presentation only.
  let name := association.reference.canonical
  ensure (declarationRoles #[association] #[] #[`statement, `proof] name == #[`proof, `statement])
    "A checked theorem contributes both roles wherever it is placed"
  ensure (declarationRoles #[{ association with placement := `proof }] #[] #[`implementation] name == #[`implementation])
    "A checked definition placed under a proof is an implementation, not a proof"
  ensure (declarationRoles #[association] #[] #[] name == #[`statement])
    "An unclassified declaration stays visible at its placement"
  ensure (declarationRoles #[{ association with placement := `body }] #[] #[] name == #[`body])
    "An arbitrary placement is retained for an unclassified declaration"
  ensure (has (({ association with realization := ⟨`sibling, key.origin, `lean⟩ } : NativeAssociation).rawIssues node)
    "source-destination-mismatch") "Native associations must retain their enclosing concept"
  let foreignContext : Context := ⟨some `rust, context.project⟩
  ensure (has (({ association with context := foreignContext } : NativeAssociation).rawIssues node)
    "wrong-native-context") "Foreign identity never enters Lean association handling"
  -- Retain the original typed Name, including metadata requiring the later
  -- selected-name admission gate. These structural checks do not replace #499.
  let internal := Name.str `SyntheticNative "bad»name"
  let retained := { association with reference := { association.reference with canonical := internal } }
  ensure ((retained.rawIssues node).isEmpty && retained.reference.canonical == internal)
    "Raw native identity must not be normalized by source construction; name admission remains separate"

#eval show IO Unit from do
  let shared : UseDeclaration := {
    node, axis := `proof, reference := { label := `unfinishedTarget, origin := .manual, intent := .technical } }
  ensure ((shared.issues node #[]).isEmpty) "Shared constraints do not invent a realization selection"
  let inferred := { shared with owner := .realization key.origin key.format none, reference := { shared.reference with origin := .automatic } }
  ensure ((inferred.issues node #[proofModel]).isEmpty && inferred.reference.intent == .technical)
    "Realization scope is explicit and independent of manual/automatic metadata"
  let manualScoped := { inferred with reference := { inferred.reference with origin := .manual } }
  ensure ((manualScoped.issues node #[proofModel, proofModel]).isEmpty) "Exact model replay creates no selection ambiguity"
  ensure (has (inferred.issues node #[]) "missing-use-realization") "Missing source realization remains diagnostic"
  ensure (has (inferred.issues node #[proofModel, { proofModel with context := ⟨some `lean, `otherProject⟩ }]) "ambiguous-use-realization")
    "Competing realization contexts cannot select a winner"
  ensure (has (({ inferred with owner := .realization key.origin key.format (some `missing) } : UseDeclaration).issues node #[proofModel]) "missing-use-realization")
    "A scoped edge must name an existing realization for its role"
  ensure (has (({ shared with node := `sibling } : UseDeclaration).issues node #[proofModel]) "use-destination-mismatch")
    "Use scope cannot leak across concepts"
  ensure (shared.reference.label == inferred.reference.label && shared.axis == inferred.axis)
    "Source validation preserves the original unresolved target and axis"

-- Raw node storage keeps producer-selected source slots distinct. Display
-- accessors may select a view, but never rewrite the authored destination or
-- collapse shared and realization-scoped uses.
#eval show IO Unit from do
  let custom := `authoredVerso
  let alternative := `translatedVerso
  let proseContext : Context := ⟨none, `canonicalProject⟩
  let doc (realization : Name) : DocumentKey :=
    ⟨proseContext, s!"{realization}.vdoc"⟩
  let prose (realization facet : Name) (text : String) : SourceSelection := {
    destination := ⟨⟨node, realization, `verso⟩, some facet⟩
    document := doc realization
    source := .unavailable "Raw preservation fixture; no source lookup"
    payload := .prose { sourceText := some text, blocks := #[.para #[.text text]] } }
  let first := prose custom `statement "Original authored statement"
  let second := prose alternative `commentary "Independent commentary source slot"
  let customKey : RealizationBase := ⟨node, custom, `verso⟩
  let alternativeStatement := { first with destination := ⟨⟨node, alternative, `verso⟩, some `statement⟩ }
  ensure (alternativeStatement.document == first.document &&
      alternativeStatement.selectedDocumentKey != first.selectedDocumentKey)
    "Same-file prose selections retain distinct direct realization ownership"
  let customProof := { first with destination := ⟨customKey, some `proof⟩ }
  ensure (customProof.document == first.document && customProof.selectedDocumentKey != first.selectedDocumentKey)
    "Statement and proof source selections stay distinct when they share one document"
  let customStatement : Realization := {
    key := customKey.keyFor `statement, context := proseContext,
    body := .materialized #[] #[first.selectedDocumentKey] }
  ensure ((first.issues node customStatement).isEmpty)
    "A prose source belongs to its direct statement realization and selected document"
  let wrongOwner := { customStatement with key := (⟨node, alternative, `verso, `statement⟩ : RealizationKey) }
  ensure (has (first.issues node wrongOwner) "source-role-mismatch")
    "A same-file prose source cannot be reassigned to another direct realization"
  let sharedUse : UseDeclaration := {
    node, axis := `statement,
    reference := { label := `sharedTarget, origin := .manual, intent := .technical } }
  let scopedUse : UseDeclaration := {
    node, owner := .realization custom `verso none, axis := `statement,
    reference := { label := `nativeTarget, origin := .automatic, intent := .auxiliary } }
  let registrations : Array Registration := #[{
    sources := #[first, second]
    uses := #[sharedUse, scopedUse] }]
  let stored ← match ({} : Data.NodeInventory).applyRegistrations node registrations with
    | .ok stored => pure stored
    | .error issues => throw <| IO.userError s!"Valid arbitrary source keys were rejected: {repr issues}"
  ensure (stored.sources.map (·.destination) == #[first.destination, second.destination])
    "Distinct authored destinations remain independently stored in order"
  ensure (((stored.proseView custom `verso `statement).any (·.hasBody)) &&
    ((stored.proseView alternative `verso `commentary).any (·.hasBody)))
    "Keyed prose is available only through its exact source realization and slot"
  ensure (stored.uses == #[sharedUse, scopedUse] &&
    stored.uses[0]!.owner == .concept && stored.uses[1]!.owner == .realization custom `verso none)
    "Shared and scoped dependencies retain their explicit scope"
  match ({} : Data.NodeInventory).applyRegistrations node #[{ sources := #[first, prose custom `statement "Conflicting duplicate"] }] with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "Two occupied prose payloads at one exact destination were accepted"

  let register (a b : SourceSelection) :=
    NodeAssembly.assemble node #[{ sources := #[a] }, { sources := #[b] }] []
  let alt := prose alternative `statement "Alternative statement"
  let .error forward := register first alt
    | throw <| IO.userError "Two noncanonical default bodies were accepted"
  let .error reverse := register alt first
    | throw <| IO.userError "Reversing two noncanonical bodies bypassed ambiguity"
  ensure (forward == reverse && forward.any (·.contains "ambiguous-default-prose"))
    "Default prose ambiguity must have the same diagnostic in both orders"
  let ambiguous : Data.NodeInventory := { sources := #[first, alt] }
  ensure ((ambiguous.authoredProseView `statement).isNone &&
    (ambiguous.proseView custom `verso `statement).any (·.hasBody) &&
    (ambiguous.proseView alternative `verso `statement).any (·.hasBody))
    "Ambiguity must leave the default empty and both exact bases addressable"
  let canonical := prose `canonicalProject `statement "Canonical statement"
  for order in #[(canonical, alt), (alt, canonical)] do
    let .ok assembled := register order.1 order.2
      | throw <| IO.userError "A canonical body and an alternative must coexist"
    ensure ((assembled.node.authoredProseView `statement).bind (·.sourceText) == some "Canonical statement" &&
      (assembled.node.proseView alternative `verso `statement).bind (·.sourceText) == some "Alternative statement")
      "Canonical Verso selection must be independent of registration order"

  let registerSequentially (sources : Array SourceSelection) :
      Except (Array String) Environment.State :=
    sources.foldlM (init := {}) fun state source =>
      (state.addNode node `Concept { introduces := true, sources := #[source] } []).map (·.1)
  let capture (state : Environment.State) :=
    Capture.evaluate (Capture.plan (Capture.Raw.ofState state)) {}
  for order in #[#[canonical, first, alt], #[first, canonical, alt],
      #[first, alt, canonical], #[alt, first, canonical]] do
    let state ← IO.ofExcept ((registerSequentially order).mapError reprStr)
    let some inventory := state.inventory.get? node
      | throw <| IO.userError "Sequential registrations lost the label"
    let snapshot ← IO.ofExcept ((capture state).mapError reprStr)
    ensure (inventory.sources.size == 3 &&
      (inventory.authoredProseView `statement).bind (·.sourceText) == some "Canonical statement" &&
      (inventory.proseView custom `verso `statement).bind (·.sourceText) == some "Original authored statement" &&
      (inventory.proseView alternative `verso `statement).bind (·.sourceText) == some "Alternative statement" &&
      order.all fun source => (snapshot.registry.realization? (source.destination.keyFor `statement)).isSome)
      "A sequential registration order lost a realization or selected the wrong default"

  let mut errors := #[]
  for order in #[#[first, alt], #[alt, first]] do
    let state ← IO.ofExcept ((registerSequentially order).mapError reprStr)
    let .error duplicate := state.addNode node `Concept { sources := #[first] } []
      | throw <| IO.userError "An occupied destination should fail immediately during registration"
    ensure (duplicate.any (·.contains "duplicate-source"))
      "Ambiguity deferral must preserve the immediate duplicate-source diagnostic"
    let .error issues := capture state
      | throw <| IO.userError "Capture accepted an ambiguous composed default"
    ensure (issues.any (·.code == DiagnosticCode.ambiguousDefaultProse))
      s!"Wrong composed-default diagnostic: {repr issues}"
    errors := errors.push issues
  ensure (errors[0]? == errors[1]?) "Composed ambiguity diagnostics must be independent of order"

  -- Text payloads have one source per exact raw realization/slot. A different
  -- slot or realization remains an independent source destination; raw bytes
  -- are retained without trimming or using emptiness to select a winner.
  let textSource (language realization facet : Name) (path raw : String) : SourceSelection := {
    destination := ⟨⟨node, realization, language⟩, some facet⟩
    document := ⟨⟨if language == `verso then none else some language, `canonicalProject⟩, path⟩
    source := .unavailable "Raw text fixture; no source lookup"
    payload := .text raw }
  let sameFacetText := textSource `verso custom `statement "statement.txt" "Independent statement source"
  for ordered in #[#[first, sameFacetText], #[sameFacetText, first]] do
    match ({} : Data.NodeInventory).applyRegistrations node #[{ sources := ordered }] with
    | .error _ => pure ()
    | .ok _ => throw <| IO.userError "A prose body and text source shared one exact raw slot"
  let placeholder : SourceSelection := { first with payload := .prose default }
  for ordered in #[#[placeholder, sameFacetText], #[sameFacetText, placeholder]] do
    let mixed ← match ({} : Data.NodeInventory).applyRegistrations node #[{ sources := ordered }] with
      | .ok stored => pure stored
      | .error issues => throw <| IO.userError s!"An empty prose placeholder conflicted with text: {repr issues}"
    ensure (mixed.sources.size == 2 &&
        (mixed.proseView custom `verso `statement).any (fun body => !body.hasBody) &&
        mixed.sources.any (fun source => source.destination == sameFacetText.destination &&
          (match source.payload with | .text raw _ => raw == "Independent statement source" | _ => false)))
      "Missing prose placeholders coexist with text without acquiring body or losing bytes"
  let rustBody := textSource `rust `rust `implementation "src/lib.rs" "pub fn value() -> u8 { 1 }"
  let rustProof := textSource `rust `rust `proof "src/proof.rs" "pub fn proof() -> bool { true }"
  let rocqBody := textSource `rocq `rocq `implementation "theories/Flag.v" "Theorem flag_ok : True."
  let textNode ← match ({} : Data.NodeInventory).applyRegistrations node #[{
      sources := #[rustBody, rustProof, rocqBody] }] with
    | .ok stored => pure stored
    | .error issues => throw <| IO.userError s!"Distinct text destinations were rejected: {repr issues}"
  let textDestinations := textNode.sources.filterMap fun source =>
    match source.payload with
    | .text raw _ => some (source.destination, source.document, raw)
    | _ => none
  ensure (textDestinations.size == 3 && textDestinations.contains
      (rustBody.destination, rustBody.document, "pub fn value() -> u8 { 1 }") &&
      textDestinations.contains (rustProof.destination, rustProof.document, "pub fn proof() -> bool { true }") &&
      textDestinations.contains (rocqBody.destination, rocqBody.document, "Theorem flag_ok : True."))
    "Different raw slots and realizations retain their exact text, context and document"
  let duplicateText := textSource `rust `rust `implementation "src/other.rs" "pub fn different() -> u8 { 3 }"
  match ({} : Data.NodeInventory).applyRegistrations node #[{ sources := #[rustBody, duplicateText] }] with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "Two text payloads at one exact raw slot were accepted"
  let emptyRustBody := textSource `rust `rust `implementation "src/placeholder.rs" ""
  let emptyNode ← match ({} : Data.NodeInventory).applyRegistrations node #[{ sources := #[emptyRustBody] }] with
    | .ok stored => pure stored
    | .error issues => throw <| IO.userError s!"An empty text payload was rejected: {repr issues}"
  ensure (emptyNode.sources.any fun source => source.document == emptyRustBody.document &&
      match source.payload with | .text raw _ => raw.isEmpty | _ => false)
    "An empty text payload remains visible byte-for-byte"
  match ({} : Data.NodeInventory).applyRegistrations node #[{ sources := #[emptyRustBody, rustBody] }] with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "An empty text payload and a second payload shared one exact raw slot"

  -- Markup slot identity is scoped to the exact raw source destination, independent
  -- of document path. Different slots coexist; the same slot is a conflict.
  let texContext : Context := ⟨none, `canonicalProject⟩
  let texDocument (path : String) : DocumentKey := ⟨texContext, path⟩
  let markupSource (path slot raw : String) : SourceSelection := {
    destination := ⟨⟨node, `blueprintFixtures, `tex⟩, some `statement⟩
    document := texDocument path
    source := .unavailable "Raw markup fixture; no source lookup"
    payload := .markup { language := .tex, slot, raw } }
  let texMain := markupSource "paper-a.tex" "statement" "\\forall x, P(x)"
  let texProof := markupSource "paper-a.tex" "proof" "by induction"
  let texMainElsewhere := markupSource "paper-b.tex" "statement" "\\forall x, Q(x)"
  let markupNode ← match ({} : Data.NodeInventory).applyRegistrations node #[{
      sources := #[texMain, texProof] }] with
    | .ok stored => pure stored
    | .error issues => throw <| IO.userError s!"Distinct markup slots were rejected: {repr issues}"
  let markupFacts := markupNode.sources.filterMap fun source =>
    match source.payload with
    | .markup markup _ => some (source.document.path, markup.slot, markup.raw)
    | _ => none
  ensure (markupFacts == #[
      ("paper-a.tex", "statement", "\\forall x, P(x)"),
      ("paper-a.tex", "proof", "by induction")])
    "Distinct markup slots retain their source documents and bytes"
  match ({} : Data.NodeInventory).applyRegistrations node #[{ sources := #[texMain, texMainElsewhere] }] with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "The same markup key at one destination was accepted from two documents"

  -- Intent disagreement conflicts only for one exact scope/source-slot/target/origin.
  let scopedIntentUse : UseDeclaration := {
    node, owner := .realization custom `verso none, axis := `statement,
    reference := { label := `sharedTarget, origin := .manual, intent := .technical } }
  let sharedIntentUse := { scopedIntentUse with
    owner := .concept
    reference := { scopedIntentUse.reference with intent := .regular } }
  let scopedStored ← match ({} : Data.NodeInventory).applyRegistrations node #[{ uses := #[scopedIntentUse, sharedIntentUse] }] with
    | .ok stored => pure stored
    | .error issues => throw <| IO.userError s!"Distinct dependency scopes were merged: {repr issues}"
  ensure (scopedStored.uses == #[scopedIntentUse, sharedIntentUse])
    "Raw dependency scope and intent survive even for the same target/slot/origin"
  let conflictingIntent := { scopedIntentUse with reference := { scopedIntentUse.reference with intent := .regular } }
  match ({} : Data.NodeInventory).applyRegistrations node #[{ uses := #[scopedIntentUse, conflictingIntent] }] with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "Conflicting intent for one exact scoped use was accepted"

-- Synthetic metadata only: these controls establish source membership, never
-- native resolution, proof completion or review acceptance.
#eval show IO Unit from do
  let a := `SyntheticNative.a
  let b := `SyntheticNative.b
  let missing := `SyntheticNative.missing
  let object (name : Name) : ObjectKey := ⟨context, name.toString⟩
  let association (name : Name) (placement : Name) : NativeAssociation := {
    realization := key, context, placement
    reference := { Data.ExternalRef.ofName name with present := false } }
  let associations := #[association a `statement, association b `proof,
    association missing `statement, association a `proof]
  let inlineDef := `SyntheticNative.inlineDef
  let inlineTheorem := `SyntheticNative.inlineTheorem
  let source : SourceSelection := {
    destination := ⟨key, none⟩, document
    source := Data.SourceLocationResult.unavailable "Synthetic inline metadata; no source lookup"
    payload := .leanInline {
      definedDefs := #[{ kind := .defn, name := inlineDef }]
      definedTheorems := #[{ kind := .thm, name := inlineTheorem }] } }
  let expected := #[a, b, missing, inlineDef, inlineTheorem]
  let checkedRoles : Array (Name × Array Name) := #[
    (a, #[`statement, `proof]), (b, #[`proof]), (missing, #[`statement, `proof]),
    (inlineDef, #[`proof]), (inlineTheorem, #[`proof])]
  let declaration (name : Name) (projection : ContentScope) : Realizations.Declaration :=
    { object := object name, projection }
  let withDeclarations (model : Realization) (declarations : Array Realizations.Declaration) :=
    { model with body := .materialized declarations model.documents }
  let statementModel := withDeclarations model #[declaration a .statement, declaration missing .statement]
  let complete := withDeclarations proofModel #[
    declaration a .implementation, declaration b .implementation, declaration missing .implementation,
    declaration inlineDef .implementation, declaration inlineTheorem .implementation]
  ensure (nativeNames associations #[source] == expected)
    "Full native collection preserves registration order and unions external/inline identities once"
  ensure (statementModel.declarations.all (·.projection == .statement) &&
      complete.declarations.all (·.projection == .implementation))
    "Direct source roles select explicit statement/type and proof/value projections"
  ensure ((nativeMembershipIssues node statementModel associations #[source] checkedRoles).isEmpty &&
      (nativeMembershipIssues node complete associations #[source] checkedRoles).isEmpty)
    "Native declarations belong to their exact direct realization role"
  ensure ((nativeMembershipIssues node statementModel (associations ++ associations) #[source, source] checkedRoles).isEmpty &&
      (nativeMembershipIssues node complete (associations ++ associations) #[source, source] checkedRoles).isEmpty)
    "Raw replay does not duplicate semantic membership"
  let reorderedStatement := withDeclarations statementModel statementModel.declarations.reverse
  let reorderedProof := withDeclarations complete complete.declarations.reverse
  ensure ((nativeMembershipIssues node reorderedStatement associations #[source] checkedRoles).isEmpty &&
      (nativeMembershipIssues node reorderedProof associations #[source] checkedRoles).isEmpty)
    "Membership equality is independent of model declaration presentation order"
  let explicitContract := withDeclarations complete (complete.declarations.map fun decl =>
    if decl.object == object b then
      { decl with required := #[⟨.declaration proofKey (object b), `selectedCheck⟩] }
    else decl)
  ensure ((nativeMembershipIssues node explicitContract associations #[source] checkedRoles).isEmpty)
    "Exact native membership does not restrict an independently explicit declaration requirement"
  ensure (has (nativeMembershipIssues node
    (withDeclarations statementModel (statementModel.declarations.filter (·.object != object missing)))
    associations #[source] checkedRoles) "native-role-membership")
    "Unavailable native references cannot disappear from the direct statement realization"
  ensure (has (nativeMembershipIssues node
    (withDeclarations complete (complete.declarations.filter (·.object != object inlineDef)))
    associations #[source] checkedRoles) "native-role-membership")
    "Inline definitions participate independently of inline theorems"
  ensure (has (nativeMembershipIssues node
    (withDeclarations complete (complete.declarations.push (declaration `uncollectedSibling .implementation)))
    associations #[source] checkedRoles) "native-role-membership")
    "An uncollected sibling cannot appear in a direct realization"
  let wrongRole := withDeclarations statementModel (statementModel.declarations.push (declaration b .statement))
  ensure (has (nativeMembershipIssues node wrongRole associations #[source] checkedRoles) "native-role-membership")
    "A declaration checked only for proof cannot be assigned to the statement realization"
  let wrongStatementProjection := withDeclarations statementModel
    (statementModel.declarations.map fun decl => { decl with projection := .implementation })
  ensure (has (nativeMembershipIssues node wrongStatementProjection associations #[source] checkedRoles)
      "native-role-projection")
    "A statement realization must select the checked declaration type projection"
  let wrongProofProjection := withDeclarations complete
    (complete.declarations.map fun decl => { decl with projection := .statement })
  ensure (has (nativeMembershipIssues node wrongProofProjection associations #[source] checkedRoles)
      "native-role-projection")
    "A proof realization must select the checked declaration value projection"
  let omittedInline := withDeclarations complete (complete.declarations.filter (·.object != object inlineTheorem))
  ensure (has (nativeMembershipIssues node omittedInline associations #[source] checkedRoles) "native-role-membership")
    "Inline theorem membership must survive in its exact proof realization"
  let otherProject := { associations[0]! with context := ⟨some `lean, `anotherProject⟩ }
  ensure (has (nativeMembershipIssues node complete (associations.push otherProject) #[source] checkedRoles)
    "source-context-mismatch") "A same-spelled native identity in another project cannot be silently accepted"
  let otherRealization := { source with destination := ⟨⟨node, `alternative, `lean⟩, some `proof⟩ }
  ensure (has (nativeMembershipIssues node complete associations #[otherRealization] checkedRoles)
      "source-destination-mismatch")
    "An inline source cannot move to another direct realization with the same role"
  let unsupported := Name.str `SyntheticNative "bad»name"
  let raw := #[association unsupported `statement]
  ensure (nativeNames raw #[] == #[unsupported]) "Collection retains the exact typed unsupported native name"
  let unsupportedRoles := checkedRoles.push (unsupported, #[`statement])
  let unsupportedModel := withDeclarations statementModel #[declaration unsupported .statement]
  ensure (has (nativeMembershipIssues node unsupportedModel raw #[] unsupportedRoles) "unsupported-native-identity")
    "The ObjectKey boundary rejects lossy names rather than comparing an incorrectly parsed declaration"
  let escaped := Name.str `SyntheticNative "with.dot"
  let escapedModel : Realization := {
    key := statementKey, context
    body := .materialized #[declaration escaped .statement] #[] }
  let escapedRoles := checkedRoles.push (escaped, #[`statement])
  ensure ((nativeMembershipIssues node escapedModel #[association escaped `statement] #[] escapedRoles).isEmpty)
    "A losslessly escaped dot remains a supported native identity"
  ensure (has (nativeMembershipIssues node complete associations
    #[{ source with document := { source.document with context := ⟨some `rust, context.project⟩ } }] checkedRoles) "source-context-mismatch")
    "Inline collection cannot relabel compiled Lean source as foreign content"
  ensure (has (nativeMembershipIssues `anotherConcept complete associations #[source] checkedRoles)
    "source-destination-mismatch") "An enclosing concept mismatch remains explicit"
  ensure (has (nativeMembershipIssues node { model with context := ⟨some `lean, .anonymous⟩ } #[] #[])
    "source-context-mismatch") "Empty input cannot conceal an invalid composed context"

-- Real owning-source preparation feeds the same membership boundary. It supplies
-- no proof/review observation; membership success cannot certify native validity.
run_cmd Lean.Elab.Command.liftTermElabM do
  let prepared ← NativeSource.prepare {
    project := context.project, canonical := `RealizationAdapterFixture.flagInvolutive
    moduleName := `VersoBlueprintTests.BlueprintRealizationAdapter.Provider }
  let .ok prepared := prepared | throwError "Real native owning-source preparation failed"
  unless prepared.roles == #[`statement, `proof] do
    throwError "Prepared native theorem lost a checked declaration role"
  let models : Array Realization := #[
    { key := key.keyFor `statement, context
      body := .materialized #[{ object := prepared.declaration, projection := .statement }] #[] },
    { key := key.keyFor `proof, context
      body := .materialized #[{ object := prepared.declaration, projection := .implementation }] #[] }]
  let checkedRoles : Array (Name × Array Name) := #[(prepared.canonical, prepared.roles)]
  let association : NativeAssociation := {
    realization := key, context, placement := `statement
    reference := Data.ExternalRef.ofName prepared.canonical }
  unless models.all (fun model => (nativeMembershipIssues node model #[association] #[] checkedRoles).isEmpty) do
    throwError "Real native source membership must preserve exact source identity"
  let omittedProof := { models[1]! with body := .materialized #[] #[] }
  unless (nativeMembershipIssues node omittedProof #[association] #[] checkedRoles).any
      (·.code == "native-role-membership") do
    throwError "Real native proof-role source membership cannot be silently dropped"

end VersoBlueprintTests.BlueprintCanonicalSources
