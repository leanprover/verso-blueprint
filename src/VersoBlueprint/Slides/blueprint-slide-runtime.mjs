import { createPagePreview } from "./Commands/preview-runtime-api.mjs";
import { startGraphRuntime } from "./Commands/graph.mjs";
import { startPageUi } from "./Commands/page-ui-vir.mjs";
import { start as startBlueprintSlides } from "./Slides/blueprint-slides.mjs";

export function startBlueprintSlideRuntime(options = {}) {
  const { context, features, hydrate } = createPagePreview({ dataBaseUrl: import.meta.url, ...options });
  const preview = { ...features, hydrate, dataApi: context.dataApi };
  startPageUi(context);
  startGraphRuntime(preview);
  startBlueprintSlides(preview);
  return preview;
}

export const blueprintSlideRuntime = startBlueprintSlideRuntime();

export default {
  blueprintSlideRuntime,
  startBlueprintSlideRuntime
};
