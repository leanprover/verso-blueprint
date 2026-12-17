from __future__ import annotations

import fcntl
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import uuid
from pathlib import Path


PACKAGE_ROOT = Path(__file__).resolve().parents[2]
LEAN_TOOLCHAIN = (PACKAGE_ROOT / "lean-toolchain").read_text(encoding="utf-8")
LEAN_LOW_PRIORITY = PACKAGE_ROOT / "scripts" / "lean-low-priority"
VBP = PACKAGE_ROOT / ".lake" / "build" / "bin" / "vbp"

MISSING_IMPORT_LAKEFILE = """import Lake
open Lake DSL

package MissingImportBlueprint
"""

MISSING_IMPORT_GENERATOR = """import MissingBlueprintDependency

def blueprintMain : IO Unit := pure ()
def main : IO Unit := blueprintMain
"""

MISSING_NEED_LAKEFILE = """import Lake
open Lake DSL

package MissingInputBlueprint

input_file missingGeneratorInput where
  path := "missing-generator-input.txt"
  text := true

lean_lib MissingInputBlueprint where
  roots := #[`MissingInputBlueprint]
  needs := #[missingGeneratorInput]
"""

MISSING_NEED_MODULE = """def witness : Nat := 1
"""

MISSING_NEED_GENERATOR = """import MissingInputBlueprint

def blueprintMain : IO Unit := pure ()
def main : IO Unit := blueprintMain
"""


def write_project(
    root: Path,
    name: str,
    lakefile: str,
    files: dict[str, str],
) -> Path:
    project = root / name
    project.mkdir()
    (project / "lean-toolchain").write_text(LEAN_TOOLCHAIN, encoding="utf-8")
    (project / "lakefile.lean").write_text(lakefile, encoding="utf-8")
    for path, contents in files.items():
        (project / path).write_text(contents, encoding="utf-8")
    return project


def assert_build_failure(
    project: Path,
    *,
    expected_protocol: str,
    expected_diagnostic: str,
) -> None:
    result = subprocess.run(
        [str(LEAN_LOW_PRIORITY), "lake", "env", str(VBP), "build"],
        cwd=project,
        check=False,
        text=True,
        capture_output=True,
    )
    if result.returncode == 0:
        raise SystemExit(f"vbp unexpectedly accepted invalid project {project.name}")
    if expected_protocol not in result.stderr:
        raise SystemExit(
            f"vbp did not preserve its build-failure protocol for {project.name}; "
            f"expected {expected_protocol!r}\n"
            f"stdout:\n{result.stdout}\n"
            f"stderr:\n{result.stderr}"
        )
    if expected_diagnostic not in result.stdout + result.stderr:
        raise SystemExit(
            f"vbp did not preserve the underlying diagnostic for {project.name}; "
            f"expected {expected_diagnostic!r}\n"
            f"stdout:\n{result.stdout}\n"
            f"stderr:\n{result.stderr}"
        )
    if (project / "_out").exists():
        raise SystemExit(
            f"vbp unexpectedly created {project / '_out'} during failing fresh build for {project.name}"
        )


def check_live_label_address_and_exit_contract(site: Path, root: Path) -> None:
    """Verify live vbp exit streams (0 ok, 1 unknown-label JSON on stdout, 2 usage error on stderr),
    frontier -> status canonical/public round-trip, uses public label echo, and relocated copied-site
    parity using an existing generated site (12 live CLI launches, no extra Lean generator)."""
    copied_site = root / "relocated-site-copy"
    shutil.copytree(site, copied_site)

    def run_cli(target_site: Path, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [str(VBP), *args[:1], "--site", str(target_site), *args[1:]],
            cwd=root,
            check=False,
            text=True,
            capture_output=True,
            timeout=30,
        )

    chk = run_cli(site, "check")
    if chk.returncode != 0 or chk.stderr or not json.loads(chk.stdout).get("ok"):
        raise SystemExit(f"vbp check failed on generated site: {chk!r}")

    # Extract a canonical structural target directly from #641's frontier --full result.
    fr_full = run_cli(site, "query", "frontier", "def:showcase.ready", "--full")
    if fr_full.returncode != 0 or fr_full.stderr:
        raise SystemExit(f"frontier --full failed: {fr_full!r}")
    fr_data = json.loads(fr_full.stdout)
    base_dep = next(d for d in fr_data["dependencies"] if d["label"] == "def:showcase.base")
    structural_base = base_dep["realization"]["key"]["node"]
    if structural_base != "«def:showcase.base»":
        raise SystemExit(f"expected structural Name «def:showcase.base», got {structural_base!r}")

    # Live frontier -> status round-trip and uses public label echo (public vs canonical byte-identical).
    r_status_pub = run_cli(site, "query", "status", "def:showcase.base")
    r_status_can = run_cli(site, "query", "status", structural_base)
    if (
        r_status_pub.returncode != 0 or r_status_pub.stderr
        or r_status_can.returncode != 0 or r_status_can.stderr
        or r_status_pub.stdout != r_status_can.stdout
        or json.loads(r_status_can.stdout).get("label") != "def:showcase.base"
    ):
        raise SystemExit(f"live status public/canonical mismatch: {r_status_pub!r} / {r_status_can!r}")

    r_uses_pub = run_cli(site, "query", "uses", "def:showcase.ready")
    r_uses_can = run_cli(site, "query", "uses", "«def:showcase.ready»")
    if (
        r_uses_pub.returncode != 0 or r_uses_pub.stderr
        or r_uses_can.returncode != 0 or r_uses_can.stderr
        or r_uses_pub.stdout != r_uses_can.stdout
        or json.loads(r_uses_can.stdout).get("label") != "def:showcase.ready"
    ):
        raise SystemExit(f"live uses public/canonical mismatch: {r_uses_pub!r} / {r_uses_can!r}")

    # Relocated copied-site parity.
    r_copied = run_cli(copied_site, "query", "status", structural_base)
    if r_copied.returncode != 0 or r_copied.stderr or r_copied.stdout != r_status_can.stdout:
        raise SystemExit(f"relocated copied-site status mismatch: {r_copied!r}")

    # Missing labels, non-canonical over-quoting, and malformed names exit 1 with stdout JSON only.
    for bad in ("missing-label", "«plain»", "««x»»"):
        r_bad = run_cli(site, "query", "status", bad)
        if r_bad.returncode != 1 or r_bad.stderr:
            raise SystemExit(f"expected exit 1 and empty stderr for status {bad!r}: {r_bad!r}")
        if json.loads(r_bad.stdout) != {"apiStability": "unstable", "error": "unknown-label", "label": bad}:
            raise SystemExit(f"unexpected unknown-label JSON for status {bad!r}: {r_bad.stdout!r}")

    # Usage/parse errors exit 2 on stderr with empty stdout.
    for bad_usage in (["bogus"], ["status"]):
        r_use = run_cli(site, "query", *bad_usage)
        if r_use.returncode != 2 or r_use.stdout or not r_use.stderr:
            raise SystemExit(f"expected exit 2 on stderr for {bad_usage}: {r_use!r}")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="verso-blueprint-vbp-failure-") as tmp:
        root = Path(tmp)
        # Argument errors must precede workspace discovery and artifact reads.
        # In particular, check must not silently audit the default site when a
        # caller misspells an option. This directory has neither Lake nor a site.
        cases = [
            (["check", "--typo"], "unexpected check argument '--typo'"),
            (["check", "--site", "missing", "extra"], "unexpected check argument 'extra'"),
            (["check", "--site", "--typo"], "expected a path after --site"),
            (["query", "--site", "", "labels"], "empty path after --site"),
            (["build", "--output", "--serve"], "expected a path after --output"),
            (["build", "--output", "  "], "empty path after --output"),
        ]
        for args, diagnostic in cases:
            result = subprocess.run(
                [str(VBP), *args], cwd=root, check=False, text=True,
                capture_output=True, timeout=10,
            )
            if result.returncode != 2 or result.stdout or diagnostic not in result.stderr:
                raise SystemExit(f"invalid CLI argument protocol for {args!r}: {result!r}")
        result = subprocess.run(
            [str(VBP), "query", "--site", "./-missing", "selectors"],
            cwd=root, check=False, text=True, capture_output=True, timeout=10,
        )
        if result.returncode != 0 or result.stderr:
            raise SystemExit(f"site-independent selector query failed: {result!r}")
        if json.loads(result.stdout).get("apiStability") != "unstable":
            raise SystemExit("selector query did not return the normal JSON protocol")

        # An invalid import reaches Lean, which returns a nonzero process exit code.
        missing_import = write_project(
            root,
            "missing-import",
            MISSING_IMPORT_LAKEFILE,
            {"MissingImportBlueprintMain.lean": MISSING_IMPORT_GENERATOR},
        )
        assert_build_failure(
            missing_import,
            expected_protocol="vbp build: generator run failed with exit code 1",
            expected_diagnostic="MissingBlueprintDependency",
        )

        # A missing Lake input fails dependency preparation, so evalLeanFile throws.
        missing_need = write_project(
            root,
            "missing-need",
            MISSING_NEED_LAKEFILE,
            {
                "MissingInputBlueprint.lean": MISSING_NEED_MODULE,
                "MissingInputBlueprintMain.lean": MISSING_NEED_GENERATOR,
            },
        )
        assert_build_failure(
            missing_need,
            expected_protocol="vbp build: generator run failed:",
            expected_diagnostic="missing-generator-input.txt",
        )

        # End-to-end post-render failure handoff: if a generator renders a revised
        # manual with `blueprintMainWithPreviewData` and then fails in a post-render
        # step (exit 17), `vbp build` must keep the published tree byte-for-byte
        # until a subsequent full build exits 0. Also verify
        # canonical `new-parent/../site` resolution and `TMPDIR`/shadowed-`id` lock
        # stability.
        if (PACKAGE_ROOT / ".lake" / "packages").is_dir():
            post_fail = root / "post-render-failure"
            post_fail.mkdir()
            (post_fail / "lean-toolchain").write_text(LEAN_TOOLCHAIN, encoding="utf-8")
            (post_fail / "lakefile.toml").write_text(
                'name = "PostRenderFailureBlueprint"\n'
                f'packagesDir = {json.dumps(str(PACKAGE_ROOT / ".lake" / "packages"), ensure_ascii=False)}\n'
                '[[require]]\nname = "VersoBlueprint"\n'
                f'path = {json.dumps(str(PACKAGE_ROOT), ensure_ascii=False)}\n',
                encoding="utf-8",
            )
            (post_fail / "PostRenderMain.lean").write_text(
                "import VersoBlueprint\n"
                "set_option verso.blueprint.project \"PostRenderFixture\"\n"
                "set_option verso.blueprint.policies \"[{\\\"kind\\\":\\\"formalization\\\",\\\"sourceOrigin\\\":\\\"PostRenderFixture\\\",\\\"sourceFormat\\\":\\\"verso\\\",\\\"targetOrigin\\\":\\\"PostRenderFixture\\\",\\\"targetFormat\\\":\\\"lean\\\"}]\"\n"
                "open Verso Genre Manual in\n"
                "#docs (Manual) docV1 \"Doc V1\" :=\n"
                ":::::::\n# Old Chapter\nOld body.\n:::::::\n"
                "open Verso Genre Manual Informal in\n"
                "#docs (Manual) docV2 \"Doc V2\" :=\n"
                ":::::::\n# New Chapter\n"
                ":::definition \"def:showcase.base\"\nBase punctuated definition.\n:::\n"
                ":::theorem \"def:showcase.ready\" (uses := \"def:showcase.base\")\nReady theorem.\n:::\n"
                ":::definition \"plain\"\nPlain definition.\n:::\n"
                ":::::::\n"
                "def model : Informal.RenderModel := blueprint_render_model%\n"
                "def main (args : List String) : IO UInt32 := do\n"
                "  let mode := (← IO.FS.readFile \"mode.txt\").trimAscii.toString\n"
                "  let doc := if mode == \"v1\" then docV1.toPart else docV2.toPart\n"
                "  let cfg : Verso.Genre.Manual.RenderConfig :=\n"
                "    if mode == \"single\" then\n"
                "      { htmlDepth := 2, emitHtmlSingle := .immediately, emitHtmlMulti := .no, features := {} }\n"
                "    else\n"
                "      { htmlDepth := 2, emitHtmlSingle := .no, features := {} }\n"
                "  let renderArgs : List String :=\n"
                "    if mode == \"wrong-dest\" then [\"--output\", \"other-site\"]\n"
                "    else if mode == \"wrong-case-dest\" then [\"--output\", \"Site\"]\n"
                "    else args\n"
                "  let code ← Informal.PreviewManifest.blueprintMainWithPreviewData doc renderArgs\n"
                "    (by exact extension_impls%) (config := cfg) (model := model)\n"
                "  if code != 0 then return code\n"
                "  if mode == \"v2-fail-post\" then\n"
                "    IO.eprintln \"post-render validation failed\"\n"
                "    return 17\n"
                "  return 0\n",
                encoding="utf-8",
            )
            fake_bin = root / "fake-bin"
            fake_bin.mkdir()
            fake_id = fake_bin / "id"
            fake_id.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            fake_id.chmod(0o755)
            alt_tmp = root / "alt-tmp"
            alt_tmp.mkdir()

            def run_vbp_build(mode: str, output_arg: str, *, shadow_env: bool = False) -> subprocess.CompletedProcess[str]:
                (post_fail / "mode.txt").write_text(mode, encoding="utf-8")
                env = dict(os.environ)
                if shadow_env:
                    env["TMPDIR"] = str(alt_tmp)
                    env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
                return subprocess.run(
                    [str(LEAN_LOW_PRIORITY), "lake", "env", str(VBP), "build", "--output", output_arg],
                    cwd=post_fail,
                    env=env,
                    check=False,
                    text=True,
                    capture_output=True,
                )

            r1 = run_vbp_build("v1", "site")
            if r1.returncode != 0:
                raise SystemExit(f"post-render fixture build 1 failed: {r1.stdout}\n{r1.stderr}")
            html = post_fail / "site/html-multi"
            marker = html / ".vbp-generated.json"

            def check_inventory() -> None:
                expected = sorted(
                    path.relative_to(html).as_posix() + ("/" if path.is_dir() else "")
                    for path in html.rglob("*")
                )
                if json.loads(marker.read_text(encoding="utf-8")) != expected:
                    raise SystemExit("ownership marker does not match generated paths")

            check_inventory()
            if not (html / "Old-Chapter/index.html").is_file():
                raise SystemExit("initial chapter missing")
            (html / "custom").mkdir()
            (html / "custom/added.txt").write_text("user file", encoding="utf-8")
            (html / "note.txt").write_text("another file", encoding="utf-8")
            (post_fail / "site/sibling").write_text("outside", encoding="utf-8")

            def published_files() -> dict[Path, bytes]:
                return {
                    path.relative_to(post_fail / "site"): path.read_bytes()
                    for path in (post_fail / "site").rglob("*") if path.is_file()
                }

            previous = published_files()
            r2 = run_vbp_build("v2-fail-post", "site")
            if r2.returncode != 17:
                raise SystemExit(f"expected exit 17 from post-render failure, got {r2.returncode}: {r2.stderr}")
            if published_files() != previous or list(post_fail.glob(".vbp-build-*")):
                raise SystemExit("post-render failure changed the published tree or leaked staging files")
            if "custom/added.txt" in r2.stderr:
                raise SystemExit("reported a removal on a failed build")

            r3 = run_vbp_build("v2-ok", "new-parent/../site", shadow_env=True)
            if r3.returncode != 0:
                raise SystemExit(f"post-render fixture build 3 failed: {r3.stdout}\n{r3.stderr}")
            check_inventory()
            if (post_fail / "new-parent").exists():
                raise SystemExit("vbp build created missing 'new-parent' for new-parent/../site")
            if (html / "Old-Chapter").exists() or not (html / "New-Chapter/index.html").is_file():
                raise SystemExit("successful retry failed to replace the old chapter")
            if (html / "custom").exists() or (html / "note.txt").exists():
                raise SystemExit("successful retry retained hand-added files")
            if not all(text in r3.stderr for text in
                       ("WARNING", "custom/added.txt", "note.txt", "removed", "deployment")):
                raise SystemExit(f"missing ownership warning on stderr: {r3.stderr}")
            if (post_fail / "site/sibling").read_text(encoding="utf-8") != "outside":
                raise SystemExit("build changed a file outside the generated tree")
            previous = published_files()
            check_live_label_address_and_exit_contract(post_fail / "site", root)

            # A single-page build leaves unrequested, unmarked multi-page output alone.
            single_site = post_fail / "single-site"
            foreign = single_site / "html-multi"
            foreign.mkdir(parents=True)
            (foreign / "keep").write_text("keep", encoding="utf-8")
            r4 = run_vbp_build("single", "single-site")
            if r4.returncode != 0 or not (single_site / "html-single/index.html").is_file():
                raise SystemExit(f"single-page build failed: {r4.stdout}\n{r4.stderr}")
            if (foreign / "keep").read_text(encoding="utf-8") != "keep":
                raise SystemExit("unrequested output changed")

            # A generator that renders to a different destination (`other-site`, unconditionally,
            # and `Site` on case-sensitive filesystems) while `vbp build --output site` locks `site`
            # must fail before emission instead of writing HTML elsewhere and committing under `site`.
            mismatch_cases = [("wrong-dest", "other-site")]
            if not (post_fail / "Site").exists():
                mismatch_cases.append(("wrong-case-dest", "Site"))
            for mismatch_mode, target_name in mismatch_cases:
                r_mismatch = run_vbp_build(mismatch_mode, "site")
                if r_mismatch.returncode == 0 or "VBP_ROUTE_HANDOFF_FILE locks" not in (r_mismatch.stdout + r_mismatch.stderr):
                    raise SystemExit(
                        f"expected destination mismatch rejection for site vs {target_name}, got rc={r_mismatch.returncode}\n"
                        f"stdout:\n{r_mismatch.stdout}\nstderr:\n{r_mismatch.stderr}"
                    )
                if (post_fail / target_name).exists():
                    raise SystemExit(f"destination mismatch build unexpectedly created {target_name!r}")
                if published_files() != previous:
                    raise SystemExit("destination mismatch changed the published site")

            # Cold compilation of generator imports must happen before acquiring the output lock,
            # so a freshly compiled import that acquires a build lock for an unrelated ASCII
            # destination cannot deadlock against `vbp build --output École`. Use a per-run tag
            # and marker file so the shared Lake artifact cache never skips the helper's `#eval`,
            # while reusing the repository's populated `packagesDir`.
            cold_lock_project = root / "cold-lock-import"
            cold_lock_project.mkdir()
            cold_lock_tag = uuid.uuid4().hex
            cold_lock_marker = cold_lock_project / "cold-lock-checked.txt"
            (cold_lock_project / "lean-toolchain").write_text(LEAN_TOOLCHAIN, encoding="utf-8")
            (cold_lock_project / "lakefile.toml").write_text(
                'name = "ColdLockImport"\n'
                f'packagesDir = {json.dumps(str(PACKAGE_ROOT / ".lake" / "packages"), ensure_ascii=False)}\n'
                '[[require]]\nname = "VersoBlueprint"\n'
                f'path = {json.dumps(str(PACKAGE_ROOT), ensure_ascii=False)}\n'
                '[[lean_lib]]\nname = "ColdLockHelper"\n'
                '[[lean_exe]]\nname = "blueprint-site"\nroot = "ColdLockMain"\n',
                encoding="utf-8",
            )
            (cold_lock_project / "ColdLockHelper.lean").write_text(
                "import VersoBlueprint.OutputTransaction.Lock\n"
                f"def coldLockRunTag : String := {json.dumps(cold_lock_tag)}\n"
                "#eval show IO Unit from do\n"
                "  let lockDir ← VersoBlueprint.OutputTransaction.defaultBuildLockDir\n"
                "  let got ← VersoBlueprint.OutputTransaction.tryWithBuildOutputLock lockDir \"ascii-unrelated\" (pure ())\n"
                "  unless got.isSome do\n"
                "    throw <| IO.userError \"output lock was unexpectedly held during import compilation\"\n"
                f"  IO.FS.writeFile {json.dumps(str(cold_lock_marker), ensure_ascii=False)} coldLockRunTag\n",
                encoding="utf-8",
            )
            # Both a direct renderer and a vbp child can start a second
            # build while the outer writer holds the exclusive Unicode barrier.
            (cold_lock_project / "ColdLockMain.lean").write_text(
                """import ColdLockHelper
import VersoBlueprint
import VersoBlueprint.Slides
open Verso VersoSlides

#docs (Genre.Manual) doc "Cold Lock Doc" :=
:::::::
# Chapter
Body.
:::::::

#docs (Slides) deck "Deck" :=
:::::::
# Slide
Body.
:::::::

def buildDeck : IO UInt32 :=
  Informal.Slides.slidesMainWithBlueprintPreviews
    { outputDir := "deck" } (doc := deck.toPart) (quiet := true)

def expectConflict : IO Unit := do
  try
    discard buildDeck
  catch e =>
    if e.toString.contains "Another build holds a conflicting output lock" then return
    throw e
  throw <| IO.userError "Nested deck bypassed the site lock"

def main (args : List String) : IO UInt32 := do
  if args == ["--direct"] then
    let site ← VersoBlueprint.OutputTransaction.resolveCanonicalOutputPath "École"
    discard <| VersoBlueprint.OutputTransaction.run site fun _ => pure do
      expectConflict
      return 0
    -- Independent ASCII outputs can still nest under the shared barrier.
    let ascii ← VersoBlueprint.OutputTransaction.resolveCanonicalOutputPath "site"
    if ascii.toString.toList.all (·.val < 128) then
      let rc ← VersoBlueprint.OutputTransaction.run ascii fun _ => pure buildDeck
      if rc != 0 then return rc
    -- A standalone deck still succeeds after the outer lock is released.
    return ← buildDeck
  expectConflict
  Informal.PreviewManifest.blueprintMainWithPreviewData doc.toPart args
    (by exact extension_impls%) (config := { htmlDepth := 2, emitHtmlSingle := .no, features := {} })
""",
                encoding="utf-8",
            )
            r_cold_lock = subprocess.run(
                [str(LEAN_LOW_PRIORITY), "lake", "env", str(VBP), "build", "--output", "École"],
                cwd=cold_lock_project,
                check=False,
                text=True,
                capture_output=True,
                timeout=90,
            )
            if (
                r_cold_lock.returncode != 0
                or not cold_lock_marker.exists()
                or cold_lock_marker.read_text(encoding="utf-8") != cold_lock_tag
                or (cold_lock_project / "deck").exists()
                or not (cold_lock_project / "École/html-multi/Chapter/index.html").exists()
            ):
                raise SystemExit(
                    f"cold import lock regression failed (rc={r_cold_lock.returncode}, "
                    f"marker_exists={cold_lock_marker.exists()}):\n"
                    f"stdout:\n{r_cold_lock.stdout}\nstderr:\n{r_cold_lock.stderr}"
                )

            direct = subprocess.run(
                [str(LEAN_LOW_PRIORITY), "lake", "lean", "ColdLockMain.lean",
                 "--", "--run", "ColdLockMain.lean", "--direct"],
                cwd=cold_lock_project,
                text=True,
                capture_output=True,
                timeout=90,
            )
            if direct.returncode or not (cold_lock_project / "deck/index.html").is_file():
                raise SystemExit(f"nested deck lock regression: {direct.stdout}\n{direct.stderr}")

            # An unreadable, missing, or malformed advertised VBP_ROUTE_HANDOFF_FILE must
            # fail promptly with a diagnostic instead of falling back to standalone locking
            # and deadlocking while the parent holds the output lock.
            resolved_site = (post_fail / "site").resolve()
            parts = [p for p in str(resolved_site).split("/") if p]
            norm_parts = [s.lower() for s in parts]
            lock_key = hashlib.sha256(("/\x00" + "\x00".join(norm_parts)).encode("utf-8")).hexdigest()
            lock_dir = Path(f"/tmp/verso-blueprint-vbp-locks-uid-{os.geteuid()}")
            lock_dir.mkdir(parents=True, exist_ok=True)
            barrier_file = lock_dir / "non-ascii-barrier.lock"
            lock_file = lock_dir / f"{lock_key}.lock"
            bad_handoff = root / "malformed.handoff.json"
            bad_handoff.write_text("{broken", encoding="utf-8")
            (post_fail / "mode.txt").write_text("v1", encoding="utf-8")
            with barrier_file.open("a+") as barrier_fh, lock_file.open("a+") as fh:
                has_non_ascii = any(ord(c) >= 128 for c in str(resolved_site))
                fcntl.flock(barrier_fh.fileno(), fcntl.LOCK_EX if has_non_ascii else fcntl.LOCK_SH)
                if not has_non_ascii:
                    fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
                try:
                    for handoff_target, expected_err in (
                        (root / "missing.handoff.json", "missing route handoff file"),
                        (bad_handoff, "cannot read route handoff"),
                    ):
                        env = dict(os.environ)
                        env["VBP_ROUTE_HANDOFF_FILE"] = str(handoff_target)
                        res = subprocess.run(
                            [
                                str(LEAN_LOW_PRIORITY), "lake", "lean", "PostRenderMain.lean",
                                "--", "--run", "PostRenderMain.lean", "--output", str(resolved_site),
                            ],
                            cwd=post_fail,
                            env=env,
                            check=False,
                            text=True,
                            capture_output=True,
                            timeout=30,
                        )
                        if res.returncode == 0 or expected_err not in res.stdout + res.stderr:
                            raise SystemExit(
                                f"expected prompt handoff error {expected_err!r}, got rc={res.returncode}\n"
                                f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
                            )
                finally:
                    if not has_non_ascii:
                        fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
                    fcntl.flock(barrier_fh.fileno(), fcntl.LOCK_UN)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
