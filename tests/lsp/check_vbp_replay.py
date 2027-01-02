"""Exercise saved Rosetta replay from a downstream project's vbp build."""

from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit

REPO = Path(__file__).resolve().parents[2]
LEAN_LOW_PRIORITY = REPO / "scripts/lean-low-priority"
VBP = REPO / ".lake/build/bin/vbp"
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


def resolve_worker_count(num_tasks: int) -> int:
    default_jobs = min(4, max(1, os.cpu_count() or 1))
    for var in ("VBP_INTEGRATION_SUBJOBS", "VBP_INTEGRATION_JOBS"):
        raw = os.environ.get(var)
        if raw is not None and raw.strip():
            try:
                value = int(raw)
            except ValueError as err:
                raise SystemExit(f"[check-vbp-replay] invalid {var}={raw!r}: expected positive integer") from err
            if value < 1:
                raise SystemExit(f"[check-vbp-replay] invalid {var}={raw!r}: expected >= 1")
            return min(num_tasks, value)
    return min(num_tasks, default_jobs)


def populate_fixture_project(
    project: Path, run_tag: str, packages_dir: Path, src_dir: str = "."
) -> None:
    shutil.copy(REPO / "lean-toolchain", project)
    # Give the consumer its own modules, distinct from VBP's test library.
    # All temp checkouts in one run share the exact same `run_tag` so their
    # source bytes are 100% identical (exercising shared-cache artifact reuse),
    # while staying isolated from deleted temp directories of earlier runs.
    mod_root = project / src_dir / "ReplayFixture"
    mod_root.mkdir(parents=True, exist_ok=True)
    for source in (REPO / "tests/RosettaDocs").glob("*.lean"):
        content = source.read_text().replace("RosettaDocs", "ReplayFixture")
        (mod_root / source.name).write_text(
            f"{content}\n-- replay-run: {run_tag}\n"
        )
    shutil.copy(REPO / "tests/lsp/BlueprintMain.lean", project)
    src_line = f'srcDir = {json.dumps(src_dir)}\n' if src_dir != "." else ""
    (project / "lakefile.toml").write_text(
        'name = "RosettaReplayFixture"\n'
        f'packagesDir = {json.dumps(str(packages_dir), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[lean_lib]]\nname = "ReplayFixture"\n'
        f'{src_line}'
        '[[lean_exe]]\nname = "replay-main"\nroot = "BlueprintMain"\n'
    )


def write_path_manifest(
    project: Path,
    packages_dir: Path,
    *,
    extra_path_deps: list[tuple[str, str, str]] = (),
) -> None:
    """Synthesize a downstream `lake-manifest.json` from REPO's manifest so temp
    checkouts reuse REPO's populated `.lake/packages` read-only without copying
    hundreds of megabytes or running `lake update`."""
    base = json.loads((REPO / "lake-manifest.json").read_text(encoding="utf-8"))
    inherited_packages = [{**pkg, "inherited": True} for pkg in base["packages"]]
    direct_packages: list[dict] = [
        {
            "type": "path",
            "scope": "",
            "name": "VersoBlueprint",
            "manifestFile": "lake-manifest.json",
            "inherited": False,
            "dir": str(REPO),
            "copy": False,
            "configFile": "lakefile.lean",
        }
    ]
    for dep_name, dep_dir, config_file in extra_path_deps:
        direct_packages.append(
            {
                "type": "path",
                "scope": "",
                "name": dep_name,
                "manifestFile": "lake-manifest.json",
                "inherited": False,
                "dir": dep_dir,
                "copy": False,
                "configFile": config_file,
            }
        )
    manifest = {
        "version": base["version"],
        "packagesDir": str(packages_dir),
        "packages": direct_packages + inherited_packages,
    }
    (project / "lake-manifest.json").write_text(json.dumps(manifest, indent=1) + "\n", encoding="utf-8")


def run_cmd(cwd: Path, command: list[str], expected: int = 0, error: str = "") -> str:
    result = subprocess.run(command, cwd=cwd, text=True, capture_output=True)
    assert result.returncode == expected and error in result.stderr, (
        command, result.returncode, result.stdout, result.stderr
    )
    return result.stdout


def lake(cwd: Path, *args: str, expected: int = 0, error: str = "") -> str:
    return run_cmd(
        cwd, [str(LEAN_LOW_PRIORITY), "lake", *args],
        expected=expected, error=error,
    )


def vbp(cwd: Path, *args: str, expected: int = 0, error: str = "") -> str:
    """Invoke pre-built `vbp` inside `lake env` when available (avoiding repeated
    `lake exe vbp` workspace target checks), falling back to `lake exe vbp`."""
    if VBP.is_file():
        return lake(cwd, "env", str(VBP), *args, expected=expected, error=error)
    return lake(cwd, "exe", "vbp", *args, expected=expected, error=error)


def vbp_query(cwd: Path, *args: str, expected: int = 0, error: str = "") -> str:
    """Invoke `vbp query` directly when pre-built (pure manifest read; no Lake needed)."""
    if VBP.is_file():
        return run_cmd(cwd, [str(VBP), "query", *args], expected=expected, error=error)
    return lake(cwd, "exe", "vbp", "query", *args, expected=expected, error=error)


def replay_exe(cwd: Path, *args: str, expected: int = 0, error: str = "") -> str:
    return run_cmd(
        cwd, [str(cwd / ".lake/build/bin/replay-main"), *args],
        expected=expected, error=error,
    )


def check_sibling_path_dependency(
    sibling_root: Path, run_tag: str, packages_dir: Path, use_prebuilt_manifest: bool
) -> None:
    """Sibling path-dependency control: a foreign-code chapter inside `../dep-pkg`
    must compile cleanly when built from a sibling consumer checkout (not fail
    with `outside the workspace directory`) and resolve strictly to `dep-pkg`."""
    sibling_dep = sibling_root / "dep-pkg"
    sibling_consumer = sibling_root / "consumer-pkg"
    sibling_dep.mkdir()
    sibling_consumer.mkdir()
    shutil.copy(REPO / "lean-toolchain", sibling_dep)
    shutil.copy(REPO / "lean-toolchain", sibling_consumer)
    (sibling_dep / "lakefile.toml").write_text(
        'name = "SiblingDep"\n'
        f'packagesDir = {json.dumps(str(packages_dir), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[lean_lib]]\nname = "DepChapter"\n'
    )
    (sibling_dep / "DepChapter.lean").write_text(
        'import VersoBlueprint\n'
        'import VersoRosetta\n'
        'open Verso Verso.Genre.Manual Informal VersoRosetta\n'
        'set_option doc.verso true\n'
        'set_option verso.blueprint.project "SiblingDep"\n'
        '#docs (Genre.Manual) depDoc "Sibling Dep Doc" :=\n'
        ':::::::\n'
        ':::definition "sibling.panel"\n'
        'Tagged foreign panel and {lspRef "sibling-ref" (context := "rust-values")}[`sibling_step`]\n'
        'in a sibling path dependency.\n'
        ':::\n'
        '```rust "sibling.panel" (context := "rust-values") (key := "sibling-rust")\n'
        'pub fn sibling_step(n: u64) -> u64 { n + 1 }\n'
        '```\n'
        ':::::::\n'
        f'-- replay-run: {run_tag}\n'
    )
    (sibling_consumer / "lakefile.toml").write_text(
        'name = "SiblingConsumer"\n'
        f'packagesDir = {json.dumps(str(packages_dir), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[require]]\nname = "SiblingDep"\n'
        'path = "../dep-pkg"\n'
    )
    (sibling_consumer / "DepChapter.lean").write_text("-- unrelated consumer decoy\n")
    (sibling_consumer / "CheckSibling.lean").write_text(
        'import VersoBlueprint\n'
        'import VersoBlueprint.Rosetta\n'
        'import DepChapter\n'
        'open Lean Informal.RosettaReplay\n'
        'def main (args : List String) : IO UInt32 := do\n'
        '  let [depDir, consumerDir] := args | return 2\n'
        '  let resolve ← IO.ofExcept (← (resolveBlueprintModuleSources #[depDir, consumerDir] depDoc.toPart\n'
        '    (packageSrcDirs := #[("SiblingDep", depDir), ("SiblingConsumer", consumerDir)])).run)\n'
        '  let reqs ← IO.ofExcept (collectRosettaRequests resolve depDoc.toPart)\n'
        '  IO.println (toJson reqs).compress\n'
        '  return 0\n'
    )
    if use_prebuilt_manifest:
        write_path_manifest(sibling_dep, packages_dir)
        write_path_manifest(
            sibling_consumer,
            packages_dir,
            extra_path_deps=[("SiblingDep", "../dep-pkg", "lakefile.toml")],
        )
    else:
        lake(sibling_consumer, "update", "VersoBlueprint", "SiblingDep")
    sibling_out = lake(sibling_consumer, "lean", "CheckSibling.lean", "--", "--run",
                       "CheckSibling.lean", str(sibling_dep), str(sibling_consumer))
    sibling_reqs = json.loads(sibling_out.strip().splitlines()[-1])
    expected_dep_uri = (sibling_dep / "DepChapter.lean").resolve().as_uri()
    assert len(sibling_reqs) == 2, sibling_reqs
    assert {r["kind"] for r in sibling_reqs} == {"code", "reference"}, sibling_reqs
    for req in sibling_reqs:
        for origin in req["origins"]:
            assert origin["uri"] == expected_dep_uri, (req["kind"], origin["uri"], expected_dep_uri)


def check_primary_project_replays(
    project: Path, bundle_path: str, panels_bundle: str
) -> None:
    baseline, replay = "baseline", "replay"
    vbp(project, "build", "--output", baseline)
    vbp(project, "build", "--rosetta-bundle", bundle_path, "--output", replay)
    baseline_site, replay_site = f"{baseline}/html-multi", f"{replay}/html-multi"
    assert MARKER not in (project / baseline_site / "index.html").read_text()
    assert MARKER in (project / replay_site / "index.html").read_text()
    assert MARKER in (project / replay / "tex/main.tex").read_text()
    for selector in ("labels", "work-queue", "stats"):
        before = vbp_query(project, "--site", baseline_site, selector)
        after = vbp_query(project, "--site", replay_site, selector)
        assert json.loads(before) == json.loads(after), selector

    # Grafted copies on the same page must have distinct occurrence IDs while
    # keeping definition links aimed at the single canonical occurrence.
    grafted = "grafted"
    vbp(project, "build", "--site", "ReplayFixture.Site:ReplayFixture.graftedSite",
        "--output", grafted, "--rosetta-bundle", bundle_path)
    grafted_site = f"{grafted}/html-multi"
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

    # Rosetta-tagged Blueprint foreign code panels (rust/rocq/c++) must render
    # fallback mkCodePanel without a bundle, upgrade in-place inside mkCodePanel
    # with a bundle, link {lspRef} into the panels, and preserve Blueprint queries.
    panels_base, panels_replay = "panels-baseline", "panels-replay"
    vbp(project, "build",
        "--site", "ReplayFixture.ForeignPanelsSite:ReplayFixture.foreignPanelsSite",
        "--output", panels_base)
    vbp(project, "build",
        "--site", "ReplayFixture.ForeignPanelsSite:ReplayFixture.foreignPanelsSite",
        "--output", panels_replay, "--rosetta-bundle", panels_bundle)
    panels_base_html = (project / panels_base / "html-multi/index.html").read_text()
    panels_replay_html = (project / panels_replay / "html-multi/index.html").read_text()
    assert MARKER not in panels_base_html
    assert "bp_rust_kw" in panels_base_html
    assert "bp_foreign_code" in panels_base_html
    assert ">C++<span class=\"bp_code_for\">" in panels_replay_html
    assert 'data-bp-owner="«lsp.foreign.panel»"' in panels_replay_html
    assert MARKER in panels_replay_html
    assert MARKER in (project / panels_replay / "tex/main.tex").read_text()
    for selector in ("labels", "work-queue", "stats"):
        before = vbp_query(project, "--site", f"{panels_base}/html-multi", selector)
        after = vbp_query(project, "--site", f"{panels_replay}/html-multi", selector)
        assert json.loads(before) == json.loads(after), selector
    panel_audit = GraftHtmlAudit()
    panel_audit.feed(panels_replay_html)
    panel_id_counts = Counter(panel_audit.ids)
    assert not {k: v for k, v in panel_id_counts.items() if v > 1}, panel_id_counts
    assert len(panel_audit.panel_ids) == 3, panel_audit.panel_ids
    assert panel_audit.ref_count == 2, panel_audit.ref_count
    assert len(panel_audit.ref_hrefs) == 2, panel_audit.ref_hrefs
    for href in panel_audit.ref_hrefs:
        fragment = urlsplit(href).fragment
        assert fragment and panel_id_counts[fragment] == 1, (href, panel_id_counts[fragment])
        assert fragment in panel_audit.panel_ids, (fragment, panel_audit.panel_ids)

    # Error handling for stale, missing, malformed, and duplicate CLI flags.
    bundle = json.loads((project / bundle_path).read_text())
    assert len(bundle["requests"]) == 5
    bundle["requests"][0]["text"] = " " + bundle["requests"][0]["text"]
    (project / "stale.json").write_text(json.dumps(bundle))
    (project / "invalid.json").write_text("{")
    for path, error in (
        ("stale.json", "analysis request changed"),
        ("absent.json", "Rosetta bundle absent.json"),
        ("invalid.json", "Rosetta bundle invalid.json"),
    ):
        vbp(project, "build", "--rosetta-bundle", path, "--output", "rejected",
            expected=1, error=error)
        assert not (project / "rejected").exists()
    vbp(project, "build", "--rosetta-bundle", expected=2, error="Missing filename")
    vbp(project, "build", "--rosetta-bundle", "", expected=2, error="empty path")
    vbp(project, "build", "--rosetta-bundle", bundle_path, "--rosetta-bundle", bundle_path,
        expected=2, error="may only be given once")

    # Negative control: changing a tagged fence's declared language in the same
    # file (rust -> rocq, identical text/key/context/source offsets) must reject
    # replay of the saved Rust bundle before writing output.
    panels_src = project / "ReplayFixture/ForeignPanels.lean"
    original_src = panels_src.read_text()
    rust_fence = '```rust "lsp.foreign.panel" (context := "rust-values") (key := "rust-panel")'
    rocq_fence = '```rocq "lsp.foreign.panel" (context := "rust-values") (key := "rust-panel")'
    assert rust_fence in original_src
    panels_src.write_text(original_src.replace(rust_fence, rocq_fence, 1))
    vbp(project, "build",
        "--site", "ReplayFixture.ForeignPanelsSite:ReplayFixture.foreignPanelsSite",
        "--output", "rejected-lang", "--rosetta-bundle", panels_bundle,
        expected=1, error="does not match Rosetta analysis languageId")
    assert not (project / "rejected-lang").exists()


def check_second_checkout_relocation(
    second_project: Path,
    run_tag: str,
    packages_dir: Path,
    manifest_bytes: bytes,
    first_blueprint_bytes: bytes,
    expected_project_uri: str,
    panels_bundle_bytes: bytes,
    foreign_only_bundle_bytes: bytes,
) -> None:
    """Two-checkout shared-cache relocation & portable-bundle control:
    BOTH mixed `{lspRef}` + foreign panels and pure foreign panels relocate
    seamlessly from checkout A to checkout B even when checkout B reuses
    checkout A's cached `.olean`s."""
    populate_fixture_project(second_project, run_tag, packages_dir)
    (second_project / "lake-manifest.json").write_bytes(manifest_bytes)
    assert (second_project / "ReplayFixture/Blueprint.lean").read_bytes() == first_blueprint_bytes
    lake(second_project, "build", "replay-main")
    (second_project / "from-first-panels.json").write_bytes(panels_bundle_bytes)
    (second_project / "from-first-only.json").write_bytes(foreign_only_bundle_bytes)
    vbp(second_project, "build",
        "--site", "ReplayFixture.ForeignPanelsSite:ReplayFixture.foreignPanelsSite",
        "--output", "portable-mixed", "--rosetta-bundle", "from-first-panels.json")
    assert MARKER in (second_project / "portable-mixed/html-multi/index.html").read_text()
    replay_exe(second_project, "foreign-panels-plan", "second-panels-plan.json")
    replay_exe(second_project, "foreign-panels-bundle", "second-panels.json")
    second_panels_plan = json.loads((second_project / "second-panels-plan.json").read_text())
    expected_second_uri = (second_project / "ReplayFixture/ForeignPanels.lean").resolve().as_uri()
    assert expected_second_uri != expected_project_uri
    assert len(second_panels_plan) == 5, len(second_panels_plan)
    for req in second_panels_plan:
        for origin in req["origins"]:
            assert origin["uri"] == expected_second_uri, (origin["uri"], expected_second_uri)
    vbp(second_project, "build",
        "--site", "ReplayFixture.ForeignPanelsSite:ReplayFixture.foreignPanelsSite",
        "--output", "second-panels-replay", "--rosetta-bundle", "second-panels.json")
    assert MARKER in (second_project / "second-panels-replay/html-multi/index.html").read_text()

    vbp(second_project, "build",
        "--site", "ReplayFixture.ForeignOnlySite:ReplayFixture.foreignOnlySite",
        "--output", "portable-only", "--rosetta-bundle", "from-first-only.json")
    second_html = (second_project / "portable-only/html-multi/index.html").read_text()
    assert MARKER in second_html
    assert "Isabelle code for" in second_html


def check_manual_src_dir_and_stale_controls(
    manual_dir_project: Path,
    run_tag: str,
    packages_dir: Path,
    manifest_bytes: bytes,
    foreign_only_bundle_bytes: bytes,
) -> None:
    """Custom `srcDir = "manual"` consumer (like HOListic), decoy target
    rejection, executable-root chapter resolution, stale-source controls,
    decoy hijack prevention, and symlink escape control."""
    populate_fixture_project(manual_dir_project, run_tag, packages_dir, src_dir="manual")
    (manual_dir_project / "lake-manifest.json").write_bytes(manifest_bytes)
    (manual_dir_project / "ReplayFixture").mkdir(parents=True)
    shutil.copy(
        manual_dir_project / "manual/ReplayFixture/ForeignOnly.lean",
        manual_dir_project / "ReplayFixture/ForeignOnly.lean",
    )
    (manual_dir_project / "aux/ReplayFixture").mkdir(parents=True)
    (manual_dir_project / "aux/Aux.lean").write_text("def auxHelper : Nat := 1\n")
    shutil.copy(
        manual_dir_project / "manual/ReplayFixture/ForeignOnly.lean",
        manual_dir_project / "aux/ReplayFixture/ForeignOnly.lean",
    )
    (manual_dir_project / "cli/ReplayFixture").mkdir(parents=True)
    (manual_dir_project / "cli/ReplayFixture/ForeignOnly.lean").write_text("-- unrelated cli decoy\n")
    (manual_dir_project / "cli/ExecChapter.lean").write_text(
        'import VersoBlueprint\n'
        'import VersoBlueprint.Rosetta.Analysis\n'
        'open Lean Verso Verso.Genre.Manual Informal Informal.RosettaReplay Informal.RosettaAnalysis\n'
        'set_option doc.verso true\n'
        'set_option verso.blueprint.project "ExecChapter"\n'
        '#docs (Genre.Manual) execDoc "Exec Root Chapter" :=\n'
        ':::::::\n'
        ':::definition "exec.panel"\n'
        'Tagged panel inside an executable root module.\n'
        ':::\n'
        '```rust "exec.panel" (context := "rust-values") (key := "exec-rust")\n'
        'pub fn exec_step(x: u64) -> u64 { x }\n'
        '```\n'
        ':::::::\n'
        'def main : IO UInt32 := do\n'
        '  let resolve ← IO.ofExcept (← resolveSourceForPart execDoc.toPart)\n'
        '  let reqs ← IO.ofExcept (collectRosettaRequests resolve execDoc.toPart)\n'
        '  IO.println (toJson reqs).compress\n'
        '  return 0\n'
        f'-- replay-run: {run_tag}\n'
    )
    (manual_dir_project / "lakefile.toml").write_text(
        (manual_dir_project / "lakefile.toml").read_text()
        + '[[lean_lib]]\nname = "Aux"\nsrcDir = "aux"\nroots = ["ReplayFixture", "Aux"]\nglobs = ["Aux"]\n'
        + '[[lean_exe]]\nname = "cli-decoy"\nsrcDir = "cli"\nroot = "ReplayFixture.ForeignOnly"\n'
        + '[[lean_exe]]\nname = "exec-chapter"\nsrcDir = "cli"\nroot = "ExecChapter"\nsupportInterpreter = true\n'
    )
    # Build both executables in a single Lake invocation.
    lake(manual_dir_project, "build", "replay-main", "exec-chapter")
    replay_exe(manual_dir_project, "fixture-bundle", "manual-bundle.json", "manual")
    vbp(manual_dir_project, "build",
        "--rosetta-bundle", "manual-bundle.json", "--output", "manual-site")
    assert MARKER in (manual_dir_project / "manual-site/html-multi/index.html").read_text()
    # Verify `vbp build` ignores unrelated `lean_exe cli-decoy` (`cli/`), while
    # `resolveSourceForPart` without an active build target reports ambiguity
    # when BOTH `lean_lib ReplayFixture` (`manual/`) and `lean_exe cli-decoy`
    # (`cli/`) claim `ReplayFixture.ForeignOnly` and both files exist on disk.
    (manual_dir_project / "CheckManualActiveTarget.lean").write_text(
        'import VersoBlueprint\n'
        'import VersoBlueprint.Rosetta.Analysis\n'
        'import ReplayFixture.ForeignOnly\n'
        'open Lean Informal.RosettaReplay Informal.RosettaAnalysis\n'
        'def main : IO UInt32 := do\n'
        '  let resolve ← IO.ofExcept (← resolveSourceForPart ReplayFixture.foreignOnlyPart)\n'
        '  let reqs ← IO.ofExcept (collectRosettaRequests resolve ReplayFixture.foreignOnlyPart)\n'
        '  IO.println (toJson reqs).compress\n'
        '  return 0\n'
    )
    lake(manual_dir_project, "lean", "CheckManualActiveTarget.lean", "--", "--run",
         "CheckManualActiveTarget.lean", expected=1, error="ambiguous authored source")
    # Once `cli/ReplayFixture/ForeignOnly.lean` is absent, automatic discovery
    # resolves `foreignOnlyPart` strictly to `manual/ReplayFixture/ForeignOnly.lean`,
    # ignoring BOTH the inactive root copy AND `aux/ReplayFixture/ForeignOnly.lean`.
    (manual_dir_project / "cli/ReplayFixture/ForeignOnly.lean").unlink()
    active_out = lake(manual_dir_project, "lean", "CheckManualActiveTarget.lean", "--", "--run",
                      "CheckManualActiveTarget.lean")
    active_reqs = json.loads(active_out.strip().splitlines()[-1])
    expected_manual_uri = (manual_dir_project / "manual/ReplayFixture/ForeignOnly.lean").resolve().as_uri()
    assert len(active_reqs) == 4, active_reqs
    for req in active_reqs:
        for origin in req["origins"]:
            assert origin["uri"] == expected_manual_uri, (origin["uri"], expected_manual_uri)
    # Verify an executable-root chapter (`cli/ExecChapter.lean`) resolves
    # automatically through LakeWorkspace target ownership.
    exec_out = run_cmd(manual_dir_project, [str(manual_dir_project / ".lake/build/bin/exec-chapter")])
    exec_reqs = json.loads(exec_out.strip().splitlines()[-1])
    expected_exec_uri = (manual_dir_project / "cli/ExecChapter.lean").resolve().as_uri()
    assert len(exec_reqs) == 1, exec_reqs
    for origin in exec_reqs[0]["origins"]:
        assert origin["uri"] == expected_exec_uri, (origin["uri"], expected_exec_uri)

    (manual_dir_project / "manual-foreign-only.json").write_bytes(foreign_only_bundle_bytes)
    vbp(manual_dir_project, "build",
        "--site", "ReplayFixture.ForeignOnlySite:ReplayFixture.foreignOnlySite",
        "--output", "manual-foreign-only-site",
        "--rosetta-bundle", "manual-foreign-only.json")
    assert MARKER in (manual_dir_project / "manual-foreign-only-site/html-multi/index.html").read_text()
    # Remove the inactive root copy before running standalone stale-source tests below.
    shutil.rmtree(manual_dir_project / "ReplayFixture")

    # Stale source controls on replay (without rebuilding the compiled executable):
    plain_file = manual_dir_project / "manual/ReplayFixture/Plain.lean"
    saved_plain_text = plain_file.read_text()
    for mutated in (
        "-- truncated\n",
        saved_plain_text.replace('{lspRef "step-ref" (context := "rust-values")}[`step`]',
                                 '{lspRef "step-ref" (context := "rust-values")}[`steps`]', 1),
        saved_plain_text.replace("Check missing_name.", "Check missing_name. Check nat.", 1),
        saved_plain_text.replace('```lspCode "body" (context := "rust-values")',
                                 '```lspCode "body" (context := "rust-decoys")', 1),
        saved_plain_text.replace('{lspRef "step-ref" (context := "rust-values")}[`step`]',
                                 '{lspRef "other-ref" (context := "rust-values")}[`step`]', 1),
    ):
        assert mutated != saved_plain_text
        plain_file.write_text(mutated)
        replay_exe(manual_dir_project,
                   "--rosetta-bundle", "manual-bundle.json",
                   "--rosetta-source-dir", "manual",
                   "--rosetta-package-src-dir", f"RosettaReplayFixture={manual_dir_project / 'manual'}",
                   "--output", "rejected-stale-src",
                   expected=1, error="stale or modified source")
        assert not (manual_dir_project / "rejected-stale-src").exists()

    # Decoy hijack prevention: if `manual/ReplayFixture/Plain.lean` is stale while
    # a same-named `cli/ReplayFixture/Plain.lean` decoy holds the old compiled text,
    # standalone source resolution MUST fail as ambiguous.
    cli_plain_decoy = manual_dir_project / "cli/ReplayFixture/Plain.lean"
    cli_plain_decoy.write_text(saved_plain_text)
    plain_file.write_text("-- stale manual copy\n")
    replay_exe(manual_dir_project,
               "--rosetta-bundle", "manual-bundle.json",
               "--rosetta-source-dir", "manual",
               "--rosetta-source-dir", "cli",
               "--rosetta-package-src-dir", f"RosettaReplayFixture={manual_dir_project / 'manual'}",
               "--rosetta-package-src-dir", f"RosettaReplayFixture={manual_dir_project / 'cli'}",
               "--output", "rejected-hijack",
               expected=1, error="ambiguous authored source")
    assert not (manual_dir_project / "rejected-hijack").exists()
    cli_plain_decoy.unlink()
    plain_file.write_text(saved_plain_text)

    # Symlink escape control: symlinking a referenced module file (`Plain.lean`)
    # outside `srcDir` must be rejected by `resolveBlueprintModuleSources`.
    escape_target = manual_dir_project / "outside-plain.lean"
    escape_target.write_text(saved_plain_text)
    plain_file.unlink()
    plain_file.symlink_to(escape_target)
    vbp(manual_dir_project, "build",
        "--rosetta-bundle", "manual-bundle.json", "--output", "rejected-escape",
        expected=1, error="escapes source directory")
    assert not (manual_dir_project / "rejected-escape").exists()


def check_gen_collision(
    gen_collision_dir: Path,
    run_tag: str,
    packages_dir: Path,
    manifest_bytes: bytes,
    gen_bundle_json: str,
) -> None:
    """Verify `vbp build` disambiguates its own selected site library
    (`manual/ManualLib/Site.lean`) even when a decoy executable owns a
    byte-identical `cli/ManualLib/Site.lean`."""
    (gen_collision_dir / "manual/ManualLib").mkdir(parents=True)
    (gen_collision_dir / "cli/ManualLib").mkdir(parents=True)
    shutil.copy(REPO / "lean-toolchain", gen_collision_dir)
    (gen_collision_dir / "lake-manifest.json").write_bytes(manifest_bytes)
    gen_src = (
        'import VersoBlueprint\n'
        'import VersoBlueprint.Site\n'
        'open Verso Verso.Genre.Manual Informal\n'
        'set_option doc.verso true\n'
        'set_option verso.blueprint.project "GenCollision"\n'
        '#docs (Genre.Manual) genDoc "Generator Chapter" :=\n'
        ':::::::\n'
        ':::definition "gen.panel"\n'
        'Tagged panel inside the active site module itself.\n'
        ':::\n'
        '```rust "gen.panel" (context := "rust-values") (key := "gen-rust")\n'
        'pub fn gen_step(x: u64) -> u64 { x }\n'
        '```\n'
        ':::::::\n'
        'def ManualLib.site : Informal.SiteBuild := fun capture args =>\n'
        '  Informal.buildSite capture genDoc.toPart args\n'
        f'-- replay-run: {run_tag}\n'
    )
    (gen_collision_dir / "manual/ManualLib/Site.lean").write_text(gen_src)
    (gen_collision_dir / "cli/ManualLib/Site.lean").write_text(gen_src)
    (gen_collision_dir / "lakefile.toml").write_text(
        'name = "GenCollision"\n'
        f'packagesDir = {json.dumps(str(packages_dir), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[lean_lib]]\nname = "ManualLib"\nsrcDir = "manual"\n'
        '[[lean_exe]]\nname = "docs-decoy"\nsrcDir = "cli"\nroot = "ManualLib.Site"\n'
    )
    (gen_collision_dir / "gen-bundle.json").write_text(gen_bundle_json)
    vbp(gen_collision_dir, "build", "--rosetta-bundle", "gen-bundle.json", "--output", "gen-site")
    assert MARKER in (gen_collision_dir / "gen-site/html-multi/index.html").read_text()


def check_loose_driver(
    loose_dir: Path,
    run_tag: str,
    packages_dir: Path,
    manifest_bytes: bytes,
    gen_bundle_json: str,
) -> None:
    """A site module that imports a separate library chapter module with custom
    `srcDir = "manual"` resolves the imported chapter cleanly without needing
    a top-level Main file."""
    (loose_dir / "manual/ManualLib").mkdir(parents=True)
    shutil.copy(REPO / "lean-toolchain", loose_dir)
    (loose_dir / "lake-manifest.json").write_bytes(manifest_bytes)
    (loose_dir / "manual/ManualLib/Chapter.lean").write_text(
        'import VersoBlueprint\n'
        'open Verso Verso.Genre.Manual Informal\n'
        'set_option doc.verso true\n'
        'set_option verso.blueprint.project "LooseDriver"\n'
        '#docs (Genre.Manual) looseDoc "Library Chapter" :=\n'
        ':::::::\n'
        ':::definition "loose.panel"\n'
        'Tagged panel inside library module manual/ManualLib/Chapter.lean.\n'
        ':::\n'
        '```rust "loose.panel" (context := "rust-values") (key := "gen-rust")\n'
        'pub fn gen_step(x: u64) -> u64 { x }\n'
        '```\n'
        ':::::::\n'
        f'-- replay-run: {run_tag}\n'
    )
    (loose_dir / "manual/ManualLib/Site.lean").write_text(
        'import ManualLib.Chapter\n'
        'import VersoBlueprint.Site\n'
        'def ManualLib.site : Informal.SiteBuild := fun capture args =>\n'
        '  Informal.buildSite capture looseDoc.toPart args\n'
    )
    (loose_dir / "lakefile.toml").write_text(
        'name = "LooseDriver"\n'
        f'packagesDir = {json.dumps(str(packages_dir), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[lean_lib]]\nname = "ManualLib"\nsrcDir = "manual"\n'
    )
    (loose_dir / "gen-bundle.json").write_text(gen_bundle_json)
    vbp(loose_dir, "build", "--rosetta-bundle", "gen-bundle.json", "--output", "loose-site")
    assert MARKER in (loose_dir / "loose-site/html-multi/index.html").read_text()


def check(
    project: Path,
    second_project: Path,
    manual_dir_project: Path,
    gen_collision_dir: Path,
    loose_dir: Path,
    sibling_root: Path,
    fallback_packages_dir: Path,
) -> None:
    t_total_start = time.monotonic()
    repo_packages = REPO / ".lake/packages"
    use_prebuilt_manifest = repo_packages.is_dir() and (REPO / "lake-manifest.json").is_file()
    if use_prebuilt_manifest:
        # Reuse REPO's populated `.lake/packages` read-only via synthesized
        # manifests — zero 956MB copy and zero `lake update` mutation.
        packages_dir = repo_packages
    else:
        packages_dir = fallback_packages_dir
        packages_dir.mkdir(parents=True, exist_ok=True)

    run_tag = project.name
    populate_fixture_project(project, run_tag, packages_dir)
    if use_prebuilt_manifest:
        write_path_manifest(project, packages_dir)
    else:
        lake(project, "update", "VersoBlueprint")

    jobs = resolve_worker_count(6)

    def prepare_primary_project() -> tuple[str, str, str, bytes, bytes, str, bytes, bytes, str]:
        lake(project, "build", "replay-main")
        vbp(project, "discover")
        bundle_path = "saved analysis.json"
        panels_bundle = "foreign panels.json"
        panels_plan = "foreign-panels-plan.json"
        foreign_only_bundle = "foreign-only.json"
        replay_exe(project, "fixture-bundle", bundle_path)
        replay_exe(project, "foreign-panels-plan", panels_plan)
        replay_exe(project, "foreign-panels-bundle", panels_bundle)
        replay_exe(project, "foreign-only-bundle", foreign_only_bundle)

        panels_data = json.loads((project / panels_bundle).read_text())
        assert panels_data["formatRevision"] == 3, panels_data["formatRevision"]
        assert len(panels_data["requests"]) == 5, len(panels_data["requests"])
        for snap in panels_data["requests"]:
            assert "origins" not in snap and "request" not in snap, snap
        panels_plan_data = json.loads((project / panels_plan).read_text())
        assert len(panels_plan_data) == 5, len(panels_plan_data)
        expected_project_uri = (project / "ReplayFixture/ForeignPanels.lean").resolve().as_uri()
        for req in panels_plan_data:
            for origin in req["origins"]:
                assert origin["uri"] == expected_project_uri, (req["kind"], origin["uri"], expected_project_uri)

        gen_bundle = {
            "formatRevision": 3,
            "contexts": [{
                "key": "rust-values", "languageId": "rust",
                "diagnosticCoverage": "Synthetic generator fixture",
                "completion": None, "generatedDiagnostics": [],
            }],
            "requests": [{
                "key": json.dumps(["rust-values", "gen-rust"], separators=(",", ":")),
                "context": "rust-values", "kind": "code",
                "text": "pub fn gen_step(x: u64) -> u64 { x }\n", "languageId": "rust",
                "tokens": panels_data["requests"][0]["tokens"],
                "diagnostics": [{
                    "range": {"start": {"line": 0, "character": 0}, "end": {"line": 0, "character": 1}},
                    "message": MARKER,
                }],
                "queries": [],
            }],
        }
        return (
            bundle_path,
            panels_bundle,
            expected_project_uri,
            (project / "lake-manifest.json").read_bytes(),
            (project / "ReplayFixture/Blueprint.lean").read_bytes(),
            json.dumps(gen_bundle),
            (project / panels_bundle).read_bytes(),
            (project / foreign_only_bundle).read_bytes(),
            run_tag,
        )

    def run_timed(name: str, fn) -> tuple[str, float, BaseException | None]:
        t0 = time.monotonic()
        try:
            fn()
        except BaseException as err:
            return name, time.monotonic() - t0, err
        return name, time.monotonic() - t0, None

    failures: list[tuple[str, float, BaseException]] = []
    if jobs == 1:
        t0 = time.monotonic()
        (
            bundle_path,
            panels_bundle,
            expected_project_uri,
            manifest_bytes,
            first_blueprint_bytes,
            gen_bundle_json,
            panels_bundle_bytes,
            foreign_only_bundle_bytes,
            _,
        ) = prepare_primary_project()
        print(f"[check-vbp-replay] PASS ({time.monotonic() - t0:6.2f}s) primary-setup", flush=True)
        stage_tasks = [
            ("primary-replays", lambda: check_primary_project_replays(project, bundle_path, panels_bundle)),
            ("second-relocation", lambda: check_second_checkout_relocation(
                second_project, run_tag, packages_dir, manifest_bytes, first_blueprint_bytes,
                expected_project_uri, panels_bundle_bytes, foreign_only_bundle_bytes,
            )),
            ("manual-src-dir", lambda: check_manual_src_dir_and_stale_controls(
                manual_dir_project, run_tag, packages_dir, manifest_bytes, foreign_only_bundle_bytes,
            )),
            ("gen-collision", lambda: check_gen_collision(
                gen_collision_dir, run_tag, packages_dir, manifest_bytes, gen_bundle_json,
            )),
            ("loose-driver", lambda: check_loose_driver(
                loose_dir, run_tag, packages_dir, manifest_bytes, gen_bundle_json,
            )),
            ("sibling-path-dep", lambda: check_sibling_path_dependency(
                sibling_root, run_tag, packages_dir, use_prebuilt_manifest,
            )),
        ]
        for name, fn in stage_tasks:
            r_name, elapsed, err = run_timed(name, fn)
            if err is None:
                print(f"[check-vbp-replay] PASS ({elapsed:6.2f}s) {r_name}", flush=True)
            else:
                print(f"[check-vbp-replay] FAIL ({elapsed:6.2f}s) {r_name}", flush=True)
                failures.append((r_name, elapsed, err))
    else:
        with ThreadPoolExecutor(max_workers=jobs) as executor:
            # Start independent sibling path-dep immediately alongside primary setup.
            sibling_future = executor.submit(
                run_timed,
                "sibling-path-dep",
                lambda: check_sibling_path_dependency(sibling_root, run_tag, packages_dir, use_prebuilt_manifest),
            )
            t0 = time.monotonic()
            (
                bundle_path,
                panels_bundle,
                expected_project_uri,
                manifest_bytes,
                first_blueprint_bytes,
                gen_bundle_json,
                panels_bundle_bytes,
                foreign_only_bundle_bytes,
                _,
            ) = prepare_primary_project()
            print(f"[check-vbp-replay] PASS ({time.monotonic() - t0:6.2f}s) primary-setup", flush=True)

            # Submit longest independent checkouts first for minimal makespan.
            futures = [
                sibling_future,
                executor.submit(
                    run_timed,
                    "primary-replays",
                    lambda: check_primary_project_replays(project, bundle_path, panels_bundle),
                ),
                executor.submit(
                    run_timed,
                    "manual-src-dir",
                    lambda: check_manual_src_dir_and_stale_controls(
                        manual_dir_project, run_tag, packages_dir, manifest_bytes, foreign_only_bundle_bytes,
                    ),
                ),
                executor.submit(
                    run_timed,
                    "second-relocation",
                    lambda: check_second_checkout_relocation(
                        second_project, run_tag, packages_dir, manifest_bytes, first_blueprint_bytes,
                        expected_project_uri, panels_bundle_bytes, foreign_only_bundle_bytes,
                    ),
                ),
                executor.submit(
                    run_timed,
                    "gen-collision",
                    lambda: check_gen_collision(
                        gen_collision_dir, run_tag, packages_dir, manifest_bytes, gen_bundle_json,
                    ),
                ),
                executor.submit(
                    run_timed,
                    "loose-driver",
                    lambda: check_loose_driver(
                        loose_dir, run_tag, packages_dir, manifest_bytes, gen_bundle_json,
                    ),
                ),
            ]
            for future in as_completed(futures):
                r_name, elapsed, err = future.result()
                if err is None:
                    print(f"[check-vbp-replay] PASS ({elapsed:6.2f}s) {r_name}", flush=True)
                else:
                    print(f"[check-vbp-replay] FAIL ({elapsed:6.2f}s) {r_name}", flush=True)
                    failures.append((r_name, elapsed, err))

    total_elapsed = time.monotonic() - t_total_start
    print(
        f"[check-vbp-replay] completed in {total_elapsed:.2f}s (jobs={jobs}, failed={len(failures)})",
        flush=True,
    )
    if failures:
        for r_name, elapsed, err in failures:
            print(f"\n=== FAIL: {r_name} ({elapsed:.2f}s) ===\n{err}", file=sys.stderr)
        raise SystemExit(1)


if __name__ == "__main__":
    with (
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-a-") as temp_a,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-b-") as temp_b,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-m-") as temp_m,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-g-") as temp_g,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-l-") as temp_l,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-s-") as temp_s,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-pkgs-") as temp_pkgs,
    ):
        check(
            Path(temp_a),
            Path(temp_b),
            Path(temp_m),
            Path(temp_g),
            Path(temp_l),
            Path(temp_s),
            Path(temp_pkgs),
        )
    print("Downstream vbp build replays Rosetta bundles, relocates across checkouts, isolates graft IDs, and rejects invalid inputs.")
