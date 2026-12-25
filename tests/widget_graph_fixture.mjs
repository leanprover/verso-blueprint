// Use Lake's cached resources and the real RPC encoder in both Node and Chromium.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { build } from "esbuild";

export function readWidgetFixture(siteDir) {
  const dir = mkdtempSync(join(tmpdir(), "vbp-widget-"));
  try {
    const source = "tests/WidgetGraphFixture.lean";
    const output = join(dir, "widget.json");
    const env = { ...process.env, VBP_WIDGET_OUTPUT: output };
    if (siteDir) env.VBP_WIDGET_SITE_DIR = siteDir;
    else delete env.VBP_WIDGET_SITE_DIR;
    execFileSync("./scripts/lean-low-priority", ["lake", "lean", source], {
      cwd: new URL("../", import.meta.url),
      env,
      encoding: "utf8", maxBuffer: 8 * 1024 * 1024,
    });
    return JSON.parse(readFileSync(output, "utf8"));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

// Bundle the generated host with just the editor imports substituted.
if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const editor = "./tests/integration/widget_graph_editor.mjs";
  const result = await build({
    stdin: { resolveDir: process.cwd(), contents: `
      import Host from "./src/VersoBlueprint/blueprint-widget-host.mjs";
      import { mount } from "${editor}";
      mount(Host);
    ` },
    bundle: true, write: false,
    alias: {
      "@leanprover/infoview": editor,
      "widget_module:hash,GRAPHVIZ_DISPLAY_HASH": editor,
      "widget_module:hash,MAXIMIZABLE_HASH": editor,
    },
  });
  console.log("window.fixture = " + JSON.stringify(readWidgetFixture()) + ";");
  console.log(result.outputFiles[0].text);
}
