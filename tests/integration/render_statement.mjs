// Build-time proof of concept. No running editor or cached HTML input.
import { renderToString } from "react-dom/server";
import { build } from "esbuild";
import { readWidgetFixture } from "../widget_graph_fixture.mjs";
import { previewElements } from "./statement_ssr.mjs";

const siteDir = process.argv[2];
if (!siteDir) throw new Error("Expected an output directory for the generated Blueprint");
const { previewBundle, statement, facets } = readWidgetFixture(siteDir);
const input = { previewBundle, statement, facets };
const consumer = new AbortController();
let html, siteHtml;
try {
  const [preview] = await previewElements(input, consumer.signal);
  html = renderToString(preview.element);
  const blocks = await previewElements(input, consumer.signal, { site: true });
  siteHtml = blocks.map(({selector, element}) => ({selector, html: renderToString(element)}));
} finally {
  consumer.abort();
}

const client = await build({
  stdin: { resolveDir: process.cwd(), contents: `
    import { createElement, useEffect } from "react";
    import { hydrateRoot } from "react-dom/client";
    import { previewElements } from "./tests/integration/statement_ssr.mjs";
    window.hydrate = async ({input, site}) => {
      const consumer = new AbortController();
      const roots = [];
      function release() {
        try { while (roots.length) roots.pop().unmount(); }
        finally { consumer.abort(); }
      }
      try {
        const blocks = await previewElements(input, consumer.signal, {
          site, onReveal(event) { window.revealed = event.currentTarget.value; },
        });
        for (const {selector, element} of blocks) {
          const wrapper = document.querySelector(selector);
          const mount = site ? wrapper.querySelector(":scope > [data-site-statement]") : wrapper;
          function Panel() {
            useEffect(() => { mount.dataset.hydrated = "true"; }, []);
            return element;
          }
          roots.push(hydrateRoot(mount, createElement(Panel), {
            onRecoverableError(error) { window.recovery = error.message; },
          }));
        }
        window.release = release;
      } catch (error) {
        release();
        throw error;
      }
    };
  ` },
  bundle: true, write: false,
});
console.log(JSON.stringify({ html, siteHtml, input, script: client.outputFiles[0].text }));
