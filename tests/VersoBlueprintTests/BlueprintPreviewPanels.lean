/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Lib.HoverRender
import VersoBlueprint.Lib.HtmlId
import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintPreviewPanels

open Informal.HoverRender
open Verso.VersoBlueprintTests.Blueprint.Support

#guard previewKey "alpha.beta" == Informal.HtmlId.key "alpha.beta"

-- A trigger and a single local template share their enclosing element.
/-- info: true -/
#guard_msgs in
#eval
  let body : Verso.Output.Html := .element "p" #[] (.text "Local")
  let html := (templatePreviewRoot "root" "wrap" "wrap_active" "Title"
    "bp_code_summary_preview_panel" .empty body (focusable := true)
    (eyebrow := "Lean code") (closeLabel := "Close it")).render
  hasSubstr html "data-bp-template-preview=\"bp_code_summary_preview_panel\"" &&
    hasSubstr html "data-bp-preview-eyebrow=\"Lean code\"" &&
    hasSubstr html "data-bp-preview-close-label=\"Close it\"" &&
    hasSubstr html "data-bp-preview-title=\"Title\"" &&
    hasSubstr html "role=\"button\"" &&
    hasSubstr html "<template><p>Local</p></template>" &&
    !hasSubstr html "data-bp-preview-key" &&
    !hasSubstr html "<aside"

end Verso.VersoBlueprintTests.BlueprintPreviewPanels
