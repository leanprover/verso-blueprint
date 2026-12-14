// Build-time proof of concept. No running editor or generated HTML cache.
import { renderToString } from "react-dom/server";
import { build } from "esbuild";
import { readWidgetFixture } from "../widget_graph_fixture.mjs";
import { previewElements } from "./statement_ssr.mjs";

const { previewBundle, statement, facets } = readWidgetFixture();
const input = { previewBundle, panels: [statement, ...facets] };
const consumer = new AbortController();
let html;
try {
  html = renderToString(await previewElements(input, consumer.signal));
} finally {
  consumer.abort();
}

const client = await build({
  stdin: { resolveDir: process.cwd(), contents: `
    import { hydrateRoot } from "react-dom/client";
    import { previewElements } from "./tests/integration/statement_ssr.mjs";
    window.hydrate = async input => {
      const consumer = new AbortController();
      try {
        const element = await previewElements(input, consumer.signal, event => {
          window.revealed = event.currentTarget.value;
        });
        const root = hydrateRoot(document.querySelector("main"), element, {
          onRecoverableError(error) { window.recovery = error.message; },
        });
        window.release = () => {
          try { root.unmount(); }
          finally { consumer.abort(); }
        };
      } catch (error) {
        consumer.abort();
        throw error;
      }
    };
  ` },
  bundle: true, write: false,
});
console.log(JSON.stringify({ html, input, script: client.outputFiles[0].text }));
