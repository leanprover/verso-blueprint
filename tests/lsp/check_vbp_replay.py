"""Exercise saved Rosetta replay from a downstream project's vbp build."""

from collections import Counter
from html.parser import HTMLParser
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from urllib.parse import urlsplit

REPO = Path(__file__).resolve().parents[2]
MARKER = "Saved Rosetta fixture diagnostic"


class GraftHtmlAudit(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.ids: list[str] = []
        self.panel_ids: list[str] = []
        self.ref_depth = 0
        self.ref_count = 0
        self.ref_hrefs: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        attr_map = dict(attrs)
        elem_id = attr_map.get("id")
        if elem_id:
            self.ids.append(elem_id)
        classes = set((attr_map.get("class") or "").split())
        if "lsp-panel" in classes:
            assert elem_id, "expected each .lsp-panel to carry an id"
            self.panel_ids.append(elem_id)
        if "lsp-reference" in classes:
            self.ref_count += 1
            self.ref_depth += 1
        elif self.ref_depth > 0:
            self.ref_depth += 1
            if tag == "a" and attr_map.get("href"):
                self.ref_hrefs.append(attr_map["href"])

    def handle_endtag(self, tag: str) -> None:
        if self.ref_depth > 0:
            self.ref_depth -= 1


def check(project: Path) -> None:
    shutil.copy(REPO / "lean-toolchain", project)
    # Give the consumer its own modules, distinct from VBP's test library.
    (project / "ReplayFixture").mkdir()
    for source in (REPO / "tests/RosettaDocs").glob("*.lean"):
        (project / "ReplayFixture" / source.name).write_text(
            source.read_text().replace("RosettaDocs", "ReplayFixture")
        )
    shutil.copy(REPO / "tests/lsp/BlueprintMain.lean", project)
    (project / "lakefile.toml").write_text(
        'name = "RosettaReplayFixture"\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[lean_lib]]\nname = "ReplayFixture"\n'
    )

    def lake(*args: str, expected: int = 0, error: str = "") -> str:
        command = [str(REPO / "scripts/lean-low-priority"), "lake", *args]
        result = subprocess.run(command, cwd=project, text=True, capture_output=True)
        assert result.returncode == expected and error in result.stderr, (
            command, result.returncode, result.stdout, result.stderr
        )
        return result.stdout

    lake("update", "VersoBlueprint")
    lake("exe", "vbp", "discover")
    bundle_path = "saved analysis.json"
    lake("lean", "BlueprintMain.lean", "--", "--run", "BlueprintMain.lean",
         "fixture-bundle", bundle_path)
    baseline, replay = "baseline", "replay"
    lake("exe", "vbp", "build", "--output", baseline)
    lake("exe", "vbp", "build", "--rosetta-bundle", bundle_path, "--output", replay)
    baseline_site, replay_site = f"{baseline}/html-multi", f"{replay}/html-multi"
    assert MARKER not in (project / baseline_site / "index.html").read_text()
    assert MARKER in (project / replay_site / "index.html").read_text()
    assert MARKER in (project / replay / "tex/main.tex").read_text()
    assert json.loads(lake("exe", "vbp", "check", "--site", replay_site))["ok"]
    for selector in ("labels", "work-queue", "stats"):
        before = lake("exe", "vbp", "query", "--site", baseline_site, selector)
        after = lake("exe", "vbp", "query", "--site", replay_site, selector)
        assert json.loads(before) == json.loads(after), selector

    # Grafted copies on the same page must have distinct occurrence IDs while
    # keeping definition links aimed at the single canonical occurrence.
    grafted = "grafted"
    lake("lean", "BlueprintMain.lean", "--", "--run", "BlueprintMain.lean",
         "grafted", "--output", grafted, "--rosetta-bundle", bundle_path)
    grafted_site = f"{grafted}/html-multi"
    assert json.loads(lake("exe", "vbp", "check", "--site", grafted_site))["ok"]
    audit = GraftHtmlAudit()
    audit.feed((project / grafted_site / "index.html").read_text())
    id_counts = Counter(audit.ids)
    duplicates = {key: count for key, count in id_counts.items() if count > 1}
    assert not duplicates, f"duplicate HTML IDs in grafted Rosetta Blueprint page: {duplicates}"
    assert len(audit.panel_ids) == 6, audit.panel_ids
    assert audit.ref_count == 4, audit.ref_count
    assert len(audit.ref_hrefs) == 4, audit.ref_hrefs
    canonical_targets = set()
    for href in audit.ref_hrefs:
        fragment = urlsplit(href).fragment
        assert fragment, f"missing definition fragment in {href}"
        assert id_counts[fragment] == 1, f"definition target #{fragment} matched {id_counts[fragment]} elements"
        assert not fragment.startswith("bp-graft-"), f"definition link targeted grafted copy #{fragment}"
        canonical_targets.add(fragment)
    assert len(canonical_targets) == 2, canonical_targets

    bundle = json.loads((project / bundle_path).read_text())
    assert len(bundle["requests"]) == 5
    bundle["requests"][0]["request"]["text"] = " " + bundle["requests"][0]["request"]["text"]
    (project / "stale.json").write_text(json.dumps(bundle))
    (project / "invalid.json").write_text("{")
    for path, error in (
        ("stale.json", "analysis request changed"),
        ("absent.json", "Rosetta bundle absent.json"),
        ("invalid.json", "Rosetta bundle invalid.json"),
    ):
        lake("exe", "vbp", "build", "--rosetta-bundle", path, "--output", "rejected",
             expected=1, error=error)
        assert not (project / "rejected").exists()
    lake("exe", "vbp", "build", "--rosetta-bundle", expected=2, error="Missing filename")
    lake("exe", "vbp", "build", "--rosetta-bundle", "", expected=2, error="empty path")
    lake("exe", "vbp", "build", "--rosetta-bundle", bundle_path, "--rosetta-bundle", bundle_path,
         expected=2, error="may only be given once")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-") as temp:
        check(Path(temp))
    print("Downstream vbp build replays Rosetta bundles, isolates graft IDs, and rejects invalid inputs.")
