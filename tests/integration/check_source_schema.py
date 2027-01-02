"""Validate real Lean-serialized manifests, including inherited source fields."""

from __future__ import annotations

from copy import deepcopy
import json
import os
from pathlib import Path
import subprocess
import tempfile

from jsonschema import Draft202012Validator, ValidationError


PACKAGE_ROOT = Path(__file__).resolve().parents[2]


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / "source-identity.json"
        env = os.environ.copy()
        env["VBP_SOURCE_IDENTITY_OUTPUT"] = str(output)
        subprocess.run(
            [
                "./scripts/lean-low-priority",
                "lake",
                "lean",
                "tests/SourceIdentityMain.lean",
            ],
            cwd=PACKAGE_ROOT,
            env=env,
            check=True,
        )
        fixture = json.loads(output.read_text(encoding="utf-8"))

    schema = fixture["schema"]
    Draft202012Validator.check_schema(schema)
    validator = Draft202012Validator(schema)
    cases = fixture["cases"]
    assert {case["name"] for case in cases} == {
        "original", "anchor", "citation", "no-anchor", "no-citation", "location"
    }
    for case in cases:
        try:
            validator.validate(case["manifest"])
        except ValidationError as error:
            def details(error):
                if error.context:
                    return "\n".join(details(child) for child in error.context)
                path = ".".join(map(str, error.absolute_path))
                return f"{path}: {error.validator}: {error.message[:300]}"
            raise AssertionError(f"{case['name']}: {details(error)}") from None

    manifest = cases[0]["manifest"]
    primary_index = next(
        index for index, entry in enumerate(manifest["previews"])
        if entry["key"] == "source_identity_primary--statement"
    )

    # These payloads are produced by Lean's current status serializer. Unknown
    # axes/origins and mixed evidence must remain valid in generated manifests.
    for status in fixture["statusCases"]:
        with_status = deepcopy(manifest)
        with_status["previews"][primary_index]["codeData"]["externalDecls"][0]["binding"]["provedStatus"] = status
        validator.validate(with_status)

    with_frontier = deepcopy(manifest)
    with_frontier["frontier"] = fixture["frontier"]
    validator.validate(with_frontier)
    row = fixture["frontier"]["requirements"][0]
    selection = fixture["frontier"]["uses"][0]["resolutionOutcome"]
    if row["prerequisites"] != [1] or selection["requirements"] != [1]:
        raise SystemExit("Expected both references to the second live requirement")
    if row["blockedBy"] != [fixture["frontier"]["requirements"][1]["key"]]:
        raise SystemExit("Blockers must keep full keys")

    rejection_count = 0

    def reject(name, invalid):
        nonlocal rejection_count
        try:
            validator.validate(invalid)
        except ValidationError:
            rejection_count += 1
            return
        raise AssertionError(f"Schema accepted {name}")

    with_rows = deepcopy(manifest)
    with_rows["previews"][primary_index]["declPopupItems"] = fixture["popupRows"]
    validator.validate(with_rows)
    invalid = deepcopy(with_rows)
    invalid["previews"][primary_index]["declSnippet"] = fixture["popupRows"][0]["fields"]["locator"]
    reject("obsolete declaration locator", invalid)
    invalid = deepcopy(with_rows)
    del invalid["previews"][primary_index]["declPopupItems"]
    reject("missing declaration rows", invalid)
    for name, path, replacement in [
        ("unknown popup row", (0, "kind"), "unknown"),
        ("incomplete locator", (0, "fields", "locator"), {"recordKey": "Foo.bar"}),
        ("untagged badge", (0, "fields", "badge"), None),
        ("unknown declaration status", (0, "fields", "badge", "value"), "notAssessed"),
        ("missing option value", (0, "fields", "origin"), {"kind": "some"}),
        ("untagged origin link", (0, "fields", "origin", "value", "href?"), "link"),
        ("invalid missing declaration", (2, "value"), 23),
        ("invalid error message", (3, "fields", "message"), None),
        ("extra option field", (3, "fields", "sourceHref"), {"kind": "some", "value": "#source", "extra": None}),
        ("extra option value", (4, "fields", "sourceHref"), {"kind": "none", "value": ""}),
    ]:
        invalid = deepcopy(with_rows)
        target = invalid["previews"][primary_index]["declPopupItems"]
        for key in path[:-1]:
            target = target[key]
        target[path[-1]] = replacement
        reject(name, invalid)

    invalid = deepcopy(with_frontier)
    del invalid["frontier"]["actions"][0]["action"]["createTarget"]["target"]["role"]
    reject("createTarget without an exact role", invalid)
    invalid = deepcopy(with_frontier)
    invalid["frontier"]["actions"][0]["action"]["createTarget"]["policyDestination"] = {}
    reject("obsolete createTarget policy destination", invalid)
    invalid = deepcopy(with_frontier)
    del invalid["frontier"]["relations"][0]["spec"]["authored"]["target"][0]["role"]
    reject("relation incidence without an endpoint role", invalid)
    invalid = deepcopy(with_frontier)
    del invalid["frontier"]["relations"][0]["spec"]["authored"]["target"][0]["realization"]["role"]
    reject("endpoint without an exact realization role", invalid)
    invalid = deepcopy(with_frontier)
    del invalid["frontier"]["relations"][1]["spec"]["policy"]["roles"]
    reject("policy relation missing its selected target roles", invalid)
    invalid = deepcopy(with_frontier)
    invalid["frontier"]["relations"][1]["source"] = []
    reject("duplicate relation endpoints", invalid)
    invalid = deepcopy(with_frontier)
    invalid["frontier"]["uses"][0]["citationChecks"][0]["destination"] = {}
    reject("duplicate citation destination", invalid)
    invalid = deepcopy(with_frontier)
    invalid["frontier"]["uses"][1]["authoredSelector"]["reachedBase"]["demand"] = "proof"
    reject("unknown reached-base demand", invalid)
    invalid = deepcopy(with_frontier)
    invalid["frontier"]["requirements"][0]["status"] = "finished"
    reject("non-wire requirement status", invalid)

    invalid = deepcopy(with_frontier)
    review = invalid["frontier"]["actions"][-1]["action"]["reviewCorrespondence"]
    review["requirement"]["policyReview"]["reviewer"][-1]["num"] = 9007199254740993
    reject("lossy numeric reviewer component", invalid)

    def status_payload(data):
        target = data["previews"][primary_index]["codeData"]["externalDecls"][0]["binding"]
        target["provedStatus"] = deepcopy(fixture["statusCases"][1])
        return target["provedStatus"]["incomplete"]

    for field in ("location", "reason"):
        invalid = deepcopy(manifest)
        status_payload(invalid)["unverified"][0][field] = "invalid"
        reject(f"invalid verification {field}", invalid)
    invalid = deepcopy(manifest)
    payload = status_payload(invalid)
    payload["knownSorry"] = [{"location": "invalid", "origin": "unknown"}]
    reject("invalid sorry location", invalid)
    invalid = deepcopy(manifest)
    payload = status_payload(invalid)
    payload["knownSorry"] = [{"location": "unknown", "origin": "invalid"}]
    reject("invalid sorry origin", invalid)
    invalid = deepcopy(manifest)
    target = invalid["previews"][primary_index]["codeData"]["externalDecls"][0]["binding"]
    target["provedStatus"] = {"containsSorry": []}
    reject("obsolete sorry payload", invalid)

    def span(data):
        return data["previews"][primary_index]["sources"][0]["spans"][0]

    # Lean serializes optional fields as explicit nulls; absence is not the same
    # contract. Exercise every source-span field with the actual serialized data.
    for field in ("page", "anchor", "citation", "text", "pdf"):
        invalid = deepcopy(manifest)
        del span(invalid)[field]
        reject(f"missing span.{field}", invalid)
    for field in ("page", "anchor", "citation"):
        invalid = deepcopy(manifest)
        span(invalid)[field] = 12
        reject(f"numeric span.{field}", invalid)
    invalid = deepcopy(manifest)
    del invalid["sourceDocuments"][0]["title"]
    reject("missing inherited document title", invalid)
    invalid = deepcopy(manifest)
    invalid["sourceDocuments"][0] = {"toDocumentMetadata": invalid["sourceDocuments"][0]}
    reject("nested inherited document fields", invalid)
    if "graphs" in manifest:
        raise AssertionError("Manifest duplicates page graph data")
    invalid = deepcopy(manifest)
    invalid["previews"][primary_index]["codeData"]["externalDecls"][0]["binding"]["provedStatus"] = "unknown"
    reject("unknown formalization status", invalid)

    def position(data):
        return data["previews"][primary_index]["codeData"]["externalDecls"][0]["binding"]["range"]["start"]

    for field in ("line", "character"):
        invalid = deepcopy(manifest)
        del position(invalid)[field]
        reject(f"missing LSP position {field}", invalid)
        invalid = deepcopy(manifest)
        position(invalid)[field] = "invalid"
        reject(f"non-numeric LSP position {field}", invalid)
    invalid = deepcopy(manifest)
    invalid["previews"][primary_index]["codeData"]["externalDecls"][0]["binding"]["range"]["start"] = [1, 0]
    reject("obsolete LSP position tuple", invalid)
    print(f"Source schema: {len(cases)} serialized manifests, "
          f"{len(fixture['statusCases'])} status payloads and {rejection_count} rejection cases passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
