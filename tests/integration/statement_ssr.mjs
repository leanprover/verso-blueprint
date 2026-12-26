// Exercise the existing Lean statement component in Node and the browser.
// Only typed content and VIR resources cross the process boundary.
import { createElement, Fragment } from "react";
import katex from "../../.lake/packages/verso/vendored-js/katex/katex.min.js";
import { createMathComponent } from "../../scripts/react-host-entry.mjs";
import { acquireWidget } from "../../scripts/widget-runtime.mjs";

export async function previewElements(input, signal, {site = false, onReveal} = {}) {
  const { previewBundle, statement, facets: [theorem, proof, definition] } = input;
  const session = {
    async call(method) {
      if (method.endsWith(".virManifest")) {
        const { runtimeContentId, programContentId } = previewBundle;
        return { runtimeContentId, programContentId };
      }
      if (method.endsWith(".virBundle")) return previewBundle;
      throw new Error(method);
    },
  };
  const shell = await acquireWidget(session, signal, true);
  const component = shell.statement.createPanel(createMathComponent(katex));
  const render = panel => createElement(component, {
    statement: shell.statement.decode(panel), busy: false, onReveal,
  });
  if (site) {
    return [theorem, definition].map(({href, panel}) => ({
      selector: href, element: render(panel),
    }));
  }
  return [{ selector: "main", element: createElement(Fragment, null,
    render(statement), render(theorem.panel), render(proof.panel)) }];
}
