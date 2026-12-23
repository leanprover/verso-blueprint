from __future__ import annotations

import argparse
import json
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile

PACKAGE_ROOT = Path(__file__).resolve().parents[1]
TEMPLATE_ROOT = PACKAGE_ROOT / "project_template"

if str(PACKAGE_ROOT) not in sys.path:
    sys.path.insert(0, str(PACKAGE_ROOT))

from scripts.blueprint_harness_project_commands import rewrite_local_blueprint_dependency
from scripts.blueprint_harness_utils import lean_low_priority_command


def run(command: list[str], *, cwd: Path) -> subprocess.CompletedProcess[str]:
    print(f"[project-template-smoke] $ {shlex.join(command)}", flush=True)
    result = subprocess.run(
        command,
        cwd=cwd,
        check=False,
        text=True,
        capture_output=True,
    )
    if result.stdout:
        print(result.stdout, end="", flush=True)
    if result.stderr:
        print(result.stderr, end="", file=sys.stderr, flush=True)
    if result.returncode != 0:
        raise SystemExit(
            f"[project-template-smoke] command failed with exit code {result.returncode}: {shlex.join(command)}"
        )
    return result


def resolve_output_path(path_text: str) -> Path:
    path = Path(path_text)
    if path.is_absolute():
        return path
    return (PACKAGE_ROOT / path).resolve()


def verify_template_manifest(site_root: Path, combined_output: str) -> None:
    if "designed for use with the module system; consider adding `module`" in combined_output:
        raise SystemExit(
            "[project-template-smoke] unexpected `requiresModuleSystem` warning during template build"
        )

    data_dir = site_root / "-verso-data"
    manifest_path = data_dir / "blueprint-manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

    completion = manifest.get("completion", {})
    blueprint_comp = completion.get("blueprint", {})
    nodes_comp = completion.get("nodes", {})
    if blueprint_comp != {"satisfied": 23, "total": 30} or nodes_comp != {"satisfied": 6, "total": 11}:
        raise SystemExit(
            f"[project-template-smoke] unexpected template completion: {completion!r}"
        )
    if completion.get("unassessedNodes") != 0:
        raise SystemExit(
            f"[project-template-smoke] expected 0 unassessed nodes, got {completion!r}"
        )

    nodes_by_label = {node["label"]: node for node in manifest.get("nodes", [])}
    expected_complete = {
        "addition_right_identity": {"satisfied": 4, "total": 4},
        "addition_assoc": {"satisfied": 4, "total": 4},
        "addition_zero_compiled": {"satisfied": 2, "total": 2},
        "multiplication_one_right": {"satisfied": 4, "total": 4},
        "multiplication_assoc": {"satisfied": 4, "total": 4},
        "collatz_step": {"satisfied": 3, "total": 3},
        "collatz_conjecture": {"satisfied": 2, "total": 4},
    }
    for label, expected in expected_complete.items():
        actual = nodes_by_label.get(label, {}).get("completion")
        if actual != expected:
            raise SystemExit(
                f"[project-template-smoke] node {label!r} completion mismatch: got {actual!r}, expected {expected!r}"
            )

    previews_by_key = {entry["key"]: entry for entry in manifest.get("previews", [])}

    # Verify inline Lean code declarations inside `module` chapters carry
    # capture-time `proved` status rather than exported-import unverified status.
    for key, decl_kind, decl_name in (
        ("addition_right_identity--statement", "definedTheorems", "nat_add_zero_right"),
        ("multiplication_one_right--statement", "definedTheorems", "multiplication_one_right"),
        ("collatz_step--statement", "definedDefs", "collatzStep"),
    ):
        decls = (
            previews_by_key.get(key, {})
            .get("codeData", {})
            .get("literateDeclarations", {})
            .get(decl_kind, [])
        )
        matched = [d for d in decls if d.get("name") == decl_name]
        if not matched or matched[0].get("provedStatus") != "proved":
            raise SystemExit(
                f"[project-template-smoke] expected inline {decl_name!r} in {key!r} to be 'proved', got {matched!r}"
            )

    # Verify external declaration previews from `module` chapters retain source
    # ranges and non-hidden declaration snippets after capture refresh.
    snippet_chunks: dict[str, dict] = {}
    snippets_dir = data_dir / "snippets"
    if snippets_dir.is_dir():
        for chunk_path in snippets_dir.glob("*.json"):
            snippet_chunks[chunk_path.name] = json.loads(chunk_path.read_text(encoding="utf-8"))

    for decl_name in ("Nat.add_assoc", "Nat.mul_assoc"):
        preview_key = f"Informal.LeanCodePreview.{decl_name}"
        preview = previews_by_key.get(preview_key)
        if preview is None:
            raise SystemExit(f"[project-template-smoke] missing preview {preview_key!r}")
        src_loc = preview.get("sourceLocation", {})
        if not src_loc.get("ok"):
            raise SystemExit(
                f"[project-template-smoke] expected resolved sourceLocation for {decl_name!r}, got {src_loc!r}"
            )
        popup_items = preview.get("declPopupItems", [])
        if not popup_items:
            raise SystemExit(f"[project-template-smoke] missing declPopupItems for {decl_name!r}")
        locator = popup_items[0].get("fields", {}).get("locator", {})
        chunk = snippet_chunks.get(locator.get("chunkName", ""), {})
        decl_entry = None
        for pair in chunk.get("records", []):
            if isinstance(pair, dict) and pair.get("fst") == decl_name:
                decl_entry = pair.get("snd")
                break
        if decl_entry is None:
            raise SystemExit(
                f"[project-template-smoke] missing snippet record for {decl_name!r} in {locator!r}"
            )
        decl_kind = decl_entry.get("declKind")
        kind_name = decl_kind.get("kind") if isinstance(decl_kind, dict) else decl_kind
        if decl_entry.get("bodyHidden") is not False or kind_name != "theorem":
            raise SystemExit(
                f"[project-template-smoke] expected non-hidden theorem snippet for {decl_name!r}, got {decl_entry!r}"
            )

    # Verify popup signature tokens for a documented `module` declaration
    # (`addition_comm_compiled`) retain imported constant docstrings (`Nat`, `+`, `=`).
    def decode_lean_name(obj: object) -> str:
        if not isinstance(obj, dict):
            return ""
        kind = obj.get("kind")
        fields = obj.get("fields", {})
        if kind == "anonymous":
            return ""
        if kind == "str":
            pre = decode_lean_name(fields.get("pre"))
            seg = fields.get("str", "")
            return f"{pre}.{seg}" if pre else seg
        if kind == "num":
            pre = decode_lean_name(fields.get("pre"))
            seg = str(fields.get("i", ""))
            return f"{pre}.{seg}" if pre else seg
        return ""

    compiled_decl = "ProjectTemplate.Formalization.Addition.addition_comm_compiled"
    compiled_preview = previews_by_key.get(f"Informal.LeanCodePreview.{compiled_decl}")
    if compiled_preview is None or not compiled_preview.get("declPopupItems"):
        raise SystemExit(f"[project-template-smoke] missing compiled declaration preview {compiled_decl!r}")
    compiled_chunk_name = (
        compiled_preview["declPopupItems"][0].get("fields", {}).get("locator", {}).get("chunkName", "")
    )
    compiled_chunk = snippet_chunks.get(compiled_chunk_name, {})
    chunk_tokens = compiled_chunk.get("exports", {}).get("tokens", [])
    for required_const in ("Nat", "HAdd.hAdd", "Eq"):
        matching = [
            tok for tok in chunk_tokens
            if tok.get("kind", {}).get("kind") == "const"
            and decode_lean_name(tok["kind"].get("fields", {}).get("name")) == required_const
        ]
        if not matching:
            raise SystemExit(
                f"[project-template-smoke] missing {required_const!r} token in {compiled_chunk_name}"
            )
        undocumented = [
            tok for tok in matching
            if tok["kind"]["fields"].get("docs", {}).get("kind") != "some"
            or not str(tok["kind"]["fields"]["docs"].get("value", "")).strip()
        ]
        if undocumented:
            raise SystemExit(
                f"[project-template-smoke] popup token {required_const!r} lost docs in {compiled_chunk_name}: {undocumented!r}"
            )

    # Verify inline Lean blocks in `module` chapters still emit working type hovers
    # (imported docstrings on inline tokens await the planned `vbp` capture worker).
    addition_html = (site_root / "Addition" / "index.html").read_text(encoding="utf-8")
    verso_docs = json.loads((site_root / "-verso-docs.json").read_text(encoding="utf-8"))
    import re
    nat_hover_ids = sorted(set(
        re.findall(r'data-binding="const-Nat"[^>]*data-verso-hover="(\d+)"', addition_html)
        + re.findall(r'data-verso-hover="(\d+)"[^>]*data-binding="const-Nat"', addition_html)
    ))
    if not nat_hover_ids:
        raise SystemExit("[project-template-smoke] no const-Nat type hover tokens found in Addition/index.html")
    for hover_id in nat_hover_ids:
        hover_html = verso_docs.get(hover_id, "")
        if "Type" not in hover_html:
            raise SystemExit(
                f"[project-template-smoke] inline Nat hover entry {hover_id!r} missing type signature: {hover_html!r}"
            )


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Materialize project_template as a fresh standalone repository and run its local CI script.",
    )
    parser.add_argument(
        "--site-output",
        default=None,
        help="Optional path where the generated html-multi site should be copied after a successful run.",
    )
    args = parser.parse_args()

    with tempfile.TemporaryDirectory(prefix="verso-blueprint-template-smoke-") as tmp:
        fresh_root = Path(tmp) / "project-template"
        shutil.copytree(TEMPLATE_ROOT, fresh_root)
        rewrite_local_blueprint_dependency(fresh_root, PACKAGE_ROOT)
        run(lean_low_priority_command(PACKAGE_ROOT, "lake", "update", "VersoBlueprint"), cwd=fresh_root)
        build_res = run(
            lean_low_priority_command(PACKAGE_ROOT, "bash", "./scripts/ci-pages.sh"),
            cwd=fresh_root,
        )

        site_root = fresh_root / "_out" / "site" / "html-multi"
        if not site_root.exists():
            raise SystemExit(f"[project-template-smoke] expected generated site at {site_root}")

        verify_template_manifest(site_root, build_res.stdout + "\n" + build_res.stderr)

        if args.site_output is not None:
            destination = resolve_output_path(args.site_output)
            if destination.exists():
                shutil.rmtree(destination)
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copytree(site_root, destination)
            print(f"[project-template-smoke] copied site artifact: {destination}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
