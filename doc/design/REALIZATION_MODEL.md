# Realization Model: Semantic Contract and Architecture

This document defines the architectural and semantic contract for Blueprint
nodes, realizations, directed relations, review judgments, and assessment
snapshots. For the implemented Lean API, binding encoding (`vbp-binding-sha256-v6`),
and consumer pilot contracts, see
[Realizations and translations](REALIZATIONS_AND_TRANSLATIONS.md).

## 1. Architectural Contract

Given an authored Blueprint, its selected sources, and observations from the
current checking environment, Verso Blueprint compiles a single **immutable
assessment snapshot** of claims, assessments, and their reasons.

```mermaid
flowchart TD
  A[Source modules and imports] --> B[Environment collection]
  B --> C[Pure plan: requests and identities]
  C --> D[Observe: checked env and disk sources]
  C --> E[Replay: typed facts]
  D --> E
  E --> F[Elaborate and admit atomically]
  F --> G[Immutable assessment snapshot]
  G --> H[Graph, summary, manifest, and CLI queries]
```

### Authority and Pipeline Boundaries

| Boundary | Inputs and authority | Invariants |
| --- | --- | --- |
| **Authoring & imports** | Source-canonical nodes, realizations, selections, relation claims, contracts, and explicit current-review selections (`Environment`, `Authoring`). | Persist authored facts and recorded human judgments, never native validation success. Ordinary node admission is distinct from final assessment admission. |
| **Plan** | Immutable collected input → typed request inventories and an ordered recipe (`Capture.plan`). | Preserves exact source identity, ownership, and context without deriving meaning from display names. |
| **Observe** | Plan + current checked Lean environment and external disk sources (`Capture.observe`, `NativeSource`, `Validation.Lean`, `Validation.Semantic`). | Each request is answered at most once per capture; physical reads and semantic work are reused only within one compatible capture. |
| **Replay** | Plan + supplied observations (`Capture.replay`). | Performs no file or tool reads; missing, duplicate, or mismatched answers fail; unrequested answers have no effect. |
| **Elaborate & admit** | Replayed `Capture.Facts` + configured policies (`Elaboration`, `Translations.Registry`). | Generates native contracts, proof demands, policy relations, and dependency gates; admits and binds the complete batch atomically (no partial registry on structural/import conflicts). |
| **Query & presentation** | Read-only admitted snapshot and derived indexes (`Snapshot.assessmentFor`, `RealizationDisplay.Index`, graph, summary, CLI). | Derived views cannot independently mutate ownership or completion; every result explains itself through its exact contract. |

Raw contributions, resolved records, and derived indexes are legitimate
representations, but they must flow through one construction boundary rather
than acting as independently writable authorities.

### Lifetime and Scope Discipline

- Restore Lean environment, metavariable, and info state on every observation
  exit (ordinary exceptions become `capture-failed` diagnostics; resource
  exhaustion and interrupts escape without returning partial observations).
- Tie capture-owned caches strictly to one immutable environment; failed
  capture never publishes a partial assessment.
- Persistent extension records and serialized reports have distinct lifetimes
  and must never restore prior native success as current.

### Three Distinct Dependency Structures

Keep three dependency concepts separate across the entire pipeline:

1. **Semantic dependencies** determine a selected object's mathematical meaning
   and review-binding freshness (for example, computational definitions
   unfolded by a statement's type).
2. **Validation prerequisites** gate completion without implicitly selecting
   the prerequisite's proof body into the dependent's binding.
3. **Authored and display relationships** describe exposition, grouping, or
   intent (`regular`, `auxiliary`, `technical`, `bpref`, plus planned
   decomposition relations such as `is_part_of`) and have only their explicitly
   declared validation consequences.

### Compiled-Artifact Authority

Production capture resolves Lean declarations, inline Lean membership, and
named specifications from the checked Lean environment (including compiled
docstrings and declaration ranges). Verso prose and fenced source bodies are
copied during elaboration and persisted in compiled Blueprint registrations.
Capture therefore runs without reopening owning Lean/Verso source files or
reading Lake traces.

- Compiled document keys encode typed module names losslessly and identify
  selections independently of the checkout path.
- Markdown docstrings bind Lean's stored string; Verso docstrings bind the
  elaborated tree and supported decoded extension data (an unsupported
  extension makes canonical review content unavailable without blocking
  display of verified prose).
- Proof-only edits leave statement bindings current when the selected statement
  and its meaning are unchanged; editing a selected statement, prose body, or
  compiled docstring changes its binding.
- Only explicitly authored external non-Lean documents use the disk provider
  (with project-relative keys). Source ranges and links are presentation
  metadata.

## 2. Objects, Selections, and Assessment Rules

### Core Objects

| Object | Responsibility |
| --- | --- |
| **Node** | Stable globally labeled mathematical home, independent of language or implementation. |
| **Realization** | Independently addressable statement, proof, or definition/account keyed by `(node, origin, format, role)` in a language/project context. |
| **Source association** | Exact semantic owner, source identity, selection, interpretation, and context together. Shared source files never merge distinct owners. |
| **Relation** | Independently keyed directed claim (`Translation`) with kind, exact endpoint roles (`semantic` vs `context`), joint interpretation/mapping (`Claim`), assumptions/domain restrictions, contract, and inert classificatory tags. |
| **Validation contract** | Explicit conjunctive requirements for accepting a realization or relation. |
| **Evidence** | Supplied observations about a requirement's selected content. A proof artifact is not itself evidence that it establishes a statement. |

Role and medium are orthogonal: Verso can contain a proof; a Lean `def` can
define a proposition or contain its proof witness. Role comes from explicit
data or checked type classification, never from a naming convention like
`lean` or `proof`. Realization and relation keys address current objects with
no cross-revision stability promise; unchanged keys or source locators never
imply content freshness.

### Supported Content Selections

Support exact native Lean declaration selections and well-defined authored
text selections:

- Lean **statement meaning** includes relevant computational definitions;
  selected **proof implementation** includes its own body and explicitly
  selected helpers.
- Authored text is byte-bound; semantic content and byte text sharing a file
  remain independently selected.
- Unsupported sources report explicit unsupported/unavailable diagnostics
  rather than substituting another passage.

### Nine Assessment Rules

1. **Owned content.** Multiple selections jointly constitute one assessed
   object; alternatives are separate realizations. Preserve ordered
   composition; canonicalize only set-like membership. Source reassignment
   cannot hide in a secondary map.
2. **Local bindings.** Bind each judgment to its exact subject, selected
   content and interpretation, criterion, reviewer, coverage, and validation
   conditions (and for relations, exact endpoints, mapping, and assumptions).
   Changing Bob's sibling obligation to Carol's leaves Alice's unchanged
   judgment current.
3. **Prerequisites are gates.** Requiring another obligation does not
   implicitly select its proof body. Proof-only edits preserve a statement
   judgment when selected content/interpretation is unchanged, while `sorry`
   still breaks dependent completion. Explicitly selected proof content
   remains bound regardless of the criterion name.
4. **No circular binding.** Evidence records, current-review selections,
   lifecycle state, prerequisite outcomes, and completion results never enter
   assessed-content bindings. Recording or withdrawing an approval changes
   eligibility, not its assessed binding.
5. **Joint claims.** Grouped endpoints assert one interpreted claim, never
   all-pairs correspondences or automatic composition. Claim meaning is
   explicit; tags such as `rocq-faithful` only classify and never generate
   policy or stale mathematical evidence when edited.
6. **Meaningful support.** Built-in `proves(P, S)` requires exact formal target
   matching and native completeness, or a required mathematical review of that
   connection. Lint or testing alone cannot supply it (`missing-mathematical-support`).
   Enforce this in evaluation, not only in constructors, so directly
   constructed or deserialized translations cannot bypass the check.
   Non-`proves` kinds report contract-relative success (plus semantic target
   coverage for `formalization`). All required conditions remain conjunctive:
   native success cannot override a required rejection or vice versa.
7. **Exact resolution.** Resolve the selected source or report missing,
   unsupported, or ambiguous selection; never substitute another passage.
   Structural identity conflicts reject the batch atomically; unavailable
   material and negative judgments remain localized to affected assessments.
8. **Explicit dependencies.** Preserve authored mathematical uses and observed
   native references, source role, and scope. Select exact targets deterministically
   (or diagnose ambiguity); completion never chooses targets, and alternative
   proofs never repair the native closure of code using an admitted helper.
   See [bindings and prerequisites](REALIZATIONS_AND_TRANSLATIONS.md#bindings-and-prerequisites).
9. **Derived views.** Publish labeled realization/relation results, local
   evidence, and prerequisite reasons. There is no hidden universal
   node-completion Boolean; display grouping and graph filtering never alter
   validation.

### Native Support Boundary

- **Own-type support:** selects a declaration's checked proof value and its
  checked proposition type in the same compatible context/parameter
  interpretation. A well-typed `Nat` value is not a proof.
- **Independent target support:** requires kernel conversion of the complete
  selected propositions; logical equivalence requires a checked adapter.
  Target universes stay rigid under bound-name renaming; retain the full term
  telescope and use named wrappers for specialization. Unsupported matching
  diagnoses rather than silently instantiating a general target.
- **Classification:** distinguish proposition definitions from proof-valued
  definitions consistently in selection, fingerprints, and native reporting,
  never by declaration command spelling.
- **Assumptions:** keep formal hypotheses, used native axioms, and authored
  correspondence assumptions separate; a passed native check is not an
  axiom-free claim.
- **Reuse:** capture-local native facts may be shared only after checking
  applicability to each receiving edge and binding its evidence locally; bound
  evidence and completed results cannot be copied across edges.

### Explicit Current Review Selection

A required-review slot names its reviewer and criterion explicitly and selects
one current judgment identifier, or none (competing effective selections are
unresolved; multiple reviewers are separate conjunctive requirements). These
are symbolic authored identities, not an authentication service.

Resolve the selection first, then check reviewer, criterion, exact subject,
binding, coverage, and approval outcome:

- A missing, stale, rejected, unavailable, or unsuitable selection supplies no
  approval; **never search older records** for one that fits.
- Withdrawal selects none; supersession selects a replacement. Neither
  resurrects an unselected older judgment.
- Conflicting payloads for one immutable evidence identity are structural
  admission errors (distinct from well-formed reviewer disagreement).
- Required-review rejection prevents completion; optional exposition rejection
  never vetoes unrelated mathematical obligations. Failure of an assessment
  does not generally establish mathematical falsity. Builds never silently
  renew stale human judgments.

### Conjunctive Completion Semantics

Compute local results from current eligible evidence. Starting from the empty
set of completed requirements, iteratively add a locally successful requirement
once all its prerequisites are complete, until reaching a least fixed point:

- Positive local judgments in a prerequisite cycle cannot bootstrap completion
  (local results remain visible; final completion fails). Prerequisite cycles
  are distinct from legitimate mutual definitions in source code.
- A realization or relation completes only under a meaningful declared
  contract, its kind's applicable minimum support, and finite prerequisite
  justification for every required obligation. Missing contracts remain
  unassessed; deleting the last obligation cannot manufacture success.

## 3. Reference Case and Use-Case Catalog

### Reference Case: `toggle_twice`

A globally labeled node `toggle_twice` has a prose statement T ("toggling a
flag twice returns the original flag") and a Lean declaration supplying
statement S and proof P. Attachment alone makes no correspondence claim.
The author declares:

- `proves(P, S)` requiring native mathematical support;
- correspondence between T and S requiring Alice's mathematical review and the
  exact native-support obligation of `proves(P, S)` (a single prerequisite key,
  so adding a sibling obligation to `proves(P, S)` does not silently extend
  Alice's prerequisites).

| Situation | Native proof | Alice's judgment | Correspondence contract |
| --- | --- | --- | --- |
| Valid proof, no review | Complete | Awaiting review | Unfinished |
| Alice approves current statements | Complete | Current approval | Complete |
| Proof P rewritten, selected statement S unchanged | Rechecked | Approval stays current | Complete if new proof passes |
| Proof P replaced with `sorry` | Incomplete | Approval stays current | Unfinished |
| Selected statement S or mapping changes | Independently assessed | Previous approval is stale | Unfinished |
| Alice withdraws selected approval | Independently assessed | No current approval (no historical fallback) | Unfinished |
| Unfinished alternative proof added | Each proof assessed separately | Unchanged if assessed content unchanged | Existing contract keeps its exact prerequisites |

The live regression fixture for this path is `BlueprintAssessmentSnapshot`
together with `tests/test-assessment-snapshot.py` (using explicitly mocked
Alice judgments).

### Use-Case Catalog (U1–U9)

1. **Formal proof of a statement (`proves(P, S)`):** Own-type native checking
   verifies that a declaration's value establishes its declared type; it does
   not establish agreement with prose or an independent specification.
2. **Two proofs of one statement:** `proves(P1, S)` and `proves(P2, S)` have
   separate contracts, results, and native-axiom inventories. Coexisting native
   Lean proofs of a statement declared elsewhere remain a boundary case until
   independent target matching checks the exact selected S with rigid target
   universes, full telescope, and fresh completeness (tested today with an
   informal alternative plus required mathematical review). An alternative
   proof never repairs the native dependency closure of code referencing an
   admitted declaration.
3. **Informal argument and review:** A Verso proof realization for a prose
   statement can require a mathematical review (not reported as kernel
   validation). Optional exposition proofreading never vetoes mathematical
   obligations.
4. **Source/PDF, Verso, and Lean documents:** A paper passage, its Verso
   account, and its Lean formalization are separately addressable. Citations
   alone are not assessable content; OCR/transcription is a derived account,
   not the original source. Reviewing PDF→Verso, Verso→Lean, and Lean proof
   answers three independent questions with no automatic composition; alignments
   may be many-to-many and explicit about corrections.
5. **Translation from Rocq to Lean:** Directed relations bind explicit source
   and target selections, interpretation mappings, and assumptions. Native Lean
   proof success never overrides a negative correspondence review; readable
   Rocq source is not Rocq proof validation. Alignment strategies are use cases
   captured in explicit contracts (not a strategy enum):
   - *Close port:* corresponding definitions, statements, and any requested
     proof-structure preservation.
   - *Change of representation:* encodings, adapters, domain restrictions,
     assumptions, and preserved behavior.
   - *Independent proof reconstruction:* preserved statement while permitting a
     different proof method or library layout.
   - *Split or merged development:* explicit joint endpoints without implicit
     all-pairs correspondence.
6. **Definition and proved properties:** A concept may have a Lean model, a
   Rust implementation, and prose. Proofs about the Lean model do not establish
   that Rust matches the model; definitions need no invented theorem-proof
   task; computational definition bodies contribute to meaning while
   proposition definitions differ from proof-valued definitions.
7. **Informal accounts with Lean and Rust attachments:** Code placement alone
   asserts no semantic relation. Illustrative examples, implementations of a
   prose spec, Rust+Lean-model+proofs, and code generated from Lean remain
   distinguishable via explicit claims and checks.
8. **Authored dependencies, observed references, and alternative proofs:**
   Authored mathematical dependencies (`uses`) and Lean-observed declaration
   references are distinct assertions that may coexist; display consolidation
   never becomes validation authority, and an authored `automatic` tag is not
   evidence that Lean observed a reference. Distinguish a proof's authored
   dependency, the selected target realization, and the exact Lean declaration
   referenced in code: complete `substitution_v2` never repairs code calling
   admitted `substitution_v1`.
9. **Gradual theorem presentation:** Overview tags (`key-result`) and
   decomposition relations (`is_part_of`) organize presentation without
   altering validation or completion. Hiding an inferred edge from a reader
   overview never removes it from native completeness checks.

## 4. Regression Control Matrix

Rows below combine controls already exercised by current tests with boundary
targets reserved for deferred extensions (such as polymorphic independent-target
matching and external PDF-region resolution); connect each deferred control
when its corresponding provider or matching path lands.

| Control | Required distinction |
| --- | --- |
| One declaration supplies S and P | Separate owned selections of one checked declaration. |
| Proof-only rewrite or proof prerequisite becomes `sorry` | Statement judgment stays current; native and combined completion respond. |
| Replace selected declaration `t` with renamed `t_fast` of identical type | Judgments selecting `t` stale: selection identity changed; never transfer evidence by statement digest alone. |
| Imported computational meaning changes | Dependent statement binding responds despite unchanged local text. |
| Helper proof changes | Only explicitly covered reviews stale; native dependency checks stay fresh. |
| Native content and prose share a file; content moves between owners | Preserve byte selection and owner relationships despite equal flattened inventories. |
| Polymorphic witness/target vs concrete specialization | Rigid target universes and full telescope; explicit specialization only. |
| Wrong target, missing hypothesis, or non-proposition witness | No borrowed proof support. |
| Alice required, Bob approves; withdrawal; conflicting judgments | Enforce reviewer and effective-current policy without global admission failure. |
| Mapping/assumptions change with unchanged code | Correspondence evidence stales; retagging alone does not. |
| PDF absent or selector ambiguous, transcription available | No silent substitution; unrelated assessments stay available. |
| Empty contract or future empty aggregate | No accidental vacuous completion. |
| Change only a sibling review's required reviewer | Preserve unchanged local judgments; recompute containing conjunction. |
| Record/select an approval, then withdraw it | Binding stays unchanged; eligibility and completion change. |
| Rewrite P as prerequisite only vs explicitly selected proof content | Only the latter changes the judgment's binding. |
| J2 supersedes J1, then J2 becomes stale while J1 matches | No resurrection of J1; withdrawn successor also supplies no approval. |
| Competing approval/rejection successors in either input order | Unresolved without explicit selection; ordering never arbitrates. |
| Native support passes while a required review rejects (and conversely) | No bypass of conjunction or implicit contract downgrade. |
| One compatible native fact supports two edges | Recheck applicability and bind evidence separately for each edge. |
| A and B pass locally but require each other | Preserve local results; prohibit circular final completion. |

## 5. Deferred Extensions and Boundaries

Deferred beyond the current release (`v4.37`):

- Arbitrary completion predicates, aggregate "any/all/independent proofs"
  requests (must specify exact targets, assumption policy, satisfying relation
  IDs, and non-vacuous empty semantics), and automatic correspondence
  composition.
- Independent formal `proves` support for coexisting native Lean proofs
  targeting an externally declared statement with full universe generality.
- Review history/authentication services, quorums, implicit term applications,
  general source-selection/alignment DSLs, transitive proof-body review
  policies, and foreign proof-checking providers.
- Any future multi-project storage backend belongs strictly behind the
  snapshot boundary and must never become a second assessment interpreter
  (yesterday's stored native result never certifies today's capture).

General cryptographic hash injectivity and external provider authenticity
remain outside the formal proof claims. Architectural precedents for the
input/derived-model boundary include
[rust-analyzer's architecture](https://rust-analyzer.github.io/book/contributing/architecture.html)
and [Build Systems à la Carte](https://blogs.ncl.ac.uk/andreymokhov/build-systems-a-la-carte/).
