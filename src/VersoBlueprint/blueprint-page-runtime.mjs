import { createPagePreview } from "./Commands/preview-runtime-api.mjs";
import { startGraphRuntime } from "./Commands/graph.mjs";
import { ensurePageUiMounted, startPageUi } from "./Commands/page-ui-vir.mjs";

export function startBlueprintPageRuntime(options = {}) {
  const { context, features, hydrate } = createPagePreview({ dataBaseUrl: import.meta.url, ...options });
  const preview = { ...features, hydrate, dataApi: context.dataApi };
  startPageUi(context);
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
