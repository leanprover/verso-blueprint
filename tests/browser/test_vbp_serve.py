"""Cache behavior of the actual CLI server across an ordinary browser reload."""

import json
import os
import signal
import subprocess
import time

import pytest

from support import PACKAGE_ROOT, find_free_port, lake_build_lock, wait_for_server


@pytest.fixture(scope="session")
def vbp_binary():
    with lake_build_lock():
        subprocess.run(
            [PACKAGE_ROOT / "scripts/lean-low-priority", "lake", "build", "vbp"],
            cwd=PACKAGE_ROOT, check=True,
        )
    return PACKAGE_ROOT / ".lake/build/bin/vbp"


def test_preview_reload_after_same_second_publication(page, tmp_path, vbp_binary):
    site = tmp_path / "html-multi"
    (site / "-verso-data").mkdir(parents=True)
    paths = [
        "-verso-data/blueprint-manifest.json",
        "-verso-docs.json",
        "-verso-data/blueprint-html-cache.json",
        "xref.json",
    ]
    # Give both versions identical HTTP dates and enough age for heuristic caching.
    stamp = int(time.time()) - 86400

    def publish(revision):
        files = {path: json.dumps(revision) for path in paths}
        files["index.html"] = f"<!doctype html><title>{revision}</title>"
        for path, body in files.items():
            pending = site / "pending"
            pending.write_text(body, encoding="utf-8")
            os.utime(pending, (stamp, stamp))
            pending.replace(site / path)

    def check_revision(revision):
        assert page.title() == revision
        # Use the browser's normal HTTP cache. Playwright routing disables it.
        for path in paths:
            value = page.evaluate("async path => (await fetch(path)).json()", path)
            assert value == revision, path

    publish("A")
    port = find_free_port()
    url = f"http://127.0.0.1:{port}/"
    proc = subprocess.Popen(
        [PACKAGE_ROOT / "scripts/lean-low-priority", vbp_binary, "serve",
         "--site", site, "--port", str(port)],
        cwd=PACKAGE_ROOT, start_new_session=True,
    )
    try:
        wait_for_server(url, proc)
        page.goto(url)
        check_revision("A")
        probe = url + "-verso-docs.json"
        published = page.request.head(probe)
        publish("B")
        page.reload()
        check_revision("B")
        assert published.headers.get("cache-control") == "no-cache"
        revalidated = page.request.get(
            probe, headers={"If-Modified-Since": published.headers["last-modified"]},
        )
        assert revalidated.status == 200 and revalidated.json() == "B"
        # Nested multi-page chapters rely on `<base href="../"/>` to fetch root `-verso-docs.json`
        # without duplicating `-verso-docs.json` into every chapter subdirectory.
        (site / "Chapter1").mkdir(exist_ok=True)
        (site / "Chapter1" / "index.html").write_text(
            '<!doctype html><head><base href="../"/><title>Chapter 1</title></head><body>ok</body>',
            encoding="utf-8",
        )
        page.goto(url + "Chapter1/")
        nested_docs = page.evaluate('async () => (await fetch("-verso-docs.json")).json()')
        assert nested_docs == "B"
    finally:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(timeout=5)
