"""Run the Lean protocol spike against a mock and explicitly selected servers.

Only this maintainer experiment uses Python; the adapter library imports Lean
and Std and does not depend on this script or the mock server at runtime.
"""

import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--rust-command")
    parser.add_argument("--rocq-command")
    parser.add_argument("--rustc-command")
    parser.add_argument("--cargo-command")
    parser.add_argument("--rocq-prover-command")
    parser.add_argument("--documents", action="store_true",
                        help="Also exercise compiled requests and offline Verso/Blueprint rendering")
    parser.add_argument("--documents-only", action="store_true",
                        help="Skip standalone protocol checks already covered by Rosetta CI")
    args = parser.parse_args()
    args.documents = args.documents or args.documents_only
    if args.documents and not (args.rust_command and args.rocq_command):
        parser.error("--documents requires both --rust-command and --rocq-command")
    repo = Path(__file__).resolve().parents[2]
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    wrapper = str(repo / "scripts/lean-low-priority")
    manifest = json.loads((repo / "lake-manifest.json").read_text())
    core = next(entry for entry in manifest["packages"] if entry["name"] == "rosetta")
    bridge = next(entry for entry in manifest["packages"] if entry["name"].strip("«»") == "verso-rosetta")
    assert core["type"] == bridge["type"] == "git"
    assert core["url"] == bridge["url"] and core["rev"] == bridge["rev"]
    package = (repo / manifest["packagesDir"] / core["name"].strip("«»") /
               (core.get("subDir") or "")).resolve()
    for toolchain in (package / "lean-toolchain", package / "verso/lean-toolchain"):
        assert toolchain.read_text().strip() == (repo / "lean-toolchain").read_text().strip(), \
            f"package toolchain differs from this VBP checkout: {toolchain}"
    package_files = sorted(path for path in package.rglob("*")
                           if path.is_file() and not {".lake", ".beam", ".git", "__pycache__"}.intersection(path.relative_to(package).parts)
                           and path.suffix != ".pyc")
    identity = hashlib.sha256()
    sources = {Path("rosetta") / path.relative_to(package): path for path in package_files}
    for path in [*(repo / "tests/RosettaDocs").glob("*.lean"),
                 repo / "tests/RosettaDocsMain.lean", repo / "src/VersoBlueprintRosetta.lean",
                 repo / "lakefile.lean", repo / "lean-toolchain", repo / "lake-manifest.json",
                 *Path(__file__).parent.rglob("*")]:
        if path.is_file() and "__pycache__" not in path.parts:
            sources[path.relative_to(repo)] = path
    for relative, path in sorted(sources.items()):
        identity.update(str(relative).encode())
        identity.update(path.read_bytes())
        saved = output / "source" / relative
        saved.parent.mkdir(parents=True, exist_ok=True)
        saved.write_bytes(path.read_bytes())
    # Content-addressed, test-owned copy: no VBP sources or canonical build
    # outputs are available inside the proposed standalone repository.
    standalone = output / "standalone" / identity.hexdigest()[:16]
    standalone.mkdir(parents=True, exist_ok=True)
    for path in ([] if args.documents_only else package_files):
        target = standalone / path.relative_to(package)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(path.read_bytes())
    prefix = [wrapper, "lake", "exe", "rosetta-spike"]
    metadata = {"sourceSha256": identity.hexdigest(),
                "leanToolchain": (repo / "lean-toolchain").read_text().strip(),
                "rosetta": {"url": bridge["url"], "revision": bridge["rev"]},
                "servers": {}}
    (output / "identity.json").write_text(json.dumps(metadata, indent=2) + "\n")
    verified_tools = None
    prover_tools = None
    if args.documents_only:
        spec = importlib.util.spec_from_file_location("rosetta_real_provers", package / "scripts/check_real_provers.py")
        prover_tools = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(prover_tools)
        rust = Path(shutil.which(args.rust_command) or args.rust_command).resolve(strict=True)
        rocq = Path(shutil.which(args.rocq_command) or args.rocq_command).resolve(strict=True)
        verified_tools = prover_tools.verify_tools({
            "rust-analyzer": rust, "coq-lsp": rocq,
            "rustc": args.rustc_command or rust.parent / "rustc",
            "cargo": args.cargo_command or rust.parent / "cargo",
            "rocq": args.rocq_prover_command or rocq.parent / "rocq"})
        metadata["toolchain"] = verified_tools
    cases = [] if args.documents_only else [("mock", None)]
    for language, command in (("rust", args.rust_command), ("rocq", args.rocq_command)):
        if command:
            project = output / "projects" / language
            shutil.copytree(package / "tests/lsp/projects" / language, project, dirs_exist_ok=True)
            version = subprocess.run([command, "--version"], capture_output=True, text=True,
                                     check=True, timeout=15).stdout.strip()
            executable = Path(shutil.which(command) or command).resolve(strict=True)
            digest = hashlib.sha256(executable.read_bytes()).hexdigest()
            metadata["servers"][language] = {"command": command, "version": version, "sha256": digest}
            if not args.documents_only:
                cases.append((language, ["probe", language, command, str(project)]))
    (output / "identity.json").write_text(json.dumps(metadata, indent=2) + "\n")
    failed = []
    for name, case in cases:
        case_command = [wrapper, "lake", "test"] if case is None else prefix + case
        result = subprocess.run(case_command, cwd=standalone, capture_output=True,
                                text=True, timeout=120)
        (output / f"{name}.jsonl").write_text(result.stdout)
        (output / f"{name}.stderr").write_text(result.stderr)
        print(f"{name}: {'passed' if result.returncode == 0 else 'FAILED'}", flush=True)
        if result.returncode:
            failed.append(name)
            print(result.stderr[-4000:], flush=True)
    if failed:
        raise SystemExit("failed cases: " + ", ".join(failed))
    if args.documents:
        docs = output / "documents"
        docs.mkdir(exist_ok=True)
        command = [wrapper, "lake", "exe", "rosetta-docs"]

        def run_document_case(name, arguments, tool=command, cwd=repo, expect_success=True, env=None):
            result = subprocess.run(tool + arguments, cwd=cwd, capture_output=True,
                                    text=True, timeout=120, env=env)
            (docs / f"{name}.stdout").write_text(result.stdout)
            (docs / f"{name}.stderr").write_text(result.stderr)
            if (result.returncode == 0) != expect_success:
                raise SystemExit(f"{name} had unexpected exit {result.returncode}:\n{result.stderr[-4000:]}")
            print(f"{name}: passed", flush=True)
            return result

        # Package and Git-consumer isolation tests belong to Rosetta's own CI.
        # This harness tests the exact pinned package through VBP's generators.
        run_document_case("plan", ["plan", str(docs / "plan.json")])
        plan = json.loads((docs / "plan.json").read_text())
        assert len(plan) == 5
        for request in plan:
            for text, origin in zip(request["text"].split("\n"), request["origins"], strict=True):
                from urllib.parse import unquote, urlparse
                source = Path(unquote(urlparse(origin["uri"]).path)).read_text().splitlines()
                # A final empty line denotes the insertion point before the fence.
                if text:
                    row = source[origin["line"]].encode("utf-16-le")
                    start = origin["character"] * 2
                    assert row[start:start + len(text.encode("utf-16-le"))].decode("utf-16-le") == text
        analyze_args = ["analyze", str(docs / "bundle.json"),
                        str(docs / "runtime"), args.rust_command, args.rocq_command]
        if verified_tools is not None:
            with prover_tools.tool_environment(verified_tools) as env:
                run_document_case("analyze", analyze_args, env=env)
        else:
            run_document_case("analyze", analyze_args)
        run_document_case("snapshot-check", ["check", str(docs / "bundle.json")])
        run_document_case("baseline", ["baseline", str(docs / "baseline")])
        for kind in ("plain", "blueprint"):
            run_document_case(f"offline-{kind}", ["render", str(docs / "bundle.json"),
                              str(docs / kind), kind])
            assert (docs / kind / "html-single/index.html").exists()
            tex = (docs / kind / "tex/main.tex").read_text()
            assert all(text in tex for text in ("pub fn step", "Definition step", "missing", "cargo check disabled"))
        run_document_case("offline-grafted", ["render", str(docs / "bundle.json"),
                          str(docs / "grafted"), "grafted"])
        run_document_case("offline-navigation", ["render", str(docs / "bundle.json"),
                          str(docs / "navigation"), "navigation"])
        vbp = [wrapper, "lake", "exe", "vbp"]
        site = docs / "blueprint/html-single"
        run_document_case("vbp-check", ["check", "--site", str(site)], tool=vbp)
        run_document_case("vbp-check-grafted", ["check", "--site", str(docs / "grafted/html-single")], tool=vbp)
        for selector in ("labels", "work-queue", "stats"):
            snapshots = []
            for kind in ("baseline", "blueprint"):
                result = subprocess.run(vbp + ["query", "--site", str(docs / kind / "html-single"), selector],
                                        cwd=repo, capture_output=True, text=True, check=True, timeout=60)
                snapshots.append(json.loads(result.stdout))
            assert snapshots[0] == snapshots[1], f"Blueprint {selector} changed after LSP enrichment"
        (docs / "semantic-comparison.json").write_text(json.dumps({
            "selectors": ["labels", "work-queue", "stats"], "unchanged": True}, indent=2) + "\n")
        print("Blueprint semantic comparison: passed", flush=True)
    print(f"evidence: {output}", flush=True)


if __name__ == "__main__":
    main()
