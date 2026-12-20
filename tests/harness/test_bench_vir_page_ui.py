"""Regression cases for the declaration hover benchmark without a browser dependency."""
from __future__ import annotations

import json
from pathlib import Path
import tempfile
import unittest

from scripts import bench_vir_page_ui as bench


def snippet(name: str, chunk: str = "decls-0-abc.json") -> dict:
    locator = {"chunkName": chunk, "recordKey": name, "revision": "abc"}
    return {"kind": "snippet", "fields": {"locator": locator}}


def previews() -> dict:
    return {
        "inline": {"targetKind": "inlineLeanCode", "declPopupItems": []},
        "missing": {"targetKind": "leanDecl", "declPopupItems": [{"kind": "missing"}]},
        "mixed": {"targetKind": "block", "codeOnlyPreview": True,
                  "leanCodePreviewKeys": ["single", "second"],
                  "panelOverrides": [["second", {"kind": "renderError"}]]},
        "single": {"targetKind": "leanDecl", "declPopupItems": [snippet("A")]},
        "second": {"targetKind": "leanDecl", "declPopupItems": [snippet("B")]},
        "pair": {"targetKind": "block", "codeOnlyPreview": True,
                 "leanCodePreviewKeys": ["single", "second"]},
    }


class TestDeclSnippetBenchmark(unittest.TestCase):
    def test_compare_requires_matching_verified_targets(self):
        cold = {"targetKey": "pair", "renderedDecls": ["A", "B"]}
        current = {"pagePath": "Summary/", "coldLocalhost": cold, "warm": {"targetKeys": ["pair", "single"]}}
        self.assertTrue(bench.same_hover_targets(current, current))
        for change in (
            {"coldLocalhost": {"coldHoverTotalMs": 300}},
            {"coldLocalhost": dict(cold, renderedDecls=["B", "A"])},
            {"coldLocalhost": dict(cold, targetKey="other")},
            {"warm": {"targetKeys": ["single"]}},
            {"pagePath": "Other/"},
        ):
            with self.subTest(change=change):
                self.assertFalse(bench.same_hover_targets(current, current | change))

    def test_manifest_lookup(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = root / "-verso-data"
            data.mkdir()
            path = data / "blueprint-manifest.json"
            path.write_text("{}")
            with self.assertRaises(RuntimeError):
                bench.load_manifest_previews(root)
            entries = [dict(entry, key=key) for key, entry in previews().items()]
            path.write_text(json.dumps({"previews": entries}))
            self.assertEqual(bench.load_manifest_previews(root)["pair"], entries[-1])

    def test_default_skips_inline_and_diagnostic_rows_and_prefers_visible_occurrences(self):
        matches = [{"previewKey": key} for key in ["inline", "missing", "mixed", "single", "single", "pair"]]
        matches[3]["visible"] = False
        plan = bench.select_decl_snippet_targets(".ref", matches, previews(), explicit=False)
        self.assertEqual(plan.eligible_match_count, 3)
        self.assertEqual([t.dom_index for t in plan.targets], [4, 5])
        self.assertEqual(plan.targets[1].expected_decls, ("A", "B"))
        self.assertEqual(plan.targets[1].expected_chunks, ("decls-0-abc.json",))

    def test_explicit_target_rejects_mixed_selections_and_non_triggers(self):
        valid = {"previewKey": "pair"}
        plan = bench.select_decl_snippet_targets(".ref", [valid], previews(), explicit=True)
        self.assertEqual(plan.targets[0].expected_decls, ("A", "B"))
        for matches in ([], [valid, {"previewKey": "inline"}], [{"previewKey": "mixed"}],
                        [dict(valid, isInlineTrigger=False)], [{"previewKey": "unknown"}]):
            with self.subTest(matches=matches), self.assertRaisesRegex(RuntimeError, "--hover-selector"):
                bench.select_decl_snippet_targets(".ref", matches, previews(), explicit=True)

    def test_pool_counts_distinct_chunks_including_multi_chunk_groups(self):
        def target(*chunks):
            return bench.DeclSnippetTarget("group", "block", ("A", "B"), chunks)
        pair, other, shared = target("a", "b"), target("c"), target("b")
        pool = bench.select_warm_snippet_pool([pair, other, shared], max_chunks=2)
        self.assertEqual(pool, [pair, shared])
        with self.assertRaises(RuntimeError):
            bench.select_warm_snippet_pool([pair], max_chunks=1)

    def test_actual_chunk_url_and_timing_window(self):
        def resource(name, start, end):
            return dict(name="/-verso-data/" + name, startTime=start, responseEnd=end,
                        duration=end - start, decodedBodySize=100)
        resources = [resource("blueprint-manifest.json", 102, 110),
                     resource("Commands/blueprint-react-host.mjs", 112, 122),
                     resource("snippets/decls-0-abc.json?test=1", 124, 130)]
        urls = [e["name"] for e in resources]
        summary = bench.summarize_cold_hover_resources(resources, 100, urls, [])
        self.assertEqual(summary["snippetRequests"], ["decls-0-abc.json"])
        self.assertEqual(summary["snippetResourceCount"], 1)
        self.assertEqual(summary["dataResourceCount"], 2)
        self.assertEqual(summary["dataFetchWallMs"], 28)
        self.assertEqual(summary["snippetFetchWallMs"], 6)
        pair, _ = bench.classify_manifest_snippet_entry("pair", previews())
        bench.validate_cold_hover_resources(pair, summary, phase="cold")
        for change in (dict(snippetRequests=[]), dict(snippetResourceCount=0),
                       dict(reactHostResourceCount=0), dict(staticSnippetRequests=1)):
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                bench.validate_cold_hover_resources(pair, summary | change, phase="cold")

    def test_cast_identity_and_fallback(self):
        pair, _ = bench.classify_manifest_snippet_entry("pair", previews())
        obs = dict(panelOpen=True, renderedDecls=["A", "B"], tokenCountsByDecl=[5, 7], castTokenCount=12)
        bench.validate_rendered_decl_snippet_sample(pair, obs, phase="cold")
        for change in (dict(renderedDecls=["B", "A"]), dict(tokenCountsByDecl=[5, 0]),
                       dict(diagnosticClasses=[".bp_preview_message"]), dict(panelOpen=False)):
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                bench.validate_rendered_decl_snippet_sample(pair, obs | change, phase="cold")
        with self.assertRaises(RuntimeError):
            bench.validate_rendered_decl_snippet_sample(
                pair, obs, phase="cold", html_cache_requests=["blueprint-html-cache.json"]
            )

    def test_warm_and_soak_reject_cold_requests(self):
        bench.validate_warm_loop_no_cold_requests(["/favicon.ico"])
        for url in ("/vir/runtime.wasm", "/snippets/decls-0-abc.json", "/blueprint-manifest.json",
                    "/blueprint-react-host.mjs", "/blueprint-html-cache.json"):
            for phase in ("warm", "soak"):
                with self.subTest(url=url, phase=phase), self.assertRaisesRegex(RuntimeError, phase):
                    bench.validate_warm_loop_no_cold_requests([url], phase=phase)
