/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoBlueprint.Stylesheet

public section

/-!
Narrow leaf owning embedded site CSS/JS text assets (`include_str`) outside
`Site.BrowserAssets` and `Commands.GraphvizBundle`.

Grouped in the narrow `VersoBlueprintSiteAssets` Lake library (which owns
`needs := #[embeddedBlueprintAssets, blueprintMathJs]`) so edits to page or
slide `.mjs`/`.css`/`.txt` files never invalidate unrelated modules in
`VersoBlueprintSite`, `VersoBlueprintAuthoring`, `VersoBlueprintWidget`,
`VersoBlueprint`, `vbp`, or user chapters.
-/

namespace Informal.Site.EmbeddedAssets

def graphCss : String :=
  Informal.Stylesheet.mark Informal.Stylesheet.featureRank (include_str "../Commands/graph.css")

def summaryCss : String :=
  Informal.Stylesheet.mark Informal.Stylesheet.featureRank (include_str "../Commands/summary.css")

def bibliographyCss : String :=
  Informal.Stylesheet.mark Informal.Stylesheet.featureRank (include_str "../Commands/bibliography.css")

def blueprintMathJs : String :=
  include_str "../../../static-web/math.js"

def slideNodeCss : String :=
  include_str "../Slides/blueprint-slides.css"

def slideRuntimeModuleMjs : String :=
  include_str "../Slides/blueprint-slide-runtime.mjs"

def slideNodeHydrationModuleMjs : String :=
  include_str "../Slides/blueprint-slides.mjs"

end Informal.Site.EmbeddedAssets
