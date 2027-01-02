/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.Elab.DeclarationRange
public import VersoBlueprint.Docstring.Canonical
public import VersoBlueprint.Docstring.Manual
public import VersoBlueprint.ExternalModuleSource
public import VersoBlueprint.Realizations.PreparedBlocks
public import VersoBlueprint.Validation.Lean

public section

/-! Native declaration and docstring preparation from the compiled environment. -/

namespace Informal.Realizations.NativeSource

open Lean Validation

private def issue (code : String) (label : Name) (message : String) : Diagnostic :=
  { code, subject := label.toString, message }

/-- Compare optional accepted snapshot ranges with the environment's current
native ranges for that same canonical declaration. This pure check does not fill
in or mutate any accepted record. -/
def checkedSourceRanges (label : Name) (snapshotRange snapshotSelection : Option Lsp.Range)
    (native : Option DeclarationRanges) : Except Diagnostic DeclarationRanges := do
  let some ranges := native
    | throw <| issue DiagnosticCode.sourceAssociationUnavailable label "Accepted declaration has no native source ranges"
  if snapshotRange.any (· != ranges.range.toLspRange) || snapshotSelection.any (· != ranges.selectionRange.toLspRange) then
    throw <| issue DiagnosticCode.sourceAssociationUnavailable label "Accepted snapshot and current native ranges disagree"
  return ranges

/-- Declaration metadata supplied by the owning producer, not a node or display
name. Snapshot ranges are compared with current native ranges, never filled in.
Package identity is recorded for imported docstring selections. -/
structure Request where
  project : Name
  canonical : Name
  /-- A recorded owner must match. With none, use the checked declaration's owner. -/
  moduleName? : Option Name
  package? : Option String := none
  range? : Option Lsp.Range := none
  selectionRange? : Option Lsp.Range := none

/-- A declaration as the compiled environment establishes it. It carries no
source document: its content is the checked declaration, not the owning file. -/
structure Prepared where
  canonical : Name
  declaration : ObjectKey
  roles : Array Name := #[]
  moduleName : Name
  ranges : DeclarationRanges
  semanticContext : Option String := none
  statementContext : Option String := none
  semanticDiagnostics : Array Diagnostic := #[]

/-- Project-level conversion of one verified declaration docstring. -/
structure CompiledDocstring where
  format : Name
  /-- Canonical review content, which may be unavailable for a displayable docstring. -/
  content : Except Diagnostic String
  preparedBlocks : Capture.PreparedBlocks
  directUses : Array Data.UseRef

/-- An owned declaration with a verified direct, nonempty docstring. -/
structure Documented extends Prepared, CompiledDocstring

private def checkOwner (request : Request) : CoreM (Except Diagnostic (ConstantInfo × Name)) := do
  let name := request.canonical
  if request.project.isAnonymous || name.isAnonymous || request.moduleName?.any (·.isAnonymous) then
    return .error <| issue DiagnosticCode.invalidSourceRequest name "Expected a named project, declaration and any supplied module"
  unless (ObjectKey.leanSpelling name).toName == name do
    return .error <| issue DiagnosticCode.unsupportedIdentity name "Canonical Lean name cannot be represented losslessly by this adapter"
  let env ← getEnv
  let some info := env.checked.get.find? name |
    return .error <| issue DiagnosticCode.missingDeclaration name "Declaration is not in the current checked environment"
  let some owner := ExternalModuleSource.moduleNameForDecl? env name
    | return .error <| issue DiagnosticCode.sourceAssociationUnavailable name "Cannot determine the current declaration owner"
  if request.moduleName?.any (· != owner) then
    return .error <| issue DiagnosticCode.sourceAssociationUnavailable name "Source module disagrees with current declaration owner"
  if let some package := request.package? then
    unless (env.getModuleIdxFor? name).bind env.getModulePackageByIdx? == some package do
      return .error <| issue DiagnosticCode.sourceAssociationUnavailable name
        "Compiled declaration belongs to a different package"
  return .ok (info, owner)

-- Read direct compiled metadata and verify via Lean's `findInternalDocString?`
-- (which consults private `inheritDocStringExt` first) that the effective
-- docstring is the declaration's own entry rather than an inherited one.
-- Pointer identity (`unsafe ptrEq`) distinguishes distinct `VersoDocString`
-- entries even when `Repr` elides `ElabInline.custom`/`ElabBlock.custom`
-- `Dynamic` payloads (such as `{name}` links to different constants). Identical
-- content deduplicated during `.olean` compaction still requires Lean to expose
-- `Lean.getInheritedDocStringTarget?` (see UPC-0022).
private def ownDocstringMetadata (name : Name) : CoreM (Except Diagnostic (String ⊕ Lean.VersoDocString)) := do
  let env ← getEnv
  let direct ← match Docstring.directCompiled env name with
    | .ok direct => pure direct
    | .error .missing =>
      return .error <| issue DiagnosticCode.unsupportedDocstring name "No direct own native docstring metadata"
    | .error .ambiguous =>
      return .error <| issue DiagnosticCode.ambiguousDocstring name "Conflicting own native docstring formats"
  -- Note: `Lean.findInternalDocString?` is partial without fuel and loops on
  -- self-inheritance (`attribute [inherit_doc foo] foo`) or ≥3-cycles accepted
  -- by `addInheritedDocString`; see UPC-0022 for a direct, non-recursive query.
  let effective? ← liftM <| Lean.findInternalDocString? env name (includeBuiltin := false)
  match direct, effective? with
  | .inl markdown, some (.inl effective) =>
    if unsafe ptrEq markdown effective then return .ok direct
    else
      return .error <| issue DiagnosticCode.inheritedDocstring name
        "Compiled docstring is inherited from another declaration"
  | .inr verso, some (.inr effective) =>
    if unsafe ptrEq verso effective then return .ok direct
    else
      return .error <| issue DiagnosticCode.inheritedDocstring name
        "Compiled Verso docstring is inherited from another declaration"
  | _, _ =>
    return .error <| issue DiagnosticCode.inheritedDocstring name
      "Compiled docstring is inherited from another declaration"

/-- Fingerprint both projections of an already verified source association. -/
def Prepared.withSemantics (source : Prepared) (semantics : NativeLean.SemanticContext) :
    CoreM Prepared := do
  let project := source.declaration.context.project
  let statement ← semantics .statement project #[source.canonical]
  let implementation ← semantics .implementation project #[source.canonical]
  return { source with
    semanticContext := implementation.toOption, statementContext := statement.toOption
    semanticDiagnostics := Realizations.canonical ((match implementation with | .ok _ => #[] | .error issue => #[issue]) ++
      (match statement with | .ok _ => #[] | .error issue => #[issue])) }

private def environmentRanges (request : Request) : CoreM (Except Diagnostic DeclarationRanges) := do
  return checkedSourceRanges request.canonical request.range? request.selectionRange?
    (← findDeclarationRanges? request.canonical)

/-- Verify ownership and ranges before planning which descriptors are needed. -/
def identify (request : Request) :
    CoreM (Except Diagnostic Prepared) := do
  let (info, owner) ← match ← checkOwner request with
    | .ok info => pure info
    | .error diagnostic => return .error diagnostic
  let ranges ← match ← environmentRanges request with
    | .ok ranges => pure ranges
    | .error diagnostic => return .error diagnostic
  let roles ← NativeLean.declarationRoles info
  return .ok {
    canonical := request.canonical
    declaration := .ofLean (.forSystem `lean request.project) request.canonical
    roles := roles.map NativeLean.NativeRole.toName, moduleName := owner, ranges }

/-- Prepare an owned declaration from compiled identity, ranges and semantics. -/
def prepare (request : Request)
    (semantics : NativeLean.SemanticContext := NativeLean.semanticContext) :
    CoreM (Except Diagnostic Prepared) := do
  match ← identify request with
  | .error d => return .error d
  | .ok source => return .ok (← source.withSemantics semantics)

/-- Compile the selected comment independently of the selection's owner and package checks. -/
def compileDocstring (name : Name) (doc : String ⊕ Lean.VersoDocString) :
    CoreM CompiledDocstring := do
  let content := match doc with
    | .inl markdown => .ok markdown
    | .inr verso => (Docstring.canonicalVersoDocstring verso).mapError fun diagnostic =>
      { diagnostic with subject := name.toString }
  return {
    format := Docstring.format doc
    content
    preparedBlocks := .ofBlocks (Docstring.manualBlocks doc)
    directUses := Docstring.directUses doc }

/-- Verify this request before using the capture's shared docstring conversion. -/
def identifyDocumented (request : Request)
    (compile : Name → (String ⊕ Lean.VersoDocString) → CoreM CompiledDocstring)
    (finish : Prepared → CoreM Prepared := pure) :
    CoreM (Except Diagnostic Documented) := do
  let source ← match ← identify request with
    | .ok source => pure source
    | .error diagnostic => return .error diagnostic
  let doc ← match ← ownDocstringMetadata request.canonical with
    | .ok doc => pure doc
    | .error diagnostic => return .error diagnostic
  unless Docstring.isNonEmpty doc do
    return .error <| issue DiagnosticCode.missingDocstring request.canonical "Empty compiled docstring"
  return .ok {
    toPrepared := ← finish source
    toCompiledDocstring := ← compile request.canonical doc }

/-- Include the exact descriptors when returning a reusable documented source. -/
def prepareDocumented (request : Request)
    (semantics : NativeLean.SemanticContext := NativeLean.semanticContext)
    (compile : Name → (String ⊕ Lean.VersoDocString) → CoreM CompiledDocstring := compileDocstring) :
    CoreM (Except Diagnostic Documented) :=
  identifyDocumented request compile (·.withSemantics semantics)

end Informal.Realizations.NativeSource
