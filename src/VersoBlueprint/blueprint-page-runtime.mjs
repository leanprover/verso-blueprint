import { createPreview } from "./api/preview.mjs";
import { startGraphRuntime } from "./Commands/graph.mjs";
import { ensurePageUiMounted, startPageUi } from "./Commands/page-ui-vir.mjs";

export function startBlueprintPageRuntime(options = {}) {
  const preview = createPreview(options);
  startPageUi(preview);
  startGraphRuntime(preview);
  return preview;
}

export const blueprintPageRuntime = startBlueprintPageRuntime();

export { ensurePageUiMounted };

export default {
  blueprintPageRuntime,
  startBlueprintPageRuntime,
  ensurePageUiMounted,
};
