/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import Lean
import VersoBlueprint.Validation.Semantic
import VersoBlueprint.Validation.Lean
import VersoBlueprint.Translations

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
  let native : RealizationKey := ⟨node, `nativeStatement, `statement⟩
  let prose : RealizationKey := ⟨node, `proseStatement, `statement⟩
  let object : ObjectKey := ⟨leanContext, "Golden.witness"⟩
  let document : DocumentKey := ⟨proseContext, "golden.md"⟩
  let check : RequirementKey := ⟨.declaration native object, `statement⟩
  let review : RequirementKey := ⟨.realization prose, `review⟩
  let input : Translations.Input := {
    nodes := #[producer `node { label := node, title := "Binding golden vectors" }]
    documents := #[producer `doc { key := document, format := `verso, text := "Fixed statement prose (λ)." }]
    objects := #[producer `object { key := object, resolution := .resolved }]
    realizations := #[
      producer `native {
        key := native, context := leanContext, origin := { kind := .native }
        declarations := #[{ object, projection := .statement, required := #[check] }] },
      producer `prose {
        key := prose, context := proseContext, origin := { kind := .authored }
        documents := #[document], required := #[review] }]
    requirements := #[
      producer `check { key := check, expected := .check statementValidator, coverage := .dependencyClosure },
      producer `review { key := review, expected := .review `statementAgreement `mockReviewer, prerequisites := #[check] }]
    bindingInputs := #[producer `context {
      subject := check.subject, name := statementContext, content := "fixed compiled statement descriptor" }] }
  let .ok registry := Translations.admit input | throwError "Binding golden model was rejected"
  let reference : Data.UseRef := { label := node, origin := .automatic, intent := .technical }
  let encode := BindingEncoding.selectedUse `dependent (some leanContext) (.realization `customBase none) `statement reference
  let selected := (encode (.ok #[check])).compress
  let unresolved := (encode (.error {
    code := "unavailable-native-contract", subject := "display subject", message := "display message"
    provenance := #[{ id := `site, moduleName := `Producer.Module, source := "module:producer", generated := true }] })).compress
  ensure (registry.bindingFor review == some
    "vbp-binding-sha256-v4:0a116e712101c214445fb329497eb75b8b4904c1ceda6a3f9ddf038c44b861f9")
    "Admitted review binding golden vector changed unexpectedly"
  ensure (registry.bindingFor check == some
    "vbp-binding-sha256-v4:749714633f789063a8de74212b8e77d37ec6ab873f4dc737f9e3296bc7aff505")
    "Admitted native check binding golden vector changed unexpectedly"
  ensure (SHA256.text selected == "43c4e81b6b5f427c092b6b474ddcde7f6ca27382deaee7b0c4c570317c5e69b4")
    "Resolved selected-use encoding golden vector changed unexpectedly"
  ensure (SHA256.text unresolved == "331bc1cc074426a08fef80227c2f06aa345cc76d86e9da5eaaf100eb47275dc9")
    "Unresolved selected-use encoding golden vector changed unexpectedly"

open Informal Realizations Validation in
example (origin : RealizationOrigin) (label : Option String) :
    BindingEncoding.realizationOrigin { origin with displayLabel := label } =
      BindingEncoding.realizationOrigin origin := rfl

open Informal Realizations Validation in
run_cmd liftCoreM do
  let site : Provenance := { id := `originContract, moduleName := ← getMainModule }
  let context : Realizations.Context := ⟨none, `originProject⟩
  let key : RealizationKey := ⟨`node, `explanation, `statement⟩
  let requirement : RequirementKey := ⟨.realization key, `review⟩
  let doc : DocumentKey := ⟨context, "origin-prose"⟩
  let binding (origin : RealizationOrigin) (format : Name) : CoreM String := do
    let .ok registry := Translations.admit {
      nodes := #[⟨{ site with id := `node }, { label := key.node, title := "Origin contract" }⟩]
      documents := #[⟨{ site with id := `doc }, { key := doc, format, text := "Same prose." }⟩]
      realizations := #[⟨{ site with id := `model }, { key, context, origin, documents := #[doc] }⟩]
      requirements := #[⟨{ site with id := `review }, { key := requirement, expected := .review `accuracy `reviewer }⟩]
    } | throwError "Origin binding fixture was rejected"
    let some digest := registry.bindingFor requirement | throwError "Origin contract has no binding"
    return digest
  let authored : RealizationOrigin := { kind := .authored }
  let original ← binding authored `verso
  ensure (original == (← binding { authored with displayLabel := some "Reviewed wording" } `verso))
    "Changing the origin display label changed a review binding"
  ensure (original != (← binding { authored with kind := .attachedDocstring } `verso))
    "Changing the origin kind failed to invalidate a review binding"
  ensure (original != (← binding { authored with sourceProject := some `upstream } `verso))
    "Changing the origin source project failed to invalidate a review binding"
  ensure (original != (← binding authored `markdown))
    "Changing the document format failed to invalidate a review binding"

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
      (Informal.Validation.BindingEncoding.claim ⟨⟨`proj, `tr⟩, `c⟩ "interp" #["a1", "a2"]).compress ==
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
  let keyA : Informal.Realizations.RealizationKey := ⟨`node, nameA, `statement⟩
  let keyB : Informal.Realizations.RealizationKey := ⟨`node, nameB, `statement⟩
  let requirementA : Informal.Realizations.RequirementKey := ⟨.realization keyA, `review⟩
  let requirementB : Informal.Realizations.RequirementKey := ⟨.realization keyB, `review⟩
  let makeInput (key : Informal.Realizations.RealizationKey)
      (requirement : Informal.Realizations.RequirementKey) : Informal.Translations.Input := {
    nodes := #[⟨{ id := `node, moduleName := `MOCK_NAME_TEST }, { label := `node, title := "Mock name test" }⟩]
    documents := #[⟨{ id := `doc, moduleName := `MOCK_NAME_TEST }, { key := document, format := `verso, text := "MOCK prose" }⟩]
    realizations := #[⟨{ id := `realization, moduleName := `MOCK_NAME_TEST }, {
      key, origin := { kind := .authored }, context, documents := #[document], required := #[requirement] }⟩]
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

end VersoBlueprintTests.BlueprintSemanticFingerprint
