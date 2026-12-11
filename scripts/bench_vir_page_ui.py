#!/usr/bin/env python3
"""Focused browser runtime benchmark for the Lean VIR Page UI (`VersoBlueprintVir.PageUi`).

Measures the VIR-2a browser surface against a generated Blueprint site (defaulting to
`preview_runtime_showcase/html-multi`):
  - `.irpkg` closure (module count, raw bytes, gzip bytes, top modules)
  - Option A static-load laziness (`/vir/` request count on page load)
  - Cold `ensurePageUiMounted()` breakdown (localhost and optional CDP `--rtt-ms`)
  - Warm interactive p50/p95 latencies (first build+open, reopen, close, row hover)
  - Repeated open/close soak check (DOM node count delta + `disposePageUi()` teardown)

Run via the browser test virtualenv:
  uv run --project tests/browser python scripts/bench_vir_page_ui.py --site-dir <html-multi>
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
                return {
                    mountTotalMs: +(t1 - t0).toFixed(1),
                    virResourceCount: res.length,
                    virFetchWallMs: +fetchWallMs.toFixed(1),
                    decodeAndMountMs: +Math.max(0, (t1 - t0) - fetchWallMs).toFixed(1),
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
