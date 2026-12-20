// Reproducible entry point for the lazily loaded browser React host bundle
// (`src/VersoBlueprint/Commands/blueprint-react-host.mjs`).
//
// Bundled with `node scripts/build-react-host.mjs` into a single minified ESM
// asset so static Blueprint sites and offline tests run React + VersoCast with
// zero CDN requests and zero bytes downloaded on initial static page load.

import * as React from "react";
import { createRoot } from "react-dom/client";

import { createHostLifecycle } from "../.lake/packages/lean_vir/web/src/host/vir-active-host-bindings.js";
import { createBrowserReactHostBindings } from "../.lake/packages/lean_vir/web/src/vir-react-host-bindings.js";

// Page UI teardown runs before this host, while the VIR program is live.
// Use VIR's React bindings so Cast and the editor see the same event API.
export function createReactHostBindings() {
  const lifecycle = createHostLifecycle();
  return {
    hostBindings: createBrowserReactHostBindings(lifecycle),
    dispose: () => lifecycle.dispose(),
  };
}

/**
 * KaTeX formula leaf compatible with `VersoCast.Renderer.Renderers.mathComponent?`
 * (mirrors `verso-cast/js/katex.mjs`).
 *
 * Each formula evaluates `prelude` afresh against a fresh `macros: {}` map so
 * formula-local `\gdef` definitions never leak across formulas.
 */
export function createMathComponent(katex, { prelude = "" } = {}) {
  return function MathFormula({ source, children: _children, ...attributes }) {
    const displayMode = attributes["data-verso-math-mode"] === "display";
    const html = React.useMemo(
      () =>
        katex.renderToString(prelude ? `${prelude}\n${source}` : source, {
          displayMode,
          output: "htmlAndMathml",
          throwOnError: false,
          trust: false,
          macros: {},
        }),
      [source, displayMode],
    );
    return React.createElement("span", {
      ...attributes,
      dangerouslySetInnerHTML: { __html: html },
    });
  };
}

export { React, createRoot };
