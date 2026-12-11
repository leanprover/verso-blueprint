/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

meta import Vir.Attributes
public import VersoBlueprintVir.Widget.Renderer
public import VersoBlueprintVir.Widget.GraphPanel
public import VersoBlueprintVir.Widget.PreviewPanel
public import VersoBlueprintVir.Widget.BlueprintPanel
public import VersoCast.Debug
public import Vir.React

/-!
Compiled VIR entry point for the Blueprint Lean Infoview widget.

Built as a sibling `virResourcePack` (`VersoBlueprintVirWidgetProgram`) separate
from `VersoBlueprintVir.Program` so the static website bundle remains unaffected.
-/

public section
namespace VersoBlueprint.Vir.Widget

open Lean.Vir Lean.Vir.React
open scoped Lean.Vir.Js

/-- Construct the reusable Lean/VIR Infoview widget shell once per runtime:
- `blueprintPanel`: unified collapsible `Blueprint` panel (`Preview | Graph` tabs on `#doc` files,
  `Graph` + `Blueprint Statement` card on plain `.lean` files)
- `graphPanel`: `BlueprintGraph` React component (toolbar, cones, focus CSS, warnings)
- `previewPanel`: live Cast Blueprint document preview React component
- `decodePreview`: decodes `VersoCast.Manual.Preview.Server.DocumentReply` into `JSL PreviewSnapshot`
- `locatePreview`: maps a `data-verso-block` render path to its source LSP range for double-click reveal
-/
@[vir_export]
def createShell (mathFn : @& Js.Any) : RuntimeM Js.Object := do
  let mathComponent? ← VersoBlueprint.Vir.DeclSnippet.optionalMathComponent mathFn
  let bridge ← createPreviewBridge mathComponent?
  let debugPanel ← VersoCast.Debug.PanelFromJson
  let graphPanel ← createGraphPanel
  let previewPanel ← createPreviewPanel bridge debugPanel
  let blueprintPanel ← createBlueprintPanel graphPanel previewPanel
  js%{
    "blueprintPanel" := blueprintPanel,
    "graphPanel" := graphPanel,
    "previewPanel" := previewPanel,
    "decodePreview" := bridge.decode,
    "decodeCursorCard" := bridge.decodeCursorCard,
    "locatePreview" := bridge.locate
  }

/-- Stateless direct Blueprint Manual preview render entry for Node/SSR tests. -/
@[vir_export]
def renderPreviewDocument (documentJson : String) (mathFn : @& Js.Any) : ReactM Node :=
  renderPreviewDirect documentJson mathFn

end VersoBlueprint.Vir.Widget
