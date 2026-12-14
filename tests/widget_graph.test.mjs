/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import * as React from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { decodeResourcePack } from "../.lake/packages/lean_vir/web/src/resources/descriptor.js";
import { acquireWidget } from "../scripts/widget-runtime.mjs";

const packageRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const runtimePackPath = path.join(
  packageRoot,
  ".lake/packages/lean_vir/.vir-generated/VirResourceRuntime.virres",
);
const widgetPackPath = path.join(
  packageRoot,
  ".lake/build/lib/lean/vir-assets/VersoBlueprintVir/Widget/Program.virres",
);

async function readBundle() {
  const runtimePack = await decodeResourcePack(readFileSync(runtimePackPath));
  const wasmPath = runtimePack.descriptor.fileEntries.find((e) => e.role === "wasm").path;
  const wasmBytes = runtimePack.files.get(wasmPath);
  const runtimeManifest = {
    contentId: runtimePack.contentId,
    descriptor: runtimePack.descriptor,
  };

  const programPack = await decodeResourcePack(readFileSync(widgetPackPath));
  const setPath = programPack.descriptor.fileEntries.find((e) => e.role === "programSet").path;
  const setJson = JSON.parse(new TextDecoder().decode(programPack.files.get(setPath)));
  const irPackageSet = setJson.packages.map((member) => programPack.files.get(member.path));
  const encode = bytes => Buffer.from(bytes).toString("base64");
  return {
    runtimeContentId: runtimePack.contentId,
    programContentId: programPack.contentId,
    runtimeManifestJson: JSON.stringify(runtimeManifest),
    wasmBase64: encode(wasmBytes),
    irPackagesBase64: irPackageSet.map(encode),
  };
}

test("a failed bundle request is evicted and mismatched resource IDs are rejected", async () => {
  let calls = 0;
  const session = {
    async call(method) {
      if (method.endsWith(".virManifest")) return { runtimeContentId: "one", programContentId: "two" };
      calls++;
      if (calls === 1) throw new Error("offline");
      return { runtimeContentId: "one", programContentId: "three" };
    },
  };
  const load = () => acquireWidget(session, new AbortController().signal);
  await assert.rejects(load(), /offline/);
  await assert.rejects(load(), /resources changed/);
  assert.equal(calls, 2);
});

test("shared VIR program survives cancellation and renders the live graph", async () => {
  const bundle = await readBundle();
  let requests = 0;
  const first = new AbortController();
  const session = {
    async call(method, _, { abortSignal }) {
      if (method.endsWith(".virManifest")) {
        const { runtimeContentId, programContentId } = bundle;
        return { runtimeContentId, programContentId };
      }
      assert.equal(method, "Informal.Widget.BlueprintWidget.virBundle");
      requests++;
      await Promise.resolve();
      first.abort();
      assert.equal(abortSignal.aborted, false);
      return bundle;
    },
  };
  const [, lease] = await Promise.all([
    assert.rejects(acquireWidget(session, first.signal), { name: "AbortError" }),
    acquireWidget(session, new AbortController().signal),
  ]);
  lease.release();
  lease.release();
  const warm = await acquireWidget(session, new AbortController().signal);
  assert.equal(requests, 1);
  assert.equal(warm.shell, lease.shell);
  const render = overrides => renderToStaticMarkup(React.createElement(warm.shell.graphPanel, {
    panelId: "vbp-lg-test1",
    isOpen: true,
    hops: 2,
    cone: "up",
    focusLabel: "«thm:Cohn-Elkies»",
    activeSvgId: "bp_node_42",
    dot: "digraph { a -> b }",
    hasNodes: true,
    totalNodes: 10,
    shownNodes: 3,
    warnings: ["sample warning"],
    notes: [{ message: "Showing live nodes only", detail: "missing manifest" }],
    centerOnVertex: "a",
    onSelectHops() {},
    onSelectCone() {},
    onRefresh() {},
    attributer() {},
    onClickNode() {},
    GraphvizDisplay: ({ dot, style, options, centerOnVertex }) =>
      React.createElement("div", {
        "data-stub-dot": dot, "data-stub-height": style.height,
        "data-fit": options.fit, "data-center": centerOnVertex,
      }),
    Maximizable: ({ children }) => children,
    ...overrides,
  }));
  try {
    const safeHtml = render({ busy: true });
    assert.match(safeHtml, /Blueprint Graph \(3 \/ 10 nodes\)/);
    assert.match(safeHtml, /title="Focused on thm:Cohn-Elkies"[^>]*>◎ thm:Cohn-Elkies</, "expected guillemets stripped and focus glyph");
    assert.match(safeHtml, /#vbp-lg-test1 svg g\.node#bp_node_42/, "expected scoped focus CSS");
    assert.match(safeHtml, /aria-label="Dependency direction"/);
    assert.match(safeHtml, /Uses ↑/);
    assert.match(safeHtml, /Used by ↓/);
    assert.match(safeHtml, /data-stub-height="260px"/, "expected content-sized graph height");
    assert.match(safeHtml, /class="vbp-live-graph-note" title="missing manifest">Showing live nodes only<\/p>/);
    assert.match(safeHtml, /sample warning/);
    assert.match(safeHtml, /aria-busy="true"/);
    assert.match(safeHtml, /data-fit="true"/);
    assert.doesNotMatch(safeHtml, /data-center=/);

    const full = render({ hops: null, activeSvgId: "x} body{display:none", shownNodes: 10 });
    assert.doesNotMatch(full, /display:none/);
    assert.match(full, /aria-label="Dependency direction"[^>]*><button[^>]*disabled=""/);
    assert.match(full, /data-center="a"/);

    const closed = render({ isOpen: false });
    assert.match(closed, /Blueprint Graph/);
    assert.doesNotMatch(closed, /data-stub-dot|<button/);
    const empty = render({ hasNodes: false });
    assert.match(empty, /sample warning/);
    assert.doesNotMatch(empty, /data-stub-dot/);
  } finally {
    warm.release();
  }
});
