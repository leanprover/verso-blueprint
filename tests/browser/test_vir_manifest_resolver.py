import json
import subprocess
import hashlib
import os
import time

import pytest

from conftest import serve_site
from support import PACKAGE_ROOT
from scripts.blueprint_harness_paths import detect_harness_layout
from test_vir_client import vir_client_site


@pytest.fixture(scope="session")
def vir_manifest_resolver_site():
    output = detect_harness_layout(PACKAGE_ROOT).artifact_root / "manifest-resolver-client"
    wrapper = str(PACKAGE_ROOT / "scripts/lean-low-priority")
    subprocess.run(
        [wrapper, "lake", "build", "manifest-resolver-oracle", "manifest-resolver-client"],
        cwd=PACKAGE_ROOT, check=True,
    )
    subprocess.run(
        [wrapper, "lake", "exe", "manifest-resolver-client", str(output)],
        cwd=PACKAGE_ROOT, check=True,
    )
    native = subprocess.run(
        ["node", "tests/runtime_manifest_resolver_conformance.mjs",
         ".lake/build/bin/manifest-resolver-oracle", "--emit-campaign"],
        cwd=PACKAGE_ROOT, check=True, capture_output=True, text=True,
    )
    with serve_site(output) as url:
        yield url, json.loads(native.stdout)


def test_vir_manifest_resolver_matches_native_and_recovers(page, vir_manifest_resolver_site):
    url, campaign = vir_manifest_resolver_site
    page.goto(f"{url}/client.json")
    result = page.evaluate("""async campaign => {
        const client = await (await fetch(location.href)).json();
        const {createProgram} = await import(new URL(client.runtimeModule, location.href));
        const program = await createProgram({
            runtimeManifestUrl: new URL(client.runtimeManifest, location.href),
            programManifestUrl: new URL(client.programManifest, location.href),
        });
        const rejects = f => { try { f(); return false; } catch { return true; } };
        const result = {};
        try {
            result.actual = campaign.map(({input}) => JSON.parse(program.call(client.entry, input)));
            result.badArgument = rejects(() => program.call(client.entry, 17));
            result.missingExport = rejects(() => program.call('Missing.export', campaign[0].input));
            result.recovered = JSON.parse(program.call(client.entry, campaign[0].input));
        } finally {
            program.dispose();
        }
        result.disposed = rejects(() => program.call(client.entry, campaign[0].input));
        return result;
    }""", campaign)
    assert result["actual"] == [case["expected"] for case in campaign]
    assert result["badArgument"] and result["missingExport"] and result["disposed"]
    assert result["recovered"] == campaign[0]["expected"]


def test_vir_manifest_resolver_retains_index_and_checks_ownership(page, vir_manifest_resolver_site):
    url, campaign = vir_manifest_resolver_site
    page.goto(f"{url}/client.json")
    result = page.evaluate("""async campaign => {
        const client = await (await fetch(location.href)).json();
        const {createProgram} = await import(new URL(client.runtimeModule, location.href));
        const options = {
            runtimeManifestUrl: new URL(client.runtimeManifest, location.href),
            programManifestUrl: new URL(client.programManifest, location.href),
        };
        const program = await createProgram(options);
        let other = null, held;
        const rejects = f => { try { f(); return false; } catch { return true; } };
        const request = input => {
            const {abiVersion, requests} = JSON.parse(input);
            return JSON.stringify({abiVersion, requests});
        };
        const lookup = (value, text) => JSON.parse(program.call(client.lookupEntry, value, text));
        const baselineRequests = request(campaign[0].input);
        const result = {actual: [], prepareFailures: []};
        try {
            held = program.call(client.prepareEntry, campaign[0].input);
            for (const testCase of campaign) {
                if (!testCase.expected.ok) {
                    result.prepareFailures.push(rejects(() => program.call(client.prepareEntry, testCase.input)));
                } else {
                    const value = program.call(client.prepareEntry, testCase.input);
                    result.actual.push({id: testCase.id, output: lookup(value, request(testCase.input))});
                }
            }
            result.malformedRequest = lookup(held, 'not json');
            result.wrongVersion = lookup(held, JSON.stringify({abiVersion: 2, requests: []}));
            result.invalidHandle = rejects(() => lookup({}, baselineRequests));
            result.copiedHandle = rejects(() => lookup({...held}, baselineRequests));
            result.badArgument = rejects(() => program.call(client.lookupEntry, held, 17));
            result.recovered = lookup(held, baselineRequests);
            other = await createProgram(options);
            const foreign = other.call(client.prepareEntry, campaign[0].input);
            result.crossRuntime = rejects(() => lookup(foreign, baselineRequests));
        } finally {
            other?.dispose();
            program.dispose();
        }
        result.disposed = rejects(() => program.call(client.lookupEntry, held, baselineRequests));
        const replacement = await createProgram(options);
        try {
            result.staleHandle = rejects(() => replacement.call(client.lookupEntry, held, baselineRequests));
            const fresh = replacement.call(client.prepareEntry, campaign[0].input);
            result.replacement = JSON.parse(replacement.call(client.lookupEntry, fresh, baselineRequests));
        } finally {
            replacement.dispose();
        }
        return result;
    }""", campaign)
    assert result["actual"] == [
        {"id": case["id"], "output": case["expected"]}
        for case in campaign if case["expected"]["ok"]
    ]
    assert len(result["prepareFailures"]) == sum(not case["expected"]["ok"] for case in campaign)
    assert all(result["prepareFailures"])
    assert result["recovered"] == result["replacement"] == campaign[0]["expected"]
    for field in ("malformedRequest", "wrongVersion"):
        assert not result[field]["ok"]
        assert result[field]["error"]
        assert result[field]["results"] == []
    for field in ("invalidHandle", "copiedHandle", "badArgument", "crossRuntime", "disposed", "staleHandle"):
        assert result[field]


def test_data_api_uses_shared_lean_lookups_and_original_objects(page, vir_client_site, vir_manifest_resolver_site):
    _, campaign = vir_manifest_resolver_site
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async campaign => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const shared = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const ready = await shared.getBlueprintProgram();
        const originalProgram = ready.program;
        const calls = {label: 0, declaration: 0};
        // Acceptance counters only; the timing campaign does not install this wrapper.
        ready.program = {call(entry, ...args) {
            if (entry === ready.entries.manifestResolveLabel) calls.label++;
            if (entry === ready.entries.manifestResolveDeclaration) calls.declaration++;
            return originalProgram.call(entry, ...args);
        }};
        const actual = [];
        let identity = true;
        try {
            for (const testCase of campaign) {
                if (!testCase.expected.ok) continue;
                const input = JSON.parse(testCase.input);
                const requests = input.requests.filter(request =>
                    request.kind === 'label' || request.kind === 'declaration');
                if (!requests.length) continue;
                const data = createBlueprintDataApi({fetchJson: async () => input.manifest});
                const map = await data.loadManifest();
                const before = calls.label + calls.declaration;
                const outputs = await Promise.all(requests.map(request => request.kind === 'label'
                    ? data.resolveLabel(request.value, request.facet ? {facet: request.facet} : undefined)
                    : data.resolveDeclaration(request.value)));
                const nonEmptyCount = requests.filter(request => typeof request.value === 'string' && request.value.trim()).length;
                if ((calls.label + calls.declaration) - before !== nonEmptyCount) {
                    throw Error('Expected one zero-copy VIR lookup per non-empty request');
                }
                outputs.forEach(output => {
                    if (output.manifestEntry) {
                        const entry = map.get(output.manifestEntry.key.trim());
                        identity &&= output.manifestEntry === entry && output.sourceLocation === entry.sourceLocation;
                    }
                });
                actual.push({id: testCase.id, outputs});
            }
            const manifest = JSON.parse(campaign[0].input).manifest;
            const data = createBlueprintDataApi({fetchJson: async () => manifest});
            await data.resolveLabel('alpha');
            const beforeReset = calls.label + calls.declaration;
            data.resetStores();
            await Promise.all([data.resolveLabel('alpha'), data.resolveDeclaration('Nat.add')]);
            const resetPreparedOnce = (calls.label + calls.declaration) === beforeReset + 2;
            const replacementEntry = {...manifest.previews[0], key: 'beta--statement', label: 'beta',
                authoredLabel: 'beta', parent: null, parentTitle: null};
            const replacement = {previews: [replacementEntry], groups: [], nodes: [{label: 'beta'}], sourceDocuments: []};
            let finishOld;
            const changing = createBlueprintDataApi({fetchJson: () => new Promise(resolve => {finishOld = resolve;})});
            const oldLookup = changing.resolveLabel('alpha');
            changing.setFetchJson(async () => replacement);
            const newLookup = await changing.resolveLabel('beta');
            finishOld(manifest);
            const oldResult = await oldLookup;
            const current = await changing.loadManifest();
            const staleLoadIgnored = newLookup.manifestEntry === replacementEntry && !oldResult.ok &&
                current.size === 1 && current.get('beta--statement') === replacementEntry;
            ready.program = originalProgram;
            shared.disposeBlueprintProgram();
            let disposed = false;
            try { await data.resolveLabel('alpha'); } catch (error) {disposed = /disposed/.test(error.message);}
            return {actual, identity, resetPreparedOnce, staleLoadIgnored, disposed, calls};
        } finally {
            ready.program = originalProgram;
            shared.disposeBlueprintProgram();
        }
    }""", campaign)
    expected = []
    for case in campaign:
        if not case["expected"]["ok"]:
            continue
        outputs = []
        for output in case["expected"]["results"]:
            if output["kind"] not in ("label", "declaration"):
                continue
            fields = ("ok", "reason", "key", "manifestEntry", "href", "sourceLocation")
            if output["kind"] == "label":
                fields += ("label", "facet")
            else:
                fields += ("declaration",)
            outputs.append({field: output[field] for field in fields})
        if outputs:
            expected.append({"id": case["id"], "outputs": outputs})
    assert result["actual"] == expected
    for field in ("identity", "resetPreparedOnce", "staleLoadIgnored", "disposed"):
        assert result[field]


def test_data_api_reset_during_runtime_startup_uses_current_manifest(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    held_requests = []
    page.route("**/*.wasm", lambda route: held_requests.append(route))
    # Hold the real cold-start asset request, not a replacement runtime or timer.
    with page.expect_request("**/*.wasm"):
        page.evaluate("""async () => {
            const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
            const entry = {key: 'alpha--statement', label: 'alpha', targetKind: 'block',
                facet: 'statement', href: '#old', sourceLocation: {ok: false}};
            window.changingData = createBlueprintDataApi({fetchJson: async () => ({previews: [entry], groups: [], nodes: [{label: 'alpha'}]})});
            window.oldLookup = changingData.resolveLabel('alpha');
        }""")
    page.evaluate("""async () => {
        window.currentEntry = {key: 'alpha--statement', label: 'alpha', targetKind: 'block',
            facet: 'statement', href: '#current', sourceLocation: {ok: false}};
        changingData.setFetchJson(async () => ({previews: [currentEntry], groups: [], nodes: [{label: 'alpha'}]}));
        window.newLookup = changingData.resolveLabel('alpha');
        await changingData.loadManifest();
    }""")
    assert len(held_requests) == 1
    held_requests[0].continue_()
    result = page.evaluate("""async () => {
        const results = await Promise.all([oldLookup, newLookup]);
        const current = await changingData.resolveLabel('alpha');
        const {disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        disposeBlueprintProgram();
        return {hrefs: results.map(result => result.href),
            currentObjects: results.every(result => result.manifestEntry === currentEntry &&
                result.sourceLocation === currentEntry.sourceLocation),
            retainedCurrent: current.manifestEntry === currentEntry};
    }""")
    assert result["hrefs"] == ["#current", "#current"]
    assert result["currentObjects"] and result["retainedCurrent"]


def test_data_api_discards_obsolete_preparation_errors_and_retries_current_errors(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const shared = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const ready = await shared.getBlueprintProgram();
        const originalProgram = ready.program;
        const oldEntry = {key: 'alpha--statement', label: 'alpha', targetKind: 'block',
            facet: 'statement', href: '#old', sourceLocation: {ok: false}};
        const currentEntry = {...oldEntry, href: '#current'};
        const data = createBlueprintDataApi({fetchJson: async () => ({previews: [oldEntry], groups: [], nodes: [{label: 'alpha'}]})});
        let lookupCalls = 0;
        try {
            // Fault injection at the lookup boundary: current failures reject cleanly
            // without poisoning the store, and subsequent retries succeed.
            ready.program = {call(entry, ...args) {
                if (entry === ready.entries.manifestResolveLabel && ++lookupCalls === 1) {
                    throw Error('transient lookup failure');
                }
                return originalProgram.call(entry, ...args);
            }};
            let currentRejected = false;
            try { await data.resolveLabel('alpha'); }
            catch (error) { currentRejected = error.message === 'transient lookup failure'; }
            const retried = await data.resolveLabel('alpha');
            const retryWorks = retried.manifestEntry === oldEntry && lookupCalls === 2;
            data.setFetchJson(async () => ({previews: [currentEntry], groups: [], nodes: [{label: 'alpha'}]}));
            const replaced = await data.resolveLabel('alpha');
            return {
                currentRejected,
                retryWorks,
                obsoleteIgnored: replaced.manifestEntry === currentEntry && lookupCalls === 3,
            };
        } finally {
            ready.program = originalProgram;
            shared.disposeBlueprintProgram();
        }
    }""")
    assert all(result.values())


def test_source_metadata_uses_lean_policy_and_original_references(page, vir_client_site, vir_manifest_resolver_site):
    _, campaign = vir_manifest_resolver_site
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async campaign => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const shared = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const ready = await shared.getBlueprintProgram();
        const originalProgram = ready.program;
        let fullManifestPrepares = 0;
        ready.program = {call(entry, ...args) {
            if (entry === ready.entries.manifestResolveLabel || entry === ready.entries.manifestResolveDeclaration) {
                fullManifestPrepares++;
            }
            return originalProgram.call(entry, ...args);
        }};
        const actual = [];
        let identity = true, noUnnecessaryFetch = true;
        try {
            for (const testCase of campaign) {
                if (!testCase.expected.ok) continue;
                const input = JSON.parse(testCase.input);
                const requests = input.requests.filter(request => request.kind === 'sourceMetadata');
                if (!requests.length) continue;
                let fetches = 0;
                const data = createBlueprintDataApi({fetchJson: async () => {fetches++; return input.manifest;}});
                const outputs = [];
                for (const request of requests) {
                    const expected = testCase.expected.results.find(result => result.requestId === request.id);
                    const before = fetches;
                    const output = await data.resolveSourceMetadata(request.value);
                    const entry = expected.inputEntryIsNested === true ? request.value.manifestEntry :
                        expected.inputEntryIsNested === false ? request.value :
                        input.manifest.previews.find(entry => entry.key.trim() === output.key) || null;
                    identity &&= output.manifestEntry === entry;
                    output.sources.forEach((resolved, index) => {
                        const ref = entry.sources[index];
                        if (ref && typeof ref === 'object' && !Array.isArray(ref)) identity &&= resolved.sourceRef === ref;
                        if (Array.isArray(ref?.spans)) identity &&= resolved.spans === ref.spans;
                        const document = (input.manifest.sourceDocuments || []).find(document =>
                            document.id.trim() === resolved.documentId) || null;
                        identity &&= resolved.document === document;
                    });
                    // Missing inputs and direct inputs without document IDs do not fetch the manifest.
                    if (output.reason === 'missing-key' || (expected.inputEntryIsNested !== null &&
                        output.sources.every(ref => !ref.documentId))) {
                        noUnnecessaryFetch &&= fetches === before;
                    }
                    outputs.push(output);
                }
                actual.push({id: testCase.id, outputs});
            }
            const manifest = JSON.parse(campaign[0].input).manifest;
            const direct = {key: 'detached', sources: [{document: 'paper', spans: []},
                {document: ' paper ', spans: []}]};
            let attempts = 0;
            const retrying = createBlueprintDataApi({fetchJson: async () => {
                if (++attempts === 1) throw Error('offline source fixture');
                return manifest;
            }});
            const failed = await retrying.resolveSourceMetadata(direct);
            const recovered = await retrying.resolveSourceMetadata(direct);
            const retryWorks = failed.ok && failed.sources.every(ref => ref.document === null) &&
                recovered.sources.every(ref => ref.document === manifest.sourceDocuments[0]) && attempts === 2;
            const cache = createBlueprintDataApi({fetchJson: async () => manifest});
            await cache.loadManifest();
            ready.program = originalProgram;
            shared.disposeBlueprintProgram();
            let disposed = false;
            try { await cache.resolveSourceMetadata(direct); } catch (error) {disposed = /disposed/.test(error.message);}
            return {actual, identity, noUnnecessaryFetch, fullManifestPrepares, retryWorks, disposed};
        } finally {
            ready.program = originalProgram;
            shared.disposeBlueprintProgram();
        }
    }""", campaign)
    expected = []
    for case in campaign:
        if not case["expected"]["ok"]:
            continue
        outputs = [
            {key: output[key] for key in ("ok", "key", "reason", "manifestEntry", "sources")}
            for output in case["expected"]["results"] if output["kind"] == "sourceMetadata"
        ]
        if outputs:
            expected.append({"id": case["id"], "outputs": outputs})
    assert result["actual"] == expected
    for field in ("identity", "noUnnecessaryFetch", "retryWorks", "disposed"):
        assert result[field]
    assert result["fullManifestPrepares"] == 0


def test_data_api_reset_while_warm_lookup_is_pending_returns_replacement(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const {disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const oldEntry = {key: 'n--statement', label: 'n', authoredLabel: 'n', targetKind: 'block',
            facet: 'statement', href: '#old', sourceLocation: {ok: false}};
        const replacementEntry = {key: 'n--statement', label: 'n', authoredLabel: 'n', targetKind: 'block',
            facet: 'statement', href: '#replacement', sourceLocation: {ok: false}};
        let replacementFetches = 0;
        const data = createBlueprintDataApi({
            fetchJson: async () => ({previews: [oldEntry], groups: [], nodes: [{label: 'n'}]})
        });
        try {
            const warmed = await data.resolveLabel('n');
            const pending = data.resolveLabel('n');
            data.setFetchJson(async () => {
                replacementFetches++;
                return {previews: [replacementEntry], groups: [], nodes: [{label: 'n'}]};
            });
            const resolved = await pending;
            const after = await data.resolveLabel('n');
            return {
                warmedHref: warmed.href,
                replacementFetches,
                ok: resolved.ok,
                reason: resolved.reason,
                href: resolved.href,
                sameObject: resolved.manifestEntry === replacementEntry,
                afterSameObject: after.manifestEntry === replacementEntry,
            };
        } finally {
            disposeBlueprintProgram();
        }
    }""")
    assert result["warmedHref"] == "#old"
    assert result["replacementFetches"] == 1
    assert result["ok"] and result["reason"] == ""
    assert result["href"] == "#replacement"
    assert result["sameObject"] and result["afterSameObject"]


def test_data_api_nested_microtask_reset_on_warm_label_and_declaration_lookups(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const shared = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const ready = await shared.getBlueprintProgram();
        const originalProgram = ready.program;
        const oldBlock = {key: 'n--statement', label: 'n', authoredLabel: 'n', targetKind: 'block',
            facet: 'statement', href: '#old-block', sourceLocation: {ok: false}};
        const newBlock = {key: 'n--statement', label: 'n', authoredLabel: 'n', targetKind: 'block',
            facet: 'statement', href: '#new-block', sourceLocation: {ok: false}};
        const oldDecl = {key: 'Informal.LeanCodePreview.Foo', label: 'Foo', authoredLabel: 'Foo',
            targetKind: 'leanDecl', facet: 'statement', href: '#old-decl', sourceLocation: {ok: false}};
        const newDecl = {key: 'Informal.LeanCodePreview.Foo', label: 'Foo', authoredLabel: 'Foo',
            targetKind: 'leanDecl', facet: 'statement', href: '#new-decl', sourceLocation: {ok: false}};
        const oldManifest = {previews: [oldBlock, oldDecl], groups: [], nodes: [{label: 'n'}]};
        const newManifest = {previews: [newBlock, newDecl], groups: [], nodes: [{label: 'n'}]};
        const runCase = async (kind, depth) => {
            const trace = [];
            let trackingLookup = false;
            let newFetches = 0;
            ready.program = {call(target, ...args) {
                if (trackingLookup && (target === ready.entries.manifestResolveLabel ||
                    target === ready.entries.manifestResolveDeclaration)) {
                    trace.push('lookup');
                }
                return originalProgram.call(target, ...args);
            }};
            const data = createBlueprintDataApi({fetchJson: async () => oldManifest});
            if (kind === 'label') await data.resolveLabel('n');
            else await data.resolveDeclaration('Foo');
            trackingLookup = true;
            const pending = kind === 'label' ? data.resolveLabel('n') : data.resolveDeclaration('Foo');
            let schedule = () => {
                trace.push('reset');
                data.setFetchJson(async () => {
                    newFetches++;
                    return newManifest;
                });
            };
            for (let i = 0; i < depth; i++) {
                const next = schedule;
                schedule = () => queueMicrotask(next);
            }
            schedule();
            const resolved = await pending;
            trackingLookup = false;
            for (let i = 0; i <= depth; i++) await Promise.resolve();
            const pendingTrace = trace.slice();
            const pendingNewFetches = newFetches;
            const after = kind === 'label' ? await data.resolveLabel('n') : await data.resolveDeclaration('Foo');
            ready.program = originalProgram;
            const expectedNew = kind === 'label' ? newBlock : newDecl;
            const expectedOld = kind === 'label' ? oldBlock : oldDecl;
            return {
                trace: pendingTrace,
                newFetches: pendingNewFetches,
                ok: resolved.ok,
                isNew: resolved.manifestEntry === expectedNew,
                isOld: resolved.manifestEntry === expectedOld,
                afterIsNew: after.manifestEntry === expectedNew,
            };
        };
        try {
            const results = {};
            for (const kind of ['label', 'declaration']) {
                for (const depth of [0, 1, 2, 3]) {
                    results[`${kind}_${depth}`] = await runCase(kind, depth);
                }
            }
            return results;
        } finally {
            ready.program = originalProgram;
            shared.disposeBlueprintProgram();
        }
    }""")
    for kind in ("label", "declaration"):
        for depth in (0, 1, 2, 3):
            entry = result[f"{kind}_{depth}"]
            assert entry["ok"] and entry["afterIsNew"], (kind, depth, entry)
            assert entry["trace"] in (["reset", "lookup"], ["lookup", "reset"]), (kind, depth, entry)
            if entry["trace"][0] == "reset":
                # If reset fired before VIR lookup, the lookup MUST return the new entry.
                assert entry["isNew"] and entry["newFetches"] == 1, (kind, depth, entry)
            else:
                # If lookup completed synchronously before reset fired, it legitimately saw old.
                assert entry["isOld"] and entry["newFetches"] == 0, (kind, depth, entry)
        # Depth 0 and 1 must always intercept before lookup.
        assert result[f"{kind}_0"]["trace"] == ["reset", "lookup"] and result[f"{kind}_0"]["isNew"]
        assert result[f"{kind}_1"]["trace"] == ["reset", "lookup"] and result[f"{kind}_1"]["isNew"]


def test_data_api_rejects_invalid_lookup_response(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const shared = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const ready = await shared.getBlueprintProgram();
        const originalProgram = ready.program;
        const entry = {key: 'alpha--statement', label: 'alpha', authoredLabel: 'alpha', targetKind: 'block',
            facet: 'statement', href: '#alpha', sourceLocation: {ok: false}};
        const data = createBlueprintDataApi({
            fetchJson: async () => ({previews: [entry], groups: [], nodes: [{label: 'alpha'}]})
        });
        try {
            ready.program = {call(target, ...args) {
                if (target === ready.entries.manifestResolveLabel) {
                    return {ok: 'invalid'};
                }
                return originalProgram.call(target, ...args);
            }};
            let rejected = false;
            let message = '';
            try { await data.resolveLabel('alpha'); }
            catch (error) { rejected = true; message = String(error.message || error); }
            return {rejected, message};
        } finally {
            ready.program = originalProgram;
            shared.disposeBlueprintProgram();
        }
    }""")
    assert result["rejected"] and "Invalid manifest resolver response" in result["message"]


def test_source_metadata_preserves_own_manifest_entry_guard(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const {disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const indexedEntry = {
            key: 'alpha--statement',
            targetKind: 'block',
            label: 'alpha',
            authoredLabel: 'alpha',
            facet: 'statement',
            href: '#alpha',
            sourceLocation: {ok: false},
            sources: [{document: 'paper', spans: [{page: '42'}]}],
        };
        const manifest = {
            previews: [indexedEntry],
            groups: [],
            nodes: [{label: 'alpha'}],
            sourceDocuments: [
                {id: 'paper', title: 'Paper'},
                {id: 'wrong', title: 'Wrong'},
            ],
        };
        const data = createBlueprintDataApi({fetchJson: async () => manifest});
        try {
            const nonEnumerableNull = {
                key: 'alpha--statement',
                sources: [{document: 'wrong', spans: [{page: '1'}]}],
            };
            Object.defineProperty(nonEnumerableNull, 'manifestEntry', {
                value: null, enumerable: false, configurable: true,
            });
            const enumerableUndefined = {
                key: 'alpha--statement',
                manifestEntry: undefined,
                sources: [{document: 'wrong', spans: [{page: '2'}]}],
            };
            const first = await data.resolveSourceMetadata(nonEnumerableNull);
            const second = await data.resolveSourceMetadata(enumerableUndefined);
            return {
                firstOk: first.ok,
                firstSameEntry: first.manifestEntry === indexedEntry,
                firstDocs: first.sources.map(ref => ref.documentId),
                secondOk: second.ok,
                secondSameEntry: second.manifestEntry === indexedEntry,
                secondDocs: second.sources.map(ref => ref.documentId),
            };
        } finally {
            disposeBlueprintProgram();
        }
    }""")
    assert result["firstOk"] and result["firstSameEntry"] and result["firstDocs"] == ["paper"]
    assert result["secondOk"] and result["secondSameEntry"] and result["secondDocs"] == ["paper"]


def test_source_metadata_snapshots_input_across_deferred_fetch(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const {disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const alphaEntry = {
            key: 'alpha--statement',
            targetKind: 'block',
            label: 'alpha',
            authoredLabel: 'alpha',
            facet: 'statement',
            href: '#alpha',
            sourceLocation: {ok: false},
            sources: [{document: 'alpha-doc', spans: [{page: '1'}]}],
        };
        const betaEntry = {
            key: 'beta--statement',
            targetKind: 'block',
            label: 'beta',
            authoredLabel: 'beta',
            facet: 'statement',
            href: '#beta',
            sourceLocation: {ok: false},
            sources: [{document: 'beta-doc', spans: [{page: '2'}]}],
        };
        const alphaDoc = {id: 'alpha-doc', title: 'Alpha Paper'};
        const betaDoc = {id: 'beta-doc', title: 'Beta Paper'};
        const manifest = {
            previews: [alphaEntry, betaEntry],
            groups: [],
            nodes: [{label: 'alpha'}, {label: 'beta'}],
            sourceDocuments: [alphaDoc, betaDoc],
        };
        let releaseFetch;
        let markFetchStarted;
        const fetchStarted = new Promise(resolve => { markFetchStarted = resolve; });
        const data = createBlueprintDataApi({
            fetchJson: () => new Promise(resolve => {
                releaseFetch = () => resolve(manifest);
                markFetchStarted();
            }),
        });
        try {
            const wrapper = {key: 'alpha--statement', manifestEntry: null};
            const pending = data.resolveSourceMetadata(wrapper);
            await fetchStarted;
            // Mutate caller wrapper while manifest fetch is suspended.
            wrapper.key = 'beta--statement';
            releaseFetch();
            const resolved = await pending;
            return {
                ok: resolved.ok,
                key: resolved.key,
                sameEntry: resolved.manifestEntry === alphaEntry,
                docIds: resolved.sources.map(ref => ref.documentId),
                sameDoc: resolved.sources.length === 1 && resolved.sources[0].document === alphaDoc,
            };
        } finally {
            disposeBlueprintProgram();
        }
    }""")
    assert result["ok"] and result["key"] == "alpha--statement"
    assert result["sameEntry"] and result["docIds"] == ["alpha-doc"] and result["sameDoc"]


def test_source_metadata_snapshots_source_slots_across_mutations(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const {disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const docA = {id: 'a', title: 'Document A'};
        const docB = {id: 'b', title: 'Document B'};
        const manifest = {
            previews: [],
            groups: [],
            nodes: [],
            sourceDocuments: [docA, docB],
        };
        let releaseDocFetch;
        let markDocFetchStarted;
        const docFetchStarted = new Promise(resolve => { markDocFetchStarted = resolve; });
        const data = createBlueprintDataApi({
            fetchJson: () => new Promise(resolve => {
                releaseDocFetch = () => resolve(manifest);
                markDocFetchStarted();
            }),
        });
        try {
            // Case 1: replace the entire entry.sources array immediately while VIR startup is pending.
            const spansA1 = [{page: '1'}];
            const refA1 = {document: 'a', spans: spansA1};
            const entry1 = {key: 'direct-1--statement', sources: [refA1]};
            const pending1 = data.resolveSourceMetadata(entry1);
            entry1.sources = [{document: 'b', spans: [{page: '99'}]}];

            // Case 2: replace an individual element in entry.sources while document fetch is pending.
            const spansA2 = [{page: '1'}];
            const refA2 = {document: 'a', spans: spansA2};
            const entry2 = {key: 'direct-2--statement', sources: [refA2]};
            const pending2 = data.resolveSourceMetadata(entry2);

            await docFetchStarted;
            entry2.sources[0] = {document: 'b', spans: [{page: '99'}]};
            releaseDocFetch();

            const [res1, res2] = await Promise.all([pending1, pending2]);
            return {
                ok1: res1.ok,
                docId1: res1.sources[0]?.documentId,
                sameDoc1: res1.sources[0]?.document === docA,
                sameRef1: res1.sources[0]?.sourceRef === refA1,
                sameSpans1: res1.sources[0]?.spans === spansA1,
                ok2: res2.ok,
                docId2: res2.sources[0]?.documentId,
                sameDoc2: res2.sources[0]?.document === docA,
                sameRef2: res2.sources[0]?.sourceRef === refA2,
                sameSpans2: res2.sources[0]?.spans === spansA2,
            };
        } finally {
            disposeBlueprintProgram();
        }
    }""")
    assert result["ok1"] and result["docId1"] == "a"
    assert result["sameDoc1"] and result["sameRef1"] and result["sameSpans1"]
    assert result["ok2"] and result["docId2"] == "a"
    assert result["sameDoc2"] and result["sameRef2"] and result["sameSpans2"]


def test_source_metadata_honors_own_enumerable_fields_and_sparse_sources(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const {disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const paperDoc = {id: 'paper', title: 'Paper'};
        const otherDoc = {id: 'other', title: 'Other'};
        const indexedEntry = {
            key: 'alpha--statement',
            targetKind: 'block',
            label: 'alpha',
            authoredLabel: 'alpha',
            facet: 'statement',
            href: '#alpha',
            sourceLocation: {ok: false},
            sources: [{document: 'paper', spans: [{page: '7'}]}],
        };
        const manifest = {
            previews: [indexedEntry],
            groups: [],
            nodes: [{label: 'alpha'}],
            sourceDocuments: [paperDoc, otherDoc],
        };
        const data = createBlueprintDataApi({fetchJson: async () => manifest});
        try {
            const inheritedWrapper = Object.create({
                sources: [{document: 'other', spans: [{page: '99'}]}],
            });
            inheritedWrapper.key = 'alpha--statement';
            const inheritedRes = await data.resolveSourceMetadata(inheritedWrapper);

            const nonEnumWrapper = {key: 'alpha--statement'};
            Object.defineProperty(nonEnumWrapper, 'sources', {
                value: [{document: 'other', spans: [{page: '98'}]}],
                enumerable: false,
                configurable: true,
            });
            const nonEnumRes = await data.resolveSourceMetadata(nonEnumWrapper);

            const sparseSources = [];
            sparseSources[1] = {document: 'paper', spans: [{page: '12'}]};
            const sparseEntry = {key: 'sparse--statement', sources: sparseSources};
            const sparseRes = await data.resolveSourceMetadata(sparseEntry);

            return {
                inheritedOk: inheritedRes.ok,
                inheritedSameEntry: inheritedRes.manifestEntry === indexedEntry,
                inheritedDocs: inheritedRes.sources.map(ref => ref.documentId),
                nonEnumOk: nonEnumRes.ok,
                nonEnumSameEntry: nonEnumRes.manifestEntry === indexedEntry,
                nonEnumDocs: nonEnumRes.sources.map(ref => ref.documentId),
                sparseOk: sparseRes.ok,
                sparseSameEntry: sparseRes.manifestEntry === sparseEntry,
                sparseDocs: sparseRes.sources.map(ref => ref.documentId),
                sparseSlot1SameRef: sparseRes.sources[1]?.sourceRef === sparseSources[1],
                sparseSlot1SameDoc: sparseRes.sources[1]?.document === paperDoc,
            };
        } finally {
            disposeBlueprintProgram();
        }
    }""")
    assert result["inheritedOk"] and result["inheritedSameEntry"] and result["inheritedDocs"] == ["paper"]
    assert result["nonEnumOk"] and result["nonEnumSameEntry"] and result["nonEnumDocs"] == ["paper"]
    assert result["sparseOk"] and result["sparseSameEntry"]
    assert result["sparseDocs"] == ["", "paper"]
    assert result["sparseSlot1SameRef"] and result["sparseSlot1SameDoc"]


def test_prewarm_failure_recovers_on_first_explicit_lookup(page, vir_client_site):
    fail_once = {"remaining": 1, "requests": 0}

    def intercept_program_manifest(route):
        fail_once["requests"] += 1
        if fail_once["remaining"] > 0:
            fail_once["remaining"] -= 1
            route.fulfill(status=503, content_type="text/plain", body="transient 503")
        else:
            route.continue_()

    page.route("**/vir/*/bundle.json", intercept_program_manifest)
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const shared = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const entry = {
            key: 'alpha--statement',
            targetKind: 'block',
            label: 'alpha',
            authoredLabel: 'alpha',
            facet: 'statement',
            defaultPreview: true,
            href: '#alpha',
            sourceLocation: {ok: false},
        };
        const data = createBlueprintDataApi({
            fetchJson: async () => ({previews: [entry], groups: [], nodes: [{label: 'alpha'}]}),
        });
        try {
            shared.prewarmBlueprintProgram();
            // Wait for the real idle callback to fire and fail on the 503.
            await new Promise(resolve => {
                if (typeof requestIdleCallback === 'function') {
                    requestIdleCallback(() => setTimeout(resolve, 100), {timeout: 2000});
                } else {
                    setTimeout(resolve, 1700);
                }
            });
            const resolved = await data.resolveLabel('alpha');
            shared.disposeBlueprintProgram();
            let disposedRejected = false;
            try { await data.resolveLabel('alpha'); }
            catch (error) { disposedRejected = /disposed/.test(error.message); }
            return {
                ok: resolved.ok,
                sameEntry: resolved.manifestEntry === entry,
                disposedRejected,
            };
        } finally {
            shared.disposeBlueprintProgram();
        }
    }""")
    assert fail_once["remaining"] == 0
    assert fail_once["requests"] >= 3
    assert result["ok"] and result["sameEntry"] and result["disposedRejected"]


def test_data_api_large_manifest_stays_instant_with_zero_copy_handles(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const shared = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const nodes = [];
        const previews = [];
        const heavyBlob = 'x'.repeat(12000);
        for (let i = 0; i < 305; i++) {
            const label = `node_${i}`;
            nodes.push({label, assessment: {details: heavyBlob, assumptions: ['propext', 'Classical.choice']}});
            previews.push({
                key: `${label}--statement`,
                targetKind: 'block',
                label,
                authoredLabel: label,
                facet: 'statement',
                defaultPreview: true,
                href: `Chapter/#${label}`,
                sourceLocation: {ok: true, location: {path: 'Blueprint.lean', range: {start: {line: i, character: 0}, end: {line: i, character: 5}}}},
                codeData: {highlighted: heavyBlob},
                externalMarkup: [{language: 'markdown', slot: 'statement', raw: heavyBlob}],
                uses: [{label: 'node_0', title: 'Node 0'}],
                usedBy: [],
                sources: [{document: 'paper', spans: [{page: String(i)}]}],
            });
            previews.push({
                key: `${label}--proof`,
                targetKind: 'block',
                label,
                authoredLabel: label,
                facet: 'proof',
                href: `Chapter/#${label}--proof`,
                sourceLocation: {ok: false},
                codeData: {highlighted: heavyBlob},
                uses: [],
                usedBy: [],
                sources: [],
            });
        }
        for (let i = 0; i < 119; i++) {
            previews.push({
                key: `Informal.LeanCodePreview.Decl_${i}`,
                targetKind: 'leanDecl',
                label: `Decl_${i}`,
                authoredLabel: `Decl_${i}`,
                facet: 'statement',
                href: `Code/#Decl_${i}`,
                sourceLocation: {ok: false},
                codeData: {highlighted: heavyBlob},
            });
        }
        const manifest = {
            previews,
            groups: [],
            nodes,
            graphs: [{schemaVersion: 8, key: 'graph:large', dot: 'digraph {' + heavyBlob.repeat(80) + '}'}],
            sourceDocuments: [{id: 'paper', title: 'Large paper', raw: heavyBlob}],
        };
        const fullBytes = JSON.stringify(manifest).length;
        try {
            await shared.getBlueprintProgram();
            const data = createBlueprintDataApi({fetchJson: async () => manifest});
            await data.loadManifest();
            const start = performance.now();
            let timerDelayMs = null;
            const timerDone = new Promise(resolve => {
                setTimeout(() => {
                    timerDelayMs = performance.now() - start;
                    resolve();
                }, 0);
            });
            const lookup = await data.resolveLabel('node_300');
            const firstLookupMs = performance.now() - start;
            await timerDone;
            const secondStart = performance.now();
            const secondLookup = await data.resolveLabel('node_12');
            const secondLookupMs = performance.now() - secondStart;
            const expectedEntry = previews.find(entry => entry.key === 'node_300--statement');
            return {
                fullBytes,
                ok: lookup.ok,
                sameEntry: lookup.manifestEntry === expectedEntry,
                sameSourceLocation: lookup.sourceLocation === expectedEntry.sourceLocation,
                secondOk: secondLookup.ok,
                firstLookupMs,
                secondLookupMs,
                timerDelayMs,
            };
        } finally {
            shared.disposeBlueprintProgram();
        }
    }""")
    assert result["fullBytes"] > 10_000_000
    assert result["ok"] and result["sameEntry"] and result["sameSourceLocation"] and result["secondOk"]
    assert result["firstLookupMs"] < 100, result
    assert result["timerDelayMs"] < 100, result


@pytest.mark.skipif(not os.environ.get("VBP_RESOLVER_BENCH_INPUT"), reason="opt-in full manifest measurement")
def test_data_api_full_manifest_costs(page, browser, vir_client_site):
    input_path = os.environ["VBP_RESOLVER_BENCH_INPUT"]
    with open(input_path, "rb") as source:
        raw = source.read()
    manifest = json.loads(raw)
    blocks = [entry for entry in manifest["previews"] if entry.get("targetKind") == "block"]
    label = blocks[len(blocks) // 2]["label"]
    missing = "__manifest_measurement_missing__"
    assert all(entry.get("label") != missing for entry in blocks)
    requests = [{"id": "present", "kind": "label", "value": label},
                {"id": "missing", "kind": "label", "value": missing}]
    native = subprocess.run(
        [str(PACKAGE_ROOT / "scripts/lean-low-priority"), str(PACKAGE_ROOT / ".lake/build/bin/manifest-resolver-oracle")],
        cwd=PACKAGE_ROOT, input=json.dumps({"abiVersion": 1, "manifest": manifest, "requests": requests}) + "\n",
        capture_output=True, text=True, check=True, timeout=60,
    )
    native_output = json.loads(native.stdout)
    assert native_output["ok"], native_output["error"]
    fields = ("ok", "reason", "key", "label", "facet", "manifestEntry", "href", "sourceLocation")
    expected = [{key: result[key] for key in fields} for result in native_output["results"]]
    page.goto(f"{vir_client_site}/client.json")
    setup = page.evaluate("""async ({manifest, requests, expected}) => {
        const {createBlueprintDataApi} = await import('./-verso-data/Commands/preview-runtime-data.mjs');
        const {getBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const data = createBlueprintDataApi({fetchJson: async () => manifest});
        const normalize = value => Array.isArray(value) ? value.map(normalize) :
            value && typeof value === 'object' ? Object.fromEntries(Object.keys(value).sort().map(key =>
                [key, normalize(value[key])])) : value;
        const check = outputs => {
            if (JSON.stringify(normalize(outputs)) !== JSON.stringify(normalize(expected))) {
                throw Error('Full native/public-API parity failed');
            }
            if (outputs[0].manifestEntry !== map.get(outputs[0].key.trim())) throw Error('Entry identity lost');
        };
        const mapStart = performance.now();
        const map = await data.loadManifest();
        const hostValidationMs = performance.now() - mapStart;
        const openStart = performance.now();
        const ready = await getBlueprintProgram();
        const runtimeOpenMs = performance.now() - openStart;
        const firstStart = performance.now();
        const first = await data.resolveLabel(requests[0].value);
        const prepareAndFirstLookupMs = performance.now() - firstStart;
        check([first, await data.resolveLabel(requests[1].value)]);
        const pair = async () => Promise.all(requests.map(request => data.resolveLabel(request.value)));
        for (let i = 0; i < 3; i++) check(await pair());
        window.resolverMeasurement = {pair, check};
        return {hostValidationMs, runtimeOpenMs, prepareAndFirstLookupMs,
            entries: manifest.previews.length, programEntries: ready.entries};
    }""", {"manifest": manifest, "requests": requests, "expected": expected})
    runs = []
    for block in range(6):
        row = page.evaluate("""async () => {
            const {pair, check} = window.resolverMeasurement;
            let output;
            const start = performance.now();
            for (let i = 0; i < 10; i++) output = await pair();
            const elapsedMs = performance.now() - start;
            check(output); // Validation is outside the measured interval.
            return {iterations: 10, elapsedMs, perPairMs: elapsedMs / 10};
        }""")
        runs.append({"block": block, **row})
    # Separate attribution capture, excluded from headline observations.
    cdp = page.context.new_cdp_session(page)
    cdp.send("Profiler.enable")
    cdp.send("Profiler.setSamplingInterval", {"interval": 1000})
    cdp.send("Profiler.start")
    page.evaluate("""async () => {
        for (let i = 0; i < 20; i++) {
            const result = await window.resolverMeasurement.pair();
            window.resolverMeasurement.check(result);
        }
    }""")
    profile = cdp.send("Profiler.stop")["profile"]
    cdp.detach()
    ordered = sorted(run["perPairMs"] for run in runs)
    median = (ordered[2] + ordered[3]) / 2
    bundle = detect_harness_layout(PACKAGE_ROOT).artifact_root / "manifest-data-api-perf" / str(time.time_ns())
    bundle.mkdir(parents=True)
    (bundle / "input-manifest.json").write_bytes(raw)
    (bundle / "warm.cpuprofile").write_text(json.dumps(profile))
    relative_sources = ["src/VersoBlueprint/Commands/preview-runtime-data.mjs",
                        "src/VersoBlueprint/Commands/manifest-resolver.mjs",
                        "src/VersoBlueprintVir/Program.lean",
                        "src/VersoBlueprintRuntime/ManifestPolicy.lean",
                        "src/VersoBlueprintRuntime/ManifestResolver.lean",
                        "tests/browser/test_vir_manifest_resolver.py"]
    metadata = {
        "inputPath": input_path, "inputBytes": len(raw), "inputSha256": hashlib.sha256(raw).hexdigest(),
        "head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=PACKAGE_ROOT, text=True).strip(),
        "trackedDiffSha256": hashlib.sha256(subprocess.check_output(["git", "diff", "HEAD"], cwd=PACKAGE_ROOT)).hexdigest(),
        "sources": {path: hashlib.sha256((PACKAGE_ROOT / path).read_bytes()).hexdigest() for path in relative_sources},
        "browser": browser.version, "toolchain": (PACKAGE_ROOT / "lean-toolchain").read_text().strip(),
        "setup": setup, "runs": runs, "medianWarmPairMs": median,
        "boundary": "two public resolveLabel calls, retained manifest/runtime, original complete entry result",
        "exclusions": "input JSON parsing, asset/module import, RPC/LSP, build, DOM/paint; runtime open is separate",
        "repeats": "3 warmup pairs; 6 blocks of 10 pairs; no candidate speedup comparison",
        "profile": "separate Chromium main-thread capture at requested 1000 us interval; unresolved Wasm symbols",
    }
    config = detect_harness_layout(PACKAGE_ROOT).artifact_root / "vir-client-example" / "-verso-data" / "Commands" / "blueprint-vir.mjs"
    metadata["programConfig"] = config.read_text()
    metadata["programConfigSha256"] = hashlib.sha256(config.read_bytes()).hexdigest()
    (bundle / "result.json").write_text(json.dumps(metadata, indent=2))
    print(f"manifest public API: setup={setup}; warm pair median={median:.3f} ms; evidence={bundle}")
