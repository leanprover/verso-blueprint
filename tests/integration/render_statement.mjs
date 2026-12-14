// Build-time proof of concept. No running editor or generated HTML cache.
import { renderToString } from "react-dom/server";
import { build } from "esbuild";
import { readWidgetFixture } from "../widget_graph_fixture.mjs";
import { statementElement } from "./statement_ssr.mjs";

const { previewBundle, statement } = readWidgetFixture();
const input = { previewBundle, statement };
const consumer = new AbortController();
let html;
try {
  html = renderToString(await statementElement(input, consumer.signal));
} finally {
  consumer.abort();
}

const client = await build({
  stdin: { resolveDir: process.cwd(), contents: `
    import { hydrateRoot } from "react-dom/client";
    import { statementElement } from "./tests/integration/statement_ssr.mjs";
    window.hydrate = async input => {
      const consumer = new AbortController();
      const element = await statementElement(input, consumer.signal, event => {
        window.revealed = event.currentTarget.value;
      });
      const root = hydrateRoot(document.querySelector("main"), element, {
        onRecoverableError(error) { window.recovery = error.message; },
      });
      window.release = () => { root.unmount(); consumer.abort(); };
    };
  ` },
  bundle: true, write: false,
});
console.log(JSON.stringify({ html, input, script: client.outputFiles[0].text }));
