import os
import urllib.request
from pathlib import Path

import conftest
from conftest import MULTI_SITE_REQUIRED_FILES, build_test_blueprint_site, prebuilt_site_is_current, selected_browser_types, serve_site


def test_empty_playwright_browser_option_uses_default_browser():
    assert selected_browser_types([]) == {"chromium"}


def test_missing_browser_option_uses_default_browser():
    assert selected_browser_types(None) == {"chromium"}
    assert selected_browser_types("") == {"chromium"}


def test_explicit_browser_selection_is_preserved():
    assert selected_browser_types("firefox") == {"firefox"}
    assert selected_browser_types(["chromium", "firefox"]) == {"chromium", "firefox"}


def test_static_web_asset_edit_invalidates_prebuilt_site_freshness(tmp_path, monkeypatch):
    pkg = tmp_path / "pkg"
    (pkg / "static-web").mkdir(parents=True)
    math_js = pkg / "static-web" / "math.js"
    math_js.write_text("// v1\n", encoding="utf-8")
    os.utime(math_js, (1000.0, 1000.0))

    site = tmp_path / "site"
    (site / "-verso-data").mkdir(parents=True)
    for rel in MULTI_SITE_REQUIRED_FILES:
        target = site / rel
        target.write_text("ok\n", encoding="utf-8")
        os.utime(target, (1500.0, 1500.0))

    monkeypatch.setattr(conftest, "PACKAGE_ROOT", pkg)
    monkeypatch.setattr(conftest, "_newest_site_source_mtime", None)
    assert prebuilt_site_is_current(site, MULTI_SITE_REQUIRED_FILES) is True

    math_js.write_text("// v2\n", encoding="utf-8")
    os.utime(math_js, (2000.0, 2000.0))
    monkeypatch.setattr(conftest, "_newest_site_source_mtime", None)
    assert prebuilt_site_is_current(site, MULTI_SITE_REQUIRED_FILES) is False


def test_lake_manifest_edit_invalidates_prebuilt_site_freshness(tmp_path, monkeypatch):
    pkg = tmp_path / "pkg"
    pkg.mkdir()
    manifest = pkg / "lake-manifest.json"
    manifest.write_text('{"version": "1.1.0"}\n', encoding="utf-8")
    os.utime(manifest, (1000.0, 1000.0))

    site = tmp_path / "site"
    (site / "-verso-data").mkdir(parents=True)
    for rel in MULTI_SITE_REQUIRED_FILES:
        target = site / rel
        target.write_text("ok\n", encoding="utf-8")
        os.utime(target, (1500.0, 1500.0))

    monkeypatch.setattr(conftest, "PACKAGE_ROOT", pkg)
    monkeypatch.setattr(conftest, "_newest_site_source_mtime", None)
    assert prebuilt_site_is_current(site, MULTI_SITE_REQUIRED_FILES) is True

    manifest.write_text('{"version": "1.2.0"}\n', encoding="utf-8")
    os.utime(manifest, (2000.0, 2000.0))
    monkeypatch.setattr(conftest, "_newest_site_source_mtime", None)
    assert prebuilt_site_is_current(site, MULTI_SITE_REQUIRED_FILES) is False


def test_fallback_generation_leaves_existing_served_directory_untouched(tmp_path, monkeypatch):
    existing_site = tmp_path / "canonical" / "html-multi"
    (existing_site / "-verso-data").mkdir(parents=True)
    (existing_site / "index.html").write_text("old-index", encoding="utf-8")
    (existing_site / "-verso-data" / "probe.mjs").write_text("old-probe", encoding="utf-8")

    session_root = tmp_path / "session"
    session_root.mkdir()

    def fake_run(cmd, cwd, check):
        output_root = Path(cmd[cmd.index("--output-root") + 1])
        slug = cmd[-1]
        multi = output_root / slug / "html-multi"
        (multi / "-verso-data").mkdir(parents=True)
        for rel in MULTI_SITE_REQUIRED_FILES:
            (multi / rel).write_text("new-content", encoding="utf-8")

    monkeypatch.setattr(conftest.subprocess, "run", fake_run)
    with serve_site(existing_site) as url:
        with urllib.request.urlopen(f"{url}/-verso-data/probe.mjs") as resp:
            assert resp.status == 200 and resp.read() == b"old-probe"
        generated = build_test_blueprint_site("demo_fixture", session_root=session_root)
        assert generated != existing_site
        assert (generated / "index.html").read_text(encoding="utf-8") == "new-content"
        # Existing live server must keep serving its immutable directory continuously.
        with urllib.request.urlopen(f"{url}/-verso-data/probe.mjs") as resp:
            assert resp.status == 200 and resp.read() == b"old-probe"


def test_default_single_page_fixture_ignores_canonical_dir_and_propagates_failure(tmp_path, monkeypatch):
    import subprocess
    import pytest
    import support
    import test_graph_layout_runtime as graph_mod
    from scripts.blueprint_harness_paths import canonical_test_blueprint_output_dir

    # Create a synthetic package root and populate its exact canonical single-page output dir
    # with fresh files so reverting to canonical lookup would bypass generation and fail this test.
    pkg = tmp_path / "pkg"
    (pkg / "src" / "VersoBlueprint").mkdir(parents=True)
    (pkg / "tests" / "browser").mkdir(parents=True)
    (pkg / "lakefile.lean").write_text("", encoding="utf-8")
    (pkg / "AGENTS.md").write_text("", encoding="utf-8")
    os.utime(pkg / "lakefile.lean", (1000.0, 1000.0))

    canonical_single = canonical_test_blueprint_output_dir("preview_runtime_showcase", pkg) / "html-single"
    (canonical_single / "-verso-data").mkdir(parents=True)
    for rel in graph_mod.SHOWCASE_SINGLE_REQUIRED_FILES:
        target = canonical_single / rel
        target.write_text("stale-canonical", encoding="utf-8")
        os.utime(target, (2000.0, 2000.0))

    monkeypatch.setattr(conftest, "PACKAGE_ROOT", pkg)
    monkeypatch.setattr(support, "PACKAGE_ROOT", pkg)
    monkeypatch.setattr(graph_mod, "PACKAGE_ROOT", pkg)
    monkeypatch.setattr(graph_mod, "__file__", str(pkg / "tests" / "browser" / "test_graph_layout_runtime.py"))
    monkeypatch.setattr(conftest, "_newest_site_source_mtime", None)
    monkeypatch.chdir(pkg)
    assert prebuilt_site_is_current(canonical_single, graph_mod.SHOWCASE_SINGLE_REQUIRED_FILES) is True

    session_root = tmp_path / "session"
    session_root.mkdir()
    calls = []

    def failing_run(cmd, cwd, check):
        calls.append(cmd)
        raise subprocess.CalledProcessError(returncode=1, cmd=cmd)

    monkeypatch.setattr(graph_mod.subprocess, "run", failing_run)
    with pytest.raises(subprocess.CalledProcessError):
        graph_mod.resolve_or_build_showcase_single_output(None, session_root)
    assert len(calls) == 1
    assert not (session_root / "session-single-preview_runtime_showcase").exists()
