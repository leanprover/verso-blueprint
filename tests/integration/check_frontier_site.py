"""Exercise citations from authored proof blocks through a saved site and the CLI."""
from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import tempfile

PACKAGE_ROOT = Path(__file__).resolve().parents[2]
LOW_PRIORITY = PACKAGE_ROOT / "scripts" / "lean-low-priority"
VBP = PACKAGE_ROOT / ".lake" / "build" / "bin" / "vbp"


def site_cli(output: Path):
    def cli(command: str, *args: str) -> dict:
        run = subprocess.run(
            [LOW_PRIORITY, VBP, command, "--site", output, *args],
            cwd=PACKAGE_ROOT,
            check=True,
            text=True,
            stdout=subprocess.PIPE,
        )
        value = json.loads(run.stdout)
        assert "error" not in value, value
        return value

    return cli


def target(node: str, role: str) -> list[str]:
    return [node, "FrontierFixture", "lean", role]


def candidates(backlog: dict) -> dict[str, list[tuple]]:
    return {
        entry["label"]: sorted(
            (c["target"], c["readyToCreate"], c.get("inCycle", False)) for c in entry["targetCandidates"]
        )
        for entry in backlog["entries"]
    }


def vertex_realization(vertex: dict) -> dict:
    if "realization" in vertex:
        return vertex["realization"]["key"]
    return vertex["requirement"]["key"]["subject"]["realization"]["key"]


def check_creation_endpoints(cli, output: Path) -> None:
    """This fixture only requests creation. A path reaches an anchor or the exact
    target, possibly through a requirement on it. An empty path starts there."""
    manifest = json.loads((output / "html-multi" / "-verso-data" / "blueprint-manifest.json").read_text())
    places = {}
    for row in manifest["frontier"]["actions"]:
        keys = places.setdefault(json.dumps(row["action"], sort_keys=True), [])
        keys.extend(row["anchors"])
        keys.append(row["action"]["createTarget"]["target"])
    for label in [row["label"] for row in cli("query", "labels")["labels"]]:
        for item in cli("query", "frontier", label, "--full")["nextActions"]:
            keys = places[json.dumps(item["action"], sort_keys=True)]
            if item["path"]:
                assert vertex_realization(item["path"][-1]["target"]) in keys, (label, item)
            else:
                assert any(key["node"] == label for key in keys), (label, item)


def check_request(cli, policies: bool) -> None:
    """An explicit proof request stays a plain requirement, whatever the policies say."""
    why = cli("query", "why-not-complete", "requested")
    assert "policyObligations" not in why, why
    rows = why["outstanding"]
    requirement, = [row for row in rows if row["kind"] == "requirement"]
    assert requirement["status"] == "pending" and "policySlot" not in requirement, requirement
    deliveries = sorted(row["policySlot"] for row in rows if row["kind"] == "coverage")
    assert deliveries == (["proof", "statement"] if policies else []), rows


def check_policies_on(output: Path) -> None:
    cli = site_cli(output)
    check_request(cli, policies=True)
    backlog = cli("query", "prose-backlog")
    assert (backlog["totalCount"], backlog["readyCount"], backlog["cyclicCount"]) == (9, 8, 1), backlog
    ready = candidates(backlog)
    assert ready["alpha"] == [(target("alpha", "proof"), False, False), (target("alpha", "statement"), True, False)]
    assert ready["delta"] == [(target("delta", "proof"), False, True), (target("delta", "statement"), True, False)]
    assert ready["requested"] == [
        (target("requested", "proof"), True, False), (target("requested", "statement"), True, False)]
    # The policy owns the requested proof of `checked`, so its statement's citation holds it.
    assert ready["checked"] == [(target("checked", "proof"), False, False)]
    check_creation_endpoints(cli, output)

    # `anchor` cites the formalized statement of `checked`. The pending citation to `open`
    # gates only the proof of `checked`: it stays on the authored route but does not block `anchor`.
    for args in ((), ("--full",)):
        anchor = cli("query", "frontier", "anchor", *args)
        actions = sorted((a["label"], a["action"]["createTarget"]["target"]["role"]) for a in anchor["nextActions"])
        assert actions == [("anchor", "proof"), ("anchor", "statement"), ("open", "statement")], actions
        rows = [(e["referringLabel"], e["label"], e["reason"], e["blocksRoot"]) for e in anchor["unresolvedPrerequisites"]]
        assert rows == [("checked", "open", "policy-citation-pending", False)], rows
        assert anchor["cycles"] == [], anchor
    compact = cli("query", "frontier", "alpha")
    full = cli("query", "frontier", "alpha", "--full")
    expected = [
        {"createTarget": {"target": {
            "node": node, "origin": "FrontierFixture", "format": "lean", "role": "statement"
        }}}
        for node in ("alpha", "beta", "delta", "gamma")
    ]
    for result in (compact, full):
        assert result["asOf"] == "captured-build"
        actions = [item["action"] for item in result["nextActions"]]
        assert len(actions) == len(expected) and all(a in actions for a in expected), actions
        assert {d["label"] for d in result["dependencies"]} == {"beta", "gamma", "delta"}
        edges = [(e["referringLabel"], e["label"], e["reason"]) for e in result["unresolvedPrerequisites"]]
        assert all(e["blocksRoot"] for e in result["unresolvedPrerequisites"]), result
        assert sorted(edges) == [
            ("alpha", "beta", "policy-citation-pending"),
            ("beta", "delta", "policy-citation-pending"),
            ("beta", "gamma", "policy-citation-pending"),
            ("delta", "delta", "policy-citation-cycle"),
        ], edges
        cycle, = result["cycles"]
        assert cycle["path"] and cycle["realizations"] == [
            {"node": "delta", "origin": "FrontierFixture", "format": "lean", "role": "proof"}
        ], cycle

    path = full["cycles"][0]["path"]
    assert path[0]["source"]["realization"]["key"]["node"] == "alpha"
    assert path[-1]["target"]["realization"]["key"] == full["cycles"][0]["realizations"][0]
    assert all(a["target"] == b["source"] for a, b in zip(path, path[1:]))
    for edge in full["unresolvedPrerequisites"]:
        if edge["referringLabel"] != "alpha":
            assert edge["path"][-1]["target"]["realization"]["key"] == edge["selection"]["source"]


def check_policies_off(output: Path) -> None:
    """Without policies, citations create no work: no actions, cycles or held prerequisites."""
    cli = site_cli(output)
    check_request(cli, policies=False)
    for args in ((), ("--full",)):
        frontier = cli("query", "frontier", "alpha", *args)
        assert frontier["nextActions"] == [] and frontier["cycles"] == [], frontier
        assert frontier["unresolvedPrerequisites"] == [], frontier
    backlog = cli("query", "prose-backlog")
    assert (backlog["totalCount"], backlog["readyCount"], backlog["cyclicCount"]) == (2, 2, 0), backlog
    assert candidates(backlog) == {
        "requested": [(target("requested", "proof"), True, False)],
        "checked": [(target("checked", "proof"), True, False)],
    }, backlog
    check_creation_endpoints(cli, output)


def generate_both(on_dir: Path, off_dir: Path) -> None:
    source = "tests/FrontierSite.lean"
    env = os.environ.copy()
    env["VBP_FRONTIER_ON"] = str(on_dir)
    env["VBP_FRONTIER_OFF"] = str(off_dir)
    subprocess.run(
        [LOW_PRIORITY, "lake", "lean", source],
        cwd=PACKAGE_ROOT,
        env=env,
        check=True,
    )


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="vbp-frontier-") as tmp:
        on, off = Path(tmp) / "on", Path(tmp) / "off"
        generate_both(on, off)
        check_policies_on(on)
        check_policies_off(off)
    print("Saved frontier actions, proof citations, cycles and explicit requests passed with and without policies")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
