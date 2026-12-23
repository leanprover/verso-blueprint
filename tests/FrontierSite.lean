import VersoBlueprint
import VersoManual
import VersoBlueprint.Realizations.Authoring

open Lean Elab Command Verso.Genre Manual
open Informal

def Requested : Prop := True

set_option verso.blueprint.project "FrontierFixture"
set_option verso.blueprint.policies "[{\"kind\":\"formalization\",\"sourceOrigin\":\"FrontierFixture\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"FrontierFixture\",\"targetFormat\":\"lean\"}]"

#docs (Manual) frontierDoc "Reaching proof citations" :=
:::::::
:::theorem "alpha"
Main result.
:::
:::proof "alpha"
Apply {uses "beta"}[].
:::

:::theorem "beta"
Intermediate step.
:::
:::proof "beta"
Use {uses "gamma"}[] and {uses "delta"}[].
:::

:::definition "gamma"
A prerequisite with no dependencies.
:::

:::theorem "delta"
An unfinished auxiliary result.
:::
:::proof "delta"
This circular argument uses {uses "delta"}[].
:::

:::definition "unrelated"
A separate component.
:::

:::theorem "requested"
A result whose proof is requested explicitly.
:::
:::proof "requested"
Pending.
:::

:::theorem "anchor"
Cites a statement that is already formalized: {uses "checked"}[].
:::

:::theorem "checked" (lean := "Requested")
Its statement cites {uses "open"}[].
:::
:::proof "checked"
Pending.
:::

:::definition "open"
An open dependency.
:::
:::::::

run_cmd liftCoreM do
  Realizations.Authoring.configureProject `FrontierFixture
  Realizations.Authoring.expectNative `requestedProof `requested ``Requested
  Realizations.Authoring.expectNative `checkedProof `checked ``Requested

def withPolicies : RenderModel := blueprint_render_model%

set_option verso.blueprint.policies "[]" in
def withoutPolicies : RenderModel := blueprint_render_model%

/-- Pass `--policies-off` to render the same document without translation policies. -/
def main (args : List String) : IO UInt32 :=
  let off := args.contains "--policies-off"
  Informal.PreviewManifest.blueprintMainWithPreviewData
    frontierDoc.toPart (args.filter (· != "--policies-off")) (extensionImpls := by exact extension_impls%)
    (model? := some (if off then withoutPolicies else withPolicies))
