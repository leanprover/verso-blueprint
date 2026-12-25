from __future__ import annotations

import json
from pathlib import Path
import subprocess
import tempfile


PACKAGE_ROOT = Path(__file__).resolve().parents[2]


def check_originals(site: Path) -> None:
    data = site / "html-multi" / "-verso-data"
    manifest = json.loads((data / "blueprint-manifest.json").read_text())
    nodes = {row["label"]: row for row in manifest["nodes"]}
    assert all("originals" not in entry and "externalMarkup" not in entry for entry in manifest["previews"])
    assert {a["slot"] for a in nodes["inline"]["originals"]} == {"original", "proof"}
    assert nodes["otherLabel"]["originals"] == []
    # The proof remains readable as an attachment, never as a statement preview.
    assert not any(p["key"] == "wrongPart--statement" for p in manifest["previews"])
    assert nodes["standalone"]["originals"][0]["raw"].startswith("This belongs")

    # An empty proof directive may plan work. It must never supply proof text.
    frontier = manifest["frontier"]
    by_node = {}
    for row in frontier["realizations"]:
        key = row["key"]
        if not row["planned"] and key["format"] != "lean":
            by_node.setdefault(key["node"], []).append((key["format"], key["role"]))
    assert {label: sorted(parts) for label, parts in by_node.items()} == {
        "inline": [("verso", "proof"), ("verso", "statement")],
        "mixed": [("verso", "proof"), ("verso", "statement")],
        "adopted": [("docstring", "statement")],
        "noProof": [("verso", "statement")],
    }, by_node
    [edge] = [u for u in frontier["uses"] if u["source"]["node"] == "mixed"]
    issue = edge["resolutionOutcome"]["diagnostic"]
    assert issue["code"] == "missing-realization" and "same label" in issue["message"], edge

    def query(*args):
        result = subprocess.run(
            ["./scripts/lean-low-priority", ".lake/build/bin/vbp", "query", "--site", str(site), *args],
            cwd=PACKAGE_ROOT, capture_output=True, check=True, text=True,
        )
        return json.loads(result.stdout)

    full = query("node", "inline", "--full")["originals"]
    assert full == nodes["inline"]["originals"]
    assert query("node", "inline")["originals"] == [
        {k: v for k, v in item.items() if k != "raw"} for item in full
    ]
    assert query("node", "standalone", "--full")["originals"] == nodes["standalone"]["originals"]
    assert query("realizations", "standalone")["realizations"]["realizations"] == []


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / "site"
        subprocess.run(
            [
                "./scripts/lean-low-priority",
                "lake",
                "lean",
                "tests/LeanRunExternalMarkupMain.lean",
                "--",
                "--run",
                "tests/LeanRunExternalMarkupMain.lean",
                "--output",
                str(output),
            ],
            cwd=PACKAGE_ROOT,
            check=True,
        )
        check_originals(output)
        cache_path = output / "html-multi" / "-verso-data" / "blueprint-html-cache.json"
        cache = json.loads(cache_path.read_text(encoding="utf-8"))
        fragments = {entry["key"]: entry["html"] for entry in cache["entries"]}
        chapter = (output / "html-multi" / "index.html").read_text(encoding="utf-8")
        assert "upstream statement marker" in chapter
        assert chapter.count("Visible attachment beside the docstring.") == 1
        assert "Visible attachment beside the docstring." not in fragments.get("adopted--statement", "")
        assert "The statement in the original." in fragments["inline--statement"]
        assert "The attached statement." not in fragments["mixed--statement"]
        html = "\n".join(fragments.values())
        expected_fragments = (
            "bp_external_markdown_body",
            "<h1>Markdown witness</h1>",
            "&lt;span&gt;raw HTML stays text&lt;/span&gt;",
        )
        missing = [fragment for fragment in expected_fragments if fragment not in html]
        if missing:
            raise SystemExit(f"missing rendered external-markup fragments: {', '.join(missing)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
