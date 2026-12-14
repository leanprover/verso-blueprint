// Exercise the existing Lean statement component in both Node and Chromium.
// Only the typed statement and VIR resources cross the process boundary.
import { createElement } from "react";
import katex from "../../.lake/packages/verso/vendored-js/katex/katex.min.js";
import { createMathComponent } from "../../scripts/react-host-entry.mjs";
import { acquireWidget } from "../../scripts/widget-runtime.mjs";

export async function statementElement({ previewBundle, statement }, signal, onReveal) {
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
  return createElement(component, {
    statement: shell.statement.decode(statement), busy: false, onReveal,
  });
}
