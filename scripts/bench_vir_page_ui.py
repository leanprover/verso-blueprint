#!/usr/bin/env python3
"""Focused browser runtime benchmark for the Lean VIR Page UI (`VersoBlueprintVir.PageUi`).

Measures the browser runtime against a generated Blueprint site (defaulting to
`preview_runtime_showcase/html-multi`):
  - `.irpkg` closure (module count, raw bytes, gzip bytes, top modules)
  - Static-load laziness (`/vir/` request count on page load)
  - Cold `blueprintPageRuntime.mountPageUi()` breakdown + `/vir/` resource waterfall (localhost and optional CDP `--rtt-ms`)
  - Warm interactive p50/p95 latencies (first build+open, reopen, close, row hover)
  - Repeated open/close soak check (DOM node count delta + `disposePageUi()` teardown)
  - Optional `--decl-snippet` mode: manifest-filtered cold/warm Cast decl-snippet hover latency (DOM settled + animation frame) and hover soak

Run via the browser test virtualenv:
  uv run --project tests/browser --frozen --extra test python scripts/bench_vir_page_ui.py --site-dir <html-multi> --decl-snippet
"""

from __future__ import annotations

import argparse
from collections import Counter
from dataclasses import dataclass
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
                const { blueprintPageRuntime } = await import('/-verso-data/blueprint-page-runtime.mjs');
                const t0 = performance.now();
                await blueprintPageRuntime.mountPageUi();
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
                const { blueprintPageRuntime } = await import('/-verso-data/blueprint-page-runtime.mjs');
                const { disposePageUi } = await import('/-verso-data/Commands/page-ui-vir.mjs');
                await blueprintPageRuntime.mountPageUi();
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
                disposePageUi();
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

# Matches the declaration snippet store's bounded LRU (`maxEntries: 8`) so warm cycles stay cached.
MAX_WARM_SNIPPET_POOL = 8

SNIPPET_CHUNK_URL_RE = re.compile(r"/snippets/([^/?#]+\.json)(?:[?#]|$)")


@dataclass(frozen=True)
class DeclSnippetTarget:
    preview_key: str
    target_kind: str
    expected_decls: tuple[str, ...]
    expected_chunks: tuple[str, ...]
    dom_index: int = 0


@dataclass(frozen=True)
class DeclSnippetSelectionPlan:
    selector: str
    total_matches: int
    eligible_match_count: int
    targets: tuple[DeclSnippetTarget, ...]
    skipped_counts: dict[str, int]


def extract_snippet_chunk_name(url: str) -> str | None:
    match = SNIPPET_CHUNK_URL_RE.search(url)
    return match.group(1) if match else None


def is_snippet_chunk_url(url: str) -> bool:
    return extract_snippet_chunk_name(url) is not None


def is_manifest_url(url: str) -> bool:
    return "blueprint-manifest.json" in url


def is_html_cache_url(url: str) -> bool:
    return "blueprint-html-cache.json" in url


def is_react_host_url(url: str) -> bool:
    return "blueprint-react-host.mjs" in url


def is_vir_url(url: str) -> bool:
    return "/vir/" in url


def load_manifest_previews(site_dir: Path) -> dict[str, dict[str, Any]]:
    manifest_path = site_dir / "-verso-data" / "blueprint-manifest.json"
    if not manifest_path.is_file():
        raise RuntimeError(f"Blueprint manifest not found: {manifest_path}")
    try:
        payload = json.loads(manifest_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"Invalid JSON in {manifest_path}: {exc}") from exc
    previews = payload.get("previews") if isinstance(payload, dict) else None
    if not isinstance(previews, list):
        raise RuntimeError(f"Manifest {manifest_path} is missing a 'previews' list")
    indexed: dict[str, dict[str, Any]] = {}
    for entry in previews:
        if isinstance(entry, dict):
            key = entry.get("key")
            if isinstance(key, str) and key:
                indexed[key] = entry
    return indexed


def classify_manifest_snippet_entry(
    preview_key: str, previews: dict[str, dict[str, Any]], dom_index: int = 0
) -> tuple[DeclSnippetTarget | None, str | None]:
    if not preview_key:
        return None, "missing-preview-key"
    entry = previews.get(preview_key)
    if entry is None:
        return None, "missing-manifest-entry"
    target_kind = str(entry.get("targetKind") or "unknown")
    items = entry.get("declPopupItems")
    if entry.get("codeOnlyPreview"):
        items = []
        overrides = dict(entry.get("panelOverrides", []))
        for key in entry["leanCodePreviewKeys"]:
            rows = previews.get(key, {}).get("declPopupItems", [])
            if len(rows) != 1:
                return None, f"{target_kind}/no-decl-popup-items"
            items.append(overrides.get(key, rows[0]))
    if not isinstance(items, list) or len(items) == 0:
        return None, f"{target_kind}/no-decl-popup-items"

    expected_decls: list[str] = []
    expected_chunks: list[str] = []
    non_snippet_kinds: list[str] = []
    for row in items:
        if not isinstance(row, dict):
            return None, f"{target_kind}/malformed-popup-row"
        kind = row.get("kind")
        if kind != "snippet":
            non_snippet_kinds.append(str(kind))
            continue
        fields = row.get("fields")
        locator = fields.get("locator") if isinstance(fields, dict) else None
        chunk_name = locator.get("chunkName") if isinstance(locator, dict) else None
        record_key = locator.get("recordKey") if isinstance(locator, dict) else None
        if not (isinstance(chunk_name, str) and chunk_name and isinstance(record_key, str) and record_key):
            return None, f"{target_kind}/invalid-snippet-locator"
        expected_decls.append(record_key)
        if chunk_name not in expected_chunks:
            expected_chunks.append(chunk_name)

    if non_snippet_kinds:
        kinds_label = ",".join(sorted(set(non_snippet_kinds)))
        return None, f"{target_kind}/non-snippet-rows({kinds_label})"

    return (
        DeclSnippetTarget(
            preview_key=preview_key,
            target_kind=target_kind,
            expected_decls=tuple(expected_decls),
            expected_chunks=tuple(expected_chunks),
            dom_index=dom_index,
        ),
        None,
    )


def select_decl_snippet_targets(
    selector: str,
    dom_matches: list[dict[str, Any]],
    previews: dict[str, dict[str, Any]],
    *,
    explicit: bool,
) -> DeclSnippetSelectionPlan:
    if explicit and not dom_matches:
        raise RuntimeError(f"Explicit --hover-selector matched 0 elements: {selector!r}")

    skipped_counts: Counter[str] = Counter()
    rejected_samples: list[tuple[str, str]] = []
    eligible_match_count = 0
    # Preserve document order while preferring a visible DOM element per distinct key.
    chosen_by_key: dict[str, tuple[DeclSnippetTarget, bool]] = {}

    for fallback_idx, match in enumerate(dom_matches):
        dom_idx = int(match.get("domIndex", fallback_idx))
        preview_key = str(match.get("previewKey") or "").strip()
        visible = bool(match.get("visible", True))
        if match.get("isInlineTrigger", True):
            target, reason = classify_manifest_snippet_entry(preview_key, previews, dom_index=dom_idx)
        else:
            target, reason = None, "not-inline-preview-trigger"
        if target is None:
            reason_label = reason or "ineligible"
            skipped_counts[reason_label] += 1
            if len(rejected_samples) < 5:
                rejected_samples.append((preview_key or "<empty>", reason_label))
            continue
        eligible_match_count += 1
        existing = chosen_by_key.get(preview_key)
        if existing is None or (not existing[1] and visible):
            chosen_by_key[preview_key] = (target, visible)

    if explicit and skipped_counts:
        sample_text = ", ".join(f"{k} ({r})" for k, r in rejected_samples)
        raise RuntimeError(
            f"Explicit --hover-selector {selector!r} matched non-snippet or diagnostic target(s): "
            f"{sample_text} (skipped={dict(skipped_counts)}). "
            "--decl-snippet requires targets whose manifest declPopupItems contain only 'snippet' rows."
        )

    visible_targets = [target for target, vis in chosen_by_key.values() if vis]
    hidden_targets = [target for target, vis in chosen_by_key.values() if not vis]
    targets = tuple(visible_targets + hidden_targets)
    return DeclSnippetSelectionPlan(
        selector=selector,
        total_matches=len(dom_matches),
        eligible_match_count=eligible_match_count,
        targets=targets,
        skipped_counts=dict(skipped_counts),
    )


def discover_decl_snippet_plan(
    browser: Any,
    page_url: str,
    previews: dict[str, dict[str, Any]],
    explicit_selector: str | None,
) -> DeclSnippetSelectionPlan:
    """Resolve eligible decl-snippet hover targets in an isolated discovery context
    so discovery cannot load resources in the measured browser contexts."""
    context = browser.new_context()
    page = context.new_page()
    try:
        page.goto(page_url)
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")

        candidates = [explicit_selector] if explicit_selector else DEFAULT_HOVER_SELECTORS
        diagnostics: list[str] = []
        for sel in candidates:
            dom_matches = page.evaluate(
                """(selector) => Array.from(document.querySelectorAll(selector)).map((el, idx) => {
                    const rect = el.getBoundingClientRect();
                    return {
                        domIndex: idx,
                        previewKey: (el.getAttribute('data-bp-preview-key') || '').trim(),
                        visible: rect.width > 0 && rect.height > 0,
                        isInlineTrigger: Boolean(el.closest('.bp_inline_preview_ref[data-bp-preview-id]')),
                    };
                })""",
                sel,
            )
            plan = select_decl_snippet_targets(
                sel, dom_matches, previews, explicit=explicit_selector is not None
            )
            if plan.targets:
                return plan
            diagnostics.append(
                f"{sel!r} (matches={plan.total_matches}, skipped={plan.skipped_counts})"
            )

        raise RuntimeError(
            "No eligible Cast decl-snippet hover triggers found on "
            f"{page_url}; checked: {'; '.join(diagnostics)}"
        )
    finally:
        context.close()


def _url_basename(url: str) -> str:
    return url.split("?", 1)[0].split("#", 1)[0].rsplit("/", 1)[-1]


def summarize_cold_hover_resources(
    resource_entries: list[dict[str, Any]],
    t0: float,
    hover_requests: list[str],
    pre_hover_requests: list[str],
) -> dict[str, Any]:
    def span(entries: list[dict[str, Any]]) -> float:
        if not entries:
            return 0.0
        return round(max(e["responseEnd"] for e in entries) - min(e["startTime"] for e in entries), 1)

    # Count actual requests independently of the browser's resource timing buffer.
    after = [e for e in resource_entries if e["startTime"] >= t0]
    vir = [e for e in after if is_vir_url(e["name"])]
    snippets = [e for e in after if is_snippet_chunk_url(e["name"])]
    data = snippets + [e for e in after if is_manifest_url(e["name"]) or is_html_cache_url(e["name"])]
    html = [_url_basename(u) for u in pre_hover_requests + hover_requests if is_html_cache_url(u)]
    return {
        "virResourceCount": len(vir),
        "virFetchWallMs": span(vir),
        "dataResourceCount": len(data),
        "dataFetchWallMs": span(data),
        "snippetResourceCount": len(snippets),
        "snippetFetchWallMs": span(snippets),
        "snippetRequests": [_url_basename(u) for u in hover_requests if is_snippet_chunk_url(u)],
        "snippetResources": [
            {
                "name": _url_basename(e["name"]),
                "startMs": round(e["startTime"] - t0, 1),
                "endMs": round(e["responseEnd"] - t0, 1),
                "durationMs": round(e["duration"], 1),
                "decodedBodySize": e["decodedBodySize"],
            }
            for e in snippets
        ],
        "reactHostResourceCount": sum(is_react_host_url(e["name"]) for e in after),
        "reactHostRequests": [_url_basename(u) for u in hover_requests if is_react_host_url(u)],
        "htmlCacheRequestCount": len(html),
        "htmlCacheRequests": html,
        "staticVirRequests": sum(map(is_vir_url, pre_hover_requests)),
        "staticSnippetRequests": sum(map(is_snippet_chunk_url, pre_hover_requests)),
        "staticReactHostRequests": sum(map(is_react_host_url, pre_hover_requests)),
    }


def validate_rendered_decl_snippet_sample(
    target: DeclSnippetTarget,
    observation: dict[str, Any],
    *,
    phase: str,
    html_cache_requests: list[str] | None = None,
    page_errors: list[str] | None = None,
) -> None:
    if page_errors:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: page error(s) during decl-snippet hover: {page_errors}"
        )
    if html_cache_requests:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: unexpected HTML-cache fallback request(s): {html_cache_requests}"
        )
    if not observation.get("panelOpen") or observation.get("loading"):
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: preview panel did not settle open ({observation})"
        )
    diagnostics = list(observation.get("diagnosticClasses") or [])
    if diagnostics:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: diagnostic/error markup rendered instead of snippet: {diagnostics}"
        )
    rendered_decls = list(observation.get("renderedDecls") or [])
    expected_decls = list(target.expected_decls)
    if rendered_decls != expected_decls:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: rendered declarations {rendered_decls!r} "
            f"did not match expected {expected_decls!r}"
        )
    cast_tokens = int(observation.get("castTokenCount") or 0)
    per_decl_tokens = [int(n) for n in (observation.get("tokenCountsByDecl") or [])]
    if cast_tokens <= 0 or len(per_decl_tokens) != len(expected_decls) or any(n <= 0 for n in per_decl_tokens):
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: expected VersoCast highlighted tokens in every rendered "
            f"declaration (total={cast_tokens}, perDecl={per_decl_tokens}); "
            "likely static HTML fallback instead of VersoCast React render"
        )


def validate_cold_hover_resources(
    target: DeclSnippetTarget,
    resource_summary: dict[str, Any],
    *,
    phase: str,
) -> None:
    if resource_summary["staticVirRequests"] != 0:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: static page load fired "
            f"{resource_summary['staticVirRequests']} /vir/ request(s) before hover"
        )
    if resource_summary["staticSnippetRequests"] != 0:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: static page load fired "
            f"{resource_summary['staticSnippetRequests']} /snippets/ request(s) before hover"
        )
    if resource_summary["staticReactHostRequests"] != 0:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: static page load fired "
            f"{resource_summary['staticReactHostRequests']} React host request(s) before hover"
        )
    if resource_summary["htmlCacheRequestCount"] != 0:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: cold decl-snippet hover fell back to HTML cache "
            f"({resource_summary['htmlCacheRequests']})"
        )
    seen_chunks = set(resource_summary["snippetRequests"])
    missing_chunks = [c for c in target.expected_chunks if c not in seen_chunks]
    if missing_chunks or resource_summary["snippetResourceCount"] < len(target.expected_chunks):
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: expected /snippets/*.json resource(s) "
            f"{list(target.expected_chunks)!r}, observed timing count="
            f"{resource_summary['snippetResourceCount']}, requests={resource_summary['snippetRequests']!r}"
        )
    if resource_summary["reactHostResourceCount"] < 1:
        raise RuntimeError(
            f"[{phase}] {target.preview_key}: cold decl-snippet hover did not load blueprint-react-host.mjs"
        )


def select_warm_snippet_pool(
    targets: list[DeclSnippetTarget] | tuple[DeclSnippetTarget, ...],
    *,
    max_targets: int = MAX_WARM_SNIPPET_POOL,
    max_chunks: int = MAX_WARM_SNIPPET_POOL,
) -> list[DeclSnippetTarget]:
    """Select a bounded warm/soak pool whose distinct snippet chunks fit within
    the runtime LRU cache (`maxEntries: 8`) so warm cycles do not trigger cold evictions."""
    pool: list[DeclSnippetTarget] = []
    seen_chunks: set[str] = set()
    for target in targets:
        if len(pool) >= max_targets:
            break
        merged = seen_chunks | set(target.expected_chunks)
        if len(merged) > max_chunks:
            if not pool:
                raise RuntimeError(
                    f"Target {target.preview_key!r} requires {len(target.expected_chunks)} distinct "
                    f"snippet chunks, exceeding warm LRU budget of {max_chunks} chunks."
                )
            continue
        pool.append(target)
        seen_chunks = merged
    return pool


def find_cold_requests_in_warm_loop(urls: list[str]) -> list[str]:
    return [
        u
        for u in urls
        if is_vir_url(u)
        or is_react_host_url(u)
        or is_manifest_url(u)
        or is_html_cache_url(u)
        or is_snippet_chunk_url(u)
    ]


def validate_warm_loop_no_cold_requests(urls: list[str], *, phase: str = "warm") -> None:
    leaked = find_cold_requests_in_warm_loop(urls)
    if leaked:
        raise RuntimeError(
            f"[{phase}] Hover loop triggered cold network request(s) (cold cycle mixed into {phase} metrics): "
            f"{[_url_basename(u) for u in leaked]}"
        )


_INSPECT_PANEL_JS = """() => {
    const body = document.querySelector('#bp-inline-preview-panel:not([hidden]) .bp_preview_panel_body');
    if (!body) return { panelOpen: false };
    const loading = Boolean(body.querySelector('[data-bp-preview-message="loading"]'));
    const declEls = Array.from(body.querySelectorAll('.declaration.decl[data-decl]'));
    const renderedDecls = declEls.map(el => el.getAttribute('data-decl') || '');
    const tokenCountsByDecl = declEls.map(el => el.querySelectorAll('[data-verso-token="true"]').length);
    const castTokenCount = tokenCountsByDecl.reduce((total, count) => total + count, 0);
    const diagnosticSelectors = [
        '.bp_external_decl_missing',
        '.bp_external_decl_error',
        '.bp_external_decl_render_error',
        '.bp_preview_message[data-bp-preview-message="error"]',
    ];
    const diagnosticClasses = diagnosticSelectors.filter(sel => Boolean(body.querySelector(sel)));
    return {
        panelOpen: true,
        loading,
        renderedDecls,
        tokenCountsByDecl,
        castTokenCount,
        diagnosticClasses,
    };
}"""


def measure_decl_snippet_cold_hover(
    browser: Any, page_url: str, plan: DeclSnippetSelectionPlan, rtt_ms: int
) -> dict[str, Any]:
    cold_target = plan.targets[0]
    context = browser.new_context()
    page = context.new_page()
    errors: list[str] = []
    pre_hover_requests: list[str] = []
    hover_requests: list[str] = []
    hover_started = False

    def on_request(req: Any) -> None:
        if hover_started:
            hover_requests.append(req.url)
        else:
            pre_hover_requests.append(req.url)

    page.on("pageerror", lambda err: errors.append(str(err)))
    page.on("request", on_request)
    try:
        page.goto(page_url)
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")
        page.wait_for_timeout(150)

        trigger = page.locator(plan.selector).nth(cold_target.dom_index)
        actual_key = (trigger.get_attribute("data-bp-preview-key") or "").strip()
        if actual_key != cold_target.preview_key:
            raise RuntimeError(
                f"Resolved cold trigger at index {cold_target.dom_index} had key {actual_key!r}, "
                f"expected {cold_target.preview_key!r}"
            )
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
        hover_started = True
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
        raw = page.evaluate(
            f"""() => {{
                const t1 = performance.now();
                const inspect = {_INSPECT_PANEL_JS};
                const resources = performance.getEntriesByType('resource').map(e => ({{
                    name: e.name,
                    startTime: e.startTime,
                    responseEnd: e.responseEnd,
                    duration: e.duration,
                    decodedBodySize: e.decodedBodySize,
                }}));
                return {{ t1, observation: inspect(), resources }};
            }}"""
        )
        phase = f"cold-hover(rtt={rtt_ms}ms)"
        resource_summary = summarize_cold_hover_resources(
            raw["resources"], float(t0), hover_requests, pre_hover_requests
        )
        validate_rendered_decl_snippet_sample(
            cold_target,
            raw["observation"],
            phase=phase,
            html_cache_requests=resource_summary["htmlCacheRequests"],
            page_errors=errors,
        )
        validate_cold_hover_resources(cold_target, resource_summary, phase=phase)

        metrics: dict[str, Any] = {
            "coldHoverTotalMs": round(float(raw["t1"]) - float(t0), 1),
            **resource_summary,
            "rttMs": rtt_ms,
            "selector": plan.selector,
            "triggerCount": plan.total_matches,
            "eligibleTriggerCount": plan.eligible_match_count,
            "distinctEligibleKeys": len(plan.targets),
            "targetKey": cold_target.preview_key,
            "targetKind": cold_target.target_kind,
            "expectedDecls": list(cold_target.expected_decls),
            "renderedDecls": raw["observation"]["renderedDecls"],
            "expectedChunks": list(cold_target.expected_chunks),
            "castTokenCount": raw["observation"]["castTokenCount"],
            "pageErrors": len(errors),
        }
        return metrics
    finally:
        context.close()


def measure_decl_snippet_warm_and_soak(
    browser: Any,
    page_url: str,
    plan: DeclSnippetSelectionPlan,
    iterations: int,
    soak_cycles: int,
) -> dict[str, Any]:
    pool_targets = select_warm_snippet_pool(plan.targets)
    context = browser.new_context()
    page = context.new_page()
    errors: list[str] = []
    requests: list[str] = []
    page.on("pageerror", lambda err: errors.append(str(err)))
    page.on("request", lambda req: requests.append(req.url))
    try:
        page.goto(page_url)
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        page.locator("details").evaluate_all("els => els.forEach(el => { el.open = true; })")
        # Keep the loop in the browser so Playwright latency stays outside the measurements.
        run = page.evaluate_handle(
            """async ({selector, pool}) => {
                const { blueprintPageRuntime } = await import('/-verso-data/blueprint-page-runtime.mjs');
                const { disposePageUi } = await import('/-verso-data/Commands/page-ui-vir.mjs');
                await blueprintPageRuntime.mountPageUi();
                const matches = document.querySelectorAll(selector);
                const triggers = pool.map(([index, key]) => {
                    const el = matches[index];
                    if (el?.dataset.bpPreviewKey !== key) throw new Error('Expected trigger ' + key);
                    return el;
                });
                const inspect = """ + _INSPECT_PANEL_JS + """;
                const frame = () => new Promise(resolve => requestAnimationFrame(resolve));
                const waitForBody = async () => {
                    const deadline = performance.now() + 10000;
                    while (performance.now() < deadline) {
                        const body = document.querySelector('#bp-inline-preview-panel:not([hidden]) .bp_preview_panel_body');
                        if (body?.textContent.trim() && !body.querySelector('[data-bp-preview-message="loading"]')) return;
                        await new Promise(resolve => setTimeout(resolve, 1));
                    }
                    throw new Error('Timed out waiting for declaration preview');
                };
                return async ({count, soak}) => {
                    await frame();
                    const before = document.querySelectorAll('*').length;
                    const observations = [], hoverDom = [], hovers = [], hides = [];
                    for (let i = 0; i < count; ++i) {
                        const trigger = triggers[i % triggers.length];
                        const start = performance.now();
                        trigger.dispatchEvent(new MouseEvent('mouseover', { bubbles: true }));
                        await waitForBody();
                        hoverDom.push(performance.now() - start);
                        if (!soak) await frame();
                        hovers.push(performance.now() - start);
                        observations.push(inspect());
                        const hideStart = performance.now();
                        document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
                        if (document.querySelector('#bp-inline-preview-panel:not([hidden])')) {
                            throw new Error('Escape failed to dismiss the declaration popup');
                        }
                        hides.push(performance.now() - hideStart);
                    }
                    await frame();
                    const domNodeDelta = document.querySelectorAll('*').length - before;
                    const panelHiddenAfterSoak = !document.querySelector('#bp-inline-preview-panel:not([hidden])');
                    if (soak) disposePageUi();
                    return { observations, hoverDom, hovers, hides, domNodeDelta, panelHiddenAfterSoak };
                };
            }""",
            {"selector": plan.selector, "pool": [(t.dom_index, t.preview_key) for t in pool_targets]},
        )

        def run_phase(phase: str, count: int) -> dict[str, Any]:
            raw = run.evaluate("(run, args) => run(args)", {"count": count, "soak": phase == "soak"})
            if phase != "prime":
                validate_warm_loop_no_cold_requests(requests, phase=phase)
            fallback = [u for u in requests if is_html_cache_url(u)]
            for index, obs in enumerate(raw["observations"]):
                validate_rendered_decl_snippet_sample(
                    pool_targets[index % len(pool_targets)], obs, phase=phase,
                    html_cache_requests=fallback, page_errors=errors,
                )
            return raw

        # Mount React and load every chunk in the bounded pool before starting the timer.
        run_phase("prime", len(pool_targets))
        prime_snippet_requests = [_url_basename(u) for u in requests if is_snippet_chunk_url(u)]
        requests.clear()
        warm_raw = run_phase("warm", iterations)
        warm_network_count = len(find_cold_requests_in_warm_loop(requests))
        requests.clear()
        soak_raw = run_phase("soak", soak_cycles)
        if not soak_raw["panelHiddenAfterSoak"]:
            raise RuntimeError("[soak] declaration preview remained visible after dismissal")

        return {
            "selector": plan.selector,
            "triggerCount": plan.total_matches,
            "eligibleTriggerCount": plan.eligible_match_count,
            "distinctTriggers": len(pool_targets),
            "targetKeys": [t.preview_key for t in pool_targets],
            "primeSnippetRequests": prime_snippet_requests,
            "warmNetworkRequests": warm_network_count,
            "warmHoverDomP50Ms": percentile(warm_raw["hoverDom"], 0.50),
            "warmHoverDomP95Ms": percentile(warm_raw["hoverDom"], 0.95),
            "warmHoverP50Ms": percentile(warm_raw["hovers"], 0.50),
            "warmHoverP95Ms": percentile(warm_raw["hovers"], 0.95),
            "warmHideP50Ms": percentile(warm_raw["hides"], 0.50),
            "warmHideP95Ms": percentile(warm_raw["hides"], 0.95),
            "soak": {
                "cycles": soak_cycles,
                "domNodeDelta": soak_raw["domNodeDelta"],
                "panelHiddenAfterSoak": soak_raw["panelHiddenAfterSoak"],
                "soakNetworkRequests": len(find_cold_requests_in_warm_loop(requests)),
                "htmlCacheRequests": sum(map(is_html_cache_url, requests)),
                "pageErrors": len(errors),
            },
        }
    finally:
        context.close()


def format_delta(cur: float, prev: float, unit: str) -> str:
    diff = cur - prev
    sign = "+" if diff > 0 else ""
    return f" ({sign}{diff:.1f} {unit})"


def same_hover_targets(current: dict[str, Any], baseline: dict[str, Any]) -> bool:
    """Older reports can time an HTML fallback and lack verified declaration identities."""
    cold = current["coldLocalhost"]
    previous = baseline.get("coldLocalhost", {})
    return (
        baseline.get("pagePath") == current["pagePath"]
        and previous.get("targetKey") == cold["targetKey"]
        and previous.get("renderedDecls") == cold["renderedDecls"]
        and baseline.get("warm", {}).get("targetKeys") == current["warm"]["targetKeys"]
    )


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
        print("=== VIR DeclSnippet Hover Benchmark ===")
        if bds and not same_hover_targets(ds, bds):
            print("Skipping hover deltas because the baseline lacks matching verified targets.")
            bds = None
        dsc0 = ds["coldLocalhost"]
        bdsc0 = bds.get("coldLocalhost") if bds else None
        print(
            f"Cold hover (localhost, target={dsc0['targetKey']}, "
            f"decls={len(dsc0['renderedDecls'])}, castTokens={dsc0['castTokenCount']}, "
            f"eligible={dsc0['eligibleTriggerCount']}/{dsc0['triggerCount']}): "
            f"{dsc0['coldHoverTotalMs']} ms"
            + (format_delta(dsc0["coldHoverTotalMs"], bdsc0["coldHoverTotalMs"], "ms") if bdsc0 else "")
            + f" (virFetch={dsc0['virFetchWallMs']} ms, dataFetch={dsc0['dataFetchWallMs']} ms, "
            + f"snippets={dsc0['snippetResourceCount']} {dsc0['snippetRequests']}, "
            + f"reactHost={dsc0['reactHostResourceCount']}, htmlCache={dsc0['htmlCacheRequestCount']}, "
            + f"static /vir/={dsc0['staticVirRequests']}, errors={dsc0['pageErrors']})"
        )
        if "coldThrottled" in ds:
            dsct = ds["coldThrottled"]
            bdsct = bds.get("coldThrottled") if bds else None
            if bdsct and bdsct.get("rttMs") != dsct["rttMs"]:
                bdsct = None
            print(
                f"Cold hover ({dsct['rttMs']}ms RTT): {dsct['coldHoverTotalMs']} ms"
                + (format_delta(dsct["coldHoverTotalMs"], bdsct["coldHoverTotalMs"], "ms") if bdsct else "")
                + f" (virFetch={dsct['virFetchWallMs']} ms, dataFetch={dsct['dataFetchWallMs']} ms, "
                + f"snippets={dsct['snippetResourceCount']})"
            )
        dsw = ds["warm"]
        bdsw = bds.get("warm") if bds else None
        print(
            f"Warm hover ({dsw['distinctTriggers']} distinct snippet targets, "
            f"warmNetReqs={dsw['warmNetworkRequests']}): "
            f"dom p50={dsw['warmHoverDomP50Ms']} ms (p95={dsw['warmHoverDomP95Ms']} ms)"
            + (format_delta(dsw["warmHoverDomP50Ms"], bdsw["warmHoverDomP50Ms"], "ms") if bdsw and "warmHoverDomP50Ms" in bdsw else "")
            + f", frame p50={dsw['warmHoverP50Ms']} ms (p95={dsw['warmHoverP95Ms']} ms)"
            + f", hide p50={dsw['warmHideP50Ms']} ms"
        )
        dssoak = dsw["soak"]
        print(
            f"Hover soak ({dssoak['cycles']} cycles): "
            f"domNodeDelta={dssoak['domNodeDelta']}, "
            f"hiddenAfterSoak={dssoak['panelHiddenAfterSoak']}, "
            f"htmlCache={dssoak['htmlCacheRequests']}, "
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

    from conftest import serve_site
    from playwright.sync_api import sync_playwright

    site_dir = args.site_dir.resolve()
    bundle = inspect_bundle(site_dir)
    manifest_previews = load_manifest_previews(site_dir) if args.decl_snippet else None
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
                    assert manifest_previews is not None
                    hover_url = f"{base_url}/{args.hover_page_path.lstrip('/')}"
                    plan = discover_decl_snippet_plan(
                        browser, hover_url, manifest_previews, args.hover_selector
                    )
                    ds_result: dict[str, Any] = {
                        "pagePath": args.hover_page_path,
                        "selection": {
                            "selector": plan.selector,
                            "totalMatches": plan.total_matches,
                            "eligibleMatchCount": plan.eligible_match_count,
                            "distinctEligibleKeys": len(plan.targets),
                            "skippedCounts": plan.skipped_counts,
                        },
                        "coldLocalhost": measure_decl_snippet_cold_hover(
                            browser, hover_url, plan, rtt_ms=0
                        ),
                    }
                    if args.rtt_ms > 0:
                        ds_result["coldThrottled"] = measure_decl_snippet_cold_hover(
                            browser, hover_url, plan, rtt_ms=args.rtt_ms
                        )
                    ds_result["warm"] = measure_decl_snippet_warm_and_soak(
                        browser, hover_url, plan, args.hover_iterations, args.hover_soak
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
