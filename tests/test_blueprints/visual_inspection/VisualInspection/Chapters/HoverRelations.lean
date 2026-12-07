import Verso
import VersoManual
import VersoBlueprint

open Verso.Genre
open Verso.Genre.Manual
open Informal

set_option verso.blueprint.relationPanels.openOnHover true

#doc (Manual) "Hover Relations" =>

This chapter sets `verso.blueprint.relationPanels.openOnHover`, so its blocks open
their relation popups on hover. Blocks in the other chapters open them on click.

What to check:

* Resting the pointer on "uses" or "used by" opens its popup; leaving closes it.
* A click on the chip keeps the popup open after the pointer leaves.
* Blocks elsewhere still wait for a click.

:::definition "hover_base"
A base definition for the hover chapter: $`g(n) = 2n`.
:::

:::lemma_ "hover_step"
The step $`g(n + 1) = g(n) + 2` follows from {uses "hover_base"}[].
:::

:::theorem "hover_result"
Every value of $`g` is even, by {uses "hover_step"}[] and {uses "hover_base"}[].
:::
