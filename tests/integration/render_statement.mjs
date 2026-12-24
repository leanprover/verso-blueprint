// Build-time proof of concept. No running editor or cached HTML input.
import { renderToString } from "react-dom/server";
import { build } from "esbuild";
import { readWidgetFixture } from "../widget_graph_fixture.mjs";
import { previewElements } from "./statement_ssr.mjs";

const siteDir = process.argv[2];
if (!siteDir) throw new Error("Expected an output directory for the generated Blueprint");
const { previewBundle, statement, facets: [theorem, proof] } = readWidgetFixture(siteDir);
const input = { previewBundle, statement, theorem, proof };
const consumer = new AbortController();
let html, siteHtml;
try {
  html = renderToString(await previewElements(input, consumer.signal));
  siteHtml = renderToString(await previewElements(input, consumer.signal, { site: true }));
} finally {
  consumer.abort();
}

const client = await build({
  stdin: { resolveDir: process.cwd(), contents: `
    import { createElement, useEffect } from "react";
    import { hydrateRoot } from "react-dom/client";
    import { previewElements } from "./tests/integration/statement_ssr.mjs";
    window.hydrate = async ({input, selector, site}) => {
      const consumer = new AbortController();
      try {
        const element = await previewElements(input, consumer.signal, {
          site, onReveal(event) { window.revealed = event.currentTarget.value; },
        });
        const mount = document.querySelector(selector);
        function Panel() {
          useEffect(() => { mount.dataset.hydrated = "true"; }, []);
          return element;
        }
        const root = hydrateRoot(mount, createElement(Panel), {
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
console.log(JSON.stringify({ html, siteHtml, input, script: client.outputFiles[0].text }));
