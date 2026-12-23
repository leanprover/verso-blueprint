/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public section

/-!
Blueprint's self-contained stylesheets declare themselves with a leading marker.
`Informal.PreviewManifest.withBlueprintCascade` moves them to a single ordered
file at Manual emission. They must not depend on page-relative URLs. Verso
and project stylesheets keep their place even when they mention Blueprint classes.
-/

namespace Informal.Stylesheet

/-- How every marked stylesheet starts. -/
def markerPrefix : String := "/* verso-blueprint stylesheet, rank "

/-- Design tokens: custom properties every other sheet reads. -/
def tokensRank : Nat := 0

/-- The popup panel shell that every popup role builds on. -/
def panelShellRank : Nat := 1

/-- Inline previews, which size and place the shell for hover targets. -/
def inlinePreviewRank : Nat := 2

/-- Feature stylesheets: blocks, code, grafts, graphs, summaries and the rest. -/
def featureRank : Nat := 3

/--
Mark `css` as a Blueprint stylesheet. Marked sheets are emitted by rank and then by
content, so a feature sheet can rely on the shell and tokens coming first.
-/
def mark (rank : Nat) (css : String) : String :=
  s!"{markerPrefix}{rank} */\n{css}"

/-- The rank of one of Blueprint's own stylesheets, or `none` for any other stylesheet. -/
def rank? (css : String) : Option Nat :=
  if css.startsWith markerPrefix then
    ((css.drop markerPrefix.length).takeWhile Char.isDigit).toString.toNat?
  else none

/-- Whether `css` is one of Blueprint's own stylesheets. -/
def isMarked (css : String) : Bool :=
  (rank? css).isSome

end Informal.Stylesheet
