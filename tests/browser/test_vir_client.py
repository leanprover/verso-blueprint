import gzip
import json
import os
import re
import shutil
import struct
import subprocess
import tempfile
import urllib.request
from pathlib import Path

import pytest
from playwright.sync_api import expect

from conftest import (
    MULTI_SITE_REQUIRED_FILES,
    _shared_session_root,
    build_test_blueprint_site,
    prebuilt_site_is_current,
    resolve_prebuilt_showcase_dir,
    serve_site,
)
from support import PACKAGE_ROOT, lake_build_lock


@pytest.fixture(scope="session")
def vir_client_output_dir(tmp_path_factory):
    session_root = _shared_session_root(tmp_path_factory)
    destination = session_root / "session-vir-client-example"
    with lake_build_lock():
        if (destination / "client.json").is_file():
            return destination
        staging_dir = Path(tempfile.mkdtemp(prefix=".staging-vir-client-", dir=session_root))
        try:
            subprocess.run(
                [str(PACKAGE_ROOT / "scripts/lean-low-priority"), "lake", "exe",
                 "vir-client-example", str(staging_dir)],
                cwd=PACKAGE_ROOT,
                check=True,
            )
            if not (staging_dir / "client.json").is_file():
                raise RuntimeError(f"Incomplete staged vir-client-example output at {staging_dir}")
            os.replace(staging_dir, destination)
        finally:
            if staging_dir.exists():
                shutil.rmtree(staging_dir, ignore_errors=True)
    return destination


@pytest.fixture(scope="session")
def vir_client_site(vir_client_output_dir):
    with serve_site(vir_client_output_dir) as url:
        yield url


@pytest.fixture(scope="session")
def external_markup_manifest(request, tmp_path_factory):
    showcase_dir = resolve_prebuilt_showcase_dir(request.config.getoption("--site-dir"))
    if showcase_dir is not None:
        candidate = showcase_dir / "html-multi"
        if prebuilt_site_is_current(candidate, MULTI_SITE_REQUIRED_FILES):
            return candidate / "-verso-data" / "blueprint-manifest.json"
    site = build_test_blueprint_site(
        "preview_runtime_showcase",
        session_root=_shared_session_root(tmp_path_factory),
    )
    return site / "-verso-data" / "blueprint-manifest.json"


def test_vir_client_matches_native_and_disposes(page, vir_client_site):
    page.goto(vir_client_site)
    result = page.evaluate("""async () => {
        const client = await (await fetch(new URL('client.json', location.href))).json();
        const { createProgram } = await import(new URL(client.runtimeModule, location.href));
        const program = await createProgram({
            runtimeManifestUrl: new URL(client.runtimeManifest, location.href),
            programPackUrl: new URL(client.programPack, location.href),
        });
        const rejects = f => { try { f(); return false; } catch { return true; } };
        const result = {};
        try {
            result.actual = client.cases.map(({input}) => program.call(client.entry, input));
            result.expected = client.cases.map(({expected}) => expected);
            result.badArgument = rejects(() => program.call(client.entry, 17));
            result.missingExport = rejects(() => program.call('Missing.export', 'FLT'));
            result.recovered = program.call(client.entry, client.cases[1].input);
        } finally {
            program.dispose();
        }
        result.disposed = rejects(() => program.call(client.entry, 'FLT'));
        return result;
    }""")
    assert result["actual"] == result["expected"]
    assert len(result["actual"]) == 4
    assert result["badArgument"]
    assert result["missingExport"]
    assert result["recovered"] == result["expected"][1]
    assert result["disposed"]


def test_production_selector_is_lazy_shared_and_disposed(page, vir_client_site):
    requests = []
    page.on("request", lambda request: requests.append(request.url))
    # No example script: exercise the normal renderer without eager startup.
    page.goto(f"{vir_client_site}/client.json")
    native = page.evaluate("""async () => {
        const { renderBlueprintNodeInto } = await import('./-verso-data/Commands/preview-runtime-render.mjs');
        const host = document.createElement('section');
        const native = {key: 'native--statement', label: 'native', targetKind: 'block', defaultPreview: true};
        window.renderNative = () => renderBlueprintNodeInto(host, {label: 'native'}, {
            dataApi: {loadManifestEntry: async () => native,
                loadHtmlCacheEntry: async () => ({html: '<p>Native body</p>'})},
            canonicalPreviewHtmlByKey: new Map([[native.key, {html: '<p>Native shell</p>', href: ''}]]),
            hydrate: false,
        });
        return (await window.renderNative()).renderMode;
    }""")
    assert native == "native"
    assert not [url for url in requests if "/vir/" in url]
    result = page.evaluate("""async () => {
        const selector = await import('./-verso-data/Commands/preview-runtime-external-markup.mjs');
        const client = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const entry = {key: 'external--statement', label: 'external', targetKind: 'externalMarkup',
            defaultPreview: true, externalMarkup: [{language: 'markdown', slot: 'original', raw: 'Source'}]};
        const preference = {display: 'source'};
        const inputs = await Promise.all(Array.from({length: 8}, () =>
            selector.selectExternalMarkup(entry, [preference])));
        const identities = inputs.every(result => result.ok && result.markup === entry.externalMarkup[0] &&
            result.preference === preference);
        window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted: true}));
        const retained = (await selector.selectExternalMarkup(entry, [preference])).ok;
        const [firstProgram, sameProgram] = await Promise.all([
            client.getBlueprintProgram(), client.getBlueprintProgram()]);
        const shared = firstProgram === sameProgram && firstProgram.program.call(
            firstProgram.entries.externalMarkup, selector.selectionInput(entry, [preference]));
        // Explicit disposal and non-retained pagehide are both idempotent.
        client.disposeBlueprintProgram();
        window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted: false}));
        let disposed = false;
        try { await selector.selectExternalMarkup(entry, [preference]); }
        catch (error) { disposed = error.message.includes('disposed'); }
        const {renderBlueprintNodeInto} = await import('./-verso-data/Commands/preview-runtime-render.mjs');
        const host = document.createElement('section');
        const failed = await renderBlueprintNodeInto(host, {label: 'external', externalMarkup: preference}, {
            dataApi: {loadManifestEntry: async () => entry, loadHtmlCacheEntry: async () => null,
                htmlCacheDiagnosticHtml: () => 'No native body'}, hydrate: false,
        });
        const diagnostic = host.textContent;
        const quiet = await renderBlueprintNodeInto(host, {label: 'external', externalMarkup: preference}, {
            dataApi: {loadManifestEntry: async () => entry, loadHtmlCacheEntry: async () => null,
                htmlCacheDiagnosticHtml: () => 'No native body'}, hydrate: false, diagnostics: false,
        });
        return {identities, retained, disposed, shared: Boolean(shared && shared.ok), reason: failed.reason, diagnostic,
            quiet: quiet.reason === failed.reason && host.childNodes.length === 0,
            nativeAfterDisposal: (await window.renderNative()).renderMode};
    }""")
    assert result["identities"] and result["retained"] and result["disposed"] and result["shared"]
    assert result["reason"] == "external-markup-selection-failed"
    assert "External markup selection failed" in result["diagnostic"]
    assert result["quiet"]
    assert result["nativeAfterDisposal"] == "native"
    # Concurrent first requests open one program and one runtime, not eight.
    manifests = [url for url in requests if "/vir/" in url and url.endswith("/bundle.json")]
    packs = [url for url in requests if "/vir/" in url and url.endswith(".virres")]
    assert len(manifests) == len(set(manifests)) == 1
    assert len(packs) == len(set(packs)) == 1
    assert len([url for url in requests if "/vir/" in url and url.endswith(".wasm")]) == 1


def test_shared_program_encodes_graph_keys_and_creates_controls(page, vir_client_site):
    requests = []
    page.on("request", lambda request: requests.append(request.url))
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const client = await (await fetch('./client.json')).json();
        const {encodeGraphKey} = await import('./-verso-data/Commands/graph-runtime-id.mjs');
        const {createGraphBlock} = await import('./-verso-data/Commands/graph.mjs');
        const {getBlueprintProgram, disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const {selectExternalMarkup} = await import('./-verso-data/Commands/preview-runtime-external-markup.mjs');
        const graph = {schemaVersion: 12, key: 'graph:α-🦀', nodes: [], edges: [], groups: [],
            legends: [{kind: 'full', note: '', groups: [{key: 'status', title: 'Status', items: [{label: 'Node'}]}]}],
            variants: [{key: 'full', label: 'Full graph', dot: 'digraph {}', selectOnNodeId: [],
                hoverOnNodeId: [], previewKeyByNodeId: [], options: {direction: 'TB', pack: false}}]};
        const invalid = await createGraphBlock({...graph, key: ''});
        const before = performance.getEntriesByType('resource').filter(entry => entry.name.includes('/vir/')).length;
        const cases = [];
        for (const {input, expected} of client.htmlIdCases) cases.push({input, expected, actual: await encodeGraphKey(input)});
        const ready = await getBlueprintProgram();
        // Count actual entry calls outside a timing run: one per graph, not per control.
        const originalProgram = ready.program;
        let idCalls = 0;
        ready.program = {call(entry, ...args) {
            if (entry === ready.entries.htmlId) idCalls++;
            return originalProgram.call(entry, ...args);
        }};
        const encoded = originalProgram.call(ready.entries.htmlId, graph.key);
        const [first, second] = await Promise.all([createGraphBlock(graph), createGraphBlock(graph)]);
        const ids = [...first.querySelectorAll('[id]'), ...second.querySelectorAll('[id]')].map(node => node.id);
        const associations = [first, second].every(block => [...block.querySelectorAll('[for], [aria-controls]')].every(node => {
            const id = node.getAttribute('for') || node.getAttribute('aria-controls');
            return [...block.querySelectorAll('[id]')].some(target => target.id === id);
        }));
        const scalarPrefixes = ids.every(id => id.startsWith('bp-runtime-graph-' + encoded + '--'));
        ready.program = originalProgram;
        const selection = await selectExternalMarkup({externalMarkup: [{language: 'markdown', slot: '', raw: 'Body'}]}, [{display: 'source'}]);
        const same = ready === await getBlueprintProgram();
        const malformed = [];
        for (const key of [17, '\\ud800', '\\udc00', 'a\\ud800b']) {
            try { await encodeGraphKey(key); malformed.push(false); }
            catch (error) { malformed.push(error.message.includes('Unicode scalar')); }
        }
        const recovered = await encodeGraphKey('a-b.c');
        disposeBlueprintProgram();
        let disposed = false;
        try { await encodeGraphKey('after-disposal'); }
        catch (error) { disposed = error.message.includes('disposed'); }
        return {cases, invalid: invalid === null, before, ids, associations, scalarPrefixes, idCalls,
            selection: selection.ok, same, malformed, recovered, disposed};
    }""")
    assert result["invalid"] and result["before"] == 0
    assert len(result["cases"]) == 10
    for case in result["cases"]:
        assert case["actual"] == case["expected"], case
    assert len(result["ids"]) == len(set(result["ids"])) == 14
    assert result["associations"] and result["scalarPrefixes"]
    assert result["idCalls"] == 2
    assert result["selection"] and result["same"]
    assert all(result["malformed"])
    assert result["recovered"] == "a--b-002Ec"
    assert result["disposed"]
    manifests = [url for url in requests if "/vir/" in url and url.endswith("/bundle.json")]
    packs = [url for url in requests if "/vir/" in url and url.endswith(".virres")]
    assert len(manifests) == len(set(manifests)) == 1
    assert len(packs) == len(set(packs)) == 1
    assert len([url for url in requests if "/vir/" in url and url.endswith(".wasm")]) == 1


def test_production_selector_disposes_a_pending_open(page, vir_client_site):
    page.route("**/Commands/blueprint-vir.mjs", lambda route: route.fulfill(
        content_type="text/javascript", body="""export default {
            runtimeModule: './pending-runtime.mjs', runtimeManifest: './runtime.json',
            programPack: './program.virres', entries: {externalMarkup: 'select'}};"""))
    page.route("**/Commands/pending-runtime.mjs", lambda route: route.fulfill(
        content_type="text/javascript", body="""export async function createProgram() {
            window.openCount = (window.openCount || 0) + 1;
            await new Promise(resolve => {window.finishOpen = resolve;});
            return {call() {throw new Error('must not call a disposed program');},
                dispose() {window.disposeCount = (window.disposeCount || 0) + 1;}};
        }"""))
    page.goto(f"{vir_client_site}/client.json")
    page.evaluate("""async () => {
        const selector = await import('./-verso-data/Commands/preview-runtime-external-markup.mjs');
        window.pendingSelection = Promise.all(Array.from({length: 3}, () =>
            selector.selectExternalMarkup({}, []).then(() => false, error => error.message.includes('disposed'))));
    }""")
    page.wait_for_function("typeof window.finishOpen === 'function'")
    result = page.evaluate("""async () => {
        window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted: false}));
        window.finishOpen();
        return {rejected: await window.pendingSelection, opens: window.openCount, disposals: window.disposeCount};
    }""")
    assert result == {"rejected": [True, True, True], "opens": 1, "disposals": 1}


def test_production_selector_reports_missing_assets(page, vir_client_site):
    page.route("**/Commands/blueprint-vir.mjs", lambda route: route.abort())
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {renderBlueprintNodeInto} = await import('./-verso-data/Commands/preview-runtime-render.mjs');
        const host = document.createElement('section');
        const entry = {key: 'external--statement', label: 'external', targetKind: 'externalMarkup',
            defaultPreview: true, externalMarkup: [{language: 'markdown', slot: '', raw: 'Do not bypass Lean'}]};
        const result = await renderBlueprintNodeInto(host, {label: 'external', externalMarkup: {display: 'source'}}, {
            dataApi: {loadManifestEntry: async () => entry, loadHtmlCacheEntry: async () => null,
                htmlCacheDiagnosticHtml: () => 'No native body'}, hydrate: false,
        });
        return {reason: result.reason, text: host.textContent};
    }""")
    assert result["reason"] == "external-markup-selection-failed"
    assert "External markup selection failed" in result["text"]
    assert "Do not bypass Lean" not in result["text"]


def test_vir_external_markup_matches_native_and_expected(page, vir_client_site):
    page.goto(vir_client_site)
    result = page.evaluate("""async () => {
        const client = await (await fetch('client.json')).json();
        const moduleUrl = new URL('./-verso-data/Commands/preview-runtime-external-markup.mjs', location.href);
        const { default: config } = await import('./-verso-data/Commands/blueprint-vir.mjs');
        const { createProgram } = await import(new URL(config.runtimeModule, moduleUrl));
        const { createExternalMarkupSelector, selectionInput } = await import(moduleUrl);
        const { renderExternalMarkupSelectionInto } =
            await import('./-verso-data/Commands/preview-runtime-render.mjs');
        const program = await createProgram({
            runtimeManifestUrl: new URL(config.runtimeManifest, moduleUrl),
            programPackUrl: new URL(config.programPack, moduleUrl),
        });
        const select = createExternalMarkupSelector(program, config.entries.externalMarkup);
        const summarize = (result, entry, preferences) => ({
            ok: result.ok, reason: result.reason || '',
            markupIndex: result.markup === null ? null : entry.externalMarkup.indexOf(result.markup),
            preferenceIndex: result.preference === null ? null : preferences.indexOf(result.preference),
        });
        const compare = (entry, preferences, expected, facet = '') => {
            const actual = select(entry, preferences, facet);
            const summary = summarize(actual, entry, preferences);
            for (const key of Object.keys(expected)) {
                if (summary[key] !== expected[key]) {
                    throw new Error('VIR/expected selection differs: ' + JSON.stringify(summary));
                }
            }
            if (actual.markup !== (expected.markupIndex === null ? null : entry.externalMarkup[expected.markupIndex]) ||
                actual.preference !== (expected.preferenceIndex === null ? null : preferences[expected.preferenceIndex])) {
                throw new Error('Selection did not preserve object/callback identity');
            }
            return summary;
        };
        const results = [];
        let malformed, callbackIdentity, descriptorSize, disposed, badResults, providerIdentity;
        try {
            for (const test of client.selectionCases) {
                const entry = {externalMarkup: test.input.markups.map((markup, i) => ({
                    language: markup.language, slot: markup.slot,
                    raw: markup.hasContent ? 'Body ' + i : '',
                }))};
                const preferences = test.input.preferences.map(preference => preference.enabled ? {
                    language: preference.language, slot: preference.slot,
                    ...(preference.canRender ? {display: 'source'} : {}),
                } : null);
                results.push({name: test.name, actual: compare(entry, preferences, test.expected, test.input.facet || ''), expected: test.expected});
                const directInput = {
                    markups: test.input.markups,
                    preferences: test.input.preferences,
                    facet: test.input.facet ? {kind: 'some', value: test.input.facet} : {kind: 'none'},
                };
                const directRaw = program.call(config.entries.externalMarkup, directInput);
                const optIdx = opt => opt && opt.kind === 'some' ? Number(opt.value) : null;
                const direct = {
                    ok: directRaw.ok,
                    reason: directRaw.reason,
                    markupIndex: optIdx(directRaw.markupIndex),
                    preferenceIndex: optIdx(directRaw.preferenceIndex),
                };
                if (JSON.stringify(direct) !== JSON.stringify(test.expected)) {
                    for (const key of Object.keys(test.expected)) {
                        if (direct[key] !== test.expected[key]) throw new Error('Native/VIR differs: ' + test.name);
                    }
                }
            }
            const callbackError = new Error('callback error identity');
            const callback = () => { throw callbackError; };
            const opaque = {}; opaque.self = opaque;
            const entry = {externalMarkup: [null, {
                language: '\\u00a0MARKDOWN\\ufeff', slot: ' δοκιμή 🦀 ',
                raw: '\\u0000' + 'x'.repeat(100000), opaque,
            }]};
            const preferences = [17, null, {
                language: ' markdown ', slot: 'δοκιμή 🦀', render: callback,
            }];
            const expected = {ok: true, reason: '', markupIndex: 1, preferenceIndex: 2};
            compare(entry, preferences, expected);
            descriptorSize = JSON.stringify(selectionInput(entry, preferences)).length;
            const selection = select(entry, preferences);
            try {
                await renderExternalMarkupSelectionInto(document.createElement('div'), selection, {});
            } catch (error) { callbackIdentity = error === callbackError; }
            compare({externalMarkup: [{language: 'markdown', slot: 7, raw: ' '}]},
                    [{language: 'Markdown', slot: '7', display: ' SOURCE '}],
                    {ok: true, reason: '', markupIndex: 0, preferenceIndex: 0});
            compare({externalMarkup: [{language: 'Σ', slot: '', raw: 'x'}]},
                    [{language: 'σ', display: 'source'}],
                    {ok: true, reason: '', markupIndex: 0, preferenceIndex: 0});
            const sparseMarkups = [];
            sparseMarkups[2] = {language: 'markdown', slot: '', raw: 'Body'};
            const sparsePreferences = [];
            sparsePreferences[3] = {display: 'source'};
            compare({externalMarkup: sparseMarkups}, sparsePreferences,
                    {ok: true, reason: '', markupIndex: 2, preferenceIndex: 3});
            malformed = [null, {}, {markups: [], preferences: 17}].every(input => {
                try { program.call(config.entries.externalMarkup, input); return false; }
                catch { return true; }
            });
            const invalid = [null, [],
                {ok: true, reason: '', markupIndex: {kind: 'none'}, preferenceIndex: {kind: 'none'}},
                {ok: true, reason: '', markupIndex: {kind: 'some', value: 99n}, preferenceIndex: {kind: 'some', value: 2n}},
                {ok: false, reason: 'external-markup-missing', markupIndex: {kind: 'some', value: 1n}, preferenceIndex: {kind: 'some', value: 2n}},
                {ok: false, reason: 'external-markup-renderer-missing', markupIndex: {kind: 'none'}, preferenceIndex: {kind: 'none'}},
                {ok: false, reason: 'unknown', markupIndex: {kind: 'none'}, preferenceIndex: {kind: 'none'}}];
            badResults = invalid.every(output => {
                const invalidSelect = createExternalMarkupSelector({call: () => output}, 'test');
                try { invalidSelect(entry, preferences); return false; } catch { return true; }
            });
            const providerError = new Error('provider identity');
            try {
                createExternalMarkupSelector({call: () => {throw providerError;}}, 'test')(entry, preferences);
            } catch (error) { providerIdentity = error === providerError; }
            // Errors must not poison the retained program.
            compare(entry, preferences, expected);
        } finally { program.dispose(); }
        try { select({externalMarkup: []}, []); disposed = false; }
        catch { disposed = true; }
        return {results, malformed, callbackIdentity, descriptorSize, disposed, badResults, providerIdentity};
    }""")
    assert len(result["results"]) == 20
    for case in result["results"]:
        assert case["actual"] == case["expected"], case["name"]
    assert result["malformed"]
    assert result["callbackIdentity"]
    assert result["descriptorSize"] < 1000
    assert result["disposed"]
    assert result["badResults"]
    assert result["providerIdentity"]


def test_vir_external_markup_live_example(page, vir_client_site):
    page.goto(vir_client_site)
    expect(page.locator("#status")).to_have_text("VIR selected markdown · statement")
    expect(page.locator("#preview code")).to_contain_text("For every natural number")
    page.select_option("#language", "tex")
    page.get_by_role("button", name="Preview", exact=True).click()
    expect(page.locator("#status")).to_have_text("VIR selected tex · statement")
    expect(page.locator("#preview code")).to_contain_text("\\mathbb")
    page.select_option("#display", "none")
    page.get_by_role("button", name="Preview", exact=True).click()
    expect(page.locator("#status")).to_have_text("external-markup-renderer-missing")
    expect(page.locator("#preview")).to_be_empty()
    page.select_option("#display", "callback")
    page.get_by_role("button", name="Preview", exact=True).click()
    expect(page.locator("#preview h2")).to_have_text("tex · statement")
    page.select_option("#language", "missing")
    page.get_by_role("button", name="Preview", exact=True).click()
    expect(page.locator("#status")).to_have_text("external-markup-missing")
    # Loading another manifest must use the same retained program and host path.
    manifest = {"previews": [{
        "key": "externalMarkup:uploaded", "authoredLabel": "uploaded",
        "title": "Uploaded Blueprint", "facet": "statement",
        "externalMarkup": [{"language": "markdown", "slot": "proof", "raw": "<b>Source, not HTML</b>"}],
    }]}
    page.select_option("#language", "markdown")
    page.select_option("#display", "source")
    page.set_input_files("#manifest", {
        "name": "blueprint-manifest.json", "mimeType": "application/json",
        "buffer": json.dumps(manifest).encode(),
    })
    expect(page.locator("#status")).to_have_text("VIR selected markdown · proof")
    expect(page.locator("#preview code")).to_have_text("<b>Source, not HTML</b>")
    expect(page.locator("#preview b")).to_have_count(0)
    page.evaluate("window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted: true}))")
    page.get_by_role("button", name="Preview", exact=True).click()
    expect(page.locator("#status")).to_have_text("VIR selected markdown · proof")


def test_vir_external_markup_name_navigation(page, vir_client_site):
    page.goto(vir_client_site)
    expect(page.locator("#status")).to_have_text("VIR selected markdown · statement")
    expect(page.locator("#node")).to_have_attribute("size", "8")
    expect(page.locator("#node option")).to_have_count(3)
    expect(page.locator("#node option").nth(0)).to_contain_text("external_markup_example [statement]")
    expect(page.locator("#node option").nth(1)).to_contain_text("external_markup_example [proof]")
    expect(page.locator("#node option").nth(2)).to_contain_text("native_only_example [statement]")
    expect(page.locator("#node-count")).to_have_text("3 of 3 entries")
    expect(page.locator("#node-info")).to_contain_text("markdown / proof")
    expect(page.locator("#slots option")).to_have_count(2)

    page.select_option("#node", "1")
    expect(page.locator("#status")).to_have_text("VIR selected markdown · proof")
    expect(page.locator("#preview code")).to_contain_text("By the defining equation")
    page.get_by_label("Filter names", exact=True).fill("EXTERNAL_MARKUP")
    expect(page.locator("#node-count")).to_have_text("2 of 3 entries")
    # Filtering that retains the selected entry must preserve the selection.
    expect(page.locator("#node")).to_have_value("1")
    page.get_by_label("Filter names", exact=True).fill("native_only")
    expect(page.locator("#node-count")).to_have_text("1 of 3 entries")
    expect(page.locator("#node")).to_have_value("2")
    expect(page.locator("#status")).to_contain_text("No external markup attached to native_only_example")
    expect(page.locator("#preview")).to_be_empty()
    page.get_by_label("Filter names", exact=True).fill("not-a-name")
    expect(page.locator("#status")).to_have_text("No matching names")
    expect(page.get_by_role("button", name="Preview", exact=True)).to_be_disabled()
    expect(page.locator("#node-info")).to_be_empty()
    page.get_by_label("Filter names", exact=True).fill("")
    expect(page.locator("#status")).to_have_text("VIR selected markdown · statement")
    expect(page.get_by_role("button", name="Preview", exact=True)).to_be_enabled()

    # Bad uploads do not replace the last usable manifest or poison the runtime.
    page.set_input_files("#manifest", {
        "name": "bad.json", "mimeType": "application/json", "buffer": b'{"other":[]}',
    })
    expect(page.locator("#status")).to_have_text("Expected a Blueprint manifest previews array")
    expect(page.locator("#node option")).to_have_count(3)
    expect(page.locator("#preview")).to_be_empty()
    page.get_by_role("button", name="Preview", exact=True).click()
    expect(page.locator("#status")).to_have_text("VIR selected markdown · statement")
    page.set_viewport_size({"width": 390, "height": 844})
    assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth")


def test_vir_external_markup_generated_manifest(page, vir_client_site, external_markup_manifest):
    manifest = json.loads(external_markup_manifest.read_text())
    entries = manifest["previews"]
    selected = next(entry for entry in entries if any(
        markup["language"] == "markdown" for markup in entry["externalMarkup"]
    ))
    page.goto(vir_client_site)
    expect(page.locator("#status")).to_have_text("VIR selected markdown · statement")
    page.set_input_files("#manifest", str(external_markup_manifest))
    expect(page.locator("#node option")).to_have_count(len(entries))
    page.get_by_label("Filter names", exact=True).fill(selected["authoredLabel"])
    page.select_option("#node", str(entries.index(selected)))
    page.get_by_role("button", name="Preview", exact=True).click()
    expect(page.locator("#status")).to_contain_text("VIR selected markdown")
    expected_source = next(markup["raw"] for markup in selected["externalMarkup"]
                           if markup["language"] == "markdown" and markup["raw"])
    expect(page.locator("#preview code")).to_have_text(expected_source)
    expect(page.locator("#node-info")).to_contain_text(selected["key"])


def test_public_render_node_native_stays_lazy_and_vir_failures_return_diagnostics(
    page, external_markup_manifest
):
    site_dir = external_markup_manifest.parent.parent
    with serve_site(site_dir) as url:
        requests = []
        page.on("request", lambda request: requests.append(request.url))
        page.goto(f"{url}/Preview-Relationships/")
        native = page.evaluate("""async () => {
            const { createPreview } = await import('../-verso-data/api/preview.mjs');
            const api = createPreview({ bindTemplatePreviews: false, inheritPageHydrators: false });
            const host = document.createElement('section');
            document.body.appendChild(host);
            const result = await api.renderNode(host, { label: 'group_peer_one' }, { renderMath: false });
            const text = host.textContent || '';
            host.remove();
            return { ok: result.ok, renderMode: result.renderMode, text };
        }""")
        assert native["ok"] and native["renderMode"] == "native"
        assert not [req for req in requests if "/vir/" in req]

        page.route("**/Commands/blueprint-vir.mjs", lambda route: route.abort())
        page.goto(f"{url}/Preview-Relationships/")
        blocked = page.evaluate("""async () => {
            const { createPreview } = await import('../-verso-data/api/preview.mjs');
            const api = createPreview({ bindTemplatePreviews: false, inheritPageHydrators: false });
            const nativeHost = document.createElement('section');
            document.body.appendChild(nativeHost);
            const nativeResult = await api.renderNode(
                nativeHost, { label: 'group_peer_one' }, { renderMath: false }
            );
            nativeHost.remove();

            const extHost = document.createElement('section');
            document.body.appendChild(extHost);
            const extResult = await api.renderNode(
                extHost,
                { label: 'custom_client_external_markdown_metadata', externalMarkup: { display: 'source' } },
                { renderMath: false }
            );
            const extText = extHost.textContent || '';
            const extQuiet = await api.renderNode(
                extHost,
                { label: 'custom_client_external_markdown_metadata', externalMarkup: { display: 'source' } },
                { renderMath: false, diagnostics: false }
            );
            const extQuietEmpty = extHost.childNodes.length === 0;
            extHost.remove();

            const missingHost = document.createElement('section');
            document.body.appendChild(missingHost);
            const missingResult = await api.renderNode(
                missingHost, { label: 'nonexistent_label_requiring_vir' }, { renderMath: false }
            );
            const missingText = missingHost.textContent || '';
            const missingQuiet = await api.renderNode(
                missingHost,
                { label: 'nonexistent_label_requiring_vir' },
                { renderMath: false, diagnostics: false }
            );
            const missingQuietEmpty = missingHost.childNodes.length === 0;
            missingHost.remove();

            return {
                nativeOk: nativeResult.ok,
                nativeMode: nativeResult.renderMode,
                extOk: extResult.ok,
                extMode: extResult.renderMode,
                extReason: extResult.reason,
                extText,
                extQuietReason: extQuiet.reason,
                extQuietEmpty,
                missingOk: missingResult.ok,
                missingMode: missingResult.renderMode,
                missingReason: missingResult.reason,
                missingText,
                missingQuietReason: missingQuiet.reason,
                missingQuietEmpty,
            };
        }""")
        assert blocked["nativeOk"] and blocked["nativeMode"] == "native"
        assert not blocked["extOk"] and blocked["extMode"] == "diagnostic"
        assert blocked["extReason"] == "external-markup-selection-failed"
        assert "External markup selection failed" in blocked["extText"]
        assert blocked["extQuietReason"] == "external-markup-selection-failed" and blocked["extQuietEmpty"]
        assert not blocked["missingOk"] and blocked["missingMode"] == "diagnostic"
        assert blocked["missingReason"] == "label-resolution-failed"
        assert "Blueprint label resolution failed" in blocked["missingText"]
        assert blocked["missingQuietReason"] == "label-resolution-failed" and blocked["missingQuietEmpty"]

        # Proof-only and authored-label published defaults render natively without VIR.
        defaults = page.evaluate("""async () => {
            const { createPreview } = await import('../-verso-data/api/preview.mjs');
            const manifest = {
                previews: [
                    {
                        key: 'site_node_proof_only--proof',
                        targetKind: 'block',
                        label: 'site_node_proof_only',
                        authoredLabel: 'site_node_proof_only',
                        facet: 'proof',
                        defaultPreview: true,
                        href: 'Proof/#site_node_proof_only--proof',
                        sourceLocation: { ok: false, location: null, error: 'unavailable' },
                    },
                    {
                        key: '«external-spec»--statement',
                        targetKind: 'block',
                        label: '«external-spec»',
                        authoredLabel: 'external-spec',
                        facet: 'statement',
                        defaultPreview: true,
                        href: 'Spec/#external-spec',
                        sourceLocation: { ok: false, location: null, error: 'unavailable' },
                    },
                ],
                groups: [],
                nodes: [
                    { label: 'site_node_proof_only', realizations: { realizations: [], links: [], views: [], prerequisites: [] } },
                    { label: '«external-spec»', realizations: { realizations: [], links: [], views: [], prerequisites: [] } },
                ],
                graphs: [],
                sourceDocuments: [],
            };
            const htmlCache = {
                entries: [
                    { key: 'site_node_proof_only--proof', html: '<p>Proof-only default body.</p>' },
                    { key: '«external-spec»--statement', html: '<p>Authored-label default body.</p>' },
                ],
            };
            const api = createPreview({
                bindTemplatePreviews: false,
                inheritPageHydrators: false,
                fetchJson: async (url) => {
                    if (url.endsWith('blueprint-manifest.json')) return manifest;
                    if (url.endsWith('blueprint-html-cache.json')) return htmlCache;
                    throw new Error('Unexpected fetch: ' + url);
                },
            });
            const canonical = new Map([
                ['site_node_proof_only--proof', {
                    html: '<div class="bp_wrapper"><div class="bp_content"><p>Proof-only default body.</p></div></div>',
                    href: 'Proof/#site_node_proof_only--proof',
                }],
                ['«external-spec»--statement', {
                    html: '<div class="bp_wrapper"><div class="bp_content"><p>Authored-label default body.</p></div></div>',
                    href: 'Spec/#external-spec',
                }],
            ]);
            const proofHost = document.createElement('section');
            document.body.appendChild(proofHost);
            const proofRes = await api.renderNode(
                proofHost,
                { label: 'site_node_proof_only' },
                { renderMath: false, canonicalPreviewHtmlByKey: canonical }
            );
            const proofText = proofHost.textContent || '';
            proofHost.remove();

            const authoredHost = document.createElement('section');
            document.body.appendChild(authoredHost);
            const authoredRes = await api.renderNode(
                authoredHost,
                { label: 'external-spec' },
                { renderMath: false, canonicalPreviewHtmlByKey: canonical }
            );
            const authoredText = authoredHost.textContent || '';
            authoredHost.remove();

            return {
                proofOk: proofRes.ok,
                proofMode: proofRes.renderMode,
                proofFacet: proofRes.facet,
                proofKey: proofRes.key,
                proofText,
                authoredOk: authoredRes.ok,
                authoredMode: authoredRes.renderMode,
                authoredKey: authoredRes.key,
                authoredText,
            };
        }""")
        assert defaults["proofOk"] and defaults["proofMode"] == "native"
        assert defaults["proofFacet"] == "proof" and defaults["proofKey"] == "site_node_proof_only--proof"
        assert "Proof-only default body." in defaults["proofText"]
        assert defaults["authoredOk"] and defaults["authoredMode"] == "native"
        assert defaults["authoredKey"] == "«external-spec»--statement"
        assert "Authored-label default body." in defaults["authoredText"]


def test_production_vir_program_excludes_lean_json_and_stays_compact(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    pack_url = page.evaluate("""async () => {
        const configUrl = new URL('./-verso-data/Commands/blueprint-vir.mjs', location.href).href;
        const {default: config} = await import(configUrl);
        return new URL(config.programPack, configUrl).href;
    }""")
    assert pack_url.endswith(".virres"), pack_url
    with urllib.request.urlopen(pack_url) as resp:
        raw_pack = resp.read()
    assert raw_pack[:8] == b"VIRRES\x00\x01", "Unexpected .virres header magic"
    desc_len = struct.unpack_from("<I", raw_pack, 8)[0]
    descriptor = json.loads(raw_pack[12 : 12 + desc_len].decode("utf-8"))
    offset = 12 + desc_len
    payloads = {}
    for entry in descriptor["files"]:
        length = entry["byteLength"]
        payloads[entry["path"]] = raw_pack[offset : offset + length]
        offset += length
    assert offset == len(raw_pack), f"Trailing bytes in .virres pack: {len(raw_pack) - offset}"
    set_entry = next(e for e in descriptor["fileEntries"] if e["role"] == "programSet")
    pkg_set = json.loads(payloads[set_entry["path"]].decode("utf-8"))
    ir_files = [f for f in descriptor["files"] if f["path"].endswith(".irpkg")]
    info = {
        "modules": [m["module"] for m in pkg_set["packages"]],
        "memberCount": len(pkg_set["packages"]),
        "totalIrBytes": sum(f["byteLength"] for f in ir_files),
        "totalGzipBytes": sum(len(gzip.compress(payloads[f["path"]], compresslevel=6)) for f in ir_files),
        "packBytes": len(raw_pack),
        "packGzipBytes": len(gzip.compress(raw_pack, compresslevel=6)),
    }
    forbidden = [
        m for m in info["modules"]
        if m == "Lean.Data.Json.Parser" or m.startswith("Std.Internal.Parsec")
    ]
    assert not forbidden, f"Production VIR program pulled forbidden JSON parser/Parsec modules: {forbidden}"
    # Format v13 interning/varints + single-file .virres delivery covering
    # VIR-1 + VIR-2a/2b PageUi + VersoCast DeclSnippet React renderer + keyboard/dismissal hooks.
    assert info["memberCount"] <= 85, info
    assert info["totalIrBytes"] <= 1_450_000, info
    assert info["totalGzipBytes"] <= 555_000, info
    assert info["packBytes"] <= 1_500_000, info
    assert info["packGzipBytes"] <= 525_000, info


def test_decl_snippet_popup_renders_via_verso_cast_react_and_caches_chunks(page, external_markup_manifest):
    site_root = external_markup_manifest.parent.parent
    requests = []
    page_errors = []
    page.on("request", lambda request: requests.append(request.url))
    page.on("pageerror", lambda err: page_errors.append(str(err)))
    with serve_site(site_root) as base_url:
        page.goto(f"{base_url}/Blueprint-Summary/index.html", wait_until="networkidle")
        # Static-page budget: 0 VIR, 0 React host, 0 snippet chunk requests on initial read.
        assert not [u for u in requests if "/vir/" in u], requests
        assert not [u for u in requests if "blueprint-react-host.mjs" in u], requests
        assert not [u for u in requests if "/snippets/" in u], requests

        # Open ancestor `<details>` panels so the summary declaration triggers are visible.
        page.evaluate("() => document.querySelectorAll('details').forEach(d => { d.open = true; })")

        # Hover first external declaration -> lazy-loads VIR + React + 1 snippet chunk.
        first_decl = "PreviewRuntimeShowcase.CodePanelDecls.previewExternalTheorem"
        first_trigger = page.locator(
            f'.bp_inline_preview_ref[data-bp-preview-key="Informal.LeanCodePreview.{first_decl}"]'
        ).first
        first_trigger.scroll_into_view_if_needed()
        first_trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_be_visible(timeout=15000)
        decl_root = panel.locator(f'.declaration.decl[data-decl="{first_decl}"]')
        expect(decl_root).to_be_visible(timeout=15000)
        expect(decl_root.locator('code.hl.lean .token[data-verso-token="true"]').first).to_be_visible()
        expect(decl_root.locator(".bp_external_decl_header_status")).to_have_count(1)
        expect(decl_root.locator(".bp_external_decl_header_status").first).to_have_attribute("title", re.compile(r"^complete: "))

        snippet_requests_after_first = [u for u in requests if "/snippets/" in u]
        assert len(snippet_requests_after_first) == 1, snippet_requests_after_first
        assert any("blueprint-react-host.mjs" in u for u in requests), requests
        html_cache_requests_after_first = [u for u in requests if "blueprint-html-cache.json" in u]
        assert html_cache_requests_after_first == [], html_cache_requests_after_first

        # Verify delegated `[data-binding]` hover highlighting inside the React popup.
        binding_tok = decl_root.locator('.hl.lean .token[data-binding]').first
        expect(binding_tok).to_be_visible()
        binding_value = binding_tok.get_attribute("data-binding")
        assert binding_value
        binding_tok.dispatch_event("mouseover")
        expect(decl_root.locator(f'.hl.lean .token[data-binding="{binding_value}"].binding-hl').first).to_be_visible()
        binding_tok.dispatch_event("mouseout")
        assert decl_root.locator(".hl.lean .token.binding-hl").count() == 0

        # Verify live VersoCast token hover popovers (`Highlighter.codeExport`) inside the React popup.
        hoverable_tok = decl_root.locator('code.hl.lean[data-verso-hovers="true"] .token[data-verso-token-index]').first
        expect(hoverable_tok).to_be_visible()
        hoverable_tok.hover()
        token_popover = decl_root.locator('[data-verso-hover-popover="true"]').first
        expect(token_popover).to_be_visible(timeout=5000)
        assert (token_popover.text_content() or "").strip() != ""
        # Layered Escape: 1st Escape dismisses the VersoCast token hover while keeping the Blueprint popup open.
        page.keyboard.press("Escape")
        expect(decl_root.locator('[data-verso-hover-popover="true"]')).to_have_count(0, timeout=5000)
        expect(panel).to_be_visible()
        # Re-open hover and confirm moving out of the code element also closes the VersoCast token hover cleanly.
        panel.locator(".bp_preview_panel_title").hover()
        hoverable_tok.hover()
        expect(token_popover).to_be_visible(timeout=5000)
        panel.locator(".bp_preview_panel_title").hover()
        expect(decl_root.locator('[data-verso-hover-popover="true"]')).to_have_count(0, timeout=5000)

        # Light-mode host stays light under OS dark emulation (Cast never forces color-scheme).
        page.emulate_media(color_scheme="dark")
        panel_bg = panel.evaluate("el => getComputedStyle(el).backgroundColor")
        nums = [int(n) for n in panel_bg.replace("rgba(", "").replace("rgb(", "").replace(")", "").split(",")[:3]]
        assert sum(nums) > 500, f"Light-mode Blueprint popup darkened unexpectedly under OS dark mode: {panel_bg}"
        page.emulate_media(color_scheme="light")

        # Hover second declaration in the same chunk (`PreviewStage`: inductive with constructors + Verso docstring)
        # -> 0 additional snippet fetches, renders `.bp_external_decl_section`, `.constructor`, and `.docs` via VersoCast.Manual.
        second_decl = "PreviewRuntimeShowcase.CodePanelDecls.PreviewStage"
        second_trigger = page.locator(
            f'.bp_inline_preview_ref[data-bp-preview-key="Informal.LeanCodePreview.{second_decl}"]'
        ).first
        second_trigger.scroll_into_view_if_needed()
        second_trigger.hover()
        stage_root = panel.locator(f'.declaration.decl[data-decl="{second_decl}"]')
        expect(stage_root).to_be_visible(timeout=10000)
        expect(stage_root.locator(".bp_external_decl_header_status")).to_have_count(1)
        expect(stage_root.locator(".bp_external_decl_header_status").first).to_have_attribute("title", re.compile(r"^complete: "))
        expect(stage_root.locator(".bp_external_decl_section[role='group'][aria-labelledby]").first).to_be_visible()
        expect(stage_root.locator(".constructor").first).to_be_visible()
        expect(stage_root.locator(".docs .vir-verso-bare").first).to_be_visible()
        snippet_requests_after_second = [u for u in requests if "/snippets/" in u]
        assert len(snippet_requests_after_second) == 1, snippet_requests_after_second
        html_cache_requests_after_second = [u for u in requests if "blueprint-html-cache.json" in u]
        assert html_cache_requests_after_second == [], html_cache_requests_after_second

        # Clean teardown on pagehide with zero runtime errors.
        page.evaluate("() => window.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: false }))")
        assert not page_errors, page_errors


@pytest.mark.parametrize("missing_second_record", [False, True])
def test_code_only_preview_popup_keeps_the_whole_group(
    page, external_markup_manifest, missing_second_record
):
    """A missing record after a valid one must switch the entire group to cached HTML."""
    site_root = external_markup_manifest.parent.parent
    page_errors: list[str] = []
    requests: list[str] = []
    page.on("pageerror", lambda err: page_errors.append(str(err)))
    page.on("request", lambda req: requests.append(req.url))

    with serve_site(site_root) as base_url:
        page.goto(f"{base_url}/Code-Panels/index.html", wait_until="networkidle")
        page.wait_for_selector("body[data-bp-inline-preview-bound='1']", timeout=10000)

        # Static page read: 0 VIR, 0 snippet, 0 HTML-cache requests.
        assert not any("/vir/" in u or "/snippets/" in u or "blueprint-html-cache.json" in u for u in requests), requests

        if missing_second_record:
            def break_second_record(route):
                manifest = route.fetch().json()
                group = next(e for e in manifest["previews"] if e["key"] == "panel_docstring_target--statement")
                group["declPopupItems"][1]["fields"]["locator"]["recordKey"] = "MissingRecord"
                route.fulfill(json=manifest)

            def mark_occurrence(route):
                cache = route.fetch().json()
                entries = {entry["key"]: entry for entry in cache["entries"]}
                key = "Informal.LeanCodePreview.PreviewRuntimeShowcase.CodePanelDecls.additionalCodeOnlyWitness"
                entries["panel_docstring_target--statement"]["codeOverrides"] = [
                    [key, f'<div data-test-facet="second">{entries[key]["html"]}</div>']
                ]
                route.fulfill(json=cache)

            page.route("**/blueprint-manifest.json", break_second_record)
            page.route("**/blueprint-html-cache.json", mark_occurrence)

        trigger = page.locator('.bp_inline_preview_ref[data-bp-preview-key="panel_docstring_target--statement"]').first
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_be_visible(timeout=15000)
        expect(panel.locator("ul.bp_external_decl_list > li.bp_external_decl_item")).to_have_count(2, timeout=15000)
        declarations = panel.locator("li.bp_external_decl_item [data-decl]")
        for index, name in enumerate(["docstringReferenceTarget", "additionalCodeOnlyWitness"]):
            expect(declarations.nth(index)).to_have_attribute(
                "data-decl", f"PreviewRuntimeShowcase.CodePanelDecls.{name}"
            )
            expect(declarations.nth(index)).to_be_visible()
        expect(panel.locator(".bp_external_decl_header_status")).to_have_count(2)
        tokens = panel.locator('code.hl.lean .token[data-verso-token="true"]')
        if missing_second_record:
            expect(tokens).to_have_count(0)
            expect(panel.locator('[data-test-facet="second"] [data-decl]')).to_have_attribute(
                "data-decl", "PreviewRuntimeShowcase.CodePanelDecls.additionalCodeOnlyWitness"
            )
        else:
            expect(tokens.first).to_be_visible()
        assert any("/snippets/" in u for u in requests), requests
        assert any("blueprint-html-cache.json" in u for u in requests) == missing_second_record, requests
        assert not page_errors, page_errors


def test_code_only_preview_missing_member_shows_specific_diagnostic(
    page, external_markup_manifest
):
    """A missing member in a code-only group must fail cleanly without a partial popup
    and name both the parent preview key and the affected member key."""
    site_root = external_markup_manifest.parent.parent
    page_errors: list[str] = []
    requests: list[str] = []
    page.on("pageerror", lambda err: page_errors.append(str(err)))
    page.on("request", lambda req: requests.append(req.url))

    parent_key = "panel_docstring_target--statement"
    missing_member_key = (
        "Informal.LeanCodePreview.PreviewRuntimeShowcase.CodePanelDecls.additionalCodeOnlyWitness"
    )

    with serve_site(site_root) as base_url:
        page.goto(f"{base_url}/Code-Panels/index.html", wait_until="networkidle")
        page.wait_for_selector("body[data-bp-inline-preview-bound='1']", timeout=10000)

        def drop_second_member(route):
            cache = route.fetch().json()
            cache["entries"] = [
                entry for entry in cache["entries"] if entry["key"] != missing_member_key
            ]
            route.fulfill(json=cache)

        page.route("**/snippets/*.json", lambda route: route.fulfill(status=404, body="missing"))
        page.route("**/blueprint-html-cache.json", drop_second_member)

        trigger = page.locator(f'.bp_inline_preview_ref[data-bp-preview-key="{parent_key}"]').first
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_be_visible(timeout=15000)
        notice = panel.locator(".bp_html_cache_preview_notice")
        expect(notice).to_be_visible(timeout=15000)
        expect(panel.locator("li.bp_external_decl_item")).to_have_count(0)
        expect(notice).to_contain_text("Code-only preview group incomplete.")
        expect(notice).to_contain_text(parent_key)
        expect(notice).to_contain_text(missing_member_key)
        expect(notice).to_contain_text("missing from HTML cache")
        expect(notice).not_to_contain_text("Preview entry missing from HTML cache")
        assert any("/snippets/" in u for u in requests), requests
        assert any("blueprint-html-cache.json" in u for u in requests), requests
        assert not page_errors, page_errors


def test_non_decl_vir_calls_do_not_load_react_host(page, external_markup_manifest):
    """Manifest/relation/prose preview paths boot VIR without loading `blueprint-react-host.mjs`."""
    site_root = external_markup_manifest.parent.parent
    requests: list[str] = []
    page_errors: list[str] = []
    page.on("request", lambda req: requests.append(req.url))
    page.on("pageerror", lambda err: page_errors.append(str(err)))

    with serve_site(site_root) as base_url:
        page.goto(f"{base_url}/Code-Panels/index.html", wait_until="networkidle")
        page.wait_for_selector("body[data-bp-inline-preview-bound='1']", timeout=10000)

        # Resolve a label via the VIR manifest bridge (no declaration popup opened).
        resolved = page.evaluate("""async () => {
            const { createPreview } = await import(new URL('../-verso-data/api/preview.mjs', location.href).href);
            const preview = createPreview({ bindTemplatePreviews: false, inheritPageHydrators: false });
            return await preview.resolveLabel("panel_docstring_target");
        }""")
        assert resolved and resolved.get("ok") is True, resolved
        assert any("/vir/" in u for u in requests), requests
        assert not any("blueprint-react-host.mjs" in u for u in requests), requests
        assert not any("/snippets/" in u for u in requests), requests
        assert not page_errors, page_errors


def test_docstring_ref_inside_decl_popup_resolves_canonically_into_child_panel(
    page, external_markup_manifest
):
    """Hovering a `{uses}`/`{bpref}` reference inside a declaration docstring resolves
    canonically via `resolveLabel` into `#bp-inline-preview-child-panel` with no duplicate IDs."""
    site_root = external_markup_manifest.parent.parent
    page_errors: list[str] = []
    page.on("pageerror", lambda err: page_errors.append(str(err)))

    with serve_site(site_root) as base_url:
        page.goto(f"{base_url}/Blueprint-Summary/index.html", wait_until="networkidle")
        page.wait_for_selector("body[data-bp-inline-preview-bound='1']", timeout=10000)
        page.evaluate("() => document.querySelectorAll('details').forEach(d => { d.open = true; })")

        source_trigger = page.locator(
            '.bp_inline_preview_ref[data-bp-preview-key="Informal.LeanCodePreview.PreviewRuntimeShowcase.CodePanelDecls.docstringReferenceSource"]'
        ).first
        source_trigger.scroll_into_view_if_needed()
        source_trigger.hover()

        main_panel = page.locator("#bp-inline-preview-panel")
        expect(main_panel).to_be_visible(timeout=15000)
        doc_ref = main_panel.locator(
            '.bp_inline_preview_ref[data-bp-preview-label="panel_docstring_target"]'
        ).first
        expect(doc_ref).to_be_visible(timeout=15000)
        # Canonical reference carries `data-bp-preview-label` instead of hardcoded `--statement`.
        assert doc_ref.get_attribute("data-bp-preview-key") is None

        doc_ref.hover()
        child_panel = page.locator("#bp-inline-preview-child-panel")
        expect(child_panel).to_be_visible(timeout=15000)
        expect(
            child_panel.locator('[data-decl="PreviewRuntimeShowcase.CodePanelDecls.docstringReferenceTarget"]')
        ).to_be_visible(timeout=15000)
        expect(
            child_panel.locator('[data-decl="PreviewRuntimeShowcase.CodePanelDecls.additionalCodeOnlyWitness"]')
        ).to_be_visible(timeout=15000)

        # Ensure zero duplicate DOM IDs across simultaneously open main and child panels.
        duplicate_ids = page.evaluate("""() => {
            const counts = new Map();
            for (const el of document.querySelectorAll('#bp-inline-preview-panel [id], #bp-inline-preview-child-panel [id]')) {
                const id = el.id;
                counts.set(id, (counts.get(id) || 0) + 1);
            }
            return [...counts.entries()].filter(([, n]) => n > 1);
        }""")
        assert duplicate_ids == [], f"Duplicate IDs across main/child panels: {duplicate_ids}"
        assert not page_errors, page_errors


def test_page_startup_is_private_and_lazy(page, vir_client_site, vir_client_output_dir):
    data_dir = vir_client_output_dir / "-verso-data"
    assert not (data_dir / "api/data.mjs").exists()
    assert not (data_dir / "blueprint-data-api.mjs").exists()
    requests = []
    page.on("request", lambda request: requests.append(request.url))
    page.goto(f"{vir_client_site}/client.json")
    page.evaluate("""async () => {
        await import('./-verso-data/blueprint-page-runtime.mjs');
    }""")
    expect(page.locator("body")).to_have_attribute("data-bp-inline-preview-bound", "1")
    assert not [url for url in requests if "/api/" in url or "/vir/" in url or
                url.endswith(("blueprint-preview-api.mjs", "blueprint-manifest.json"))]


def test_code_group_uses_one_manifest_and_rejects_bad_members(page, vir_client_site):
    """Exercise the emitted VIR program and the public client, including malformed inputs."""
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const { createPreview } = await import('./-verso-data/api/preview.mjs');
        const src = {ok: false, location: null, error: "no source"};
        const row = (key, targetKind) => ({key, targetKind, sourceLocation: src});
        async function run(change) {
            const group = {...row('parent', 'block'), label: 'parent', codeOnlyPreview: true,
                leanCodePreviewKeys: ['inline', 'decl']};
            const manifest = {previews: [group, row('inline', 'inlineLeanCode'), row('decl', 'leanDecl')],
                nodes: [{label: 'unrelated', assessment: 'bad',
                    realizations: {realizations: [], links: [], views: [], prerequisites: []}}],
                groups: [], sourceDocuments: []};
            const cache = {entries: [
                {key: 'parent', html: '<div></div>', codeOverrides: [['decl', '<p>override</p>']]},
                {key: 'inline', html: '<p>inline</p>'}, {key: 'decl', html: '<p>canonical</p>'}
            ]};
            change(manifest, cache, group);
            const calls = [];
            const preview = createPreview({fetchJson: url => {
                calls.push(url);
                return url.endsWith('manifest.json') ? manifest : cache;
            }});
            let diagnostic;
            try { await preview.loadManifestNode('unrelated'); } catch (e) { diagnostic = e.message; }
            const {ok, reason, html, diagnosticHtml} = await preview.resolvePreview('parent');
            return {ok, reason, html, diagnosticHtml, diagnostic, calls: calls.length};
        }
        return {
            good: await run(() => {}),
            noManifest: await run(m => m.previews.pop()),
            wrongKind: await run(m => m.previews[2].targetKind = 'other'),
            noCache: await run((m, c) => c.entries.pop()),
            noParent: await run((m, c) => c.entries.shift()),
            noKeys: await run((m, c, g) => g.leanCodePreviewKeys = []),
            self: await run((m, c, g) => g.leanCodePreviewKeys.push('parent')),
            blank: await run((m, c, g) => g.leanCodePreviewKeys.push('  ')),
            blankOverride: await run((m, c) => c.entries[0].codeOverrides[0][1] = '  '),
            blankBody: await run((m, c) => c.entries[2].html = '  ')
        };
    }""")
    assert result["good"]["ok"]
    assert result["good"]["html"] == "<p>inline</p>\n<p>override</p>"
    assert result["good"]["calls"] == 2
    assert "unrelated has invalid assessment" in result["good"]["diagnostic"]
    for case, reason, detail in [
        ("noManifest", "manifest-entry-missing", "missing from manifest"),
        ("wrongKind", "manifest-entry-missing", "not a Lean code preview entry"),
        ("noCache", "html-cache-entry-missing", "missing from HTML cache"),
        ("noParent", "html-cache-entry-missing", "Preview entry missing"),
        ("noKeys", "semantic-preview-body-missing", "Preview body unavailable"),
        ("self", "manifest-entry-missing", "references itself"),
        ("blank", "manifest-entry-missing", "empty code preview key"),
        ("blankOverride", "html-cache-entry-missing", "invalid codeOverrides"),
        ("blankBody", "html-cache-entry-missing", "has empty html"),
    ]:
        failure = result[case]
        assert not failure["ok"] and not failure["html"], case
        assert failure["reason"] == reason, case
        assert detail in failure["diagnosticHtml"], case
