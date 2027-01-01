/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.Slides

open VersoSlides

namespace Verso.VersoBlueprintTests.BlueprintSlidesRuntime

#docs (Slides) slidesRuntimeFixture "Blueprint Slides Runtime" :=
:::::::
# Blueprint Slides Runtime

{blueprint_node "collatz_step" (siteBase := "blueprint")}

# Theorem, Proof, and Code

{blueprint_node "multiplication_one_right" (siteBase := "blueprint")}

{blueprint_node "multiplication_one_right" +compact (facet := "proof") (siteBase := "blueprint")}

# Side-by-Side Grafts

:::blueprint_side_by_side +boxed
{blueprint_node "collatz_step" -header +compact (siteBase := "blueprint")}

{blueprint_node "multiplication_one_right" -header +compact (facet := "proof") (siteBase := "blueprint")}
:::

# Side-by-Side Full Cards

:::blueprint_side_by_side
{blueprint_node "addition_right_identity" (displayLabel := "Addition identity") (siteBase := "blueprint")}

{blueprint_node "addition_right_identity" (facet := "proof") (displayLabel := "Proof sketch") (siteBase := "blueprint")}
:::

# Side-by-Side Compact Statements

:::blueprint_side_by_side +boxed
{blueprint_node "addition_spec" -header +compact (displayLabel := "Addition") (siteBase := "blueprint")}

{blueprint_node "multiplication_spec" -header +compact (displayLabel := "Multiplication") (siteBase := "blueprint")}
:::

# Four-Up Compact Grafts

:::blueprint_side_by_side +boxed
{blueprint_node "addition_assoc" -header +compact (displayLabel := "Add assoc") (siteBase := "blueprint")}

{blueprint_node "multiplication_assoc" -header +compact (displayLabel := "Mul assoc") (siteBase := "blueprint")}

{blueprint_node "collatz_step" -header +compact (displayLabel := "Step") (siteBase := "blueprint")}

{blueprint_node "collatz_conjecture" -header +compact (facet := "proof") (displayLabel := "Open proof") (siteBase := "blueprint")}
:::
:::::::

#docs (Slides) singlePageFixture "Single-page references" :=
:::::::
# Single-page references

{blueprint_node "nested_outer" (siteBase := "blueprint")}
:::::::

private def usage : IO UInt32 := do
  IO.eprintln "usage: lake lean tests/browser/BlueprintSlidesRuntime.lean -- --run tests/browser/BlueprintSlidesRuntime.lean <output-dir> <template-data-dir> <single-page-data-dir>"
  pure 1

def run (args : List String) : IO UInt32 := do
  match args with
  | [outputDirArg, templateDir, singleDir] =>
    let outputDir := System.FilePath.mk outputDirArg
    let render := fun dest (data : System.FilePath) doc =>
      Informal.Slides.slidesMainWithBlueprintPreviews
        { outputDir := dest }
        (previewManifest? := some (data / Informal.PreviewManifest.manifestFilename))
        doc
        (previewHtmlCache? := some (data / Informal.PreviewManifest.htmlCacheFilename))
        (quiet := true)
    let code ← render outputDir (.mk templateDir) slidesRuntimeFixture.toPart
    if code != 0 then return code
    render (outputDir / "single") (.mk singleDir) singlePageFixture.toPart
  | _ => usage

end Verso.VersoBlueprintTests.BlueprintSlidesRuntime

def main (args : List String) : IO UInt32 :=
  Verso.VersoBlueprintTests.BlueprintSlidesRuntime.run args
