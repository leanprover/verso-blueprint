/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.Meta.Sym.ExprPtr
public import Vir.Package.Name
public import VersoBlueprint.Validation
public import VersoBlueprint.ProvedStatus
public import VersoBlueprint.Util.Merkle

public section

/-! Capture-local fingerprints of the checked semantic graph. SHA-256 collision
resistance is an explicit assumption for freshness, not a proof checker. No
native success is cached here. Pointer identity is only a memo-table accelerator;
it is never serialized or used as semantic identity. -/

namespace Informal.Validation.NativeLean.Semantic
open Lean Realizations

private structure Expressions where
  expressions : Std.HashMap Meta.Sym.ExprPtr String := {}
  levels : LevelMap String := {}

private partial def levelDigest (committed : @& Expressions) (level : Level) : StateM Expressions String := do
  if let some digest := committed.levels[level]? then return digest
  if let some digest := (← get).levels[level]? then return digest
  let (tag, parts) ← match level with
    | .zero => pure ("zero", #[])
    | .succ u => pure ("succ", #[← levelDigest committed u])
    | .max u v => pure ("max", #[← levelDigest committed u, ← levelDigest committed v])
    | .imax u v => pure ("imax", #[← levelDigest committed u, ← levelDigest committed v])
    | .param name => pure ("param", #[Vir.nameKey name])
    | .mvar name => pure ("mvar", #[Vir.nameKey name.name])
  let digest := SHA256.tagged ("lean.level.v1." ++ tag) parts
  modify fun state => { state with levels := state.levels.insert level digest }
  return digest

private def binderTag : BinderInfo → String
  | .default => "default"
  | .implicit => "implicit"
  | .strictImplicit => "strict-implicit"
  | .instImplicit => "inst-implicit"

private def literalDigest : Literal → String
  | .natVal value => SHA256.tagged "lean.lit.nat.v1" #[toString value]
  | .strVal value => SHA256.tagged "lean.lit.str.v1" #[value]

private def safetyTag : DefinitionSafety → String
  | .unsafe => "unsafe"
  | .safe => "safe"
  | .partial => "partial"

private def boolTag (value : Bool) : String :=
  if value then "true" else "false"

private def namesDigest (tag : String) (names : List Name) : String :=
  SHA256.tagged tag (names.toArray.map Vir.nameKey)

private partial def expressionDigest (committed : @& Expressions) (expression : Expr) : StateM Expressions String := do
  if let some digest := committed.expressions[(⟨expression⟩ : Meta.Sym.ExprPtr)]? then return digest
  if let some digest := (← get).expressions[(⟨expression⟩ : Meta.Sym.ExprPtr)]? then return digest
  let digest ← match expression with
    -- Metadata (including source syntax) is definitionally irrelevant. Keep
    -- source locations and formatting outside semantic review identity.
    | .mdata _ body => expressionDigest committed body
    | other => do
      let (tag, parts) ← match other with
        | .bvar index => pure ("bvar", #[toString index])
        | .fvar id => pure ("fvar", #[Vir.nameKey id.name])
        | .mvar id => pure ("mvar", #[Vir.nameKey id.name])
        | .sort level => pure ("sort", #[← levelDigest committed level])
        | .const name levels => pure ("const", #[Vir.nameKey name] ++ (← levels.toArray.mapM (levelDigest committed)))
        | .app fn arg => pure ("app", #[← expressionDigest committed fn, ← expressionDigest committed arg])
        | .lam name type body binder => pure ("lam", #[Vir.nameKey name, binderTag binder,
            ← expressionDigest committed type, ← expressionDigest committed body])
        | .forallE name type body binder => pure ("forall", #[Vir.nameKey name, binderTag binder,
            ← expressionDigest committed type, ← expressionDigest committed body])
        | .letE name type value body nondep => pure ("let", #[Vir.nameKey name, boolTag nondep,
            ← expressionDigest committed type, ← expressionDigest committed value, ← expressionDigest committed body])
        | .lit value => pure ("literal", #[literalDigest value])
        | .proj name index body => pure ("projection", #[Vir.nameKey name, toString index, ← expressionDigest committed body])
        | .mdata _ _ => unreachable!
      pure <| SHA256.tagged ("lean.expr.v1." ++ tag) parts
  modify fun state => { state with expressions := state.expressions.insert ⟨expression⟩ digest }
  return digest

/-- Structural expression identity, modulo metadata, independent of allocation
sharing. Open-expression IDs are encoded, but checked declarations below reject
open terms. This descriptor never substitutes for kernel/definitional checks. -/
def fingerprint (expression : Expr) : String :=
  (expressionDigest {} expression).run' {}

private def shapeDependencies : ConstantInfo → Array Name
  | .thmInfo v => v.all.toArray
  | .defnInfo v => v.all.toArray
  | .opaqueInfo v => v.all.toArray
  | .inductInfo v => v.all.toArray ++ v.ctors.toArray
  | .ctorInfo v => #[v.induct]
  | .recInfo v => v.all.toArray ++ v.rules.toArray.flatMap (fun rule => #[rule.ctor] ++ rule.rhs.getUsedConstants)
  | .axiomInfo _ | .quotInfo _ => #[]

private def shape (committed : @& Expressions) (info : ConstantInfo) : StateM Expressions String := do
  let (tag, parts) ← match info with
    | .axiomInfo _ => pure ("axiom", #[])
    | .thmInfo value => pure ("theorem", #[namesDigest "lean.names.all.v1" value.all])
    | .opaqueInfo value => pure ("opaque", #[namesDigest "lean.names.all.v1" value.all])
    | .defnInfo value =>
      let hints := match value.hints with
        | .abbrev => "abbrev"
        | .opaque => "opaque"
        | .regular height => "regular:" ++ toString height
      pure ("definition", #[hints, safetyTag value.safety, namesDigest "lean.names.all.v1" value.all])
    | .inductInfo value => pure ("inductive", #[
        namesDigest "lean.names.all.v1" value.all,
        namesDigest "lean.names.ctors.v1" value.ctors,
        toString value.numParams, toString value.numIndices, toString value.numNested,
        boolTag value.isRec, boolTag value.isReflexive])
    | .ctorInfo value => pure ("constructor", #[Vir.nameKey value.induct,
        toString value.cidx, toString value.numParams, toString value.numFields])
    | .recInfo value => do
      let rules ← value.rules.toArray.mapM fun rule => do
        pure <| SHA256.tagged "lean.recursor.rule.v1" #[Vir.nameKey rule.ctor, toString rule.nfields,
          ← expressionDigest committed rule.rhs]
      pure ("recursor", #[namesDigest "lean.names.all.v1" value.all,
        toString value.numParams, toString value.numIndices, toString value.numMotives,
        toString value.numMinors, boolTag value.k] ++ rules)
    | .quotInfo value =>
      let kind := match value.kind with
        | .type => "type"
        | .ctor => "constructor"
        | .lift => "lift"
        | .ind => "induction"
      pure ("quotient", #[kind])
  return SHA256.tagged ("lean.declaration.shape.v1." ++ tag) parts

private structure State where
  expressions : Expressions := {}
  declarations : Std.HashMap Name String := {}

/-- The environment is immutable and owned by this capture-local session. No
session survives a capture or supplies evidence; only structural digests are
reused. Calls within a session are sequential. -/
structure Session where
  private mk ::
  private environment : Environment
  private state : IO.Ref State

/-- Pin exactly the current checked environment. -/
def newSession : CoreM Session := do
  return ⟨← getEnv, ← IO.mkRef {}⟩

/-- Inspectable size counters for bounded regression tests, not a persistence API. -/
def Session.sizes (session : Session) : IO (Nat × Nat) := do
  let state ← session.state.get
  return (state.expressions.expressions.size, state.declarations.size)

private def unavailable (name : Name) (message : String) : Diagnostic :=
  { code := DiagnosticCode.semanticContextUnavailable, subject := name.toString, message }

initialize registerTraceClass `blueprint.capture.semantic

private structure Entry where
  info : ConstantInfo
  proofValued : Bool
  body : Option Expr
  dependencies : Array Name
  deriving Inhabited

private structure Reachable where
  typeRoots : Std.HashMap Name (ConstantInfo × Array Name)
  ownBodies : Std.HashMap Name (Expr × Array Name)
  entries : Std.HashMap Name Entry

/-- Both source diagnostics and fingerprints inspect the same checked graph.
Only previously successful walks in the same immutable environment are terminals. -/
private def discover (env : Environment) (known : Name → Bool)
    (roots : Array Name) (scope : ContentScope) (tracing : Bool) :
    CoreM (Except Diagnostic Reachable) := do
  let mut todo : Array Name := #[]
  let mut typeRoots : Std.HashMap Name (ConstantInfo × Array Name) := {}
  for name in roots do
    let some info := env.checked.get.find? name
      | return .error <| unavailable name "Selected declaration is not in the checked environment"
    let typeOnly ← if scope == .statement &&
        (Data.ConstantInfo.originalKind env info).any (fun kind => kind == .defn || kind == .opaque) then
      Meta.MetaM.run' do
        let type ← Meta.whnf info.type
        return !(← Meta.isProp info.type) && !(type matches .sort .zero)
      else pure false
    if typeOnly then
      if typeRoots.contains name then continue
      if info.type.hasFVar || info.type.hasMVar || info.type.hasLevelMVar then
        return .error <| unavailable name "Selected declaration type contains unresolved variables"
      let deps := info.type.getUsedConstants
      typeRoots := typeRoots.insert name (info, deps)
      todo := todo ++ deps
    else
      todo := todo.push name
  let mut ownBodies : Std.HashMap Name (Expr × Array Name) := {}
  if scope == .implementation then
    for name in roots do
      if ownBodies.contains name then continue
      let some info := env.checked.get.find? name
        | return .error <| unavailable name "Selected implementation is not in the checked environment"
      match Data.ConstantInfo.blueprintBodyAccess env info with
      | .unavailable => return .error <| unavailable name "Selected implementation body is unavailable"
      | .absent => pure ()
      | .available body =>
        if body.hasFVar || body.hasMVar || body.hasLevelMVar then
          return .error <| unavailable name "Selected implementation contains unresolved variables"
        let deps := body.getUsedConstants
        ownBodies := ownBodies.insert name (body, deps)
        todo := todo ++ deps
  let mut entries : Std.HashMap Name Entry := {}
  while !todo.isEmpty do
    let name := todo.back!
    todo := todo.pop
    if entries.contains name || known name then continue
    let some info := env.checked.get.find? name
      | return .error <| unavailable name "Semantic dependency is not in the current checked environment"
    -- Proof-valued definitions/opaque constants have the same statement boundary
    -- as theorems. Definitions *of propositions* are computational content.
    let proofValued ← match info with
      | .thmInfo _ => pure true
      | .defnInfo _ | .opaqueInfo _ | .axiomInfo _ => Meta.MetaM.run' (Meta.isProp info.type)
      | _ => pure false
    let body ← match (if proofValued then Data.BodyAccess.absent else Data.ConstantInfo.blueprintBodyAccess env info) with
      | .available value => pure (some value)
      | .absent => pure none
      | .unavailable => return .error <| unavailable name "Imported semantic dependency body is unavailable"
    if info.type.hasFVar || info.type.hasMVar || info.type.hasLevelMVar ||
        body.any (fun value => value.hasFVar || value.hasMVar || value.hasLevelMVar) then
      return .error <| unavailable name "Checked semantic declaration contains unresolved variables"
    let extra := if proofValued then #[] else shapeDependencies info
    let dependencies := info.type.getUsedConstants ++
      (body.map Expr.getUsedConstants).getD #[] ++ extra
    entries := entries.insert name { info, proofValued, body, dependencies }
    todo := todo ++ dependencies
    if tracing && (entries.size == 1 || entries.size % 1024 == 0) then
      trace[blueprint.capture.semantic]
        "collected={entries.size} pending={todo.size} last={name}"
  return .ok { typeRoots, ownBodies, entries }

private def Reachable.terminals (graph : Reachable) (known : Std.HashMap Name α) : Std.HashMap Name α :=
  graph.entries.fold (init := {}) fun out _ entry =>
    entry.dependencies.foldl (fun out name => match known[name]? with
      | some value => out.insert name value
      | none => out) out

private def graphIssue (message : String) : Diagnostic :=
  { code := "invalid-semantic-graph", subject := "native", message }

private def checkSession (env : Environment) (project : Name) (roots : Array Name) :
    CoreM (Except Diagnostic Unit) := do
  if project.isAnonymous || roots.isEmpty then
    return .error {
      code := "invalid-semantic-context"
      subject := "native"
      message := "Semantic capture requires explicit project and declaration roots" }
  unless unsafe ptrEq (← getEnv) env do
    return .error {
      code := "semantic-session-mismatch"
      subject := "native"
      message := "Semantic session belongs to another environment snapshot; create a fresh session" }
  return .ok ()

/-- Validate the context without encoding expressions. A checked terminal never
supplies a digest. The two memo tables are deliberately disjoint. -/
def newAvailabilityCheck : CoreM (ContentScope → Name → Array Name → CoreM (Option Diagnostic)) := do
  let env ← getEnv
  let checked ← IO.mkRef ({} : Std.HashMap Name Unit)
  return fun scope project roots => do
    if let .error issue ← checkSession env project roots then return some issue
    let known ← checked.get
    match ← discover env known.contains roots scope false with
    | .error issue => return some issue
    | .ok graph =>
      if graph.entries.isEmpty then return none
      match Merkle.checkGraph graph.entries.keysArray Vir.nameKey
          (fun n => (graph.entries[n]!).dependencies) (graph.terminals known) with
      | .error message => return some (graphIssue message)
      | .ok _ =>
        checked.modify fun all => graph.entries.fold (init := all) fun out name _ => out.insert name ()
        return none

private def computeDelta (env : Environment) (committed : @& State) (project : Name)
    (roots : Array Name) (scope : ContentScope) (tracing : Bool) :
    CoreM (Except Diagnostic (String × Expressions × Std.HashMap Name String)) := do
  -- Read committed memo tables without mutating them, accumulating only newly
  -- discovered entries in request-local deltas. The caller drops its reference
  -- to `committed` before merging the deltas in place on success, avoiding both
  -- copy-on-write duplication of the committed tables and partial writes on error.
  let mut deltaExpressions : Expressions := {}
  let mut deltaDeclarations : Std.HashMap Name String := {}
  let graph ← match ← discover env committed.declarations.contains roots scope tracing with
    | .ok graph => pure graph
    | .error issue => return .error issue
  let { typeRoots, ownBodies, entries } := graph
  let mut payloads : Std.HashMap Name String := {}
  for (name, entry) in entries do
    let { info, proofValued, body, .. } := entry
    let encode : StateM Expressions String := do
      let kind ← if proofValued then pure "proof-type-v2" else shape committed.expressions info
      let type ← expressionDigest committed.expressions info.type
      let value ← match body with
        | some value => pure <| SHA256.tagged "lean.body.present.v1" #[← expressionDigest committed.expressions value]
        | none => pure <| SHA256.tagged "lean.body.absent.v1" #[]
      return SHA256.tagged "lean.statement.v2"
        #[Vir.nameKey name, namesDigest "lean.names.levelParams.v1" info.levelParams,
          type, value, boolTag info.isUnsafe, kind]
    let (payload, updatedExpressions) := encode.run deltaExpressions
    deltaExpressions := updatedExpressions
    payloads := payloads.insert name payload
  if !entries.isEmpty then
    let computed ← match Merkle.graph entries.keysArray Vir.nameKey
        (fun name => payloads[name]!) (fun name => (entries[name]!).dependencies)
        (graph.terminals committed.declarations) with
      | .ok digests => pure digests
      | .error message => return .error (graphIssue message)
    deltaDeclarations := entries.fold (init := deltaDeclarations) fun out name _ =>
      out.insert name computed[name]!
  let declarationDigest! (name : Name) : String :=
    match deltaDeclarations[name]? with
    | some digest => digest
    | none => committed.declarations[name]!
  let mut rootParts : Array (String × String) := #[]
  for name in roots do
    let digest ← if let some (info, deps) := typeRoots[name]? then do
      -- A root type projection must never populate or reuse the full dependency
      -- digest for this name. When reached from another type, its value matters.
      let (type, updated) := (expressionDigest committed.expressions info.type).run deltaExpressions
      deltaExpressions := updated
      let dependencies := deps.map fun dependency =>
        SHA256.tagged "lean.dependency.v2" #[Vir.nameKey dependency, declarationDigest! dependency]
      pure <| SHA256.tagged "lean.statement.type.v1"
        (#[Vir.nameKey name, namesDigest "lean.names.levelParams.v1" info.levelParams,
          type, boolTag info.isUnsafe] ++ dependencies)
    else if scope == .statement then pure (declarationDigest! name) else do
      let statement := declarationDigest! name
      let body := ownBodies[name]?
      let (bodyDigest, updated) := (do
        match body with
        | none => pure <| SHA256.tagged "lean.implementation.absent.v2" #[]
        | some (value, deps) =>
          let expression ← expressionDigest committed.expressions value
          let dependencies := deps.map fun n =>
            SHA256.tagged "lean.dependency.v2" #[Vir.nameKey n, declarationDigest! n]
          pure <| SHA256.tagged "lean.implementation.body.v2" (#[expression] ++ dependencies)
        : StateM Expressions String).run deltaExpressions
      deltaExpressions := updated
      pure <| SHA256.tagged "lean.implementation.v2" #[statement, bodyDigest]
    rootParts := rootParts.push (Vir.nameKey name, digest)
  let orderedRoots := rootParts.qsort (fun a b => a.1 < b.1) |>.foldl
    (fun out item => if out.back? == some item then out else out.push item)
    (#[] : Array (String × String))
  let digest := SHA256.tagged "lean.semantic-context.v2"
    (#[Vir.nameKey project, if scope == .statement then "statement" else "implementation"] ++
      orderedRoots.map (fun (name, digest) => SHA256.tagged "lean.root.v2" #[name, digest]))
  return .ok (digest, deltaExpressions, deltaDeclarations)

@[noinline]
private def computeRequest (session : Session) (project : Name) (roots : Array Name)
    (scope : ContentScope) (tracing : Bool) :
    CoreM (Except Diagnostic (String × Expressions × Std.HashMap Name String)) := do
  let committed ← session.state.get
  computeDelta session.environment committed project roots scope tracing

@[noinline]
private def commitDelta (ref : IO.Ref State)
    (deltaExpressions : Expressions) (deltaDeclarations : Std.HashMap Name String) : IO Unit := do
  if deltaExpressions.expressions.isEmpty && deltaExpressions.levels.isEmpty &&
      deltaDeclarations.isEmpty then
    return ()
  ref.modify fun state =>
    let { expressions := exprState, declarations } := state
    let { expressions, levels } := exprState
    let expressions := deltaExpressions.expressions.fold (init := expressions)
      fun acc key digest => acc.insert key digest
    let levels := deltaExpressions.levels.fold (init := levels)
      fun acc level digest => acc.insert level digest
    let declarations := deltaDeclarations.fold (init := declarations)
      fun acc name digest => acc.insert name digest
    { expressions := { expressions, levels }, declarations }

private def Session.collectContext (session : Session) (project : Name) (roots : Array Name)
    (scope : ContentScope) (tracing : Bool) :
    CoreM (Except Diagnostic String) := do
  if let .error issue ← checkSession session.environment project roots then return .error issue
  match ← computeRequest session project roots scope tracing with
  | .error err => return .error err
  | .ok (digest, deltaExpressions, deltaDeclarations) =>
    commitDelta session.state deltaExpressions deltaDeclarations
    return .ok digest

/-- Hash each newly reached declaration once. SCC condensation handles mutual
blocks and inductive/constructor back-links. Missing/hidden bodies fail closed;
no footprint or previous capture fills in unavailable semantics. Optional tracing
reports work and committed cache sizes, never source bytes or provider inputs. -/
def Session.context (session : Session) (project : Name) (roots : Array Name) (scope : ContentScope := .implementation) :
    CoreM (Except Diagnostic String) := do
  unless ← isTracingEnabledFor `blueprint.capture.semantic do
    return ← session.collectContext project roots scope false
  let before ← session.sizes
  let started ← IO.monoMsNow
  let heartbeats ← IO.getNumHeartbeats
  letI : ExceptToTraceResult Exception (Except Diagnostic String) := ⟨fun
    | .ok (.ok _) => .success
    | .ok (.error _) => .failure
    | .error _ => .error⟩
  withTraceNode `blueprint.capture.semantic (fun result => do
    let outcome := match result with
      | .ok (.ok _) => "complete"
      | .ok (.error _) => "unavailable"
      | .error _ => "exception"
    return m!"{roots} ({repr scope}): {outcome}; elapsedMs={(← IO.monoMsNow) - started} rawHeartbeats={(← IO.getNumHeartbeats) - heartbeats}; committed (expressions,declarations) {before} -> {← session.sizes}") do
    trace[blueprint.capture.semantic] "begin {roots}"
    session.collectContext project roots scope true

end Informal.Validation.NativeLean.Semantic
