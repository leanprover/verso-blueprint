#!/usr/bin/env python3
"""Live Isabelle2025-2 Blueprint analysis, replay, and HTML/TeX check."""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def run(cmd: list[str], cwd: Path = REPO) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(cmd, cwd=cwd, text=True, capture_output=True)
    if result.returncode != 0:
        raise AssertionError(
            f"command failed ({result.returncode}): {cmd}\n"
            f"stdout:\n{result.stdout}\nstderr:\n{result.stderr}"
        )
    return result


def check_bundle(bundle: dict) -> None:
    contexts = {ctx["key"]: ctx for ctx in bundle["contexts"]}
    assert set(contexts) == {"isabelle", "isabelle-terms"}, contexts.keys()
    for key, ctx in contexts.items():
        assert ctx["languageId"] == "isabelle", (key, ctx["languageId"])
        assert ctx["completion"].get("complete") is True, (key, ctx["completion"])
        assert ctx["generatedDiagnostics"] == [], (key, ctx["generatedDiagnostics"])

    snapshots = bundle["requests"]
    assert len(snapshots) == 7, len(snapshots)
    for snap in snapshots:
        assert snap["languageId"] == "isabelle", snap
        assert snap["diagnostics"] == [], snap

    assert bundle["formatRevision"] == 3, bundle["formatRevision"]
    by_key = {snap["key"]: snap for snap in snapshots}
    key_of = lambda ctx, key: json.dumps([ctx, key], separators=(",", ":"))
    step_key = key_of("isabelle", "step-def")
    cor_key = key_of("isabelle", "step-cor")
    local_ref_key = key_of("isabelle", "local-id")
    hol_ref_key = key_of("isabelle", "hol-if-true")
    term_ref_key = key_of("isabelle-terms", "nat-suc")
    decl_hol_key = key_of("isabelle", "decl-hol-if-true")
    decl_suc_key = key_of("isabelle-terms", "decl-nat-suc")

    step_snap = by_key[step_key]
    assert "ok" in step_snap["tokens"], step_snap["tokens"]
    token_types = {span["tokenType"] for span in step_snap["tokens"]["ok"]["value"]}
    for needed in ("keyword", "comment", "variable", "typeParameter"):
        assert needed in token_types, (needed, token_types)

    hovers = [
        q["hover"]["ok"]["value"]["text"]
        for q in step_snap["queries"]
        if "ok" in q["hover"] and q["hover"]["ok"]["value"] is not None
    ]
    assert any("free variable" in h and ":: nat" in h for h in hovers), hovers
    assert any("bound variable" in h for h in hovers), hovers

    cor_snap = by_key[cor_key]
    assert "ok" in cor_snap["tokens"] and len(cor_snap["tokens"]["ok"]["value"]) > 0

    local_ref = by_key[local_ref_key]
    assert len(local_ref["queries"]) == 1
    q_local = local_ref["queries"][0]
    assert "ok" in q_local["hover"] and "rosetta_identity" in q_local["hover"]["ok"]["value"]["text"]
    assert step_key in q_local["localTargets"], q_local["localTargets"]

    hol_ref = by_key[hol_ref_key]
    q_hol = hol_ref["queries"][0]
    assert "ok" in q_hol["hover"] and "HOL.if_True" in q_hol["hover"]["ok"]["value"]["text"]
    assert "ok" in q_hol["definitions"]
    assert any(t["uri"].endswith("/src/HOL/HOL.thy") for t in q_hol["definitions"]["ok"]["value"]), q_hol

    term_ref = by_key[term_ref_key]
    q_term = term_ref["queries"][0]
    assert "ok" in q_term["hover"] and "Nat.Suc" in q_term["hover"]["ok"]["value"]["text"]
    assert "ok" in q_term["definitions"]
    assert any(t["uri"].endswith("/src/HOL/Nat.thy") for t in q_term["definitions"]["ok"]["value"]), q_term

    decl_hol = by_key[decl_hol_key]
    assert decl_hol["kind"] == "reference" and decl_hol["text"] == "HOL.if_True", decl_hol
    q_decl_hol = decl_hol["queries"][0]
    assert "ok" in q_decl_hol["hover"] and "HOL.if_True" in q_decl_hol["hover"]["ok"]["value"]["text"]
    assert any(t["uri"].endswith("/src/HOL/HOL.thy") for t in q_decl_hol["definitions"]["ok"]["value"]), q_decl_hol

    decl_suc = by_key[decl_suc_key]
    assert decl_suc["kind"] == "reference" and decl_suc["text"] == "Suc", decl_suc
    q_decl_suc = decl_suc["queries"][0]
    assert "ok" in q_decl_suc["hover"] and "Nat.Suc" in q_decl_suc["hover"]["ok"]["value"]["text"]
    assert any(t["uri"].endswith("/src/HOL/Nat.thy") for t in q_decl_suc["definitions"]["ok"]["value"]), q_decl_suc


def check_rendered_html(out_dir: Path) -> None:
    baseline_html = (out_dir / "baseline/html-single/index.html").read_text()
    enriched_html = (out_dir / "enriched/html-single/index.html").read_text()
    enriched_multi = (out_dir / "enriched/html-multi/index.html").read_text()
    enriched_tex = (out_dir / "enriched/tex/main.tex").read_text()

    assert "bp_code_panel" in baseline_html
    assert "bp_foreign_code" in baseline_html
    assert "bp_foreign_decl_symbol" in baseline_html
    assert 'class="lsp-panel"' not in baseline_html
    assert 'class="bp_foreign_decl_location"' not in baseline_html

    for label, html in [("single", enriched_html), ("multi", enriched_multi)]:
        assert "bp_code_panel" in html, label
        assert 'class="lsp-panel"' in html, label
        assert 'class="hl lsp lsp-reference"' in html, label
        assert 'class="bp_foreign_decl_header"' in html, label
        assert 'class="bp_foreign_decl_location"' in html, label
        assert "HOL.thy:" in html, label
        assert "Nat.thy:" in html, label
        # Never leak absolute filesystem paths into rendered HTML.
        assert "/home/" not in html, label
        assert 'class="lsp-keyword"' in html, label
        assert 'class="lsp-comment"' in html, label
        assert 'class="lsp-type"' in html, label
        assert "rosetta_step" in html, label
        assert "rosetta_identity" in html, label
        assert "HOL.if_True" in html, label
        assert "Nat.Suc" in html or "Suc" in html, label
        assert "isabelle.arith.step" in html, label
        assert "isabelle.arith.identity" in html, label
        assert "isabelle.conditional.true" in html, label

    assert "rosetta_step" in enriched_tex
    assert "rosetta_identity" in enriched_tex
    assert "HOL.if\\symbol{95}True" in enriched_tex or "HOL.if\\_True" in enriched_tex or "HOL.if_True" in enriched_tex
    assert "HOL.thy:" in enriched_tex
    assert "Nat.thy:" in enriched_tex
    assert "/home/" not in enriched_tex


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--isabelle",
        default=os.environ.get("ISABELLE", "isabelle"),
        help="Path to the isabelle executable (default: $ISABELLE or 'isabelle')",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=None,
        help="Optional persistent output directory for bundle and rendered previews",
    )
    args = parser.parse_args()

    run([str(REPO / "scripts/lean-low-priority"), "lake", "build", "isabelle-blueprint-docs"])

    def execute(out_dir: Path) -> None:
        out_dir.mkdir(parents=True, exist_ok=True)
        bundle_path = out_dir / "analysis.json"
        plan_path = out_dir / "plan.json"
        run([
            str(REPO / "scripts/lean-low-priority"),
            "lake", "exe", "isabelle-blueprint-docs", "plan", str(plan_path),
        ])
        run([
            str(REPO / "scripts/lean-low-priority"),
            "lake", "exe", "isabelle-blueprint-docs", "analyze",
            str(bundle_path), args.isabelle, str(out_dir),
        ])
        bundle = json.loads(bundle_path.read_text())
        check_bundle(bundle)
        run([
            str(REPO / "scripts/lean-low-priority"),
            "lake", "exe", "isabelle-blueprint-docs", "baseline", str(out_dir / "baseline"),
        ])
        run([
            str(REPO / "scripts/lean-low-priority"),
            "lake", "exe", "isabelle-blueprint-docs", "render",
            str(bundle_path), str(out_dir / "enriched"),
        ])
        check_rendered_html(out_dir)

    if args.output is not None:
        execute(args.output)
    else:
        with tempfile.TemporaryDirectory(prefix="vbp-isabelle-blueprint-") as tmp:
            execute(Path(tmp))

    print("Isabelle Blueprint analysis, single-session fact+term checks, and HTML/TeX replay passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
