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

def buildSite : Informal.SiteBuild := fun capture args => do
  let envVar := match args with
    | ["off"] => "VBP_FRONTIER_OFF"
    | _ => "VBP_FRONTIER_ON"
  let some out ← IO.getEnv envVar
    | throw <| IO.userError s!"Missing {envVar} environment variable"
  Informal.PreviewManifest.blueprintMainWithPreviewData capture frontierDoc.toPart ["--output", out]

#blueprint_build buildSite "on"

set_option verso.blueprint.policies "[]" in
#blueprint_build buildSite "off"
