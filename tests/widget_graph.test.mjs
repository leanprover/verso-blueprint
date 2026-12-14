/*
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
*/

import assert from "node:assert/strict";
import test from "node:test";
import * as React from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { acquireWidget } from "../scripts/widget-runtime.mjs";
import { readWidgetFixture } from "./widget_graph_fixture.mjs";

test("the last consumer cancels a pending bundle and permits a fresh load", async () => {
  let count = 0;
  let start;
  const started = new Promise(resolve => { start = resolve; });
  const session = {
    async call(method, _, { abortSignal }) {
      if (method.endsWith(".virManifest")) return { runtimeContentId: "a", programContentId: "b" };
      if (++count === 2) throw new Error("retried");
      start(abortSignal);
      return new Promise((_, reject) => {
        abortSignal.addEventListener("abort", () => reject(abortSignal.reason), { once: true });
      });
    },
  };
  const consumer = new AbortController();
  const result = acquireWidget(session, consumer.signal);
  const shared = await started;
  consumer.abort();
  assert.ok(shared.aborted);
  await assert.rejects(result, { name: "AbortError" });
  await assert.rejects(acquireWidget(session, new AbortController().signal), /retried/);
});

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

const fixture = readWidgetFixture();

test("shared VIR program survives cancellation and renders the live graph", async () => {
  const { bundle, panel, full: fullPanel, empty: emptyPanel } = fixture;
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
  const second = new AbortController();
  const [, shell] = await Promise.all([
    assert.rejects(acquireWidget(session, first.signal), { name: "AbortError" }),
    acquireWidget(session, second.signal),
  ]);
  second.abort();
  second.abort();
  const third = new AbortController();
  const warm = await acquireWidget(session, third.signal);
  assert.equal(requests, 1);
  assert.equal(warm, shell);
  const render = overrides => renderToStaticMarkup(React.createElement(warm.graphPanel, {
    panelId: "vbp-lg-test1",
    isOpen: true,
    hops: "2",
    cone: "up",
    panel,
    activeSvgId: "bp_node_42",
    dot: "digraph { a -> b }",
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
    assert.match(safeHtml, /title="Focused on thm:Cohn-Elkies"[^>]*>◎ thm:Cohn-Elkies</, "expected the focus display name from Lean");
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

    const full = render({ hops: "", activeSvgId: "x} body{display:none", panel: fullPanel });
    assert.doesNotMatch(full, /display:none/);
    assert.match(full, /aria-label="Dependency direction"[^>]*><button[^>]*disabled=""/);
    assert.match(full, /data-center="a"/);

    const closed = render({ isOpen: false });
    assert.match(closed, /Blueprint Graph/);
    assert.doesNotMatch(closed, /data-stub-dot|<button/);
    assert.doesNotMatch(closed, /3 \/ 10 nodes/);
    const empty = render({ panel: emptyPanel });
    assert.match(empty, /Reload generated Blueprint data/);
    assert.match(empty, /sample warning/);
    assert.doesNotMatch(empty, /data-stub-dot/);
  } finally {
    third.abort();
  }
});

test("replacing the warm program preserves active panels until the last release", async () => {
  const { bundle } = fixture;
  const session = programContentId => ({
    async call(method) {
      if (method.endsWith(".virManifest")) return { runtimeContentId: bundle.runtimeContentId, programContentId };
      return { ...bundle, programContentId };
    },
  });
  const a = session("project-a"), b = session("project-b");
  const left = new AbortController(), right = new AbortController();
  const other = new AbortController(), again = new AbortController();
  try {
    const original = await acquireWidget(a, left.signal);
    const second = await acquireWidget(a, right.signal);
    assert.equal(second, original);
    await acquireWidget(b, other.signal);
    left.abort();
    const html = renderToStaticMarkup(React.createElement(second.graphPanel, { isOpen: false }));
    assert.match(html, /Blueprint Graph/);
    right.abort();
    assert.notEqual(await acquireWidget(a, again.signal), original);
  } finally {
    for (const consumer of [left, right, other, again]) consumer.abort();
  }
});
