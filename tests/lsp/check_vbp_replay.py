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


def populate_fixture_project(
    project: Path, run_tag: str, packages_dir: Path, src_dir: str = "."
) -> None:
    shutil.copy(REPO / "lean-toolchain", project)
    # Give the consumer its own modules, distinct from VBP's test library.
    # Both temp checkouts in one run share the exact same `run_tag` so their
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


def seed_packages_dir(packages_dir: Path) -> None:
    repo_packages = REPO / ".lake/packages"
    if repo_packages.is_dir():
        shutil.copytree(repo_packages, packages_dir, symlinks=True, dirs_exist_ok=True)
    else:
        packages_dir.mkdir(parents=True, exist_ok=True)


def check(project: Path, second_project: Path, manual_dir_project: Path, packages_dir: Path) -> None:
    seed_packages_dir(packages_dir)
    run_tag = project.name
    populate_fixture_project(project, run_tag, packages_dir)

    def run_cmd(cwd: Path, command: list[str], expected: int = 0, error: str = "") -> str:
        result = subprocess.run(command, cwd=cwd, text=True, capture_output=True)
        assert result.returncode == expected and error in result.stderr, (
            command, result.returncode, result.stdout, result.stderr
        )
        return result.stdout

    def lake(cwd: Path, *args: str, expected: int = 0, error: str = "") -> str:
        return run_cmd(
            cwd, [str(REPO / "scripts/lean-low-priority"), "lake", *args],
            expected=expected, error=error,
        )

    def replay_exe(cwd: Path, *args: str, expected: int = 0, error: str = "") -> str:
        return run_cmd(
            cwd, [str(cwd / ".lake/build/bin/replay-main"), *args],
            expected=expected, error=error,
        )

    lake(project, "update", "VersoBlueprint")
    lake(project, "build", "replay-main")
    lake(project, "exe", "vbp", "discover")
    bundle_path = "saved analysis.json"
    replay_exe(project, "fixture-bundle", bundle_path)
    baseline, replay = "baseline", "replay"
    lake(project, "exe", "vbp", "build", "--output", baseline)
    lake(project, "exe", "vbp", "build", "--rosetta-bundle", bundle_path, "--output", replay)
    baseline_site, replay_site = f"{baseline}/html-multi", f"{replay}/html-multi"
    assert MARKER not in (project / baseline_site / "index.html").read_text()
    assert MARKER in (project / replay_site / "index.html").read_text()
    assert MARKER in (project / replay / "tex/main.tex").read_text()
    assert json.loads(lake(project, "exe", "vbp", "check", "--site", replay_site))["ok"]
    for selector in ("labels", "work-queue", "stats"):
        before = lake(project, "exe", "vbp", "query", "--site", baseline_site, selector)
        after = lake(project, "exe", "vbp", "query", "--site", replay_site, selector)
        assert json.loads(before) == json.loads(after), selector

    # Grafted copies on the same page must have distinct occurrence IDs while
    # keeping definition links aimed at the single canonical occurrence.
    grafted = "grafted"
    replay_exe(project, "grafted", "--output", grafted, "--rosetta-bundle", bundle_path)
    grafted_site = f"{grafted}/html-multi"
    assert json.loads(lake(project, "exe", "vbp", "check", "--site", grafted_site))["ok"]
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
    panels_bundle = "foreign panels.json"
    panels_plan = "foreign-panels-plan.json"
    replay_exe(project, "foreign-panels-plan", panels_plan)
    replay_exe(project, "foreign-panels-bundle", panels_bundle)
    panels_data = json.loads((project / panels_bundle).read_text())
    assert panels_data["formatRevision"] == 3, panels_data["formatRevision"]
    assert len(panels_data["requests"]) == 5, len(panels_data["requests"])
    for snap in panels_data["requests"]:
        assert "origins" not in snap and "request" not in snap, snap
    panels_plan_data = json.loads((project / panels_plan).read_text())
    assert len(panels_plan_data) == 5, len(panels_plan_data)
    expected_project_uri = (project / "ReplayFixture/Blueprint.lean").resolve().as_uri()
    for req in panels_plan_data:
        for origin in req["origins"]:
            assert origin["uri"] == expected_project_uri, (req["kind"], origin["uri"], expected_project_uri)
    panels_base, panels_replay = "panels-baseline", "panels-replay"
    replay_exe(project, "foreign-panels", "--output", panels_base)
    replay_exe(project, "foreign-panels", "--output", panels_replay, "--rosetta-bundle", panels_bundle)
    panels_base_html = (project / panels_base / "html-multi/index.html").read_text()
    panels_replay_html = (project / panels_replay / "html-multi/index.html").read_text()
    assert MARKER not in panels_base_html
    assert "bp_rust_kw" in panels_base_html
    assert "bp_foreign_code" in panels_base_html
    assert ">C++<span class=\"bp_code_for\">" in panels_replay_html
    assert 'data-bp-owner="«lsp.foreign.panel»"' in panels_replay_html
    assert MARKER in panels_replay_html
    assert MARKER in (project / panels_replay / "tex/main.tex").read_text()
    assert json.loads(lake(project, "exe", "vbp", "check", "--site", f"{panels_replay}/html-multi"))["ok"]
    for selector in ("labels", "work-queue", "stats"):
        before = lake(project, "exe", "vbp", "query", "--site", f"{panels_base}/html-multi", selector)
        after = lake(project, "exe", "vbp", "query", "--site", f"{panels_replay}/html-multi", selector)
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
        lake(project, "exe", "vbp", "build", "--rosetta-bundle", path, "--output", "rejected",
             expected=1, error=error)
        assert not (project / "rejected").exists()
    lake(project, "exe", "vbp", "build", "--rosetta-bundle", expected=2, error="Missing filename")
    lake(project, "exe", "vbp", "build", "--rosetta-bundle", "", expected=2, error="empty path")
    lake(project, "exe", "vbp", "build", "--rosetta-bundle", bundle_path, "--rosetta-bundle", bundle_path,
         expected=2, error="may only be given once")

    # Two-checkout shared-cache relocation & portable-bundle control:
    # With relocatable `VersoRosetta.PendingRequest` origins and path-free
    # Bundle rev 3 matching (`RequestSnapshot.matchesRequest`), BOTH mixed
    # `{lspRef}` + foreign panels (`foreign-panels`) AND pure foreign panels
    # (`foreign-only`) relocate seamlessly from checkout A to checkout B even
    # when checkout B reuses checkout A's cached `.olean`s:
    # - Checkout A's saved bundles replay directly onto checkout B without re-analysis.
    # - Re-collecting requests in checkout B resolves origins strictly to checkout B's URI.
    foreign_only_bundle = "foreign-only.json"
    replay_exe(project, "foreign-only-bundle", foreign_only_bundle)
    populate_fixture_project(second_project, run_tag, packages_dir)
    shutil.copy(project / "lake-manifest.json", second_project / "lake-manifest.json")
    assert (
        (second_project / "ReplayFixture/Blueprint.lean").read_bytes()
        == (project / "ReplayFixture/Blueprint.lean").read_bytes()
    )
    lake(second_project, "build", "replay-main")
    shutil.copy(project / panels_bundle, second_project / "from-first-panels.json")
    shutil.copy(project / foreign_only_bundle, second_project / "from-first-only.json")
    replay_exe(second_project, "foreign-panels", "--output", "portable-mixed",
               "--rosetta-bundle", "from-first-panels.json")
    assert MARKER in (second_project / "portable-mixed/html-multi/index.html").read_text()
    replay_exe(second_project, "foreign-panels-plan", "second-panels-plan.json")
    replay_exe(second_project, "foreign-panels-bundle", "second-panels.json")
    second_panels_plan = json.loads((second_project / "second-panels-plan.json").read_text())
    expected_second_uri = (second_project / "ReplayFixture/Blueprint.lean").resolve().as_uri()
    assert expected_second_uri != expected_project_uri
    assert len(second_panels_plan) == 5, len(second_panels_plan)
    for req in second_panels_plan:
        for origin in req["origins"]:
            assert origin["uri"] == expected_second_uri, (origin["uri"], expected_second_uri)
    replay_exe(second_project, "foreign-panels", "--output", "second-panels-replay",
               "--rosetta-bundle", "second-panels.json")
    assert MARKER in (second_project / "second-panels-replay/html-multi/index.html").read_text()

    replay_exe(second_project, "foreign-only", "--output", "portable-only",
               "--rosetta-bundle", "from-first-only.json")
    second_html = (second_project / "portable-only/html-multi/index.html").read_text()
    assert MARKER in second_html
    assert "Isabelle code for" in second_html

    # Custom `srcDir = "manual"` consumer (like HOListic) sharing the exact same
    # `run_tag` bytes as `project` (`srcDir = "."`), plus:
    # - an inactive byte-identical copy at the package root (`ReplayFixture/Blueprint.lean`)
    # - an unrelated `lean_lib Aux` (`srcDir = "aux"`) containing a byte-identical
    #   `aux/ReplayFixture/Blueprint.lean`
    # - an unrelated `cli/` executable target with a same-named decoy module
    # - a `lean_exe exec-chapter` (`srcDir = "cli"`, `root = "ExecChapter"`) whose
    #   root file itself contains a tagged Rust panel.
    # Lake target ownership selects `manual/ReplayFixture/Blueprint.lean` for
    # `ReplayFixture.Blueprint` (ignoring root, `aux/`, and `cli-decoy`) AND
    # resolves `ExecChapter` automatically to `cli/ExecChapter.lean`.
    populate_fixture_project(manual_dir_project, run_tag, packages_dir, src_dir="manual")
    shutil.copy(project / "lake-manifest.json", manual_dir_project / "lake-manifest.json")
    (manual_dir_project / "ReplayFixture").mkdir(parents=True)
    shutil.copy(
        manual_dir_project / "manual/ReplayFixture/Blueprint.lean",
        manual_dir_project / "ReplayFixture/Blueprint.lean",
    )
    (manual_dir_project / "aux/ReplayFixture").mkdir(parents=True)
    (manual_dir_project / "aux/Aux.lean").write_text("def auxHelper : Nat := 1\n")
    shutil.copy(
        manual_dir_project / "manual/ReplayFixture/Blueprint.lean",
        manual_dir_project / "aux/ReplayFixture/Blueprint.lean",
    )
    (manual_dir_project / "cli/ReplayFixture").mkdir(parents=True)
    (manual_dir_project / "cli/ReplayFixture/Blueprint.lean").write_text("-- unrelated cli decoy\n")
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
        + '[[lean_exe]]\nname = "cli-decoy"\nsrcDir = "cli"\nroot = "ReplayFixture.Blueprint"\n'
        + '[[lean_exe]]\nname = "exec-chapter"\nsrcDir = "cli"\nroot = "ExecChapter"\nsupportInterpreter = true\n'
    )
    # Build bundle resolving from `manual`.
    (manual_dir_project / "MakeManualBundle.lean").write_text(
        'import VersoBlueprint\n'
        'import ReplayFixture.Blueprint\n'
        'open Lean Rosetta Informal.RosettaReplay\n'
        'def main (args : List String) : IO UInt32 := do\n'
        '  let [out] := args | return 2\n'
        '  let dirs ← defaultReplaySourceDirs #["manual"]\n'
        '  let resolve ← IO.ofExcept (← (resolveBlueprintModuleSources dirs ReplayFixture.blueprintDocument.text).run)\n'
        '  let reqs ← IO.ofExcept (collectRosettaRequests resolve ReplayFixture.blueprintDocument.text)\n'
        '  let mut bundle : Bundle := { contexts := #[], requests := #[] }\n'
        '  for req in reqs do\n'
        '    let lang := if req.context.startsWith "rust" then "rust" else "coq"\n'
        '    let diag : Lsp.Diagnostic := { range := ⟨⟨0, 0⟩, ⟨0, 1⟩⟩, message := "Saved Rosetta fixture diagnostic" }\n'
        '    bundle := { bundle with requests := bundle.requests.push {\n'
        '      key := req.key, context := req.context, kind := req.kind, text := req.text,\n'
        '      languageId := lang, tokens := .ok #[],\n'
        '      diagnostics := if req.kind == .code then #[diag] else #[], queries := #[] } }\n'
        '    unless bundle.contexts.any (·.key == req.context) do\n'
        '      bundle := { bundle with contexts := bundle.contexts.push {\n'
        '        key := req.context, languageId := lang, diagnosticCoverage := "manual",\n'
        '        completion := .null, generatedDiagnostics := #[] } }\n'
        '  IO.FS.writeFile out (toJson bundle).compress\n'
        '  return 0\n'
    )
    lake(manual_dir_project, "build", "replay-main")
    lake(manual_dir_project, "lean", "MakeManualBundle.lean", "--", "--run",
         "MakeManualBundle.lean", "manual-bundle.json")
    lake(manual_dir_project, "exe", "vbp", "build",
         "--rosetta-bundle", "manual-bundle.json", "--output", "manual-site")
    assert MARKER in (manual_dir_project / "manual-site/html-multi/index.html").read_text()
    # Verify `vbp build` disambiguates via the active generator executable
    # (`BlueprintMain.lean`), ignoring unrelated `cli-decoy`, while
    # `resolveSourceForPart` without an active build target reports ambiguity
    # when BOTH `lean_lib ReplayFixture` (`manual/`) and `lean_exe cli-decoy`
    # (`cli/`) claim `ReplayFixture.Blueprint` and both files exist on disk.
    (manual_dir_project / "CheckManualActiveTarget.lean").write_text(
        'import VersoBlueprint\n'
        'import VersoBlueprint.Rosetta.Analysis\n'
        'import ReplayFixture.Blueprint\n'
        'open Lean Informal.RosettaReplay Informal.RosettaAnalysis\n'
        'def main : IO UInt32 := do\n'
        '  let resolve ← IO.ofExcept (← resolveSourceForPart ReplayFixture.foreignOnlyDocument.text)\n'
        '  let reqs ← IO.ofExcept (collectRosettaRequests resolve ReplayFixture.foreignOnlyDocument.text)\n'
        '  IO.println (toJson reqs).compress\n'
        '  return 0\n'
    )
    lake(manual_dir_project, "lean", "CheckManualActiveTarget.lean", "--", "--run",
         "CheckManualActiveTarget.lean", expected=1, error="ambiguous authored source")
    # Once `cli/ReplayFixture/Blueprint.lean` is absent, automatic discovery
    # resolves `foreignOnlyDocument` strictly to `manual/ReplayFixture/Blueprint.lean`,
    # ignoring BOTH the inactive root copy AND `aux/ReplayFixture/Blueprint.lean`
    # (whose `Aux` library has `roots = ["ReplayFixture", "Aux"]`, `globs = ["Aux"]`).
    (manual_dir_project / "cli/ReplayFixture/Blueprint.lean").unlink()
    active_out = lake(manual_dir_project, "lean", "CheckManualActiveTarget.lean", "--", "--run",
                      "CheckManualActiveTarget.lean")
    active_reqs = json.loads(active_out.strip().splitlines()[-1])
    expected_manual_uri = (manual_dir_project / "manual/ReplayFixture/Blueprint.lean").resolve().as_uri()
    assert len(active_reqs) == 4, active_reqs
    for req in active_reqs:
        for origin in req["origins"]:
            assert origin["uri"] == expected_manual_uri, (origin["uri"], expected_manual_uri)
    # Also verify an executable-root chapter (`cli/ExecChapter.lean`) resolves
    # automatically through LakeWorkspace target ownership, and that `vbp build`
    # disambiguates its own selected generator (`BlueprintMain.lean`) even when
    # a library also owns a byte-identical `manual/BlueprintMain.lean`.
    lake(manual_dir_project, "build", "exec-chapter")
    exec_out = run_cmd(manual_dir_project, [str(manual_dir_project / ".lake/build/bin/exec-chapter")])
    exec_reqs = json.loads(exec_out.strip().splitlines()[-1])
    expected_exec_uri = (manual_dir_project / "cli/ExecChapter.lean").resolve().as_uri()
    assert len(exec_reqs) == 1, exec_reqs
    for origin in exec_reqs[0]["origins"]:
        assert origin["uri"] == expected_exec_uri, (origin["uri"], expected_exec_uri)
    gen_collision_dir = manual_dir_project / "gen-collision"
    (gen_collision_dir / "manual").mkdir(parents=True)
    shutil.copy(REPO / "lean-toolchain", gen_collision_dir)
    shutil.copy(project / "lake-manifest.json", gen_collision_dir / "lake-manifest.json")
    gen_src = (
        'import VersoBlueprint\n'
        'open Verso Verso.Genre.Manual Informal\n'
        'set_option doc.verso true\n'
        'set_option verso.blueprint.project "GenCollision"\n'
        '#docs (Genre.Manual) genDoc "Generator Chapter" :=\n'
        ':::::::\n'
        ':::definition "gen.panel"\n'
        'Tagged panel inside the active generator itself.\n'
        ':::\n'
        '```rust "gen.panel" (context := "rust-values") (key := "gen-rust")\n'
        'pub fn gen_step(x: u64) -> u64 { x }\n'
        '```\n'
        ':::::::\n'
        'def genModel : Informal.RenderModel := blueprint_render_model%\n'
        'def main (args : List String) : IO UInt32 :=\n'
        '  Informal.PreviewManifest.blueprintMainWithPreviewData genDoc.toPart args\n'
        '    (extensionImpls := by exact extension_impls%)\n'
        '    (model := genModel)\n'
        f'-- replay-run: {run_tag}\n'
    )
    (gen_collision_dir / "BlueprintMain.lean").write_text(gen_src)
    (gen_collision_dir / "manual/BlueprintMain.lean").write_text(gen_src)
    (gen_collision_dir / "lakefile.toml").write_text(
        'name = "GenCollision"\n'
        f'packagesDir = {json.dumps(str(packages_dir), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[lean_lib]]\nname = "ManualLib"\nsrcDir = "manual"\nroots = ["BlueprintMain"]\n'
        '[[lean_exe]]\nname = "docs"\nroot = "BlueprintMain"\n'
    )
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
            "diagnostics": [{"range": {"start": {"line": 0, "character": 0}, "end": {"line": 0, "character": 1}},
                             "message": MARKER}],
            "queries": [],
        }],
    }
    (gen_collision_dir / "gen-bundle.json").write_text(json.dumps(gen_bundle))
    lake(gen_collision_dir, "exe", "vbp", "build", "--rosetta-bundle", "gen-bundle.json", "--output", "gen-site")
    assert MARKER in (gen_collision_dir / "gen-site/html-multi/index.html").read_text()
    # Loose generator script without a declared `lean_exe` importing a library
    # module with the same filename stem (`manual/BlueprintMain.lean`) must not
    # claim the library module's identity.
    loose_dir = manual_dir_project / "loose-driver"
    (loose_dir / "manual").mkdir(parents=True)
    shutil.copy(REPO / "lean-toolchain", loose_dir)
    shutil.copy(project / "lake-manifest.json", loose_dir / "lake-manifest.json")
    (loose_dir / "manual/BlueprintMain.lean").write_text(
        'import VersoBlueprint\n'
        'open Verso Verso.Genre.Manual Informal\n'
        'set_option doc.verso true\n'
        'set_option verso.blueprint.project "LooseDriver"\n'
        '#docs (Genre.Manual) looseDoc "Library Chapter" :=\n'
        ':::::::\n'
        ':::definition "loose.panel"\n'
        'Tagged panel inside library module manual/BlueprintMain.lean.\n'
        ':::\n'
        '```rust "loose.panel" (context := "rust-values") (key := "gen-rust")\n'
        'pub fn gen_step(x: u64) -> u64 { x }\n'
        '```\n'
        ':::::::\n'
        'def looseModel : Informal.RenderModel := blueprint_render_model%\n'
        f'-- replay-run: {run_tag}\n'
    )
    (loose_dir / "BlueprintMain.lean").write_text(
        'import BlueprintMain\n'
        'def main (args : List String) : IO UInt32 :=\n'
        '  Informal.PreviewManifest.blueprintMainWithPreviewData looseDoc.toPart args\n'
        '    (extensionImpls := by exact extension_impls%)\n'
        '    (model := looseModel)\n'
    )
    (loose_dir / "lakefile.toml").write_text(
        'name = "LooseDriver"\n'
        f'packagesDir = {json.dumps(str(packages_dir), ensure_ascii=False)}\n'
        '[[require]]\nname = "VersoBlueprint"\n'
        f'path = {json.dumps(str(REPO), ensure_ascii=False)}\n'
        '[[lean_lib]]\nname = "ManualLib"\nsrcDir = "manual"\nroots = ["BlueprintMain"]\n'
    )
    shutil.copy(gen_collision_dir / "gen-bundle.json", loose_dir / "gen-bundle.json")
    lake(loose_dir, "exe", "vbp", "build", "--rosetta-bundle", "gen-bundle.json", "--output", "loose-site")
    assert MARKER in (loose_dir / "loose-site/html-multi/index.html").read_text()
    shutil.copy(project / foreign_only_bundle, manual_dir_project / "manual-foreign-only.json")
    replay_exe(manual_dir_project, "foreign-only", "--output", "manual-foreign-only-site",
               "--rosetta-bundle", "manual-foreign-only.json",
               "--rosetta-source-dir", "manual",
               "--rosetta-package-src-dir", f"RosettaReplayFixture={manual_dir_project / 'manual'}")
    assert MARKER in (manual_dir_project / "manual-foreign-only-site/html-multi/index.html").read_text()
    # Remove the inactive root copy before running standalone stale-source tests below.
    shutil.rmtree(manual_dir_project / "ReplayFixture")

    # Stale source controls on replay (without rebuilding the compiled executable):
    # 1. Truncating the chapter to 1 line fails replay.
    # 2. Suffix-editing an `{lspRef}` body (`[`step`]` -> `[`steps`]`) fails replay.
    # 3. Appending trailing tokens to an `lspCode` line fails replay.
    # 4. Editing a standalone `lspCode` header context fails replay.
    # 5. Editing a standalone `{lspRef}` key fails replay.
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
    # standalone source resolution MUST fail as ambiguous instead of silently
    # resolving to `cli/ReplayFixture/Plain.lean`.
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

    # Sibling path-dependency control: a foreign-code chapter inside `../dep-pkg`
    # must compile cleanly when built from a sibling consumer checkout (not fail
    # with `outside the workspace directory`) and resolve strictly to `dep-pkg`.
    sibling_dep = manual_dir_project / "dep-pkg"
    sibling_consumer = manual_dir_project / "consumer-pkg"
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

    # Symlink escape control: symlinking a referenced module file (`Plain.lean`)
    # outside `srcDir` must be rejected by `resolveBlueprintModuleSources`.
    escape_target = manual_dir_project / "outside-plain.lean"
    escape_target.write_text((manual_dir_project / "manual/ReplayFixture/Plain.lean").read_text())
    (manual_dir_project / "manual/ReplayFixture/Plain.lean").unlink()
    (manual_dir_project / "manual/ReplayFixture/Plain.lean").symlink_to(escape_target)
    lake(manual_dir_project, "exe", "vbp", "build",
         "--rosetta-bundle", "manual-bundle.json", "--output", "rejected-escape",
         expected=1, error="escapes source directory")
    assert not (manual_dir_project / "rejected-escape").exists()

    # Negative control: changing a tagged fence's declared language in the same
    # file (rust -> rocq, identical text/key/context/source offsets) must reject
    # replay of the saved Rust bundle before writing output.
    blueprint_src = project / "ReplayFixture/Blueprint.lean"
    original_src = blueprint_src.read_text()
    rust_fence = '```rust "lsp.foreign.panel" (context := "rust-values") (key := "rust-panel")'
    rocq_fence = '```rocq "lsp.foreign.panel" (context := "rust-values") (key := "rust-panel")'
    assert rust_fence in original_src
    blueprint_src.write_text(original_src.replace(rust_fence, rocq_fence, 1))
    lake(project, "build", "replay-main")
    replay_exe(project, "foreign-panels", "--output", "rejected-lang", "--rosetta-bundle", panels_bundle,
               expected=1, error="does not match Rosetta analysis languageId")
    assert not (project / "rejected-lang").exists()


if __name__ == "__main__":
    with (
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-a-") as temp_a,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-b-") as temp_b,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-m-") as temp_m,
        tempfile.TemporaryDirectory(prefix="vbp-rosetta-replay-pkgs-") as temp_pkgs,
    ):
        check(Path(temp_a), Path(temp_b), Path(temp_m), Path(temp_pkgs))
    print("Downstream vbp build replays Rosetta bundles, relocates across checkouts, isolates graft IDs, and rejects invalid inputs.")
