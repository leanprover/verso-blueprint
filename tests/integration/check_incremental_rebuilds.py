#!/usr/bin/env python3
"""Incremental rebuild regression guard for the split Lake libraries.

Verifies on a warm workspace that:
1. Editing a page `.mjs` asset (`src/VersoBlueprint/Commands/graph.mjs`) rebuilds
   only `VersoBlueprintSiteAssets` and its direct Site consumers — zero
   `VersoBlueprintAuthoring`, `VersoBlueprintWidget`, `VersoBlueprint` facade,
   `VersoBlueprintCliSupport`, `vbp`, or user chapter modules.
2. Editing the Infoview widget host (`src/VersoBlueprint/blueprint-widget-host.mjs`)
   rebuilds only `VersoBlueprintWidget` and the `VersoBlueprint` facade — zero
   `VersoBlueprintAuthoring`, `VersoBlueprintSite`, `VersoBlueprintSiteAssets`,
   `VersoBlueprintCliSupport`, or `vbp` targets.
3. Editing inline page-only JS (`src/VersoBlueprint/PageBehavior.lean`) rebuilds
   only `VersoBlueprintSite` consumers — zero `VersoBlueprintAuthoring`,
   `VersoBlueprintWidget`, `VersoBlueprint` facade, `VersoBlueprintCliSupport`,
   `vbp`, or user chapter modules.
4. Editing an ordinary Blueprint chapter (`tests/VersoBlueprintTests/BlueprintNumbering/ChapterA.lean`)
   rebuilds only that chapter — zero library modules.
5. Adding private code to an authoring module (`src/VersoBlueprint/Realizations/Capture.lean`)
   leaves its ordinary, non-`meta` importers alone.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
import time
from pathlib import Path

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
LEAN_LOW_PRIORITY = PACKAGE_ROOT / "scripts" / "lean-low-priority"

BUILT_RE = re.compile(r"Built\s+([^\s\r]+)")
TARGETS = [
    "VersoBlueprint",
    "VersoBlueprintSite",
    "vbp",
    "VersoBlueprintTests.BlueprintNumbering.ChapterA",
]

# Modules belonging to the non-site libraries that must NEVER rebuild on page asset/JS edits.
NON_SITE_PREFIXES = (
    "VersoBlueprintAuthoring",
    "VersoBlueprintWidget",
    "VersoBlueprintCliSupport",
    "VersoBlueprintLakeWorkspace",
    "VersoBlueprint.Authoring",
    "VersoBlueprint.Widget",
    "VersoBlueprint.CliSupport",
    "VersoBlueprint.Vbp",
    "VersoBlueprint.VbpMain",
    "VersoBlueprint.LakeWorkspace",
    "VersoBlueprint.LakeLayout",
    "VersoBlueprint.PreviewManifest.Data",
    "VersoBlueprint.PreviewManifest.Index",
    "VersoBlueprintTests.BlueprintNumbering.ChapterA",
    "vbp",
)


def run_build(targets: list[str] | None = None) -> tuple[list[str], float]:
    cmd = [str(LEAN_LOW_PRIORITY), "lake", "build", *(targets or TARGETS)]
    env = dict(os.environ)
    env.setdefault("BP_LEAN_NICENESS", "0")
    t0 = time.monotonic()
    res = subprocess.run(
        cmd,
        cwd=PACKAGE_ROOT,
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    elapsed = time.monotonic() - t0
    if res.returncode != 0:
        raise SystemExit(
            f"[incremental-rebuilds] build failed (rc={res.returncode}):\n"
            f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    combined = f"{res.stdout}\n{res.stderr}"
    built = sorted(set(BUILT_RE.findall(combined)))
    return built, elapsed


def strip_facet(target: str) -> str:
    return target.split(":", 1)[0]


def probe_edit(rel_path: str, append_text: str) -> tuple[list[str], float]:
    path = PACKAGE_ROOT / rel_path
    original = path.read_bytes()
    stat = path.stat()
    try:
        path.write_bytes(original + append_text.encode("utf-8"))
        return run_build()
    finally:
        path.write_bytes(original)
        os.utime(path, ns=(stat.st_atime_ns, stat.st_mtime_ns))


def main() -> int:
    # Ensure warm baseline first.
    _, warm_s = run_build()
    print(f"[incremental-rebuilds] warm baseline ready in {warm_s:.2f}s", flush=True)

    nonce = f"{os.getpid()}-{time.time_ns()}"

    # 1. Page `.mjs` edit: isolated to VersoBlueprintSiteAssets + direct Site asset consumers.
    page_built, page_s = probe_edit(
        "src/VersoBlueprint/Commands/graph.mjs",
        f"\n// incremental-rebuild-probe {nonce}\n",
    )
    page_roots = {strip_facet(t) for t in page_built}
    page_lean_mods = sorted(
        m for m in page_roots
        if m.startswith("VersoBlueprint.") or m == "VersoBlueprint" or m.startswith("VersoBlueprintTests.")
    )
    leaked_page = [
        t for t in page_roots
        if t == "VersoBlueprint" or any(t == p or t.startswith(p + ".") for p in NON_SITE_PREFIXES)
    ]
    print(
        f"[incremental-rebuilds] page .mjs edit: {len(page_lean_mods)} Lean modules rebuilt in {page_s:.2f}s: {page_lean_mods}",
        flush=True,
    )
    if leaked_page:
        raise SystemExit(f"[incremental-rebuilds] FAIL: page .mjs edit rebuilt non-site targets: {sorted(leaked_page)}")
    if "VersoBlueprint.Site.BrowserAssets" not in page_roots:
        raise SystemExit(f"[incremental-rebuilds] FAIL: page .mjs edit did not rebuild Site.BrowserAssets: {page_built}")
    if len(page_lean_mods) > 24:
        raise SystemExit(
            f"[incremental-rebuilds] FAIL: page .mjs edit rebuilt too many Lean modules ({len(page_lean_mods)} > 24): {page_lean_mods}"
        )

    # Re-warm after restoring page asset.
    run_build()

    # 2. Widget `.mjs` edit: isolated to VersoBlueprintWidget + VersoBlueprint facade.
    widget_built, widget_s = probe_edit(
        "src/VersoBlueprint/blueprint-widget-host.mjs",
        f"\n// incremental-rebuild-probe {nonce}\n",
    )
    widget_roots = {strip_facet(t) for t in widget_built}
    widget_lean_mods = sorted(
        m for m in widget_roots
        if m.startswith("VersoBlueprint.") or m == "VersoBlueprint" or m.startswith("VersoBlueprintTests.")
    )
    allowed_widget_mods = {
        "VersoBlueprint",
        "VersoBlueprint.Widget",
        "VersoBlueprint.Widget.Codec",
        "VersoBlueprintTests.BlueprintNumbering.ChapterA",
    }
    unexpected_widget = sorted(set(widget_lean_mods) - allowed_widget_mods)
    print(
        f"[incremental-rebuilds] widget .mjs edit: {len(widget_lean_mods)} Lean modules rebuilt in {widget_s:.2f}s: {widget_lean_mods}",
        flush=True,
    )
    if unexpected_widget or "vbp" in widget_roots or "VersoBlueprintSite" in widget_roots:
        raise SystemExit(
            f"[incremental-rebuilds] FAIL: widget .mjs edit leaked outside Widget/facade: {widget_built}"
        )
    if "VersoBlueprint.Widget" not in widget_roots:
        raise SystemExit(f"[incremental-rebuilds] FAIL: widget .mjs edit did not rebuild Widget: {widget_built}")

    run_build()

    # 3. Inline `PageBehavior.lean` JS edit: isolated to VersoBlueprintSite consumers only.
    inline_built, inline_s = probe_edit(
        "src/VersoBlueprint/PageBehavior.lean",
        f"\n-- incremental-rebuild-probe {nonce}\n",
    )
    inline_roots = {strip_facet(t) for t in inline_built}
    inline_lean_mods = sorted(
        m for m in inline_roots
        if m.startswith("VersoBlueprint.") or m == "VersoBlueprint" or m.startswith("VersoBlueprintTests.")
    )
    leaked_inline = [
        t for t in inline_roots
        if t == "VersoBlueprint" or any(t == p or t.startswith(p + ".") for p in NON_SITE_PREFIXES)
    ]
    print(
        f"[incremental-rebuilds] PageBehavior.lean edit: {len(inline_lean_mods)} Lean modules rebuilt in {inline_s:.2f}s: {inline_lean_mods}",
        flush=True,
    )
    if leaked_inline:
        raise SystemExit(
            f"[incremental-rebuilds] FAIL: PageBehavior.lean edit rebuilt non-site targets: {sorted(leaked_inline)}"
        )
    if "VersoBlueprint.PageBehavior" not in inline_roots:
        raise SystemExit(
            f"[incremental-rebuilds] FAIL: PageBehavior.lean edit did not rebuild PageBehavior: {inline_built}"
        )

    run_build()

    # 4. Ordinary chapter edit: rebuilds ONLY that chapter.
    chap_built, chap_s = probe_edit(
        "tests/VersoBlueprintTests/BlueprintNumbering/ChapterA.lean",
        f"\n-- incremental-rebuild-probe {nonce}\n",
    )
    chap_roots = {strip_facet(t) for t in chap_built}
    chap_lean_mods = sorted(
        m for m in chap_roots
        if m.startswith("VersoBlueprint.") or m == "VersoBlueprint" or m.startswith("VersoBlueprintTests.")
    )
    print(
        f"[incremental-rebuilds] ChapterA.lean edit: {len(chap_lean_mods)} Lean modules rebuilt in {chap_s:.2f}s: {chap_lean_mods}",
        flush=True,
    )
    if chap_lean_mods != ["VersoBlueprintTests.BlueprintNumbering.ChapterA"]:
        raise SystemExit(
            f"[incremental-rebuilds] FAIL: ChapterA edit rebuilt unexpected modules: {chap_lean_mods}"
        )

    run_build()

    # 5. Private code in an authoring module: native code must not invalidate ordinary importers.
    body_built, body_s = probe_edit(
        "src/VersoBlueprint/Realizations/Capture.lean",
        f"\nprivate def incrementalRebuildProbe : String := \"{nonce}\"\n",
    )
    body_roots = {strip_facet(t) for t in body_built}
    body_lean_mods = sorted(
        m for m in body_roots
        if m.startswith("VersoBlueprint.") or m == "VersoBlueprint" or m.startswith("VersoBlueprintTests.")
    )
    print(
        f"[incremental-rebuilds] Capture.lean body edit: {len(body_lean_mods)} Lean modules rebuilt in {body_s:.2f}s: {body_lean_mods}",
        flush=True,
    )
    ordinary_importers = {
        "VersoBlueprint.Realizations.Snapshot",
        "VersoBlueprint.Graph",
        "VersoBlueprint.TraversalIndex",
    }
    leaked_body = sorted(ordinary_importers & body_roots)
    if leaked_body:
        raise SystemExit(f"[incremental-rebuilds] FAIL: private code rebuilt ordinary importers: {leaked_body}")
    if "VersoBlueprint.Realizations.Capture" not in body_roots:
        raise SystemExit(f"[incremental-rebuilds] FAIL: Capture.lean edit did not rebuild Capture: {body_built}")

    # Restore clean warm build.
    run_build()
    print("[incremental-rebuilds] ALL 5 INCREMENTAL REBUILD GUARDS PASSED.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
