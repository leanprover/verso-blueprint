# Completeness Evidence and Realizations API

Back to [Lean APIs and Runtime Internals](../API.md) · [Documentation Index](../README.md).

## Keyed source and realization data

`Informal.Data.NodeInventory` is the compiled node information for one Blueprint
label: the checked assembly of every registration, with its module provenance
(`ownerModule`, `modules`). It stores keyed `sources`, scoped `uses`, and typed
`nativeAssociations`; it no longer stores a fixed statement/proof body or fixed
external-reference arrays. The persisted input is the label's
`Environment.NodeRegistrations`; the inventory is rebuilt from it on import and is
read with `Environment.getNodeInventory?`.
Use `NodeInventory.proseView origin format role`, `usesOn role`,
`nativeRefsOn placement`, and the other `NodeInventory` helpers for display. These
are derived views and must not be written back as semantic input: they
intentionally omit some destination and scope information retained by the keyed
arrays.

Custom source producers submit an `Informal.SourceData.Registration` through
`Informal.Environment.contribute`. The registration extends the shared node
metadata and carries `SourceData.SourceSelection` values with a
`SourceDestination` (node, origin, format, and optional role), a document key
with `system` and `project` context, source location, and typed payload.
Set `introduces := true` on producers that introduce a concept, including
bodyless statements. Proof and metadata extensions can leave it false. Prose, text and markup sources
state their role, such as `statement`, `proof` or `implementation`; Rust code
blocks are `implementation`. Compiled Lean payloads state no role
(`role := none`): capture derives each declaration's roles from its checked
classification. Each `AuthoredUse` names its exact source realization and an
`AuthoredTarget`. A bare label uses the source origin, a reached base retains
the target base discovered through a Lean declaration, and an exact target
names all four fields. Lean statement and completion demands select different
contracts. A prose citation records the authored selector in its review binding
and can be resolved without depending on native completion.

A `SourceData.NativeAssociation` attaches a compiled declaration to a node. Its
`placement`, such as `statement` or `proof`, only says where the declaration is
presented. The declaration's roles come from its checked classification: a
theorem contributes a statement and proof, a data definition a type-only
statement and implementation, and a proposition definition a statement.
Only a declaration that cannot be classified falls back to its placement, so it
stays visible where its author put it.

Identified records in `Informal.Contributions.Record` carry native declaration
associations and priority. Call `Environment.contributeRecord` when supplying
those selected facts; its producer-site identity must be stable across import
replay. Ordinary directives and attributes already use the same environment
admission path. A registration/import candidate is committed as a unit;
capture rejects structural conflicts instead of returning a partial registry.

Use `Informal.Realizations.Assessment.run` for consumer validation rather than
assembling a `Registry` from display data. Capture gathers the ordinary source
inventory and explicit authoring records and checks current Lean inputs.
Elaboration derives obligations and admits the complete model. Graph, summary,
headings and CLI queries share the resulting snapshot.
Pure `Validation`/`Translations` APIs can evaluate supplied contracts
and observations, but a supplied `passed` observation is not authenticated or
rechecked by those pure functions. Use the native capture/provider path when a
real Lean check is required. See [Lean completeness and realization
assessment](#lean-completeness-evidence) for the public query contract.

`Commands.CoverageSplit` uses `nativeCompleteRequirementsPending` and
`requirementsComplete`, replacing `formalizedWithoutAncestors` and `fullyClosed`.
`requirementsComplete` counts entries whose generated native checks and selected
Blueprint prerequisites pass. `nativeCompleteRequirementsPending` counts entries
whose local native checks pass while a selected prerequisite is unfinished.
Independent expected propositions and reviews have their own detailed results.

`Validation.NodeAssessment` folds the registry standing of each selected
ordinary Lean realization into its role. Each use requires all of its target's
ordinary Lean declarations, and its axis picks a theorem's statement or proof
check. `manifest.frontier.uses` retains the exact edge inventory and failed
selections. Widgets and code headings share the same standing-based wording.

Node labels are stable global concept identifiers within the Blueprint.
Realization keys are node-scoped selectors for current representations, with no
cross-revision stability guarantee. Agent workflows should retain the node label
and query its current realizations; persisted evidence must still match current
content and requirements.

Ordinary capture validates public labels before returning a snapshot: labels must
be nonempty, round-trip through Lean name JSON, and have distinct readable CLI
spellings. The same check includes unresolved dependency targets and parent group
names (groups have their own namespace). For example, a simple string label
`"A.b"` and the hierarchical Lean name `A.b` are individually supported but cannot
identify different nodes in one capture because both query as `A.b`. Choose
explicit distinct labels to resolve the diagnostic. Pure registries can still
represent arbitrary typed names; they are not a bypass for public capture checks.

Generated name fields use Lean's display encoding. Internal admission,
producer identities, and content bindings use structural identities.

Native expected-goal results expose `Goal.fingerprint`, an opaque structural
identity scoped by its context. This replaces `Goal.proposition`; it is not
readable proposition text, and comparing fingerprints does not perform Lean
conversion checking. The native provider still checks the independently authored
expectation and witness using definitional equality and the kernel.

Realizations use the key `(node, origin, format, role)`. Markdown and Verso
docstrings use `docstring` and `versodocstring` respectively. A Lean theorem can
supply separate statement and proof realizations from one declaration: the
statement selects its proposition, while the proof selects its implementation.
In Lean, `Realization.body` is either `.planned` or `.materialized` with
declaration and document selections. Admission requires at least one selection
for a materialized body. The core `Realization` serializer emits flat `stub`,
`declarations`, and `documents` fields. The realization display row exposes
`planned` and the registry's `standing`.

Translations use the closed `TranslationKind` cases `.correspondence`,
`.proves`, `.formalization`, and `.informalization`. Endpoints name exact
realizations, with disjoint keys on each side. Lean's `EndpointRole.semantic`
serializes as `"target"`, and `.context` serializes as `"context"`. Rewriting proof content does not change a statement binding when the
selected statement and its interpretation stay unchanged. A proof required only
as a completion prerequisite remains a separate gate and is not implicitly added
to the reviewed content. Native completeness is still checked against the
current source.

Planning vocabulary is scoped by `(origin, format)`. Built-in roles apply to
known scopes, and explicitly registered realization keys can use a custom role
without authorizing that role for absent keys. A node's display includes links
incident to the node through either semantic or context endpoints.

Link display rows expose `standing` and nullable `coverageResult` and
`correspondenceResult` statuses. Formalization coverage checks semantic target
completion, and informalization coverage checks delivery of target content.
Correspondence requires an attached claim or a translation-owned review listed in
`required`. When correspondence is contracted, its own obligations are evaluated
independently of target coverage. Use `Registry.resultFor` for the aggregate
translation result, which requires all applicable projections to complete. A completed correspondence can link a realization to an
independently complete semantic peer on the opposite side at the same node.

Each review obligation names its criterion and required reviewer. A
`ReviewSelection` explicitly selects its current judgment, or selects none;
stale, missing, rejected or unsuitable selected judgments do not fall back to an
older approval. Requirement bindings include the selected subject/content and
its local contract, while evidence and review-selection state affect eligibility
and completion rather than the binding. The `vbp-binding-sha256-v6` encoding
makes older bindings stale; recapture and reassess affected judgments. See the
[bindings and prerequisites](../design/REALIZATIONS_AND_TRANSLATIONS.md#bindings-and-prerequisites)
for source identity and migration limits.

`NativeLean.CheckedDeclaration.classification` carries a closed declaration
classification when the checked environment supplies the original declaration
kind. Its roles are an ordered array of `NativeLean.NativeRole`. Convert with
`NativeRole.toName` at generic realization and source boundaries. The
`NativeSource.Prepared.roles` replay field continues to use Lean names.

`NativeLean.SemanticContext` takes `ContentScope`, project and roots. Create it
with `NativeLean.newSemanticContext` within one immutable checked environment;
reuse it sequentially within that capture only. `NativeLean.Checked` and
`NativeSource.Prepared` expose implementation `semanticContext` and
`statementContext` descriptors separately. These opaque descriptors are freshness
inputs, never proof certificates. Ordinary consumers should use capture rather
than assemble provider descriptors themselves.

Standalone source adapters can use `NativeSource.prepare` for checked declaration
identity and `NativeSource.prepareDocumented` for the declaration's own comment.
Supply a canonical declaration name and set `NativeSource.Request.moduleName?`
to `some owner` to check a recorded module. Use `none` only when no owner was
recorded. Both paths require a current owner in the checked environment and
return it in `Prepared.moduleName`. Neither performs namespace resolution.
Ordinary graph and query consumers use `Assessment.run` for admitted models and
validation evidence. For experiments on a single immutable source inventory,
call `Capture.collect (Capture.Raw.ofState state)` with resolved inventory.
This returns `Capture.Facts` before validating translation policies.
Use `Capture.plan`, `Capture.observe` and `Capture.replay` separately to
inspect or reuse the keyed provider answers.
Call `Elaboration.evaluate facts extra` for each additional array of translation
policies. Authored policies apply in every run. This pure API performs no file
reads and consults no ambient project options. `Assessment.evaluate plan answers`
is the short form with authored rules only. The production entry point resolves
the [standard rule and authored rules](../guides/lean-integration.md#translation-policies)
through `Environment.configuredPolicies` before observation.

Capture resolves native declarations, including inline Lean code and named
specifications, from the checked environment. Direct documentation comes from
Lean's compiled metadata. Markdown binds the stored string and Verso binds a
tagged encoding of its elaborated structure and supported extension payloads.
An unsupported extension produces `unsupported-docstring-extension` and
leaves the declaration's native checks available. Rebuild the owner to update
any of these inputs.

Verso registration copies the authored prose or fence body during elaboration.
Directive headers and options are separate from the prose selection. Inline
Lean registrations carry the typed module that compiled their declarations.
The `DocumentKey` encodes the module name losslessly and identifies the selection.
Source links and physical paths are presentation metadata. Only `AuthoredBatch.sources`
uses the document reader. Those keys must have project-relative paths to
external non-Lean files. Reviews over migrated selections may need to be
recaptured and reassessed.

## Node and blueprint completion in Lean

Import `VersoBlueprint.Realizations.Completion` and derive the counts once
from an admitted `Informal.Realizations.Assessment.Snapshot` with
`let index := snapshot.completionIndex`. For example, to distinguish an
unknown label from an existing node with no requests, use

```lean
import VersoBlueprint.Realizations.Completion

open Informal.Realizations.Assessment

def completionText (index : Completion.Index) (label : Lean.Name) : String :=
  match index.byNode[label]? with
  | none => "unknown node"
  | some counts =>
    if !counts.assessed then "unassessed"
    else if counts.complete then "complete"
    else s!"{counts.satisfied}/{counts.total} obligations met"
```

`snapshot.completionItems` lists the exact requests, their current results
and policy slots. Each item counts once toward the blueprint and toward at
most one node, given by `item.node?`. A relation without a policy owner counts
only toward the blueprint. `index.progress.blueprint` counts distinct requests.
`index.progress.nodes` counts assessed nodes and
`index.progress.unassessedNodes` counts the others. A blueprint can have an
outstanding review even when all assessed nodes are complete. The
[selection rules](../design/REALIZATIONS_AND_TRANSLATIONS.md#completion-selection)
explain which node each request counts toward.

There is no built-in API for attributing a request to additional nodes, and
authored attribution to several nodes is not supported. A custom view can
select and group `completionItems` itself, for example to show a cross-node
review at both endpoints.

Counts describe the current judgments, not historical effort. A checked
statement with a missing requested proof has one of two judgments satisfied
(1/2). Attaching a proof adds a judgment for that proof realization. An
unrelated theorem satisfies only the statement (1/3), since its proof
realization also depends on the independent expectation. A matching witness
satisfies all three (3/3). A single repair can close several judgments.

## Lean completeness evidence

`Informal.Data.analyzeDeclaration name` analyzes the current checked Lean
environment. Its `ProvedStatus` is `proved`, `missing`, `axiomLike`, or
`incomplete { knownSorry, unverified }`. `isProved` is true only after independently
inspecting a closed transitive declaration graph with no reachable `sorryAx`
and no coverage gap. Negative cached axiom footprints and zero source-reference
counts never establish completion. See the
[semantics matrix](#transitive-sorry-analysis-semantics-and-trusted-boundary)
and `ProvedStatus.ofInspection_not_reachable` for the precise trusted boundary.

`analyzeDeclarations names` certifies related roots together when their whole
checked union is clean; blocked batches retain individual evidence and policy.
This shares no negative cache across environments. External directive snapshots
use this batch entrypoint. When import visibility shows a body-hidden theorem or
definition as an axiom, snapshots record its original kind.

`Informal.Realizations.Assessment.run` coordinates source capture and pure
elaboration under the configured policies. It returns an admitted registry, selected
uses and diagnostics. Structural or import conflicts reject the whole assessment.
`Snapshot.assessmentFor` projects the existing evaluator for public consumers.
Source/provider errors in `Snapshot.sourceDiagnostics` retain typed node or
document associations; their human-readable subjects can name a transitive
dependency. `Snapshot.diagnostics` is the aggregate view, including unused
authored-document errors. Node assessments select errors by the originating
node or complete document identity (system, project and path), never by
matching diagnostic text. These diagnostics do not change completion policy.

Use `Assessment.run` or `Capture.observe` for reusable evidence. During
`captureRenderModel` (invoked by `#blueprint_build`), capture can consume a
fresh native check immediately and skip its fingerprint. It still checks
dependency availability and computes full fingerprints for supplied evidence,
reviews and dependency selections. The render model publishes the resulting
judgments. Temporary bindings from the render callback must stay local to that
evaluation.

For standalone assessment, use `set_option trace.blueprint.capture true`
where you call `Assessment.run`. For `lake exe vbp build`, enable the trace
on the library that owns the site. The generated capture command runs in a
separate module and does not inherit options set inside `Blueprint.lean`.
In `lakefile.toml`, add the setting to that library's options table, creating
the table if needed.

```toml
[lean_lib.leanOptions]
weak.trace.blueprint.capture = true
```

A successful assessment reports elapsed milliseconds for four stages.

| Stage | Work measured |
| --- | --- |
| `resolveInventory` | Resolve automatic dependencies against the complete node inventory. |
| `configuredPolicies` | Select the policies for that inventory. |
| `collect` | Plan, observe and replay source facts, including computing the required native fingerprints. |
| `elaborate` | Assess the collected facts under the selected policies. |

These intervals exclude the Lake build and rendering. A diagnostic returned
by either of the first two stages produces a `success: false` timing and
stops assessment. If collection fails before returning facts, neither
`collect` nor `elaborate` is logged. An interruption can also leave a stage
without a timing.

For bounded performance diagnosis, `set_option trace.blueprint.capture.semantic true`
reports each fingerprint request's roots, content scope, elapsed time, raw heartbeat delta and
committed cache sizes, with progress after the first and every 1,024 collected
declarations. Progress counts are temporary work, not published evidence.
Availability-only walks do not appear in this trace. During rendering,
`trace.blueprint.capture.inspection` reports how many Lean objects were
selected for fingerprinting alongside the declaration inspection counts.
Raw heartbeats use Lean's internal units (1,000 per user-facing heartbeat).
This trace is independently opt-in; `trace.blueprint.capture` alone does not
enable it. Tracing changes neither the budget nor rollback behavior.
Observation converts ordinary exceptions to `capture-failed` diagnostics;
Lean resource exceptions (including heartbeat exhaustion) and interrupts escape
without returning partial observations. Its scope restores the environment,
metavariables and info state on every exit, retaining traces for diagnosis.
Providers share the caller's budget; observation does not reset it per request.
The standard `#blueprint_build` capture reuses this assessment for graph,
summary, headings and manifest queries. Declaration-panel counts describe
the available native declaration snapshots.

The native assessment records the worst ordinary realization standing for
each role. `null` indicates an absent role, `complete` indicates a closed
contract, and `waiting` indicates locally complete checks with open
prerequisites. A node can have a complete proof and an unfinished
implementation. An authored expectation on the selected proof realization
contributes to that proof's standing. Correspondence reviews and declaration
checks are recorded in `manifest.frontier`. Source-only producer previews
are uncaptured.

### Transitive Sorry-Analysis Semantics and Trusted Boundary

Lean completion independently inspects the full transitive dependency closure of
associated checked declarations: their types, available values (including opaque
values), inductive constructor types, and recursor reduction rules and links.
A theorem using an unassociated admitted helper is incomplete even when its own
source has no `sorry` and the Blueprint graph has no edge for that helper.

The guarantee is conservative: **complete implies no reachable `sorryAx` in the
checked declaration closure**. Completion requires a closed inspection with
neither observed holes nor missing, hidden, or unchecked information. Lean's
cached positive axiom footprints remain useful observations. Cached absence
never certifies completion: recursive constructor traversal can leave an empty
cached footprint even when a transitive hole exists.

Blocked analysis stops after an observed witness on each axis rather than
exhaustively enumerating every reachable blocker. Breadth-first search finds
nearby admitted helpers without first unfolding large unrelated proof closures.
An axis with no observed blocker must still close its inspected graph; whole
completion always requires the full declaration certificate. Reported evidence
and verification gaps are observations, not an exhaustive hole inventory.

This assumes ordinary kernel-checked Lean artifacts and faithful checked
constant views, rather than deliberate kernel/environment manipulation.
Completion means absence of admitted `sorryAx` holes, not freedom from other
axioms, nor correctness of the intended mathematical statement. Genuine axioms
are allowed as dependencies; directly associated axiom declarations retain the
separate `axiomLike` blocking policy. Ordinary hypotheses are hypotheses.

Body access uses Lean's original declaration kind to distinguish a genuine
axiom from a hidden theorem or definition. An own-name entry in an axiom
footprint is not kind evidence: without initialized imported extension state,
the collector can synthesize that entry from a hidden axiom view. Programmatic
exported imports with `loadExts := false` therefore retain unavailable-body
coverage gaps for hidden declarations; they do not turn exposed consumers into
complete declarations. Loading the bodies with `importAll` permits ordinary
checked inspection. Original-kind lookup shares Lean's assumption that
declarations were added through its normal `Lean.addDecl` pipeline.

Known holes and verification gaps are separate facts and may coexist. Hidden
proofs remain unverified even if their cached footprint is empty. A positive
footprint proves that some hole exists, but does not reveal its origin. It can
be localized to the proof only after independently verifying the visible
statement closure; otherwise its location remains unknown. Unknown locations
block both completion tracks. Verification gaps identify the declaration, axis,
and reason (`bodyUnavailable`, `declarationUnavailable`, or
`uncheckedExpression`); they never assert that a hole was observed.

For visible bodies, identical outer lambda binder types repeating the
statement telescope belong to statement evidence. Other annotations in the body
remain proof evidence. Constructor fields belong to statement evidence. Direct
terms and inherited dependency observations retain distinct origins and both
can occur on an axis; inherited holes carry no local source-reference count.
An inherited hole or a verification failure blocks completion without proving a
local proof-writing task. Frontier advice remains tracked in
[#476](https://github.com/leanprover/verso-blueprint/issues/476).

| Inspected declaration | Known evidence | Verification | Completion |
| --- | --- | --- | --- |
| Visible clean type/body and closed clean dependencies | None | Verified | Complete |
| Visible direct `sorry` | Direct, on its observed axis | Verified or partial | Incomplete |
| Clean local body using admitted helper | Dependency, on consuming axis | Verified or partial | Incomplete |
| Constructor or nested field depending on admitted type | Statement dependency | Verified or partial | Incomplete |
| Hidden body with empty cached footprint | None unless visible evidence exists | Body unverified | Blocked |
| Hidden body with positive footprint, verified clean statement | Proof, unknown origin | Body unverified | Incomplete |
| Hidden body whose statement already explains positive footprint | Statement plus unknown-location evidence | Body unverified | Incomplete |
| Exposed body using a hidden helper with empty cache | None unless other evidence exists | Helper unverified | Blocked |
| Missing checked declaration or open dependency boundary | None unless other evidence exists | Unverified | Blocked |
| Directly associated genuine axiom | Axiom-like policy | Body intentionally absent | Blocked |
| No associated declarations | None | No declaration certificate | Unassessed |

The statement track for theorem-like nodes requires verified statement coverage
and no statement or unlocalized hole. A proof-only verification gap can leave
that statement track complete; the proof track remains blocked. Definitions
require both axes for statement completion. Whole-declaration `isProved`
describes native closure. A captured role can be `waiting` when its local
checks pass and `complete` when its selected Blueprint prerequisites also
pass. Authored contracts retain their detailed results.

`ProvedStatus.incomplete` carries `IncompletenessInfo` with `knownSorry` and
`unverified` arrays. Empty incomplete payloads and default declaration statuses
are unverified, never complete and never invented sorry evidence. `SorryWhere`
and `SorryOrigin` both include `unknown`. `hasTypeGap`/`hasProofGap` describe
observed axis blockers; `hasUnverifiedType`/`hasUnverifiedProof` describe coverage.
Use completion predicates for decisions instead of testing zero source counts.

Duplicate snapshots retain each axis/origin pair and the maximum known source
count, plus every verification gap. `proved` remains a neutral merge element;
missing and axiom-like declarations retain their blocking dominance in display
inventory. Summary completion and headings use fresh captured realization
assessments. Summary API fields are `incompleteDecls`,
`incompleteDetails`, and `withIncompleteCode`, since blockers include uncertainty.

Lean callers use `Informal.Data.analyzeDeclaration name` in the environment
monad; the classifier fetches the canonical checked declaration itself.
Direct callers of `ConstantInfo.blueprintBodyAccess` now pass `env` and its
checked `info`, replacing the former declaration-name and axiom-footprint
arguments. The environment supplies the original-kind evidence.
`ProvedStatus.ofInspection_not_reachable` connects the standalone production
completion constructor to the closure certificate theorem, and
`certifiedNoSorryModulo_not_reachable` covers session/batch incremental deltas
against an environment-pinned `CertifiedSorryRegion`. The expression extraction
and checked-environment API form the trusted boundary of those theorems.
For agents, use `lake exe vbp query status <label>` after building the current
sources; see [CLI Query Reference](cli-query.md).

Red graph warning markers identify unresolved Blueprint references. Missing
native declarations and unavailable sources remain detailed assessment
diagnostics. Missing informal coverage is informational; it does not create a
prose proofreading requirement.
