#!/usr/bin/env python3
"""Focused browser runtime benchmark for the Lean VIR Page UI (`VersoBlueprintVir.PageUi`).

Measures the VIR-2a browser surface against a generated Blueprint site (defaulting to
`preview_runtime_showcase/html-multi`):
  - `.irpkg` closure (module count, raw bytes, gzip bytes, top modules)
  - Option A static-load laziness (`/vir/` request count on page load)
  - Cold `ensurePageUiMounted()` breakdown + `/vir/` resource waterfall (localhost and optional CDP `--rtt-ms`)
  - Warm interactive p50/p95 latencies (first build+open, reopen, close, row hover)
  - Repeated open/close soak check (DOM node count delta + `disposePageUi()` teardown)
  - Optional `--decl-snippet` mode: cold/warm inline decl-snippet hover latency (DOM settled + paint) and 100-hover soak

Run via the browser test virtualenv:
  uv run --project tests/browser --frozen --extra test python scripts/bench_vir_page_ui.py --site-dir <html-multi> --decl-snippet
"""

from __future__ import annotations

import argparse
import gzip
import json
import re
import struct
import sys
from pathlib import Path
from typing import Any

PACKAGE_ROOT = Path(__file__).resolve().parents[1]
BROWSER_TESTS_DIR = PACKAGE_ROOT / "tests" / "browser"
if str(PACKAGE_ROOT) not in sys.path:
    sys.path.insert(0, str(PACKAGE_ROOT))
if str(BROWSER_TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(BROWSER_TESTS_DIR))

from conftest import serve_site  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402
from scripts.blueprint_harness_paths import canonical_test_blueprint_output_dir  # noqa: E402


def percentile(values: list[float], p: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    idx = min(len(ordered) - 1, max(0, int(round((len(ordered) - 1) * p))))
    return round(ordered[idx], 3)


def inspect_bundle(site_dir: Path) -> dict[str, Any]:
    data_dir = site_dir / "-verso-data"
    cfg_path = data_dir / "Commands" / "blueprint-vir.mjs"
    cfg = cfg_path.read_text(encoding="utf-8").strip()
    match = re.search(r'"?programPack"?\s*:\s*"([^"]+)"', cfg)
    if not match:
        raise RuntimeError(f"Could not find programPack in {cfg_path}")
    pack_path = (cfg_path.parent / match.group(1)).resolve()
    raw_pack = pack_path.read_bytes()
    if raw_pack[:8] != b"VIRRES\x00\x01":
        raise RuntimeError(f"Unexpected .virres header in {pack_path}")
    desc_len = struct.unpack_from("<I", raw_pack, 8)[0]
    descriptor = json.loads(raw_pack[12 : 12 + desc_len].decode("utf-8"))
    offset = 12 + desc_len
    payloads: dict[str, bytes] = {}
    for entry in descriptor["files"]:
        length = entry["byteLength"]
        payloads[entry["path"]] = raw_pack[offset : offset + length]
        offset += length
    set_entry = next(
        e for e in descriptor["fileEntries"] if e["role"] == "programSet"
    )
    pkg_set = json.loads(payloads[set_entry["path"]].decode("utf-8"))
    rows = []
    for pkg in pkg_set["packages"]:
        raw = payloads[pkg["path"]]
        gz = gzip.compress(raw, compresslevel=6)
        rows.append((len(raw), len(gz), pkg["module"]))
    rows.sort(reverse=True)
    total_raw = sum(r[0] for r in rows)
    total_gz = sum(r[1] for r in rows)
    pack_gz = len(gzip.compress(raw_pack, compresslevel=6))
    return {
        "memberCount": len(rows),
        "packRawBytes": len(raw_pack),
        "packGzipBytes": pack_gz,
        "totalRawBytes": total_raw,
        "totalGzipBytes": total_gz,
        "compressionRatio": round(total_raw / total_gz, 2) if total_gz else 0.0,
        "topModules": [
            {"module": mod, "rawBytes": raw, "gzipBytes": gz}
            for raw, gz, mod in rows[:8]
        ],
    }


def measure_cold_mount(browser: Any, page_url: str, rtt_ms: int) -> dict[str, Any]:
    context = browser.new_context()
    page = context.new_page()
    try:
        vir_reqs: list[str] = []
        page.on("request", lambda req: vir_reqs.append(req.url) if "/vir/" in req.url else None)
        page.goto(page_url)
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        page.wait_for_timeout(150)
        static_vir_reqs = len(vir_reqs)

        if rtt_ms > 0:
            cdp = context.new_cdp_session(page)
            cdp.send("Network.enable")
            cdp.send(
                "Network.emulateNetworkConditions",
                {
                    "offline": False,
                    "latency": rtt_ms,
                    "downloadThroughput": 10 * 1024 * 1024 / 8,  # 10 Mbps
                    "uploadThroughput": 5 * 1024 * 1024 / 8,
                },
            )

        timing = page.evaluate(
            """async () => {
                const { ensurePageUiMounted } = await import('/-verso-data/Commands/page-ui-vir.mjs');
                const t0 = performance.now();
                await ensurePageUiMounted();
                const t1 = performance.now();
                const res = performance.getEntriesByType('resource').filter(e => e.name.includes('/vir/'));
                const fetchWallMs = res.length
                    ? Math.max(...res.map(e => e.responseEnd)) - Math.min(...res.map(e => e.startTime))
                    : 0;
                const virResources = performance.getEntriesByType('resource')
                    .filter(e => e.name.includes('/vir/') || e.name.includes('blueprint-vir.mjs'))
                    .map(e => ({
                        name: e.name.split('/').slice(-2).join('/'),
                        startMs: +(e.startTime - t0).toFixed(1),
                        endMs: +(e.responseEnd - t0).toFixed(1),
                        durationMs: +e.duration.toFixed(1),
                        decodedBodySize: e.decodedBodySize,
                    }));
                return {
                    mountTotalMs: +(t1 - t0).toFixed(1),
                    virResourceCount: res.length,
                    virFetchWallMs: +fetchWallMs.toFixed(1),
                    decodeAndMountMs: +Math.max(0, (t1 - t0) - fetchWallMs).toFixed(1),
                    virResources,
                };
            }"""
        )
        timing["staticVirRequests"] = static_vir_reqs
        timing["rttMs"] = rtt_ms
        return timing
    finally:
        context.close()


def measure_warm_and_soak(
    browser: Any, page_url: str, chip_selector: str, iterations: int, soak_cycles: int
) -> dict[str, Any]:
    context = browser.new_context()
    page = context.new_page()
    try:
        page.goto(page_url)
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        raw = page.evaluate(
            """async ({ chipSelector, iterations, soakCycles }) => {
                const mod = await import('/-verso-data/Commands/page-ui-vir.mjs');
                await mod.ensurePageUiMounted();
                const chip = document.querySelector(chipSelector);
                if (!chip) throw new Error('Chip not found: ' + chipSelector);

                const b0 = performance.now();
                chip.click();
                const b1 = performance.now();
                chip.click();

                const opens = [];
                const closes = [];
                for (let i = 0; i < iterations; i++) {
                    const t0 = performance.now();
                    chip.click();
                    const t1 = performance.now();
                    chip.click();
                    const t2 = performance.now();
                    opens.push(t1 - t0);
                    closes.push(t2 - t1);
                }

                chip.click();
                const rows = Array.from(
                    document.querySelectorAll('.bp_preview_panel.bp_relation_panel:not([hidden]) .bp_relation_item')
                );
                const hovers = [];
                if (rows.length > 0) {
                    for (let i = 0; i < iterations; i++) {
                        const row = rows[i % rows.length];
                        const t0 = performance.now();
                        row.dispatchEvent(new MouseEvent('mouseenter', { bubbles: false }));
                        const t1 = performance.now();
                        hovers.push(t1 - t0);
                    }
                }
                chip.click();

                const domBefore = document.querySelectorAll('*').length;
                for (let i = 0; i < soakCycles; i++) {
                    chip.click();
                    chip.click();
                }
                const domAfter = document.querySelectorAll('*').length;
                mod.disposePageUi();
                const remainingRelationPanels = document.querySelectorAll('.bp_preview_panel.bp_relation_panel').length;

                return {
                    firstBuildAndOpenMs: +(b1 - b0).toFixed(2),
                    opens,
                    closes,
                    hovers,
                    rowCount: rows.length,
                    soakCycles,
                    domNodeDelta: domAfter - domBefore,
                    remainingRelationPanelsAfterDispose: remainingRelationPanels,
                };
            }""",
            {"chipSelector": chip_selector, "iterations": iterations, "soakCycles": soak_cycles},
        )
        return {
            "firstBuildAndOpenMs": raw["firstBuildAndOpenMs"],
            "rowCount": raw["rowCount"],
            "warmOpenP50Ms": percentile(raw["opens"], 0.50),
            "warmOpenP95Ms": percentile(raw["opens"], 0.95),
            "warmCloseP50Ms": percentile(raw["closes"], 0.50),
            "warmCloseP95Ms": percentile(raw["closes"], 0.95),
            "rowHoverP50Ms": percentile(raw["hovers"], 0.50),
            "rowHoverP95Ms": percentile(raw["hovers"], 0.95),
            "soak": {
                "cycles": raw["soakCycles"],
                "domNodeDelta": raw["domNodeDelta"],
                "remainingRelationPanelsAfterDispose": raw["remainingRelationPanelsAfterDispose"],
            },
        }
    finally:
        context.close()


DEFAULT_HOVER_SELECTORS = [
    '.bp_inline_preview_ref[data-bp-preview-key^="decl:"]',
    '.bp_summary_decl_list .bp_inline_preview_ref[data-bp-preview-key^="Informal.LeanCodePreview"]',
    '.bp_inline_preview_ref[data-bp-preview-id]',
]


def _resolve_hover_selector(page: Any, explicit_selector: str | None) -> tuple[str, int]:
    candidates = [explicit_selector] if explicit_selector else DEFAULT_HOVER_SELECTORS
    for sel in candidates:
        count = page.locator(sel).count()
        if count > 0:
            return sel, count
    raise RuntimeError(f"No inline/decl-snippet hover triggers matched any of: {candidates}")


def measure_decl_snippet_cold_hover(
    browser: Any, page_url: str, explicit_selector: str | None, rtt_ms: int
) -> dict[str, Any]:
    context = browser.new_context()
    page = context.new_page()
    errors: list[str] = []
    page.on("pageerror", lambda err: errors.append(str(err)))
    try:
        vir_reqs: list[str] = []
        page.on("request", lambda req: vir_reqs.append(req.url) if "/vir/" in req.url else None)
        page.goto(page_url)
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")
        page.wait_for_timeout(150)
        static_vir_reqs = len(vir_reqs)
        selector, trigger_count = _resolve_hover_selector(page, explicit_selector)

        trigger = page.locator(selector).first
        trigger.scroll_into_view_if_needed()

        if rtt_ms > 0:
            cdp = context.new_cdp_session(page)
            cdp.send("Network.enable")
            cdp.send(
                "Network.emulateNetworkConditions",
                {
                    "offline": False,
                    "latency": rtt_ms,
                    "downloadThroughput": 10 * 1024 * 1024 / 8,
                    "uploadThroughput": 5 * 1024 * 1024 / 8,
                },
            )

        t0 = page.evaluate("() => performance.now()")
        trigger.hover()
        page.wait_for_function(
            """() => {
                const panel = document.querySelector('#bp-inline-preview-panel');
                if (!panel || panel.hidden) return false;
                const body = panel.querySelector('.bp_preview_panel_body');
                if (!body) return false;
                if (body.querySelector('.bp_preview_message[data-bp-preview-message="loading"]')) return false;
                return (body.textContent || '').trim().length > 0 && (body.innerHTML || '').trim().length > 0;
            }"""
        )
        metrics = page.evaluate(
            """(t0) => {
                const t1 = performance.now();
                const all = performance.getEntriesByType('resource');
                const vir = all.filter(e => e.name.includes('/vir/'));
                const virFetchWallMs = vir.length
                    ? Math.max(...vir.map(e => e.responseEnd)) - Math.min(...vir.map(e => e.startTime))
                    : 0;
                const data = all.filter(
                    e => e.startTime >= t0 && (
                        e.name.includes('decl-snippet') ||
                        e.name.includes('html-cache') ||
                        e.name.includes('blueprint-manifest')
                    )
                );
                const dataFetchWallMs = data.length
                    ? Math.max(...data.map(e => e.responseEnd)) - Math.min(...data.map(e => e.startTime))
                    : 0;
                return {
                    coldHoverTotalMs: +(t1 - t0).toFixed(1),
                    virResourceCount: vir.length,
                    virFetchWallMs: +virFetchWallMs.toFixed(1),
                    dataResourceCount: data.length,
                    dataFetchWallMs: +dataFetchWallMs.toFixed(1),
                };
            }""",
            t0,
        )
        metrics["staticVirRequests"] = static_vir_reqs
        metrics["rttMs"] = rtt_ms
        metrics["selector"] = selector
        metrics["triggerCount"] = trigger_count
        metrics["pageErrors"] = len(errors)
        return metrics
    finally:
        context.close()


def measure_decl_snippet_warm_and_soak(
    browser: Any, page_url: str, explicit_selector: str | None, iterations: int, soak_cycles: int
) -> dict[str, Any]:
    context = browser.new_context()
    page = context.new_page()
    errors: list[str] = []
    page.on("pageerror", lambda err: errors.append(str(err)))
    try:
        page.goto(page_url)
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")
        selector, trigger_count = _resolve_hover_selector(page, explicit_selector)

        raw = page.evaluate(
            """async ({ selector, iterations, soakCycles }) => {
                const mod = await import('/-verso-data/Commands/page-ui-vir.mjs');
                await mod.ensurePageUiMounted();
                const allTriggers = Array.from(document.querySelectorAll(selector));
                if (allTriggers.length === 0) throw new Error('No triggers found for: ' + selector);

                // Deduplicate by preview key so cycles exercise distinct snippets when available.
                const byKey = new Map();
                for (const el of allTriggers) {
                    const key = el.getAttribute('data-bp-preview-key') || el.getAttribute('data-bp-preview-id') || '';
                    if (key && !byKey.has(key)) byKey.set(key, el);
                }
                const triggers = (byKey.size > 0 ? Array.from(byKey.values()) : allTriggers).slice(0, 8);

                const nextFrame = () => new Promise(r => requestAnimationFrame(() => r()));
                const waitForSettledDom = async () => {
                    const deadline = performance.now() + 10000;
                    while (performance.now() < deadline) {
                        const panel = document.querySelector('#bp-inline-preview-panel');
                        if (panel && !panel.hidden) {
                            const body = panel.querySelector('.bp_preview_panel_body');
                            const loading = body && body.querySelector('.bp_preview_message[data-bp-preview-message="loading"]');
                            if (body && !loading && (body.textContent || '').trim().length > 0) {
                                return;
                            }
                        }
                        await new Promise(r => setTimeout(r, 1));
                    }
                    throw new Error('Timed out waiting for #bp-inline-preview-panel to render');
                };
                const waitForSettledPanel = async () => {
                    await waitForSettledDom();
                    await nextFrame();
                };
                const dismissPanel = async () => {
                    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
                    const panel = document.querySelector('#bp-inline-preview-panel');
                    if (panel && !panel.hidden) {
                        mod.hidePreviewSurfacesViaVir(document);
                    }
                };

                // Prime every trigger in the pool once so warm measurements reflect steady-state rendering.
                for (const trig of triggers) {
                    trig.dispatchEvent(new MouseEvent('mouseover', { bubbles: true }));
                    await waitForSettledPanel();
                    await dismissPanel();
                }

                const hoverDom = [];
                const hovers = [];
                const hides = [];
                for (let i = 0; i < iterations; i++) {
                    const trig = triggers[i % triggers.length];
                    const t0 = performance.now();
                    trig.dispatchEvent(new MouseEvent('mouseover', { bubbles: true }));
                    await waitForSettledDom();
                    const tDom = performance.now();
                    await nextFrame();
                    const t1 = performance.now();
                    await dismissPanel();
                    const t2 = performance.now();
                    hoverDom.push(tDom - t0);
                    hovers.push(t1 - t0);
                    hides.push(t2 - t1);
                }

                await dismissPanel();
                await nextFrame();
                const domBefore = document.querySelectorAll('*').length;
                for (let i = 0; i < soakCycles; i++) {
                    const trig = triggers[i % triggers.length];
                    trig.dispatchEvent(new MouseEvent('mouseover', { bubbles: true }));
                    await waitForSettledDom();
                    await dismissPanel();
                }
                await nextFrame();
                const domAfter = document.querySelectorAll('*').length;
                const panel = document.querySelector('#bp-inline-preview-panel');
                const panelHiddenAfterSoak = !panel || panel.hidden;
                mod.disposePageUi();

                return {
                    distinctTriggers: triggers.length,
                    hoverDom,
                    hovers,
                    hides,
                    soakCycles,
                    domNodeDelta: domAfter - domBefore,
                    panelHiddenAfterSoak,
                };
            }""",
            {"selector": selector, "iterations": iterations, "soakCycles": soak_cycles},
        )
        return {
            "selector": selector,
            "triggerCount": trigger_count,
            "distinctTriggers": raw["distinctTriggers"],
            "warmHoverDomP50Ms": percentile(raw["hoverDom"], 0.50),
            "warmHoverDomP95Ms": percentile(raw["hoverDom"], 0.95),
            "warmHoverP50Ms": percentile(raw["hovers"], 0.50),
            "warmHoverP95Ms": percentile(raw["hovers"], 0.95),
            "warmHideP50Ms": percentile(raw["hides"], 0.50),
            "warmHideP95Ms": percentile(raw["hides"], 0.95),
            "soak": {
                "cycles": raw["soakCycles"],
                "domNodeDelta": raw["domNodeDelta"],
                "panelHiddenAfterSoak": raw["panelHiddenAfterSoak"],
                "pageErrors": len(errors),
            },
        }
    finally:
        context.close()


def format_delta(cur: float, prev: float, unit: str) -> str:
    diff = cur - prev
    sign = "+" if diff > 0 else ""
    return f" ({sign}{diff:.1f} {unit})"


def print_report(result: dict[str, Any], baseline: dict[str, Any] | None) -> None:
    b = result["bundle"]
    bb = baseline["bundle"] if baseline else None
    print("=== VIR PageUi Benchmark ===")
    print(
        f"Bundle: {b['memberCount']} modules"
        + (f" ({b['memberCount'] - bb['memberCount']:+d})" if bb else "")
        + f", {b['totalRawBytes'] / 1024:.1f} KB raw"
        + (format_delta(b["totalRawBytes"] / 1024, bb["totalRawBytes"] / 1024, "KB") if bb else "")
        + f", {b['totalGzipBytes'] / 1024:.1f} KB gzip"
        + (format_delta(b["totalGzipBytes"] / 1024, bb["totalGzipBytes"] / 1024, "KB") if bb else "")
        + f" ({b['compressionRatio']}x)"
    )
    c0 = result["coldLocalhost"]
    bc0 = baseline["coldLocalhost"] if baseline else None
    print(
        f"Cold mount (localhost): {c0['mountTotalMs']} ms"
        + (format_delta(c0["mountTotalMs"], bc0["mountTotalMs"], "ms") if bc0 else "")
        + f" (fetch={c0['virFetchWallMs']} ms, decode+mount={c0['decodeAndMountMs']} ms, "
        + f"static /vir/={c0['staticVirRequests']}, mount /vir/={c0['virResourceCount']})"
    )
    if "coldThrottled" in result:
        ct = result["coldThrottled"]
        bct = baseline.get("coldThrottled") if baseline else None
        print(
            f"Cold mount ({ct['rttMs']}ms RTT): {ct['mountTotalMs']} ms"
            + (format_delta(ct["mountTotalMs"], bct["mountTotalMs"], "ms") if bct else "")
            + f" (fetch={ct['virFetchWallMs']} ms, decode+mount={ct['decodeAndMountMs']} ms)"
        )
    w = result["warm"]
    bw = baseline["warm"] if baseline else None
    print(
        f"Warm interactive ({w['rowCount']} rows): "
        f"first={w['firstBuildAndOpenMs']} ms, "
        f"open p50={w['warmOpenP50Ms']} ms (p95={w['warmOpenP95Ms']} ms)"
        + (format_delta(w["warmOpenP50Ms"], bw["warmOpenP50Ms"], "ms") if bw else "")
        + f", close p50={w['warmCloseP50Ms']} ms, hover p50={w['rowHoverP50Ms']} ms"
    )
    soak = w["soak"]
    print(
        f"Soak ({soak['cycles']} open/close cycles): "
        f"domNodeDelta={soak['domNodeDelta']}, "
        f"panelsAfterDispose={soak['remainingRelationPanelsAfterDispose']}"
    )
    if "declSnippet" in result:
        ds = result["declSnippet"]
        bds = baseline.get("declSnippet") if baseline else None
        dsc0 = ds["coldLocalhost"]
        bdsc0 = bds.get("coldLocalhost") if bds else None
        print("=== VIR DeclSnippet / Inline Hover Benchmark ===")
        print(
            f"Cold hover (localhost, {dsc0['triggerCount']} triggers): {dsc0['coldHoverTotalMs']} ms"
            + (format_delta(dsc0["coldHoverTotalMs"], bdsc0["coldHoverTotalMs"], "ms") if bdsc0 else "")
            + f" (virFetch={dsc0['virFetchWallMs']} ms, dataFetch={dsc0['dataFetchWallMs']} ms, "
            + f"static /vir/={dsc0['staticVirRequests']}, mount /vir/={dsc0['virResourceCount']}, "
            + f"errors={dsc0['pageErrors']})"
        )
        if "coldThrottled" in ds:
            dsct = ds["coldThrottled"]
            bdsct = bds.get("coldThrottled") if bds else None
            print(
                f"Cold hover ({dsct['rttMs']}ms RTT): {dsct['coldHoverTotalMs']} ms"
                + (format_delta(dsct["coldHoverTotalMs"], bdsct["coldHoverTotalMs"], "ms") if bdsct else "")
                + f" (virFetch={dsct['virFetchWallMs']} ms, dataFetch={dsct['dataFetchWallMs']} ms)"
            )
        dsw = ds["warm"]
        bdsw = bds.get("warm") if bds else None
        print(
            f"Warm hover ({dsw['distinctTriggers']} distinct triggers): "
            f"dom p50={dsw['warmHoverDomP50Ms']} ms (p95={dsw['warmHoverDomP95Ms']} ms), "
            f"paint p50={dsw['warmHoverP50Ms']} ms (p95={dsw['warmHoverP95Ms']} ms)"
            + (format_delta(dsw["warmHoverDomP50Ms"], bdsw["warmHoverDomP50Ms"], "ms") if bdsw and "warmHoverDomP50Ms" in bdsw else "")
            + f", hide p50={dsw['warmHideP50Ms']} ms"
        )
        dssoak = dsw["soak"]
        print(
            f"Hover soak ({dssoak['cycles']} cycles): "
            f"domNodeDelta={dssoak['domNodeDelta']}, "
            f"hiddenAfterSoak={dssoak['panelHiddenAfterSoak']}, "
            f"errors={dssoak['pageErrors']}"
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--site-dir",
        type=Path,
        default=canonical_test_blueprint_output_dir("preview_runtime_showcase", Path(__file__))
        / "html-multi",
        help="Path to generated html-multi directory.",
    )
    parser.add_argument(
        "--page-path",
        default="Preview-Relationships/",
        help="Relative page path inside site-dir.",
    )
    parser.add_argument(
        "--chip-selector",
        default='.bp_wrapper[title="used_target"] .bp_extra_slot_used_by .bp_relation_chip',
        help="CSS selector for the relation chip exercised in warm/soak loops.",
    )
    parser.add_argument("--iterations", type=int, default=20, help="Warm timing iterations.")
    parser.add_argument("--soak", type=int, default=200, help="Open/close soak cycles.")
    parser.add_argument(
        "--rtt-ms",
        type=int,
        default=50,
        help="Additional CDP network latency (ms) for WAN cold-mount measurement (0 disables).",
    )
    parser.add_argument(
        "--decl-snippet",
        action="store_true",
        help="Also measure cold/warm inline decl-snippet hover latency and hover soak.",
    )
    parser.add_argument(
        "--hover-page-path",
        default="Blueprint-Summary/",
        help="Relative page path inside site-dir for --decl-snippet hover measurements.",
    )
    parser.add_argument(
        "--hover-selector",
        default=None,
        help="Optional CSS selector for --decl-snippet hover triggers (auto-detects by default).",
    )
    parser.add_argument(
        "--hover-iterations",
        type=int,
        default=20,
        help="Warm hover timing iterations for --decl-snippet.",
    )
    parser.add_argument(
        "--hover-soak",
        type=int,
        default=100,
        help="Hover/dismiss soak cycles for --decl-snippet.",
    )
    parser.add_argument("--json", type=Path, default=None, help="Write JSON report to this path.")
    parser.add_argument("--compare", type=Path, default=None, help="Compare against baseline JSON.")
    args = parser.parse_args()

    site_dir = args.site_dir.resolve()
    bundle = inspect_bundle(site_dir)
    with serve_site(site_dir) as base_url:
        page_url = f"{base_url}/{args.page_path.lstrip('/')}"
        with sync_playwright() as p:
            browser = p.chromium.launch()
            try:
                cold_local = measure_cold_mount(browser, page_url, rtt_ms=0)
                result: dict[str, Any] = {
                    "siteDir": str(site_dir),
                    "pagePath": args.page_path,
                    "bundle": bundle,
                    "coldLocalhost": cold_local,
                }
                if args.rtt_ms > 0:
                    result["coldThrottled"] = measure_cold_mount(browser, page_url, rtt_ms=args.rtt_ms)
                result["warm"] = measure_warm_and_soak(
                    browser, page_url, args.chip_selector, args.iterations, args.soak
                )
                if args.decl_snippet:
                    hover_url = f"{base_url}/{args.hover_page_path.lstrip('/')}"
                    ds_result: dict[str, Any] = {
                        "pagePath": args.hover_page_path,
                        "coldLocalhost": measure_decl_snippet_cold_hover(
                            browser, hover_url, args.hover_selector, rtt_ms=0
                        ),
                    }
                    if args.rtt_ms > 0:
                        ds_result["coldThrottled"] = measure_decl_snippet_cold_hover(
                            browser, hover_url, args.hover_selector, rtt_ms=args.rtt_ms
                        )
                    ds_result["warm"] = measure_decl_snippet_warm_and_soak(
                        browser, hover_url, args.hover_selector, args.hover_iterations, args.hover_soak
                    )
                    result["declSnippet"] = ds_result
            finally:
                browser.close()

    baseline = json.loads(args.compare.read_text(encoding="utf-8")) if args.compare else None
    print_report(result, baseline)
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
