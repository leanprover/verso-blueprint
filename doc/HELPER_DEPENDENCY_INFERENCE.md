# Helper-aware dependency inference

## LeanArchitect analysis

The reference implementation examined is LeanArchitect
[`819aa8e`](https://github.com/hanwenzhu/LeanArchitect/tree/819aa8e70f3d2800abf0629a29d7c35bfaafd682),
specifically
[`Architect/CollectUsed.lean`](https://github.com/hanwenzhu/LeanArchitect/blob/819aa8e70f3d2800abf0629a29d7c35bfaafd682/Architect/CollectUsed.lean)
and
[`Architect/Output.lean`](https://github.com/hanwenzhu/LeanArchitect/blob/819aa8e70f3d2800abf0629a29d7c35bfaafd682/Architect/Output.lean).
This is a source-level study, not an executed LeanArchitect test run.

`CollectUsed.collect` records visited Lean names before following them. A tagged
declaration other than the root is a terminal dependency. Untagged definitions,
theorems, and opaque declarations expand through their types and bodies.
An inductive root contributes the constructor inputs of its whole mutual
family, even in direct-only mode. Recursive references to the family in
constructor types are structural. An associated constructor remains a
boundary and its result type creates no reverse prerequisite. Helper walks
follow constructor and recursor types. Axioms are collected as leaves; quotient primitives and
missing declarations terminate without further expansion.

`collectUsed` first walks the root type, then the root value with the visited
set retained. Statement and proof results are made disjoint except for
`sorryAx`. `NodePart.inferUses` subsequently applies explicit additions and
exclusions, maps declarations to labels, and derives `leanOk` from axiom
evidence. For nodes without a proof part, `Node.inferUses` unions the two axes
into the statement. These operations happen when output is produced, not when
the attribute's metadata is registered.

The useful boundary is the first tagged declaration on each path, not arbitrary
transitive closure of the Blueprint graph. Excluding a discovered dependency is
a filter on the result, not an instruction to expand that tagged declaration.

## Blueprint adaptation

| Concern | Verso Blueprint decision |
| --- | --- |
| Activation | `autoDeps := true` enables inference, still disabled by default. Helper expansion is independently enabled by default. |
| Expansion | `set_option verso.blueprint.autoDeps.expandUntagged false` selects direct-only inference; `true` follows all unassociated helpers. |
| Boundary | Stop at any Lean-to-Blueprint association, whether created by an attribute, external-Lean statement, or inline code. |
| Identity | Keep the contributing declaration and role, each reached declaration and its associated bases. Aggregate for display only. Siblings remain prerequisites even when their label is shared. |
| Timing | Record per-site declarations, roles, options and exclusions at registration. The environment resolves all sites against the complete association index before capture. Individual inventory reads resolve the requested label. |
| Axes | Walk each declaration's type and body separately. The body of a proposition definition supplies its statement. A theorem's body supplies its proof. A data implementation owns both axes. |
| Precedence | Preserve references on both axes when both apply. Exclusions remove a base on the selected axis, including siblings reached via other declarations. An authored use covering a narrower inference keeps its metadata and full scope. |
| Status | Do not collect axioms as graph nodes or replace existing status analysis. |
| Recursion | Iterative worklist, per-walk visited names, reserved root, and regular Lean interruption checks. |
| Caching | Within one inventory resolution, expanding walks share only the names of helpers proved to reach no association. The extension stores no derived edges or invalidation index. Consumers with a snapshot reuse its selected uses. |

For Lean callers, `Environment.informalExt.getState` supplies authoring inputs.
Use `Environment.getNodeInventory?` for one label or `Environment.resolvedState`
for a complete inventory. Both run in `CoreM`. A command elaborator can call
them with `liftCoreM`. Call `Environment.resolveInventory.run` to handle a
structured diagnostic directly. Pass a resolved inventory to
`Realizations.Capture.Raw.ofState`. The capture pipeline rejects pending
inference inputs to prevent silently dropping dependencies.

`DependencyAnalysis.makeResolver` binds the lookup to one Lean environment and
one set of associations. A walk cuts off at the root and at labelled declarations.
It records every parent, including both arms of a diamond, then follows those
edges backwards from each cutoff. Only the remaining names are known to reach
no label. A direct-only walk cannot establish this fact. A fresh inventory or
standalone read starts with an empty set, so later registrations take effect
without invalidation.

When the same theorem occurs in both the
type and proof of a declaration, both walks reach it and the two uses select
different target contracts. Grouped declarations keep their inferred source
roles when their uses are collected under one label.

No helper code is evaluated or unfolded using a reducibility policy. Inspection
uses the available compiled expressions, including theorem and opaque bodies.
Unassociated axioms are terminal even if their types mention other declarations.
The root's own type is always analyzed, including for an axiom root.

Helper expansion uses the ordinary Boolean Lean option
`verso.blueprint.autoDeps.expandUntagged`, recorded at the authoring site. Lean supplies its
validation, command/section/namespace scoping, and document propagation. No
custom syntax, configuration encoding, or persistent environment extension is
needed. Unlike LeanArchitect's unconditional expansion, users may request
direct-only inference; selective helper lists are not supported.

## Regression surface

`BlueprintAutoDeps.HelperProvider` provides helper chains and persisted
attribute contributions across the existing Provider/Reexport module boundary.
`BlueprintAutoDeps.HelperFrontier` exercises all three authoring surfaces,
including attributes depending on sources associated by the other two surfaces.
Its manifest assertions check that the same inferred axes survive placement,
module inclusion, and export.

Coverage includes diamonds, tagged boundaries, opaque helpers, inductive types,
mutually recursive helpers, a 2,048-declaration chain, axiom/missing-name leaves,
multiple labels, manual precedence and exclusions, opt-out, and associations
added between two inference calls. A collector-level test registers a constructor
association through the contribution API; this does not extend the standard
authoring syntax to constructor attachments. Existing direct
dependency, strict-validation, and option-precedence tests remain in force.
`BlueprintAutoDeps.ExpansionPolicy` additionally checks the expanding default,
nested section/namespace scopes, command-local and document-local overrides,
import isolation, independent inference activation, direct-only inductive roots,
and manifest projections for default, disabled, and explicitly enabled expansion
across the three authoring setups.

`BlueprintAutoDeps.SharedHelpers` checks a constructor cycle back to the root,
both arms of a diamond, direct-only and expanding walks in the same resolution,
and new associations between consecutive resolutions.

The end-user contract and migration guidance live in the
[Manual](guides/lean-integration.md#automatic-dependency-inference).
