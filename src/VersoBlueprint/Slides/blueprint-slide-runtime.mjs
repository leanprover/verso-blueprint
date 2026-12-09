import { createPreview } from "./api/preview.mjs";
import { startGraphRuntime } from "./Commands/graph.mjs";
import { startPageUi } from "./Commands/page-ui-vir.mjs";
import { start as startBlueprintSlides } from "./Slides/blueprint-slides.mjs";

export function startBlueprintSlideRuntime(options = {}) {
  const preview = createPreview(options);
  startPageUi(preview);
  startGraphRuntime(preview);
  startBlueprintSlides(preview);
  return preview;
}

export const blueprintSlideRuntime = startBlueprintSlideRuntime();

export default {
  blueprintSlideRuntime,
  startBlueprintSlideRuntime
};
