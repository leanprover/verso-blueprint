/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import VersoBlueprint.SourcePayload
public import VersoBlueprint.Realizations
public import VersoBlueprint.Validation
public import VersoBlueprint.Util.SHA256
public import Vir.Package.Name

public section

/-! Keyed raw source inputs for the canonical collector. These are recipes and
subordinate presentation payloads, not admitted model fragments or observations.
Producer identities belong to the complete registration envelope. This module
installs no store, producer, default selection policy or completion evaluator. -/

namespace Informal.SourceData

open Lean Realizations

/-- Where an authored source belongs. Prose, text and markup sources state the
role of their selected content, such as `statement`, `proof` or `implementation`.
Compiled Lean payloads state no role: capture derives each declaration's roles
from its checked classification. -/
structure SourceDestination where
  realization : RealizationBase
  role : Option Name
  deriving Repr, Inhabited, BEq, DecidableEq, ToJson

def SourceDestination.keyFor (destination : SourceDestination) (role : Name) : RealizationKey :=
  destination.realization.keyFor role

def SourceDestination.address (destination : SourceDestination) : String :=
  (destination.keyFor (destination.role.getD `compiled)).address

/-- The direct doc comment of the declaration introducing an attribute node.
The attribute site locates the registration. The declaration owns the comment. -/
structure OwnDocstring where
  moduleName : Name
  canonical : Name
  /-- Raw uses before attribute exclusions or merging with other dependencies. -/
  directUses : Array Data.UseRef := #[]
  deriving Repr

/-- A consumer directive explicitly selects the direct docstring of one of its
native attachments. The site lives in SourceSelection.source. An unavailable
upstream source is assessment data and leaves the native attachment usable. -/
structure AdoptedDocstring where
  consumerModule : Name
  canonical : Name
  moduleName : Name
  package : Option String
  directUses : Array Data.UseRef := #[]
  deriving Repr, Inhabited

/-- Authored prose carries blocks. Compiled docstrings carry their typed selection and uses. -/
inductive ProviderPayload where
  | prose (body : Data.InformalBody)
  | ownDocstring (owner : OwnDocstring)
  | attachedDocstring (selection : AdoptedDocstring)
  | namedDocstring (selection : AdoptedDocstring)
  | leanInline (code : Data.Code)
  | text (raw : String) (sourceText : Option String := none)
  /-- Raw markup and its authored external location. -/
  | markup (value : Data.ExternalMarkup) (sourceText : Option String := none)
  /-- External foreign source selector whose excerpt text is not captured at elaboration. -/
  | externalReference (selector : String)
  deriving Repr, Inhabited

structure SourceSelection where
  destination : SourceDestination
  document : DocumentKey
  source : Data.SourceLocationResult
  payload : ProviderPayload
  deriving Repr, Inhabited

def SourceSelection.context (selection : SourceSelection) : Context :=
  selection.document.context

def SourceSelection.ownDocstring (selection : SourceSelection) : Option OwnDocstring :=
  match selection.payload with
  | .ownDocstring owner => some owner
  | _ => none

def SourceSelection.adoption (selection : SourceSelection) : Option AdoptedDocstring :=
  match selection.payload with
  | .attachedDocstring source | .namedDocstring source => some source
  | _ => none

def SourceSelection.format (source : SourceSelection) : Name :=
  source.destination.realization.format

def SourceSelection.isNamedDocstring (source : SourceSelection) : Bool :=
  source.payload matches .namedDocstring _

def SourceSelection.adoptedProjectIssue (source : SourceSelection) : Diagnostic :=
  { code := DiagnosticCode.docstringSourceProjectMismatch, subject := source.destination.address
    message := "The attached docstring's origin must match its selected native realization" }

/-- Built-in prose, docstring, and native Lean formats that cannot be claimed as
foreign code-block languages. -/
def isReservedForeignFormat (name : Name) : Bool :=
  name == `verso || name == `markdown || name == `docstring || name == `versodocstring || name == `lean

/-- Stable identity of an owning Lean module, independent of its display name and checkout. -/
def modulePath (moduleName : Name) : String :=
  "module:" ++ Vir.nameKey moduleName

/-- Copy the span from the first syntax node through the last in the same original compiler input. -/
def originalSourceSpan? (first last : Syntax) : Option String := do
  let .original leading _ _ _ := first.getHeadInfo | none
  let .original _ _ trailing _ := last.getTailInfo | none
  guard (leading.str == trailing.str)
  let start ← first.getPos?
  let stop ← last.getTailPos?
  guard (start.byteIdx <= stop.byteIdx &&
    String.Pos.Raw.isValid leading.str start && String.Pos.Raw.isValid leading.str stop)
  return String.Pos.Raw.extract leading.str start stop

/-- Copy only the selected text from an elaborator syntax buffer. -/
def originalSourceText? (stx : Syntax) : Option String :=
  originalSourceSpan? stx stx

/-- Copy the per-line physical body bytes from a `VersoCodeBlock`, keeping each
line's parsed body span and excluding inter-line fence-indentation trivia. -/
def originalCodeBlockText? (contents : Lean.Doc.VersoCodeBlock) : Option String := do
  let mut out := ""
  for line in contents.getVersoCodeBlockLines do
    let chunk ← originalSourceText? line.raw
    out := out ++ chunk
  return out

private def interpretedOrPhysical (interpreted : String) (physical? : Option String) : String :=
  match physical? with
  | some physical =>
    if physical.replace "\r\n" "\n" == interpreted.replace "\r\n" "\n" then physical else interpreted
  | none => interpreted

/-- Text retained by the compiled source registration. Direct docstrings are
selected separately from the compiled declaration's metadata. -/
def SourceSelection.selectedText (source : SourceSelection) : Except Diagnostic String :=
  match source.payload with
  | .prose body => match body.sourceText with
    | some text => .ok text
    | none => .error {
      code := "source-selection-unavailable", subject := source.destination.address
      message := "No original prose text was retained when the module was elaborated" }
  | .ownDocstring _ | .attachedDocstring _ | .namedDocstring _ => .error {
      code := "source-selection-unavailable", subject := source.destination.address
      message := "Docstring content comes from compiled declaration metadata" }
  | .text raw text => .ok (interpretedOrPhysical raw text)
  | .markup markup text => .ok (interpretedOrPhysical markup.raw text)
  | .leanInline _ => .error {
      code := "source-selection-unavailable", subject := source.destination.address
      message := "Inline Lean content is a compiled declaration" }
  | .externalReference selector => .error {
      code := "source-selection-unavailable", subject := source.destination.address
      message := s!"External source '{selector}' text was not captured during elaboration" }

def SourceSelection.selectedDocumentKey (source : SourceSelection) : DocumentKey := Id.run do
  if let some selection := source.adoption then
    let tag := if source.isNamedDocstring then "#named-docstring:" else "#adopted-docstring:"
    return { source.document with path := source.document.path ++ tag ++
      (toJson (Vir.nameKey selection.consumerModule, Vir.nameKey source.destination.realization.node,
        Vir.nameKey source.destination.realization.origin, Vir.nameKey source.format, Vir.nameKey (source.destination.role.getD .anonymous),
        selection.package, Vir.nameKey selection.moduleName, Vir.nameKey selection.canonical)).compress }
  let identity := match source.ownDocstring, source.payload with
    | some owner, _ => toJson ("own-docstring", Vir.nameKey owner.moduleName, Vir.nameKey owner.canonical)
    | none, .externalReference selector => toJson ("external-reference", selector)
    | none, _ => .str ((source.selectedText.map SHA256.text).toOption.getD "unavailable")
  if source.payload matches .leanInline _ then return source.document
  return { source.document with path := source.document.path ++ "#selection:" ++ (toJson (
    Vir.nameKey source.destination.realization.node,
    Vir.nameKey source.destination.realization.origin, Vir.nameKey source.format,
    Vir.nameKey (source.destination.role.getD .anonymous),
    identity)).compress }

/-- Resolve raw directive or docstring references into selectors owned by one exact source. -/
def usesFor (source : RealizationKey) (demand : UseDemand) (references : Array Data.UseRef) :
    Array AuthoredUse :=
  references.map fun ref => { source, target := .bare ref.label demand, origin := ref.origin, intent := ref.intent }

def SourceSelection.roleKey? (source : SourceSelection) : Option RealizationKey :=
  source.destination.role.map source.destination.realization.keyFor

/-- Attached and named docstrings contribute dependencies to their own editions,
including when a different edition supplies the default prose. -/
def SourceSelection.adoptedUses (source : SourceSelection) : Array AuthoredUse :=
  match source.roleKey?, source.adoption with
  | some key, some adoption => usesFor key .statement adoption.directUses
  | _, _ => #[]

/-- Whether an authored dependency target satisfies basic structural validity. -/
def validTarget : AuthoredTarget → Bool
  | .bare label _ => !label.isAnonymous
  | .reachedBase base _ => base.valid
  | .exact key => key.valid

/-- Resolve an author exclusion against the reached base. A suppressed graph
self-edge and a declaration excluded by its author are different facts. -/
def excludedDependency (excluded : Array AuthoredTarget) (reached : RealizationBase) : Bool :=
  excluded.any fun exclusion =>
    match exclusion with
    | .bare label _ => label == reached.node
    | .reachedBase target _ => target == reached
    | .exact key => key.base == reached

/-- An authored use names a whole destination. It cannot require its own base. -/
def allowsDependency (base : RealizationBase)
    (excluded : Array AuthoredTarget) (target : AuthoredTarget) : Bool :=
  let reached := match target with
    | .bare label _ => { base with node := label }
    | .reachedBase target _ => target
    | .exact key => key.base
  reached != base && !excludedDependency excluded reached

/-- One inferred use before aggregation. Both names are exact Lean identities.
The source role determines demand, including statement-valued definitions.
Only the recipe is persisted in the environment. -/
structure InferredUse where
  source : RealizationKey
  owner : Name
  target : RealizationBase
  reached : Name
  deriving Ord, Repr, Inhabited, BEq, DecidableEq

def InferredUse.toUse (hit : InferredUse) : AuthoredUse := {
  source := hit.source
  target := .reachedBase hit.target (if hit.source.role == `statement then .statement else .complete)
  origin := .automatic }

/-- The concept graph does not display internal declaration dependencies. -/
def InferredUse.visible (hits : Array InferredUse) : Array AuthoredUse :=
  canonical (hits.filterMap fun hit =>
    if hit.source.base == hit.target then none else some hit.toUse)

/-- One compiled Lean declaration tracked by an automatic-dependency request,
together with the immutable body-owner role (`statement`, `proof`, or
`implementation`) determined at registration time. -/
structure AutoDepDecl where
  name : Name
  bodyRole : Name := `statement
  deriving Inhabited, Repr, BEq, DecidableEq

/-- Persisted site-scoped dependency resolution request. Combines optional
automatic inference (`decls`) and any site-local authored uses (`authoredUses`)
that are subject to dynamic declaration exclusions (`excludedStatementDecls` /
`excludedProofDecls`). Resolved against the complete association inventory so
statement and proof edges are independent of authoring order while keeping
exclusions strictly scoped to their declaring contribution. -/
structure AutoDepSpec where
  base : RealizationBase
  decls : Array AutoDepDecl := #[]
  expandHelpers : Bool := true
  /-- Site-local authored uses filtered by this site's dynamic declaration
  exclusions (disjoint from `Registration.uses`). -/
  authoredUses : Array AuthoredUse := #[]
  /-- Optional proof planning context emitted iff a site-local proof use in
  `authoredUses` survives dynamic declaration exclusion. -/
  proofPlanning? : Option Context := none
  excludedStatementLabels : Array Name := #[]
  excludedProofLabels : Array Name := #[]
  /-- Excluded Lean declarations resolved dynamically against the active association
  inventory so earlier and later attachments on an excluded declaration behave identically. -/
  excludedStatementDecls : Array Name := #[]
  excludedProofDecls : Array Name := #[]
  deriving Inhabited, Repr, BEq, DecidableEq

def AutoDepSpec.valid (node : Name) (spec : AutoDepSpec) : Bool :=
  spec.base.valid && spec.base.node == node &&
    !spec.decls.any (fun decl => decl.name.isAnonymous || decl.bodyRole.isAnonymous) &&
    spec.authoredUses.all (fun use =>
      use.source.valid && use.source.node == node && validTarget use.target) &&
    spec.proofPlanning?.all Context.valid &&
    !spec.excludedStatementLabels.any Name.isAnonymous &&
    !spec.excludedProofLabels.any Name.isAnonymous &&
    !spec.excludedStatementDecls.any Name.isAnonymous &&
    !spec.excludedProofDecls.any Name.isAnonymous

def AutoDepSpec.allowsUse (spec : AutoDepSpec)
    (statementExcluded proofExcluded : Array AuthoredTarget) (use : AuthoredUse) : Bool :=
  let excluded := if use.sourceAxis == `proof then proofExcluded else statementExcluded
  allowsDependency spec.base excluded use.target

/-- One registration in the existing Blueprint entry/transaction. Metadata is
language independent; sources and dependencies retain their exact destinations.
This is raw authoring input, not a partial admitted model or validation result. -/
structure Registration extends Data.NodeContribution where
  /-- This producer introduces the concept, even when it supplies no source body. -/
  introduces : Bool := false
  /-- The configured project at this producer, independent of foreign attachment origins. -/
  configuredProject : Option Name := none
  sources : Array SourceSelection := #[]
  uses : Array AuthoredUse := #[]
  /-- Persisted automatic-dependency inference requests from this producer. -/
  autoDeps : Array AutoDepSpec := #[]
  /-- Explicit planning slots, with their producer's context. -/
  planning : Array (RealizationKey × Context) := #[]
  deriving Repr, Inhabited

def hasConceptEvidence (registrations : Array Registration) (hasSelectedFacts : Bool) : Bool :=
  hasSelectedFacts || registrations.any (·.introduces)

/-- Source destinations that claim an authored owner. -/
def Registration.authoredDestinations (registration : Registration) : Array SourceDestination :=
  registration.sources.filterMap fun source => do
    guard (source.destination.role == some `statement)
    match source.payload with
    | .prose body => if body.hasBody then some source.destination else none
    | .ownDocstring _ | .attachedDocstring _ => some source.destination
    | _ => none

/-- Native associations preserve Lean's typed identity and every snapshot field.
The collector must retain the whole association, including its destination, in
producer equality. Foreign identifiers never enter this Lean-provider type. -/
structure NativeAssociation where
  realization : RealizationBase
  context : Context
  /-- Where the declaration is presented, such as `statement` or `proof`. Roles
  come from the checked declaration; this placement is their fallback only when
  the declaration cannot be classified, so it stays visible where it was put. -/
  placement : Name
  reference : Data.ExternalRef
  deriving Repr, Inhabited, DecidableEq, ToJson

def NativeAssociation.keyFor (association : NativeAssociation) (role : Name) : RealizationKey :=
  association.realization.keyFor role

/-- Basic raw-envelope assertions, before a complete composed model exists.
Retain malformed typed names for their separate native admission boundary. -/
def NativeAssociation.rawIssues (association : NativeAssociation) (node : Name) : Array Diagnostic := Id.run do
  let subject := (association.keyFor association.placement).address
  let diagnostic (code message : String) : Diagnostic := { code, subject, message }
  let mut issues := #[]
  if node.isAnonymous || !association.realization.valid || association.realization.node != node then
    issues := issues.push (diagnostic "source-destination-mismatch"
      "Native association destination must retain its enclosing concept")
  if !association.context.valid || association.context.system != some `lean ||
      association.realization.format != `lean then
    issues := issues.push (diagnostic DiagnosticCode.wrongNativeContext
      "Native association requires an explicit Lean project context")
  if association.placement.isAnonymous then
    issues := issues.push (diagnostic "unknown-native-placement" "Native association requires an explicit placement")
  return issues

private def issue (code : String) (subject : Subject) (message : String) : Diagnostic :=
  { code, subject := (subject.realization?.map (·.address)).getD (toJson subject).compress, message }

private def destinationIssues (node : Name) (key : RealizationKey) (context : Context)
    (model : Realization) : Array Diagnostic := Id.run do
  let subject := Subject.realization key
  let mut issues := #[]
  if node.isAnonymous || !key.valid || key.node != node || key != model.key then
    issues := issues.push (issue "source-destination-mismatch" subject
      "Enclosing concept, source destination and composed realization must agree")
  if !context.valid || context != model.context then
    issues := issues.push (issue DiagnosticCode.sourceContextMismatch subject
      "Source context must equal its composed realization context")
  return issues

private def hasDocstringOwner (moduleName canonical : Name) : Bool :=
  !moduleName.isAnonymous && !canonical.isAnonymous

/-- Structural source assertions available before complete model composition. -/
def SourceSelection.rawIssues (source : SourceSelection) (node : Name) : Array Diagnostic := Id.run do
  let subject := Subject.realization (source.destination.keyFor (source.destination.role.getD `compiled))
  let mut issues := #[]
  if node.isAnonymous || !source.destination.realization.valid || source.destination.realization.node != node then
    issues := issues.push (issue "source-destination-mismatch" subject "Source must retain its enclosing concept")
  match source.payload, source.destination.role with
  | .leanInline _, some _ =>
    issues := issues.push (issue "unexpected-source-role" subject
      "Compiled Lean sources take their roles from the checked declarations")
  | .leanInline _, none => pure ()
  | _, none =>
    issues := issues.push (issue "unknown-source-role" subject "Source requires an explicit role")
  | _, some role =>
    if role.isAnonymous then
      issues := issues.push (issue "unknown-source-role" subject "Source requires an explicit role")
  if !source.document.valid || source.format.isAnonymous then
    issues := issues.push (issue "source-document-context" subject "Source requires an explicit project, format and owning document")
  match source.payload with
  | .leanInline _ =>
    if source.context.system != some `lean || source.format != `lean then
      issues := issues.push (issue "source-payload-context" subject "Compiled Lean payload requires a Lean source context")
  | .prose _ =>
    if source.context.system.isSome || (source.format != `verso && source.format != `markdown) then
      issues := issues.push (issue "source-payload-context" subject "Authored prose requires a Verso or Markdown format")
  | .ownDocstring _ | .attachedDocstring _ | .namedDocstring _ =>
    if source.context.system.isSome || !isDocstringFormat source.format then
      issues := issues.push (issue "source-payload-context" subject "Compiled docstrings require a docstring format")
  | .markup value _ =>
    if source.context.system.isSome || source.format != Name.mkSimple value.language.key then
      issues := issues.push (issue "source-payload-context" subject "Markup language must agree with its source context")
  | .text .. => pure ()
  | .externalReference selector =>
    if blank selector then
      issues := issues.push (issue "invalid-source-location" subject "External source selector must be non-empty")
  if let some owner := source.ownDocstring then
    unless source.destination.role == some `statement && hasDocstringOwner owner.moduleName owner.canonical do
      issues := issues.push (issue "invalid-own-docstring" subject
        "An attribute docstring requires a prose statement and its owning declaration")
  if let some selection := source.adoption then
    unless hasDocstringOwner selection.moduleName selection.canonical && !selection.consumerModule.isAnonymous &&
        (source.isNamedDocstring || source.destination.role == some `statement) do
      issues := issues.push (issue "invalid-docstring-adoption" subject
        "Docstring adoption requires a consumer and a canonical declaration; attached adoptions require the statement role")
  match source.source.ok, source.source.location, source.source.error with
  | true, some location, none =>
    if blank location.path then
      issues := issues.push (issue "invalid-source-location" subject "Presentation source location requires a path")
  | false, none, some reason =>
    if blank reason then
      issues := issues.push (issue "invalid-source-location" subject "Unavailable source needs an explanation")
  | _, _, _ =>
    issues := issues.push (issue "invalid-source-location" subject "Source location must be explicitly found or unavailable")
  return issues

/-- Structural assertions against the complete composed definition. This does
not read source, compare producer envelopes, admit a fragment or check a proof. -/
def SourceSelection.issues (source : SourceSelection) (node : Name) (model : Realization) : Array Diagnostic := Id.run do
  let subject := Subject.realization (source.destination.keyFor (source.destination.role.getD `compiled))
  let mut issues := source.rawIssues node ++
    destinationIssues node model.key source.context model
  if model.key.base != source.destination.realization ||
      source.destination.role.any (· != model.key.role) then
    issues := issues.push (issue "source-role-mismatch" subject "Source must select its realization base and any explicit role")
  if !model.documents.contains source.selectedDocumentKey then
    issues := issues.push (issue "source-document-membership" subject "Composed realization must retain its selected source document")
  return issues

/-- Missing work is keyed by placement and spelling within the native base.
Only the request at that placement is blocked. -/
def unresolvedFor (associations : Array NativeAssociation) (role : Name) : Array Name :=
  canonical <| associations.filterMap fun a =>
    if a.placement == role && !a.reference.present then some a.reference.written else none

/-- Only selected declarations and inline definitions enter native verification. -/
def nativeNames (associations : Array NativeAssociation) (sources : Array SourceSelection) : Array Name := Id.run do
  let external := associations.filterMap (·.reference.boundName?)
  let inline := sources.flatMap fun source => match source.payload with
    | .leanInline code => code.definedDefs.map (·.name) ++ code.definedTheorems.map (·.name)
    | _ => #[]
  let mut seen : Std.HashSet Name := {}
  let mut names := #[]
  for name in external ++ inline do
    unless seen.contains name do
      seen := seen.insert name
      names := names.push name
  return names

/-- The direct roles one compiled Lean declaration contributes. Only its
classification decides: the checked roles, or the owning-source roles when the
check is unavailable. Without either, the declaration still belongs somewhere:
a native association falls back to its placement and an inline payload to the
kind it was elaborated as, so an unresolved declaration stays visible. -/
def declarationRoles (associations : Array NativeAssociation) (sources : Array SourceSelection)
    (classified : Array Name) (name : Name) : Array Name := Id.run do
  unless classified.isEmpty do return canonical classified
  let mut fallback := (associations.filter (·.reference.boundName? == some name)).map (·.placement)
  for source in sources do
    if let .leanInline code := source.payload then
      if code.definedDeclNames.contains name then
        let theorems := (code.definedTheorems.map (·.name)).foldl Data.pushUniqueNativeName #[]
        fallback := fallback ++ #[`statement, if theorems.contains name then `proof else `implementation]
  return canonical fallback

/-- Check the complete native membership of an ordinary composed Lean model.
Unlike the destination-only `issues` checks, this requires the exact union of
declarations whose roles include this realization's role. Call on the whole
collected batch for this realization, including all missing references and
inline declarations, before full model admission.

The existing string ObjectKey codec has a bounded supported scope: reject a
non-round-tripping typed identity instead of comparing it to another declaration.
This is not the selected-name admission gate, source lookup or proof checking.
No model, input record, required key or presentation payload is changed. -/
def nativeMembershipIssues (node : Name) (model : Realization)
    (associations : Array NativeAssociation) (sources : Array SourceSelection)
    (checkedRoles : Array (Name × Array Name) := #[]) : Array Diagnostic := Id.run do
  let subject := Subject.realization model.key
  let rolesFor (name : Name) : Array Name :=
    declarationRoles associations sources ((checkedRoles.find? (·.1 == name)).map (·.2) |>.getD #[]) name
  let belongsHere (base : RealizationBase) : Bool := base.keyFor model.key.role == model.key
  let mut issues := destinationIssues node model.key model.context model
  issues := issues ++ associations.flatMap fun association => Id.run do
    let mut found := association.rawIssues node ++ destinationIssues node model.key association.context model
    let roles := match association.reference.boundName? with
      | some name => rolesFor name
      | none => #[association.placement]
    if roles.contains model.key.role && !belongsHere association.realization then
      found := found.push (issue "source-destination-mismatch" (.realization model.key)
        "Native association does not belong to this direct realization")
    return found
  issues := issues ++ sources.flatMap fun source => Id.run do
    let mut found := source.rawIssues node ++ destinationIssues node model.key source.context model
    let selectsHere := match source.payload with
      | .leanInline code => code.definedDeclNames.any fun name => (rolesFor name).contains model.key.role
      | _ => source.destination.role == some model.key.role
    if selectsHere && !belongsHere source.destination.realization then
      found := found.push (issue "source-destination-mismatch" (.realization model.key)
        "Source belongs to a different direct realization")
    return found
  if model.context.system != some `lean then
    issues := issues.push (issue DiagnosticCode.wrongNativeContext subject
      "Native membership checking requires an ordinary Lean realization")
  match Validation.NativeLean.NativeRole.ofName? model.key.role with
  | none =>
    return canonical (issues.push (issue "unknown-native-role" subject
      "Lean declarations require a statement, proof, or implementation role"))
  | some role =>
    if model.declarations.any (·.projection != role.projection) then
      issues := issues.push (issue "native-role-projection" subject
        "Each native declaration projection must agree with its direct realization role")
  -- Keep the typed Name through collection; only a lossless supported spelling
  -- may cross the present pure model's ObjectKey boundary.
  if model.unresolved != unresolvedFor associations model.key.role then
    issues := issues.push (issue "native-role-membership" subject
      "Unresolved attachments must stay at their authored placement")
  let names := nativeNames associations sources
  for name in names do
    if name.isAnonymous || (ObjectKey.leanSpelling name).toName != name then
      issues := issues.push (issue "unsupported-native-identity" subject
        "Collected native identity cannot be represented losslessly by the current ObjectKey codec")
  let object := ObjectKey.ofLean model.context
  let expectedNames := names.filter fun name => (rolesFor name).contains model.key.role
  let expected := canonical (expectedNames.map object)
  if canonical (model.declarations.map (·.object)) != expected then
    issues := issues.push (issue "native-role-membership" (.realization model.key)
      "Composed realization declarations must equal its selected native and inline declarations")
  return canonical issues

def validUse (node : Name) (use : AuthoredUse) : Bool :=
  use.source.valid && use.source.node == node && validTarget use.target

end Informal.SourceData
