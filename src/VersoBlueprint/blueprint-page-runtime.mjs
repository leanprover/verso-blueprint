import { createPreview } from "./api/preview.mjs";
import { installOpenTargetDetails } from "./Commands/open-target-details.mjs";
import { startGraphRuntime } from "./Commands/graph.mjs";
import { startInlinePreview } from "./Commands/inline-preview.mjs";
import { startBlockParts } from "./Informal/Block/block-parts.mjs";
import { startRelationPanels } from "./Informal/Block/relation-panel.mjs";
import { startRealizationPopups } from "./Informal/Block/realization-popups.mjs";
import { startRealizationViews } from "./Informal/Block/realization-views.mjs";

export function startBlueprintPageRuntime(options = {}) {
  const preview = createPreview(options);
  installOpenTargetDetails(globalThis);
  startBlockParts();
  startInlinePreview(preview);
  startRelationPanels(preview);
  startRealizationPopups(preview);
  startRealizationViews(preview);
  startGraphRuntime(preview);
  return preview;
}

export const blueprintPageRuntime = startBlueprintPageRuntime();

export default {
  blueprintPageRuntime,
  startBlueprintPageRuntime,
};
