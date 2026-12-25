/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import Lean
import VersoBlueprint.Validation.Semantic
import VersoBlueprint.Validation.Lean
import VersoBlueprint.Translations
import VersoBlueprint.Realizations.Assessment
import VersoBlueprintTests.SorryImport.PrivateProvider

/-! Structural Merkle fingerprint controls. These test deterministic structure,
sharing, and checked-environment dependency traversal; fingerprints are not
kernel checks and do not stand in for native proof observations. -/

open Lean Elab Command Informal.Validation.NativeLean

namespace VersoBlueprintTests.BlueprintSemanticFingerprint

private def ensure (condition : Bool) (message : String) : CoreM Unit :=
  unless condition do throwError message

open Informal Realizations Validation in
run_cmd liftCoreM do
  let producer {α : Type} (id : Name) (value : α) : Contribution α :=
    { provenance := { id, moduleName := `BindingGolden }, value }
  let node := `golden
  let leanContext : Realizations.Context := ⟨some `lean, `goldenProject⟩
  let proseContext : Realizations.Context := ⟨none, `goldenProject⟩
  let native : RealizationKey := ⟨node, `nativeStatement, `lean, `statement⟩
  let prose : RealizationKey := ⟨node, `proseStatement, `verso, `statement⟩
  let object : ObjectKey := ⟨leanContext, "Golden.witness"⟩
  let document : DocumentKey := ⟨proseContext, "golden.md"⟩
  let check : RequirementKey := .named (.declaration native object) `statement
  let review : RequirementKey := .named (.realization prose) `review
  let input : Translations.Input := {
    nodes := #[producer `node { label := node, title := "Binding golden vectors" }]
    documents := #[producer `doc { key := document, format := `verso, text := "Fixed statement prose (λ)." }]
    objects := #[producer `object { key := object, resolution := .resolved }]
    realizations := #[
      producer `native {
        key := native, context := leanContext
        body := .materialized #[{ object, projection := .statement, required := #[check] }] #[] },
      producer `prose {
        key := prose, context := proseContext
        body := .materialized #[] #[document], required := #[review] }]
    requirements := #[
      producer `check { key := check, expected := .check statementValidator, coverage := .dependencyClosure },
      producer `review { key := review, expected := .review `statementAgreement `mockReviewer, prerequisites := #[check] }]
    bindingInputs := #[producer `context {
      subject := check.subject, name := statementContext, content := "fixed compiled statement descriptor" }] }
  let .ok registry := Translations.admit input | throwError "Binding golden model was rejected"
  let encode := BindingEncoding.selectedUse ⟨`dependent, `customBase, `lean⟩ none leanContext `statement
    (.reachedBase native.base .statement) .automatic .technical
  let selected := (encode (.ok #[check])).compress
  let unresolved := (encode (.error {
    code := "unavailable-native-contract", subject := "display subject", message := "display message"
    provenance := #[{ id := `site, moduleName := `Producer.Module, source := "module:producer", generated := true }] })).compress
  ensure (registry.bindingFor review == some
    "vbp-binding-sha256-v6:8da05deab08adf6628f17eca484b13f9676ede0c49f2c48a86271e0b631b33c8")
    s!"Admitted review binding golden vector changed: {repr (registry.bindingFor review)}"
  ensure (registry.bindingFor check == some
    "vbp-binding-sha256-v6:ed44c4cdf8625e05ec8b98486b2f5b30ca901ef13e5c5735e958deaf5c51f89b")
    s!"Admitted native check binding golden vector changed: {repr (registry.bindingFor check)}"
  ensure (SHA256.text selected == "22b112b405e3c6aca07b7fc3f7aa7f9f380221f38eb468fb82f280e2afce7273")
    "Resolved selected-use encoding golden vector changed unexpectedly"
  ensure (SHA256.text unresolved == "dd39f0f0ecdc78390d6b873d2d63efc989f486a09f111e142acd0364860bc7c0")
    "Unresolved selected-use encoding golden vector changed unexpectedly"

  let relation : TranslationKey := .authored `goldenProject `alignment
  let relationReview : RequirementKey := .named (.translation relation) `review
  let additionalSource := { prose with origin := `additionalProse }
  let inputWithRole (role : Translations.EndpointRole) : Translations.Input := { input with
    realizations := input.realizations.push (producer `extraProse {
      key := additionalSource, context := proseContext, body := .materialized #[] #[document] })
    translations := #[producer `alignment {
      key := relation, source := #[{ realization := prose, role }, additionalSource], target := #[native]
      required := #[relationReview] }]
    requirements := input.requirements.push (producer `alignmentReview {
      key := relationReview, expected := .review `statementAgreement `mockReviewer }) }
  -- The same object can be checked locally and selected by a durable review.
  let asFresh (i : Translations.Input) : Translations.Input := { i with
    bindingInputs := #[]
    requirements := i.requirements.map fun r =>
      if r.value.key == check then { r with provenance.generated := true } else r }
  let fresh := ({} : Std.HashSet RequirementKey).insert check
  let localOnly := asFresh input
  ensure (!(localOnly.renderDemand fresh).contains object &&
      (localOnly.renderDemand {}).contains object &&
      ((asFresh (inputWithRole .semantic)).renderDemand fresh).contains object &&
      (input.renderDemand fresh).contains object)
    "Only a fresh native check without another content consumer may skip its descriptor"
  for name in #[statementContext, sourceContext] do
    let explicit := { localOnly with bindingInputs := #[producer `explicit {
      subject := check.subject, name, content := "Conflicting descriptor" }] }
    ensure ((explicit.renderDemand fresh).contains object)
      "A supplied descriptor must still be checked against the native provider"
  let supplied := { localOnly with evidence := #[producer `prior {
    id := `old, requirement := check, binding := "old"
    observation := .check { validator := statementValidator, declaration := some object, outcome := .failed } }] }
  ensure ((supplied.renderDemand fresh).contains object)
    "A fresh observation must not bypass an existing evidence binding"
  let foreignContext : Realizations.Context := ⟨some `isabelle, `goldenProject⟩
  let foreignObject : ObjectKey := ⟨foreignContext, object.native⟩
  let mixed := inputWithRole .semantic
  let mixed := { mixed with
    objects := mixed.objects.push (producer `foreignObject { key := foreignObject, resolution := .resolved })
    realizations := mixed.realizations.map fun record =>
      if record.value.key == additionalSource then
        { record with
          value.context := foreignContext
          value.body := .materialized #[{ object := foreignObject, projection := .statement }] #[] }
      else record }
  let demand := (asFresh mixed).renderDemand fresh
  ensure (demand.size == 1 && demand.contains object)
    "Foreign endpoints must not count toward Lean fingerprint demand"
  let .ok targetBinding := Translations.admit (inputWithRole .semantic)
    | throwError "Target endpoint failed golden admission"
  let .ok contextBinding := Translations.admit (inputWithRole .context)
    | throwError "Context endpoint failed golden admission"
  ensure ((targetBinding.bindingFor relationReview).isSome &&
      (contextBinding.bindingFor relationReview).isSome &&
      targetBinding.bindingFor relationReview != contextBinding.bindingFor relationReview)
    "Changing only the endpoint role must change its review binding"

open Informal Realizations Validation in
run_cmd liftCoreM do
  let site : Provenance := { id := `originContract, moduleName := ← getMainModule }
  let context : Realizations.Context := ⟨none, `originProject⟩
  let doc : DocumentKey := ⟨context, "origin-prose"⟩
  let binding (origin format documentFormat : Name) : CoreM String := do
    let key : RealizationKey := ⟨`node, origin, format, `statement⟩
    let requirement : RequirementKey := .named (.realization key) `review
    let .ok registry := Translations.admit {
      nodes := #[⟨{ site with id := `node }, { label := key.node, title := "Origin contract" }⟩]
      documents := #[⟨{ site with id := `doc }, { key := doc, format := documentFormat, text := "Same prose." }⟩]
      realizations := #[⟨{ site with id := `model }, { key, context, body := .materialized #[] #[doc] }⟩]
      requirements := #[⟨{ site with id := `review }, { key := requirement, expected := .review `accuracy `reviewer }⟩]
    } | throwError "Origin binding fixture was rejected"
    let some digest := registry.bindingFor requirement | throwError "Origin contract has no binding"
    return digest
  let original ← binding `originProject `docstring `docstring
  ensure (original != (← binding `originProject `versodocstring `docstring))
    "Changing the realization from a Markdown to a Verso docstring must invalidate its review"
  ensure (original != (← binding `upstream `docstring `docstring))
    "Changing the realization origin failed to invalidate a review binding"
  ensure (original != (← binding `originProject `docstring `versodocstring))
    "Changing the selected document format failed to invalidate a review binding"

private def sharedTree (depth : Nat) (leaf : Expr) : Expr :=
  match depth with
  | 0 => leaf
  | n + 1 =>
    let child := sharedTree n leaf
    .app (.app (.const `Nat.add []) child) child

private def rebuiltTree (depth : Nat) (leaf : Expr) : Expr :=
  match depth with
  | 0 => leaf
  | n + 1 =>
    .app (.app (.const `Nat.add []) (rebuiltTree n leaf)) (rebuiltTree n leaf)

namespace GraphFixture

def leaf (n : Nat) : Nat := Nat.succ n
def left (n : Nat) : Nat := leaf (Nat.succ n)
def right (n : Nat) : Nat := leaf (Nat.succ (Nat.succ n))
def diamond (n : Nat) : Nat := left n + right n

inductive Token where
  | first
  | wrap (value : Token)

end GraphFixture

run_cmd liftCoreM do
  let openFingerprint := Semantic.fingerprint (.bvar 0)
  let cases : Array (String × Expr × Expr) := #[
    ("bound variable index", .bvar 0, .bvar 1),
    ("free variable identity", .fvar ⟨`left⟩, .fvar ⟨`right⟩),
    ("metavariable identity", .mvar ⟨`left⟩, .mvar ⟨`right⟩),
    ("sort universe", .sort .zero, .sort (.succ .zero)),
    ("constant name", .const `Nat [], .const `Int []),
    ("constant universe level", .const `Nat [.zero], .const `Nat [Level.succ .zero]),
    ("application argument", .app (.const `Nat.succ []) (.bvar 0), .app (.const `Nat.succ []) (.bvar 1)),
    ("lambda binder name", .lam `x (.const `Nat []) (.bvar 0) .default,
      .lam `y (.const `Nat []) (.bvar 0) .default),
    ("lambda binder info", .lam `x (.const `Nat []) (.bvar 0) .default,
      .lam `x (.const `Nat []) (.bvar 0) .implicit),
    ("lambda strict vs inst binder info", .lam `x (.const `Nat []) (.bvar 0) .strictImplicit,
      .lam `x (.const `Nat []) (.bvar 0) .instImplicit),
    ("forall binder info", .forallE `x (.const `Nat []) (.const `True []) .default,
      .forallE `x (.const `Nat []) (.const `True []) .implicit),
    ("let value", .letE `x (.const `Nat []) (.lit (.natVal 1)) (.bvar 0) false,
      .letE `x (.const `Nat []) (.lit (.natVal 2)) (.bvar 0) false),
    ("let dependency flag", .letE `x (.const `Nat []) (.lit (.natVal 1)) (.bvar 0) false,
      .letE `x (.const `Nat []) (.lit (.natVal 1)) (.bvar 0) true),
    ("natural literal", .lit (.natVal 1), .lit (.natVal 2)),
    ("string literal", .lit (.strVal "left"), .lit (.strVal "right")),
    ("natural vs string literal", .lit (.natVal 1), .lit (.strVal "1")),
    ("projection structure", .proj `Prod 0 (.const `pair []), .proj `Prod 1 (.const `pair [])),
    ("projection type", .proj `Prod 0 (.const `pair []), .proj `Sigma 0 (.const `pair [])),
    ("projection target", .proj `Prod 0 (.const `left []), .proj `Prod 0 (.const `right []))]
  for (label, lhs, rhs) in cases do
    ensure (Semantic.fingerprint lhs != Semantic.fingerprint rhs)
      s!"Fingerprint omitted an expression field: {label}"
  -- Golden stability vectors: catch unintended serializer drift across toolchain upgrades.
  let goldenExpr := Expr.forallE `n (.const `Nat []) (.app (.const `Nat.succ []) (.bvar 0)) .default
  ensure (Semantic.fingerprint goldenExpr ==
      "809c5ec7fda6176bee7ec9ed0753890defe64d2851adca7f1f028daecedce328")
    "Semantic expression fingerprint golden vector changed unexpectedly"
  ensure ((Informal.Validation.BindingEncoding.contentScope .statement).compress ==
      "[\"content-scope\",\"statement\"]" &&
      (Informal.Validation.BindingEncoding.claim ⟨.authored `proj `tr, `c⟩ "interp" #["a1", "a2"]).compress ==
      "[\"claim\",[\"claim-key\",[\"translation-key\",\"s70726f6a/\",\"s7472/\"],\"s63/\"],\"interp\",[\"a1\",\"a2\"]]")
    "BindingEncoding golden vector changed unexpectedly"

  -- Display and Repr both collide for these distinct structured names.
  let nameA := Name.mkSimple "foo.bar»"
  let nameB := Name.str (Name.mkSimple "foo") "bar»"
  ensure (nameA != nameB && reprStr nameA == reprStr nameB) "Name collision control changed"
  ensure (Semantic.fingerprint (.const nameA []) != Semantic.fingerprint (.const nameB []))
    "Semantic fingerprints must preserve structured names"
  let context : Informal.Realizations.Context := ⟨none, `nameCollision⟩
  let document : Informal.Realizations.DocumentKey := ⟨context, "MOCK.md"⟩
  let keyA : Informal.Realizations.RealizationKey := ⟨`node, nameA, `verso, `statement⟩
  let keyB : Informal.Realizations.RealizationKey := ⟨`node, nameB, `verso, `statement⟩
  let requirementA : Informal.Realizations.RequirementKey := .named (.realization keyA) `review
  let requirementB : Informal.Realizations.RequirementKey := .named (.realization keyB) `review
  let makeInput (key : Informal.Realizations.RealizationKey)
      (requirement : Informal.Realizations.RequirementKey) : Informal.Translations.Input := {
    nodes := #[⟨{ id := `node, moduleName := `MOCK_NAME_TEST }, { label := `node, title := "Mock name test" }⟩]
    documents := #[⟨{ id := `doc, moduleName := `MOCK_NAME_TEST }, { key := document, format := `verso, text := "MOCK prose" }⟩]
    realizations := #[⟨{ id := `realization, moduleName := `MOCK_NAME_TEST }, {
      key, context, body := .materialized #[] #[document], required := #[requirement] }⟩]
    requirements := #[⟨{ id := `requirement, moduleName := `MOCK_NAME_TEST }, {
      key := requirement, expected := .review `MOCK_REVIEW `MOCK_REVIEWER }⟩] }
  let .ok firstRegistry := Informal.Translations.admit (makeInput keyA requirementA)
    | throwError "First name-collision model rejected"
  let .ok secondRegistry := Informal.Translations.admit (makeInput keyB requirementB)
    | throwError "Second name-collision model rejected"
  ensure (firstRegistry.bindingFor requirementA != secondRegistry.bindingFor requirementB)
    "Changed realization identity with the same display text must invalidate the binding"

  let metadataLeft := Expr.mdata (MData.empty.insert `fingerprintTest ("left" : String)) (.const `Nat [])
  let metadataRight := Expr.mdata (MData.empty.insert `fingerprintTest ("right" : String)) (.const `Nat [])
  ensure (Semantic.fingerprint metadataLeft == Semantic.fingerprint metadataRight &&
      Semantic.fingerprint metadataLeft == Semantic.fingerprint (.const `Nat []))
    "Expression metadata must be ignored by structural fingerprints"

  let shared := sharedTree 20 (.const `base [])
  let duplicate := rebuiltTree 8 (.const `base [])
  let sharedSmall := sharedTree 8 (.const `base [])
  ensure (Semantic.fingerprint shared != openFingerprint)
    "Nested application graph unexpectedly collapsed to an unrelated expression"
  ensure (Semantic.fingerprint sharedSmall == Semantic.fingerprint duplicate)
    "Fingerprint must depend on expression structure, not allocation sharing"

  let session ← Semantic.newSession
  let project := `semanticFingerprintProject
  let graphNamespace := Name.str (← getMainModule) "GraphFixture"
  let diamond := Name.str graphNamespace "diamond"
  let tokenType := Name.str graphNamespace "Token"
  let roots := #[
    diamond,
    tokenType,
    Name.str tokenType "first",
    Name.str tokenType "wrap",
    Name.str tokenType "rec"]
  let getContext (session : Semantic.Session) (project : Name) (roots : Array Name) : CoreM String := do
    match ← session.context project roots with
    | .ok digest => pure digest
    | .error diagnostic => throwError s!"Unexpected semantic context error: {repr diagnostic}"

  let availability ← Semantic.newAvailabilityCheck
  ensure ((← availability .statement project roots).isNone &&
    (← availability .implementation project roots).isNone)
    "Available dependencies were rejected during render"
  ensure ((← availability .implementation project #[`Missing.SemanticFingerprintRoot, diamond]).any
    (·.code == "semantic-context-unavailable")) "Missing root passed availability checking"
  let first ← getContext session project roots
  ensure (first.utf8ByteSize == 64) "Semantic context must remain a fixed-size digest"
  let firstSizes ← session.sizes
  ensure (firstSizes.1 > 0 && firstSizes.2 >= roots.size)
    "Semantic context did not memoize expression and declaration nodes"
  let tracedSession ← Semantic.newSession
  let traced ← withOptions (·.setBool `trace.blueprint.capture.semantic true) do
    getContext tracedSession project roots
  ensure (traced == first && (← tracedSession.sizes) == firstSizes)
    "Optional semantic tracing changed the digest or committed memo tables"
  let repeated ← getContext session project #[diamond]
  let repeatedSizes ← session.sizes
  ensure (repeatedSizes == firstSizes)
    "Repeated root lookup grew the capture-local semantic memo tables"
  let fresh ← Semantic.newSession
  ensure ((← getContext fresh project roots) == first)
    "A fresh session over the same checked environment changed the semantic digest"
  let reversedFresh ← Semantic.newSession
  ensure ((← getContext reversedFresh project roots.reverse) == first)
    "A fresh traversal with reversed roots changed the semantic digest"
  ensure ((← getContext session `anotherSemanticFingerprintProject roots) != first)
    "Project identity was omitted from the semantic context"

  let currentEnvironment ← getEnv
  try
    addDecl <| .defnDecl {
      name := `SemanticFingerprintUnrelated
      levelParams := []
      type := mkConst ``Nat
      value := mkNatLit 42
      hints := .abbrev
      safety := .safe }
    match ← session.context project roots with
    | .ok _ => throwError "A semantic session was reused across checked environments"
    | .error diagnostic =>
      ensure (diagnostic.code == "semantic-session-mismatch") "Wrong stale-session diagnostic"
    ensure ((← availability .implementation project roots).any
      (·.code == "semantic-session-mismatch")) "Availability reused a different environment"
    let newEnvironmentSession ← Semantic.newSession
    ensure ((← getContext newEnvironmentSession project roots) == first)
      "An unrelated declaration changed the selected semantic digest"
  finally
    setEnv currentEnvironment
  try
    addDocStringCore diamond "Extension-only test metadata"
    match ← session.context project roots with
    | .ok _ => throwError "A semantic session was reused after extension-only mutation"
    | .error diagnostic =>
      ensure (diagnostic.code == "semantic-session-mismatch") "Wrong extension-session diagnostic"
    let metadataSession ← Semantic.newSession
    ensure ((← getContext metadataSession project roots) == first)
      "Unrelated environment metadata changed the semantic digest"
  finally
    setEnv currentEnvironment
  let singletonSession ← Semantic.newSession
  ensure ((← getContext singletonSession project #[diamond]) == repeated)
    "Incremental known-terminal hashing differs from a fresh singleton closure"

  let failedSession ← Semantic.newSession
  let beforeFailure ← failedSession.sizes
  match ← failedSession.context project #[`Missing.SemanticFingerprintRoot, diamond] with
  | .ok _ => throwError "A missing checked semantic root was accepted"
  | .error diagnostic =>
    ensure (diagnostic.code == "semantic-context-unavailable")
      "Missing checked roots need the ordinary unavailable diagnostic"
  ensure ((← failedSession.sizes) == beforeFailure)
    "Failed semantic graph capture retained partially collected cache entries"
  ensure ((← getContext failedSession project #[diamond]) == repeated)
    "A failed first capture changed a subsequent successful semantic digest"
  let warmSizes ← failedSession.sizes
  match ← failedSession.context project #[`Missing.SemanticFingerprintRoot, tokenType] with
  | .ok _ => throwError "A missing root was accepted while extending a warm semantic session"
  | .error diagnostic =>
    ensure (diagnostic.code == "semantic-context-unavailable")
      "A failed warm session needs the ordinary unavailable diagnostic"
  ensure ((← failedSession.sizes) == warmSizes)
    "A failed extension changed previously committed semantic memo tables"
  let tracedFailure ← withOptions (·.setBool `trace.blueprint.capture.semantic true) do
    failedSession.context project #[`Missing.SemanticFingerprintRoot, tokenType]
  ensure (!tracedFailure.isOk && (← failedSession.sizes) == warmSizes)
    "Optional semantic tracing published entries from a failed extension"
  ensure ((← getContext failedSession project roots) == first)
    "Retrying a failed extension differs from a fresh successful semantic capture"
  match ← fresh.context project #[] with
  | .ok _ => throwError "An empty semantic root list was accepted"
  | .error diagnostic =>
    ensure (diagnostic.code == "invalid-semantic-context")
      "Empty root list needs the invalid semantic context diagnostic"

-- Real checked declarations in separate environment snapshots. Review content
-- and native proof checking must respond independently to a proof-only edit.
run_cmd liftTermElabM do
  let base ← getEnv
  let name := `StatementBindingOwnProof
  let proof := mkConst ``True.intro
  let rewritten := mkApp (mkLambda `h BinderInfo.default (mkConst ``True) (.bvar 0)) proof
  let admitted ← Lean.Meta.mkSorry (mkConst ``True) true
  let mut identities : Array (String × String) := #[]
  try
    for (body, expectedComplete) in #[(proof, true), (rewritten, true), (admitted, false)] do
      setEnv base
      addDecl <| .thmDecl { name, levelParams := [], type := mkConst ``True, value := body }
      let session ← Semantic.newSession
      let statement ← session.context `statementScope #[name] .statement
      let implementation ← session.context `statementScope #[name] .implementation
      let .ok statement := statement | throwError "Statement identity unavailable"
      let .ok implementation := implementation | throwError "Own proof identity unavailable"
      let reverse ← Semantic.newSession
      let reversedImplementation ← reverse.context `statementScope #[name] .implementation
      let reversedStatement ← reverse.context `statementScope #[name] .statement
      ensure (reversedImplementation.toOption == some implementation && reversedStatement.toOption == some statement)
        "Statement and implementation cache reuse depends on request order"
      let checked ← checkDeclaration `statementScope ⟨⟨some `lean, `statementScope⟩, name.toString⟩
      let .ok checked := checked | throwError "Native checking failed"
      ensure ((checked.body.outcome == .passed) == expectedComplete)
        "Proof fingerprint policy altered actual native completeness checking"
      identities := identities.push (statement, implementation)
    ensure (identities.all (·.1 == identities[0]!.1))
      "Statement identity changed with its own proof or admission"
    ensure (identities[0]!.2 != identities[1]!.2 && identities[0]!.2 != identities[2]!.2)
      "Implementation review failed to bind the selected own proof"
    -- A proof stored as a definition is still a proof, unlike a definition of Prop.
    let mut definitionStatements : Array String := #[]
    for body in #[proof, rewritten] do
      setEnv base
      addDecl <| .defnDecl {
        name := `StatementBindingProofDefinition, levelParams := []
        type := mkConst ``True, value := body, hints := .abbrev, safety := .safe }
      let session ← Semantic.newSession
      let .ok digest ← session.context `statementScope #[`StatementBindingProofDefinition] .statement
        | throwError "Proof-valued definition statement unavailable"
      definitionStatements := definitionStatements.push digest
    ensure (definitionStatements[0]! == definitionStatements[1]!)
      "A proof-valued definition leaked its body into statement identity"
    let mut opaqueStatements : Array String := #[]
    for body in #[proof, rewritten] do
      setEnv base
      addDecl <| .opaqueDecl {
        name := `StatementBindingOpaqueProof, levelParams := [], isUnsafe := false
        type := mkConst ``True, value := body }
      let session ← Semantic.newSession
      let .ok digest ← session.context `statementScope #[`StatementBindingOpaqueProof] .statement
        | throwError "Opaque proof statement unavailable"
      opaqueStatements := opaqueStatements.push digest
    ensure (opaqueStatements[0]! == opaqueStatements[1]!)
      "An opaque proof leaked its body into statement identity"
    setEnv base
    addDecl <| .thmDecl {
      name, levelParams := [], type := mkConst ``True, value := proof
      all := [name, `DifferentProofAuxiliaryGroup] }
    let grouped ← Semantic.newSession
    let .ok groupedStatement ← grouped.context `statementScope #[name] .statement
      | throwError "Proof grouping prevented statement identity"
    ensure (groupedStatement == identities[0]!.1)
      "Proof-only auxiliary grouping leaked into statement identity"
    -- A changed elaborated type remains a statement edit, even when its proof
    -- subterms are definitionally irrelevant. We do not normalize types here.
    let mut typeStatements : Array String := #[]
    for body in #[proof, rewritten] do
      setEnv base
      addDecl <| .thmDecl {
        name, levelParams := [], value := proof
        type := mkLet `h (mkConst ``True) body (mkConst ``True) }
      let session ← Semantic.newSession
      let .ok digest ← session.context `statementScope #[name] .statement
        | throwError "Checked type with a proof subterm unavailable"
      typeStatements := typeStatements.push digest
    ensure (typeStatements[0]! != typeStatements[1]!)
      "Structural type edits must not be confused with changes to a theorem's body"
  finally setEnv base

-- Build two checked environments containing the same names and different values.
run_cmd liftTermElabM do
  let original ← getEnv
  let bound := `n1bReviewBound
  let dependent := `n1bReviewIndex
  let capture (value : Nat) : TermElabM (String × String × String) := do
    setEnv original
    addDecl <| .defnDecl {
      name := bound, levelParams := [], type := mkConst ``Nat, value := mkNatLit value
      hints := .abbrev, safety := .safe }
    let type ← Term.elabType (← `(Fin ($(mkIdent bound) + 1)))
    let body ← Term.elabTermEnsuringType (← `(⟨0, Nat.zero_lt_succ $(mkIdent bound)⟩)) (some type)
    Term.synthesizeSyntheticMVarsNoPostponing
    let type ← instantiateMVars type
    let body ← instantiateMVars body
    addDecl <| .defnDecl {
      name := dependent, levelParams := [], type, value := body, hints := .abbrev, safety := .safe }
    let session ← Semantic.newSession
    let digest (scope : Informal.Realizations.ContentScope) (name : Name) := do
      let .ok value ← session.context `n1bReview #[name] scope
        | throwError "Missing semantic digest for {name}"
      pure value
    let statement ← digest .statement bound
    let dependentStatement ← digest .statement dependent
    ensure ((← digest .statement bound) == statement)
      "A full dependency digest was reused for a root's type-only projection"
    return (statement, ← digest .implementation bound, dependentStatement)
  try
    let (typeBefore, bodyBefore, dependentBefore) ← capture 1
    let (typeAfter, bodyAfter, dependentAfter) ← capture 2
    ensure (typeBefore == typeAfter && bodyBefore != bodyAfter && dependentBefore != dependentAfter)
      "A data definition's value must bind its implementation and types that depend on its value"
  finally
    setEnv original

-- Early root validation, incremental warm-session reuse and digest equivalence.
run_cmd liftTermElabM do
  let original ← getEnv
  let project := `deltaScalingProject
  try
    let count := 150
    let mut names : Array Name := Array.mkEmpty count
    for i in [:count] do
      let name := Name.mkSimple s!"DeltaScalingNode_{i}"
      let rhs :=
        if i == 0 then mkNatLit 0
        else mkApp2 (mkConst ``Nat.add) (mkConst names[i - 1]!) (mkNatLit i)
      addDecl <| .defnDecl {
        name, levelParams := [], type := mkConst ``Nat, value := rhs
        hints := .abbrev, safety := .safe }
      names := names.push name
    let session ← Semantic.newSession
    let mut stmtDigests : Array String := Array.mkEmpty count
    let mut implDigests : Array String := Array.mkEmpty count
    for i in [:count] do
      let name := names[i]!
      let .ok stmt ← session.context project #[name] .statement
        | throwError "Statement capture failed for {name}"
      let .ok impl ← session.context project #[name] .implementation
        | throwError "Implementation capture failed for {name}"
      stmtDigests := stmtDigests.push stmt
      implDigests := implDigests.push impl
      if i == 0 || i == 49 || i == 99 then
        let warmSizes ← session.sizes
        let nextValid := names[i + 1]!
        -- Root validation fails before traversal. The hidden-dependency test
        -- below exercises rollback after discovering new declarations.
        let bad ← session.context project #[nextValid, `Missing.DeltaRollbackRoot] .implementation
        ensure (!bad.isOk) "Missing second root in warm multi-root request was accepted"
        ensure ((← session.sizes) == warmSizes)
          "Missing root changed the warm semantic cache during validation"
        let tracedBad ← withOptions (·.setBool `trace.blueprint.capture.semantic true) do
          session.context project #[nextValid, `Missing.DeltaRollbackRoot] .statement
        ensure (!tracedBad.isOk && (← session.sizes) == warmSizes)
          "Traced failed warm multi-root request mutated committed cache"
    let finalSizes ← session.sizes
    ensure (finalSizes.1 > 0 && finalSizes.2 >= count)
      "Warm incremental session did not populate expected expression/declaration entries"
    -- Re-querying all roots must be a pure warm hit with identical digests and zero growth.
    for i in [:count] do
      let .ok stmt ← session.context project #[names[i]!] .statement
        | throwError "Warm repeat statement failed"
      let .ok impl ← session.context project #[names[i]!] .implementation
        | throwError "Warm repeat implementation failed"
      ensure (stmt == stmtDigests[i]! && impl == implDigests[i]!)
        "Warm repeat lookup diverged from committed digest"
    ensure ((← session.sizes) == finalSizes)
      "Warm repeat lookups grew the committed semantic tables"
    -- Spot-check early, middle, and late roots against fresh sessions.
    for idx in #[0, count / 2, count - 1] do
      let fresh ← Semantic.newSession
      let .ok freshStmt ← fresh.context project #[names[idx]!] .statement
        | throwError "Fresh statement capture failed"
      let .ok freshImpl ← fresh.context project #[names[idx]!] .implementation
        | throwError "Fresh implementation capture failed"
      ensure (freshStmt == stmtDigests[idx]! && freshImpl == implDigests[idx]!)
        s!"Warm incremental digest at index {idx} differed from a fresh session"
  finally
    setEnv original

-- Late dependency failure during BFS (after at least one entry has
-- been discovered in this request) must fail closed on a
-- hidden imported dependency, leave committed warm caches unchanged, and allow
-- a subsequent valid retry to match a fresh session.
private unsafe def withExportedPrivateProvider (action : CoreM Unit) : CoreM Unit := do
  liftM enableInitializersExecution
  let output ← liftM <| IO.Process.output {
    cmd := "./scripts/lean-low-priority"
    args := #["lake", "-q", "query", "-J", "+VersoBlueprintTests.BlueprintSemanticFingerprint:setup"]
  }
  unless output.exitCode == 0 do throwError "Private provider setup failed: {output.stderr}"
  let setup : ModuleSetup ← ofExcept <| Json.parse output.stdout >>= fromJson?
  let env ← liftM <| importModules
    #[{ module := `VersoBlueprintTests.SorryImport.PrivateProvider, importAll := false }]
    {} (loadExts := true) (level := .exported) (arts := setup.importArts)
  withEnv env action

#eval withExportedPrivateProvider do
  let project := `lateRollbackProject
  let hiddenName := `PrivateSorryBoundary.hiddenDef
  let env ← getEnv
  let some hiddenInfo := env.checked.get.find? hiddenName
    | throwError "Missing hidden imported dependency {hiddenName}"
  match Informal.Data.ConstantInfo.blueprintBodyAccess env hiddenInfo with
  | .unavailable => pure ()
  | _ => throwError "Expected hidden imported dependency {hiddenName} to have unavailable body"
  let warmBase := `LateRollbackWarmBase
  let validHelper := `LateRollbackValidHelper
  let failingRoot := `LateRollbackHiddenDepRoot
  addDecl <| .defnDecl {
    name := warmBase, levelParams := [], type := mkConst ``Nat, value := mkNatLit 7
    hints := .abbrev, safety := .safe }
  addDecl <| .defnDecl {
    name := validHelper, levelParams := [], type := mkConst ``Nat
    value := mkApp2 (mkConst ``Nat.add) (mkConst warmBase) (mkNatLit 123)
    hints := .abbrev, safety := .safe }
  addDecl <| .defnDecl {
    name := failingRoot, levelParams := [], type := mkConst ``Nat
    -- Place `validHelper` after `hiddenName` so the LIFO BFS stack visits and
    -- discovers `validHelper` first (`collected=1`, populating request-local
    -- deltas) before hitting the unavailable imported body of `hiddenName`.
    value := mkApp2 (mkConst ``Nat.add) (mkConst hiddenName) (mkConst validHelper)
    hints := .abbrev, safety := .safe }
  -- A fresh native check can skip encoding, but must publish the same
  -- transitive source failure as the reusable assessment.
  withEnv ((← getEnv).setMainModule `LateRollback) <| Meta.MetaM.run' <| Term.TermElabM.run' do
    addDeclarationRanges failingRoot { range := default, selectionRange := default }
    let node := `hiddenDependency
    let source : Informal.SourceData.SourceSelection := {
      destination := ⟨⟨node, project, `lean⟩, none⟩
      document := ⟨⟨some `lean, project⟩, "LateRollback.lean"⟩
      source := .found { path := "LateRollback.lean", range := default }
      payload := .leanInline { moduleName := ← getMainModule, definedDefs := #[{ kind := .defn, name := failingRoot }] } }
    let some _ ← Informal.Environment.contribute node {
        introduces := true, kind := some .definition, sources := #[source] }
      | throwError "Hidden dependency registration failed"
    let .ok eager ← Informal.Realizations.Assessment.run | throwError "Unavailable dependency rejected capture"
    let _ ← Informal.Realizations.Assessment.elabRender fun projected => do
      unless projected.registry.bindingInputs.size < eager.registry.bindingInputs.size &&
          projected.sourceDiagnostics == eager.sourceDiagnostics &&
          projected.sourceDiagnostics.nodes.any (fun (label, issue) =>
            label == node && issue.subject == hiddenName.toString && issue.code == "semantic-context-unavailable") do
        throwError "Rendering omitted a hidden imported dependency diagnostic"
      return ({} : Informal.RenderModel)
    pure ()
  let session ← Semantic.newSession
  let .ok _ ← session.context project #[warmBase] .implementation
    | throwError "Warm base capture failed"
  let warmSizes ← session.sizes
  ensure (warmSizes.1 > 0 && warmSizes.2 > 0) "Warm base did not populate semantic caches"
  -- `failingRoot` and `validHelper` both have available bodies, so BFS collects
  -- at least one entry before reaching `hiddenName`.
  let checkFailure (res : Except Informal.Realizations.Diagnostic String) : CoreM Unit := do
    match res with
    | .ok _ => throwError "Hidden imported dependency was unexpectedly accepted"
    | .error diagnostic =>
      ensure (diagnostic.code == "semantic-context-unavailable")
        s!"Unexpected diagnostic code: {diagnostic.code}"
      ensure (diagnostic.subject == hiddenName.toString)
        s!"Unexpected diagnostic subject: {diagnostic.subject}"
      ensure (diagnostic.message == "Imported semantic dependency body is unavailable")
        s!"Unexpected diagnostic message: {diagnostic.message}"
  let availability ← Semantic.newAvailabilityCheck
  for _ in [:2] do
    let some diagnostic ← availability .implementation project #[failingRoot]
      | throwError "A failed availability check cached partial success"
    checkFailure (.error diagnostic)
  checkFailure (← session.context project #[failingRoot] .implementation)
  ensure ((← session.sizes) == warmSizes)
    "Late dependency failure leaked partial entries into committed semantic caches"
  let tracedResult ← withOptions (·.setBool `trace.blueprint.capture.semantic true) do
    session.context project #[failingRoot] .implementation
  checkFailure tracedResult
  ensure ((← session.sizes) == warmSizes)
    "Traced late dependency failure mutated committed semantic caches"
  -- Retrying a valid declaration after the rolled-back late failure must
  -- succeed and match a fresh session identically.
  let .ok retryDigest ← session.context project #[validHelper] .implementation
    | throwError "Valid retry after late dependency failure failed"
  let afterRetrySizes ← session.sizes
  ensure (afterRetrySizes.1 > warmSizes.1 && afterRetrySizes.2 > warmSizes.2)
    "Valid retry did not commit new semantic entries"
  let fresh ← Semantic.newSession
  let .ok freshDigest ← fresh.context project #[validHelper] .implementation
    | throwError "Fresh session capture for validHelper failed"
  ensure (retryDigest == freshDigest)
    "Retry digest after late dependency rollback diverged from fresh session"

end VersoBlueprintTests.BlueprintSemanticFingerprint
