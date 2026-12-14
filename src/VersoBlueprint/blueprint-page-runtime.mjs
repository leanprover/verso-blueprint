import { createPagePreview } from "./Commands/preview-runtime-api.mjs";
import { startGraphRuntime } from "./Commands/graph.mjs";
import { startPageUi } from "./Commands/page-ui-vir.mjs";

// The ESM instance owns one site context for both Manual pages and slides.
export const blueprintPageRuntime = createPagePreview({ dataBaseUrl: import.meta.url });
startPageUi(blueprintPageRuntime);
startGraphRuntime(blueprintPageRuntime).catch(error => {
  console.error("Blueprint graph initialization failed", error);
});
