# Realizations and assessment snapshots

The [architectural contract](REALIZATION_MODEL.md) describes the current
boundaries and deferred extensions. This guide describes the implemented API.
The first snapshot example uses ordinary authoring/import and fresh native checks;
its Alice judgments are explicitly mocked test data, not certified human reviews.

## One captured authority

Blueprint compiles current source-canonical input into an immutable assessment
snapshot through `plan → observe → replay → elaborate → admit`.
Raw module contributions, resolved
records, indexes and reports are derived representations of that input. They
cannot independently redefine ownership or completion. Native success is never
persisted in the source extension or imported as authoritative evidence.

Use `Assessment.run` after building the owning source modules. Structural conflicts
reject the complete collected candidate, including imported and explicitly authored
records. There is no admitted partial registry. Missing sources and unsuccessful
assessments instead remain diagnostics on the admitted objects they affect.

## Objects, owned content, and relations

A node is the mathematical home with a stable global label. Its realizations are
current independently addressable accounts, with no cross-revision identity promise.
The v6 model keys each realization by `(node, origin, format, role)`. An
origin is an opaque producer identity. The context pairs a project with an
optional formal system for compilation and object identity. The key, context,
and selected documents and declaration projections enter `vbp-binding-sha256-v6`
review bindings.

A single Lean theorem supplies separate statement and proof realizations. Both
refer to the same canonical declaration; the statement selects its meaning, and
the proof selects its implementation. Proposition definitions and proof-valued
`def`s are classified from their checked types. Authored prose binds the selected
body. Adopted Lean docstrings bind the compiled Markdown text or a structural
encoding of the compiled Verso content. Alternatives have independent realizations.

`RealizationBase.keyFor` adds the role to a base containing node, origin and format. Consumers read the role from `key.role`. Each declaration has one
projection per realization. Explicit document selections enter the binding even
when a native declaration shares their source file.

The existing `Translation` record represents a directed relation with its own key,
kind, source and target realization endpoints, inert tags and required obligations.
Its named `Claim` records retain joint interpretation/mapping and assumptions.
Those claims are part of the relation's meaning, not an independent endpoint store.
Grouped endpoints assert the authored joint connection; they imply no pairwise
correspondences or automatic composition. Tags classify and do not supply policy.

Semantic facets and `Requirement.scope` are removed. Raw `SourceSelection`s use
`SourceDestination` roles. An authored use names an exact source realization
and a bare label, reached base, or exact realization as its target. Elaboration
resolves the selector within the source's formal system or prose origin and
records the selected validation contracts for native dependency checks.

## Requirements, native support, and local judgments

A requirement has an exact subject, typed expectation, coverage and explicit
prerequisite keys. Contracts are conjunctive; an absent contract is unassessed.
The evaluator retains local evidence results separately from final prerequisite
completion. Positive local evidence in a dependency cycle cannot establish final
completion. It does not search alternative proofs or invent a node-wide policy.

### Native observations

Ordinary capture checks current declarations against Lean's checked environment.
Statement and body checks remain separate, including native dependency coverage
and used axioms. A passed check is not an axiom-free claim. Admitted, hidden,
missing or unverified bodies do not become successful proofs. Ordinary authored
`uses` wiring applies only to the generated native requirements; merely naming an
unrelated requirement `proof` does not enroll it.

The first built-in `proves(P,S)` route is exact own-type support. Its expectation
`.proves witness` applies only to a proof-role implementation selection and a
statement-role type selection of that same proof-valued declaration, with the same
context and no additional endpoint content. The current native observation must
check that proposition-valued witness with dependency-closure coverage. Each edge
gets its own binding and applicability check even when capture reuses one native
fact. A complete `Nat` definition is not mathematical proof support.

A required named review with criterion `mathematicalProof` can instead supply the
reviewed support route for the selected connection. A nonempty lint-only `proves`
contract remains unassessed with `missing-mathematical-support`. Additional required
reviews or checks remain conjunctive; native success cannot override rejection.
An exact native `proves` relation needs no extra claim record. If claims are
attached, each needs its own assessment contract; native support does not
silently discharge an unassessed additional claim.
The first example's correspondence explicitly depends on its exact native support
requirement. General aggregate requests over relations remain deferred.

Independent expected-proposition checking remains a separate API. It requires an
owned checked proposition definition, kernel conversion of the witness type and
fresh completeness checking. Its current expected syntax must be closed with
concrete universes; universally parameterized independent targets remain unsupported.
The exact own-type route retains the declaration's native universes. No expected
proposition is fabricated from prose or duplicated merely to check a theorem.
The independent `.proof goal witness` requirement does not currently satisfy the
minimum support rule for `proves`. Coexisting Lean proofs of one selected statement
therefore lack an automated formal relation route. A future route must match the
receiving edge's exact selected statement, rather than merely accept a checked
witness against an unrelated expected goal.

### Observation and elaboration

`Capture.lean` plans requests and captures source identities, documents,
uses, declaration roles and provider answers. `Capture.replay` reconstructs
those facts from the same keyed requests without creating a registry.
An authored envelope can already contain explicit requirements and reviews.
Observation retains it verbatim. Ordinary declarations carry no generated
requirements at this boundary. A checked proposition with no witness stays
distinguishable from a checked witness at the same address.

`Elaboration.lean` derives contracts from these facts. It attaches ordinary
checks only for intrinsic declaration roles, retains the selected owner's
failures, elaborates author requests and expands the selected policies.
With the full vocabulary available it selects uses and wires exact prerequisites.
Only then does registry admission bind fresh evidence. `Snapshot.lean`
provides read-only views. The public `Assessment.run` coordinates these
phases and returns one admitted snapshot.

### Proof demand before a witness

The project may require a particular proposition at an exact proof address.
The authored input is a node, its configured project and a specification
definition. Capture resolves the node and validates the owned proposition
even if the address has no content. The key
`(.realization (node, project, lean, proof), expectedProof)` identifies that
requirement throughout. Specification names are presentation provenance.
The checked proposition determines agreement between equivalent requests.

With no witness, `.proofTarget goal` is pending and has no content binding.
Evidence cannot discharge it. Ordinary references still require resolution.
The only subject admission exception here is for this typed demand at an
existing node in the exact project, format and role. A matching ordinary
proof yields `.proof goal witness` on the same key. The registry checks
current evidence and the proof's other obligations. An ordinary native
dependency keeps selecting its own declaration check. A required judgment
about a translation still needs its own evidence.

The frontier derives a creation action from a pending request when no policy
owns the target. Where a policy owns it, the policy's existing readiness
conditions and anchors apply. An explicit proof request keeps the proof role
applicable at its exact destination even when the attached declarations
supply only a statement. This preserves citation and review requirements
without changing the observed roles or creating a witness.
A goal never inserts a planning stub. Existing
stubs can still own authored dependency information independently.

### Current review selection

`.review criterion reviewer` names the required reviewer explicitly. An authored
`ReviewJudgment` contains its immutable identifier, requirement, original assessed
binding and review observation. `ReviewSelection` selects one judgment identifier
or none for that requirement. Competing selections are unresolved assessment data.
Conflicting payloads for one immutable evidence identity reject admission.

Resolve selection before checking freshness, reviewer, criterion, coverage and
outcome. A stale, missing, rejected or unsuitable selected judgment supplies no
approval; an older matching approval cannot replace it. Withdrawal selects none.
No timestamp arbitration, review-history traversal or authentication is implied.
Multiple required reviewers use separate conjunctive obligations.

The pure registry checks supplied observations but does not authenticate them or
run Lean. `Realizations.Assessment.run` obtains actual native observations; human
judgments remain explicitly authored inputs. Do not stamp an old judgment with a
new binding on rebuild. Unassessed prose does not block unrelated native proof.

## Bindings and prerequisites

The `vbp-binding-sha256-v6` encoding binds each requirement's exact owner, selected
content, endpoint role, interpretation and own contract. Declaration projections select the native
statement or implementation descriptor. Explicit prose/document selections bind
bytes and their document identity. Composition order is significant; set-like
prerequisite identifiers are canonicalized. A claim-local judgment binds its own
mapping and assumptions; a whole-relation judgment binds all that relation's claims.
Changing a sibling requirement's reviewer does not change an unchanged local judgment.

The [dependency graph](../guides/rendering-and-reuse.md#dependency-graph)
summarizes uses. Assessment selects prerequisites before grouping them for display.

- An authored label use applies across its source role and requires all ordinary
  Lean declarations at the target label and selected origin. This includes
  explicit uses tagged `uses_origin := "automatic"`.
- An inferred use belongs to one source declaration and role. It selects the
  reached Lean declaration at each associated target base after exclusions.
  A sibling under the same base remains a prerequisite. The walk reserves
  its own root. Recursive occurrences inside a mutual inductive definition
  contribute no edges between its members. Each member depends on the
  family's external constructor inputs.
- When both forms apply to the same base and demand, the authored use
  retains its full scope. A hit on one proof in a group containing both a
  proof and an implementation adds no second use or review input.
- The use's axis decides each selected declaration's contract. A proof-axis use
  requires the target to be done: each theorem's proof, each data definition's
  implementation and each proposition definition's statement. A statement-axis
  use requires only what the using statement needs in order to be stated: each
  theorem's statement instead of its proof, and the same implementation and
  proposition-definition contracts.

A statement that mentions a theorem is meaningful once the theorem is stated;
its proof gates proofs. If the using statement's Lean type contains that proof
term, the using statement's own dependency-closure check observes the hole.
Missing targets and targets without ordinary Lean declarations are selection
failures; a declaration owned by several ordinary realizations of the selected
role is `ambiguous-native-contract`. Naming a target realization explicitly is
not supported. A missing source declaration produces a diagnostic on its
node. If selection of an internal target fails, its selection check blocks
the consuming declaration even though the graph omits the self-arrow.

When a theorem refers to one target in both type and value, its statement and proof
select their respective target contracts. The value of a proposition definition
supplies its statement. An exact owner and a shorthand covering that owner must
agree on intent for the same axis, target and origin. Authored uses can be
shared across realizations and gain
a proof owner later during collection. An ownerless use retains an edge diagnostic.

Policy expansion identifies a delivery by its direction, source, target
base and slot. Adding an implementation to the target keeps that identity
while changing the selected content. A policy review is keyed by its active
relation, criterion and reviewer. An authored override can own such a review.

Only `Validation.BindingEncoding` reconstructs the historical v6 names. It
orders prerequisite sets in that domain, including retired prerequisites.
This preserves saved judgments when only the key representation changes.
Newly legal authored names under the former prefixes receive a disjoint
encoding so they cannot reuse a generated judgment.

A declaration with applicable uses gets its own dependency-selection check.
The check records that declaration's selection, including any selection failures.
A declaration with no applicable use gets no such check, even when a sibling
has one. Prerequisite identities enter the requirement binding. Their content
and outcomes do not enter it implicitly. The selection record itself binds
only the check that produced it. A dependency
changing shape, such as a theorem becoming a definition, therefore re-runs that
check and can change completion, but leaves judgments of the using statement
current. Rewriting a proof that is only a completion prerequisite preserves the
statement judgment. Introducing `sorry` still prevents final completion.
Explicitly selected proof content does change its binding.
Evidence, current-review selections and evaluation state do not enter the binding.

During `captureRenderModel` (invoked by `#blueprint_build`), a generated native
declaration check can consume a fresh observation in the same checked
environment without computing a reusable fingerprint. Capture first resolves the
source inventory, policies and uses. If any other contract selects the object,
including a review of a whole translation endpoint, capture computes the same
semantic descriptors as replay. Supplied evidence also forces the exact binding.
The remaining declarations still undergo native checks and the same semantic
dependency walk for unavailable bodies and source diagnostics. Only successful
walks can supply cached availability in that environment.

The render model exports outcomes. Its temporary bindings never serve as
review or replay evidence. `Capture.observe`, `Capture.collect` and
`Assessment.run` continue to compute full semantic fingerprints.

Native statement meaning includes relevant computational dependencies. Selected
proof implementation includes its own body, with theorem dependencies interpreted
through their statements; a review of helper implementations must select them
explicitly. Fresh native completeness independently inspects the required closure.
Selected prose and fenced text bind the body copied during elaboration. Keys
use logical module identities and exact selections. Lean declarations and named
specifications bind checked semantic inputs from their compiled environment.
Inline Lean uses the same declaration path as plain native references. Direct
Markdown docstrings bind Lean's stored string. Verso docstrings bind their
elaborated tree and decoded supported extension data. An opaque extension makes
canonical review content unavailable, while verified adopted prose remains
displayable. Rebuilding the owning modules updates these
inputs. Only explicitly authored external documents use the disk reader.

Earlier binding versions are stale; no automatic review migration is performed.
SHA-256 fingerprints are compact content identities, not kernel certificates,
provider authentication or a proof of general hash injectivity.

## Authoring, imports, and consumers

Ordinary attributes/directives register through the existing Blueprint Environment
extension. Configure the logical project using `verso.blueprint.project` or the
package's weak Lake option. The owning module's project is preserved on import.
Elaboration requires unambiguous public labels. Arbitrary typed names remain
supported by the pure registry.

Ordinary chapter `(lean := ...)` directives register the declaration name,
kind, owning source, ranges, and display snippet without inspecting the proof
dependencies. Declaration previews before the project capture show `awaiting
capture`. The generator uses each declaration's current native check for the
panel and code preview. Registration records authored uses and per-site
`autoDeps` inputs. The environment resolves these dependencies after imports,
before capture.
Individual inventory reads resolve the requested label against the currently
available associations. A name that did not resolve at its authoring site remains
missing for that attachment, even if a later declaration or another node uses
the same spelling.

Explicit contracts and review inputs use `Realizations.Authoring`:

```lean
run_cmd liftCoreM <| Informal.Realizations.Authoring.configureProject `MyProject
```

Configure each module that calls `Authoring.stage id batch`. Staging retains raw
source records; it does not admit a fragment or mutate query state. `expectNative`
names a proposition definition owned by that specification module. If two modules
state the same proposition for one ordinary proof, capture checks each
specification's ownership in the loaded environment. Elaboration submits both
checked goals for admission, which compares them, retains both provenances
and binds the proposition and witness. Rebuilding updates the compiled input. Different structural
goals still conflict. An ordinary proof
dependency selects the target's native proof check regardless of the result of
an independently authored expected goal.

Authored judgments preserve their recorded binding through staging/import; native evidence is generated only
for the current capture. Uses are validated after the complete ordinary and authored
realization inventory is available, so forward/imported references are not rejected
merely because their producer was collected later.

The admitted `Translations.Registry` exposes exact requirements, local and
prerequisite-aware results, review selections, and evidence. The node display
projects subject `Validation.Standing`, requirement `Validation.Status`, and
correspondence witnesses from that registry. Use `RealizationDisplay.Index` for
the display projection. Provider success and current-binding suitability remain
separate.

`Snapshot.assessmentFor` folds the registry standing of each ordinary native
realization into `Validation.NodeAssessment` by role. Graphs, summaries, and
CLI status share these standings. `waiting` preserves local completion when
prerequisite closure remains open. Proof and computational implementation
standings are independent. Exact ordinary keys and readiness live in
`manifest.frontier`. The common Lean reader derives labeled results from the same
project records for `realizations <label>`
and `why-not-complete <label>`.

The registry evaluates prerequisite cycles and transitive blockers before
assigning a requirement status. For each pending ordinary declaration check,
`Frontier.capture` emits one `finishNative` action anchored to that realization,
even if the declaration has no page. For example, an unfinished proof in a
dependency cycle has a local hole but its requirement is blocked. It offers
no native action until the cycle is resolved.

HTML traversal and the manifest reader check the action against its
requirement, anchor and direct prerequisites. They trust the captured statuses for deeper
dependencies. To refresh readiness after editing a proof or a dependency,
rebuild the site.

```sh
lake exe vbp query status <label>
```

`sourceDeclarationSnapshots` reports the declaration inventory from registration
in each facet, including unresolved requests. When the site has a captured
assessment, `validation.externalDeclarationChecks` reports checks only for
declarations selected at elaboration. A later declaration with the same
spelling cannot satisfy an unresolved request.

Build the owning sources first. Queries read a generated capture; they do not
recheck edited files. Preview declaration inventories remain display data and
cannot establish native completeness without capture.

## Completion selection

`Assessment.Snapshot.completionItems` reads existing registry results. It
builds one item per requested result. `completionIndex` counts each node's
share of the work from those items.
The blueprint includes all items. A selection is unassessed when empty,
complete when nonempty with all results complete, and incomplete otherwise.
A pending review, missing witness, unassessed selected result or failed
prerequisite keeps a nonempty selection incomplete.

| Why the item counts | Result used | Counted at |
| --- | --- | --- |
| Ordinary Lean attachment or a realization with required checks | Whole realization, including declaration checks | Its node |
| Explicit proof demand before or after a witness arrives | Exact proof requirement | Its node |
| Translation selected by policy, including an override | Coverage and correspondence separately where applicable | Policy destination |
| Authored relation with required work on the relation or a claim | Applicable projections, or the whole subject for a proves relation | Blueprint only unless selected by policy |

A statement and an independent proof demand are different promises. Likewise
a check of the attached proof as a whole and its agreement with a requested
proposition answer different questions. Their results can share prerequisites.
A correspondence result includes its required reviews and claims. The unit
of progress is the selected result, so two required reviewers for that
correspondence still produce one correspondence item.

A retired root stays with its holder. Internal prerequisites contribute
through their parent. Merely declaring a relation, registering an optional
check or mentioning a contextual endpoint assigns no work. A policy override
uses the actual authored relation key and retains the policy slot.

Each item counts toward at most one node. Counting has no effect on evidence,
prerequisite closure, readiness or the number of blueprint requests. The
native assessment remains a separate projection.

The renderer builds the item list once per snapshot to produce node counts,
blueprint totals and the outstanding rows saved in the manifest. Recomputing a
selection from the visible pages would drop project-wide reviews and could
count the same node twice.
See the [Lean API](../reference/completeness-and-realizations.md#node-and-blueprint-completion-in-lean) and
[completion regression](../../tests/VersoBlueprintTests/BlueprintCompletion.lean).

## Migration and bounded example

Update clients from `Facet` / facet subjects to separately keyed realizations with
roles and direct documents/declaration projections. Endpoints name realizations;
requirements no longer choose scope. Add named reviewers and explicit selections
for required human reviews. Rebuild snapshots and reassess old bindings.

`BlueprintAssessmentSnapshot.Owner` is ordinary source authoring with Lean S/P and
Verso T plus an unfinished informal alternative. Its imported consumer checks actual
native support, explicitly mocked Alice input, separate local/prerequisite results,
withdrawal/conflict/no-resurrection, and per-edge evidence reuse. The reversible
`tests/test-assessment-snapshot.py` runner saves one original mock binding and tests
normal source edits/builds for proof rewrite, admission, statement/mapping/prose
changes, then restores the exact original source bytes. It must run under the
maintainer's whole-tree resource cap. Validation receipts distinguish setup from
capture time; this tiny example is not a large-project scalability certification.

Foreign Rocq/Rust resolution/checking, polymorphic independent-target matching,
aggregate completion requests and the formal proof-layer port remain separate work.
Readable foreign source/configuration does not establish foreign proof validity.

## Consumer pilot contracts and pending extensions

The Rocq-to-Lean pilot motivates the following contracts. These specify the
intended boundaries before choosing additional schemas or UI. They do not adopt
the pilot's receipt adapters, requirement-query patch, or its validation claims
as production Blueprint behavior.

### Document identity and relocation

`DocumentKey` contains a `system`/`project` context and a path. A document
also carries its `format`. For prose, foreign source and document-only
content, the whole key and format participate in bindings. Relocating a selected path therefore invalidates old evidence even
with identical bytes. Declaration-backed Lean content instead uses its native
semantic descriptor as described above. This means the evidence no longer
matches the current binding; it does not establish a semantic regression.

The intended extension separates a project/package-scoped logical source identity
from its filesystem locator. Moving only the checkout root should preserve
correspondence acceptance when logical identities, bytes, semantic dependencies,
contracts and their interpretation are unchanged. A renamed or replaced
logical source remains a binding change unless an explicit identity is preserved.
Do not infer identity by basename, content equality, or stripping path prefixes.
Use the existing owning source registration for location; no second authoritative
document database is needed. The precise field/API amendment is still pending.

Identity migration must be explicit and fail closed: existing path-based bindings
are not silently rewritten or accepted under a new encoding. Rebuild the captured
model and reassess affected reviews. Native validation is rerun normally. This
does not require a historical receipt store or a new completion status.

Acceptance cases for that extension: identical bytes at another checkout root;
changed bytes under one logical identity; equal relative names in distinct
projects/packages; multiple locator aliases resolving to one identity; conflicting
bytes for one identity; and old bindings after the encoding change. Equal repeated
contributions may still deduplicate under ordinary admission. Conflicting owners
or locator resolutions must produce diagnostics rather than choose a winner.
The existing `BlueprintTranslations` pilot controls pin the current conservative
path behavior and project separation; they do not test a locator-independent API.

### Validation, correspondence, freshness, and readiness

Keep provider outcome, current-binding suitability, local requirement completion,
and prerequisite completion separate. Native checks can all pass while a local
correspondence review is stale and pending. A second locally pending review can
be blocked by the first correspondence. Task ownership/status does not discharge
either requirement. A correspondence review does not establish a runtime result.

The pure pilot regression uses explicitly mocked evidence to test this distinction:
a path-only source relocation stales two reviews, leaves the unrelated native
proof complete, and exposes only the upstream translation as actionable. This is
not a foreign-provider or performance certification. Existing
`VersoBlueprintTests.BlueprintTranslations` controls cover native/correspondence
separation and prerequisite readiness.

Current binding mismatch diagnostics are conservative. Readable reasons should
identify source, target, contract or dependency changes when supported by retained
inputs; an opaque old hash alone cannot establish which component changed. Do not
invent a semantic-change explanation when only a binding mismatch is known.

### Shared blockers and typed queries

The intended query identifies an exact typed requirement, its expected evidence,
local result, prerequisite path and affected translations. Shared actionable work
should appear once per requirement identity while retaining all affected
translations. Complete and blocked requirements remain inspectable. A prose
support node links to these obligations; its presence does not certify them.

The pilot's structural identity query is a candidate, not yet an owner API.
Required controls include same-display/different-structural Names, conflicting
rows, malformed identities, obsolete report schemas and ambiguous display aliases.
Invalid graph copies must not disappear when another copy looks valid.

Distinguish a complete-capture unknown identity from an inconclusive miss in a
partial exported view. This does **not** authorize partial registry admission:
capture still admits one complete collected batch atomically. Export coverage
must be explicit and cannot be inferred from graph presence or an empty array.
An output reader inspects captured results; it does not authenticate providers,
reevaluate proofs, or certify arbitrary edited JSON. Exact identities and display
text should come from the same typed values without duplicating evaluation policy.

### Rocq dependency scope

Accept justified source/dependency scope as the criterion for future Rocq evidence
binding. A source locator map is not a dependency closure. Retain conservative
bindings until a provider can justify narrower coverage, including imported
dependencies and assumptions. Mutation tests must invalidate relevant changes;
only then may an unrelated-file change preserve a scoped claim. This work belongs
at the provider boundary and does not make readable Rocq files proof evidence.

### Natural alignment and workload comparison

A correspondence can relate native representations without making them identical:
for example Rocq positive/Z/N and Lean Positive/Int/Nat. Each authored relation
must say what happens for empty and unsorted lists, duplicates, zero/negative
coefficients, absent keys and out-of-range indices. Sorting or normalization is
not an implicit precondition. An operational adaptation such as one comparator
versus equality followed by numeric comparison is explicit.

A separate workload contract binds endpoint variants, adapters, paired inputs,
key sizes/equal-key distribution, output oracle and timing boundary. Endpoint,
adapter or workload changes invalidate its benchmark evidence. A new comparator
variant cannot inherit the baseline's result. Proof-build timing is not algorithm
runtime evidence. These are consumer-authored contracts and future provider tests,
not a reason to add benchmark policy to the core evaluator or infer performance
readiness from completed correspondence.
