/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

/-! Pure `Init`-only Graphviz color theme and palette definitions shared between
the server DOT emitter (`Informal.Graph`, `Informal.Widget`) and the browser/VS Code
VIR graph panel legend (`VersoBlueprintVir.Widget.GraphPanel`). -/

public section
namespace VersoBlueprint

/-- Visual color theme for rendered Blueprint dependency graphs. -/
inductive GraphTheme where
  | light
  | dark
  | hc
deriving Repr, Inhabited, BEq, DecidableEq

def GraphTheme.toString : GraphTheme → String
  | .light => "light"
  | .dark => "dark"
  | .hc => "hc"

def GraphTheme.ofString? : String → Option GraphTheme
  | "light" => some .light
  | "dark" => some .dark
  | "hc" => some .hc
  | _ => none

/-- Semantic color palette for Blueprint dependency graph nodes, edges, clusters, and legend. -/
structure GraphPalette where
  statementBorderUnassessed : String
  statementBorderBlocked : String
  statementBorderReady : String
  statementBorderFormalized : String
  proofBgNeutral : String
  proofBgIncomplete : String
  proofBgFormalized : String
  proofBgFormalizedAnc : String
  definitionBg : String
  fontDefault : String
  fontFormalizedAnc : String
  unresolvedFill : String
  unresolvedBorder : String
  unresolvedFont : String
  edgeColor : String
  clusterBorder : String
deriving Repr, Inhabited, BEq, DecidableEq

/-- Canonical light palette (matches the published web Blueprint graph). -/
def GraphPalette.light : GraphPalette := {
  statementBorderUnassessed := "#6b7280"
  statementBorderBlocked := "#f59e0b"
  statementBorderReady := "#2563eb"
  statementBorderFormalized := "#16a34a"
  proofBgNeutral := "#f8fafc"
  proofBgIncomplete := "#fef3c7"
  proofBgFormalized := "#dcfce7"
  proofBgFormalizedAnc := "#166534"
  definitionBg := "#ffffff"
  fontDefault := "#111827"
  fontFormalizedAnc := "#ffffff"
  unresolvedFill := "#fee2e2"
  unresolvedBorder := "#b91c1c"
  unresolvedFont := "#7f1d1d"
  edgeColor := "#6b7280"
  clusterBorder := "#cbd5e1"
}

/-- Glare-free dark palette for VS Code Dark+ and dark themes (WCAG AA+ contrast). -/
def GraphPalette.dark : GraphPalette := {
  statementBorderUnassessed := "#94a3b8"
  statementBorderBlocked := "#fbbf24"
  statementBorderReady := "#60a5fa"
  statementBorderFormalized := "#4ade80"
  proofBgNeutral := "#252a33"
  proofBgIncomplete := "#3b2f13"
  proofBgFormalized := "#163326"
  proofBgFormalizedAnc := "#15803d"
  definitionBg := "#1e2430"
  fontDefault := "#e5e7eb"
  fontFormalizedAnc := "#f8fafc"
  unresolvedFill := "#3f1519"
  unresolvedBorder := "#f87171"
  unresolvedFont := "#fecaca"
  edgeColor := "#94a3b8"
  clusterBorder := "#475569"
}

/-- High-contrast dark palette for VS Code High Contrast themes. -/
def GraphPalette.hc : GraphPalette := {
  statementBorderUnassessed := "#cbd5e1"
  statementBorderBlocked := "#fcd34d"
  statementBorderReady := "#93c5fd"
  statementBorderFormalized := "#86efac"
  proofBgNeutral := "#0f172a"
  proofBgIncomplete := "#2e2100"
  proofBgFormalized := "#052e16"
  proofBgFormalizedAnc := "#166534"
  definitionBg := "#000000"
  fontDefault := "#ffffff"
  fontFormalizedAnc := "#ffffff"
  unresolvedFill := "#3b0a0a"
  unresolvedBorder := "#ff6b6b"
  unresolvedFont := "#ffffff"
  edgeColor := "#e2e8f0"
  clusterBorder := "#94a3b8"
}

def GraphPalette.ofTheme : GraphTheme → GraphPalette
  | .light => .light
  | .dark => .dark
  | .hc => .hc

end VersoBlueprint
