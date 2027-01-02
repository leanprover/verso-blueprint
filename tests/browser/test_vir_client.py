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
    SITE_REQUIRED_FILES,
    _shared_session_root,
    build_test_blueprint_site,
    prebuilt_site_is_current,
    resolve_prebuilt_showcase_dir,
    serve_site,
)
from support import PACKAGE_ROOT, lake_build_lock, reveal_summary_trigger, route_rich_code_group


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
        if prebuilt_site_is_current(candidate, SITE_REQUIRED_FILES):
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


@pytest.mark.parametrize("outcome", ["fulfill", "reject"])
@pytest.mark.parametrize("stage", ["manifest", "fragment"])
def test_page_promise_guard_preserves_live_errors_and_drops_late_callbacks(page, vir_client_site, outcome, stage):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async ([outcome, stage]) => {
        const client = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const {program} = await client.getBlueprintProgram();

        async function request() {
            // A live callback propagates the precise value across VIR and the
            // native promise chain, including a rejection with undefined.
            const thrown = outcome === 'fulfill' ? Object.create(null) : undefined;
            let settle, chain;
            let reads = 0, renders = 0;
            const promise = new Promise((resolve, reject) => {
                settle = () => outcome === 'reject' ? reject({get message() { reads++; return 'load failed'; }}) :
                    resolve(stage === 'manifest' ? [] : [{key: 'example', get html() { reads++; return 'ok'; }}]);
            });
            // Observe the actual chain returned by the native Promise binding.
            promise.then = (...args) => chain = Promise.prototype.then.call(promise, ...args);
            const controller = program.call('VersoBlueprint.PageUi.mountPage', {
                loadManifest: () => stage === 'manifest' ? promise :
                    Promise.resolve([{key: 'example', title: 'Example'}]),
                loadFragments: () => promise,
                ensureReactHost() { throw Error('unexpected React host load'); },
                fetchChunk() { throw Error('unexpected chunk load'); },
                reportChunkFailure() { throw Error('unexpected chunk failure'); },
                hydrate(body) {
                    if (!body.textContent) throw Error('hydration ran before fragment insertion');
                    renders++;
                    throw thrown;
                }
            });
            controller.createSurface({}).showPreview({previewKey: 'example'});
            if (stage === 'fragment') await Promise.resolve();
            if (!chain) throw Error('No preview callback was installed');
            return {controller, async finish() {
                settle();
                try { await chain; return {reads, renders}; }
                catch (error) { return {reads, renders, sameValue: error === thrown}; }
            }};
        }

        const previous = await request();
        previous.controller.dispose();
        const disposedPage = await previous.finish();
        const pending = await request();
        const current = await request();
        window.dispatchEvent(new PageTransitionEvent('pagehide', {persisted: true}));
        window.dispatchEvent(new PageTransitionEvent('pageshow', {persisted: true}));
        const live = await current.finish();
        client.disposeBlueprintProgram();
        const retired = await pending.finish();
        return {disposedPage, live, retired};
    }""", [outcome, stage])
    assert result["disposedPage"] == result["retired"] == {"reads": 0, "renders": 0}
    assert result["live"]["reads"] == int(outcome == "reject" or stage == "fragment")
    assert result["live"]["renders"] == 1
    assert result["live"]["sameValue"]


def test_vir_selector_is_lazy_shared_and_disposed(page, vir_client_site):
    requests = []
    page.on("request", lambda request: requests.append(request.url))
    page.goto(f"{vir_client_site}/client.json")
    page.evaluate("import('./selector.mjs')")
    assert not [url for url in requests if "/vir/" in url]
    result = page.evaluate("""async () => {
        const selector = await import('./selector.mjs');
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
        return {identities, retained, disposed, shared: Boolean(shared && shared.ok)};
    }""")
    assert result["identities"] and result["retained"] and result["disposed"] and result["shared"]
    # Concurrent first requests open one program and one runtime, not eight.
    manifests = [url for url in requests if "/vir/" in url and url.endswith("/bundle.json")]
    packs = [url for url in requests if "/vir/" in url and url.endswith(".virres")]
    assert len(manifests) == len(set(manifests)) == 1
    assert len(packs) == len(set(packs)) == 1
    assert len([url for url in requests if "/vir/" in url and url.endswith(".wasm")]) == 1


def test_native_preview_buttons_follow_page_lifetime(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    states = page.evaluate("""async () => {
        const {createPagePreview, startPageUi, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const preview = createPagePreview();
        const body = document.createElement('div');
        document.body.append(body);
        body.innerHTML = '<button class="bp_preview_only" disabled>Page</button>';
        const disabled = () => [...body.querySelectorAll('button')].map(b => b.disabled);
        startPageUi(preview);
        const initial = disabled();
        const fragment = document.createElement('div');
        fragment.innerHTML = '<button class="bp_preview_only" disabled>Fragment</button>';
        body.append(fragment);
        preview.hydrate(fragment);
        const live = disabled();
        disposePageUi();
        const retired = disabled();
        startPageUi(preview);
        const resumed = disabled();
        disposePageUi();
        return [initial, live, retired, resumed];
    }""")
    assert states == [[False], [False, False], [True, True], [False, False]]


def test_retired_bootstrap_cannot_start_graphs_on_document_ready(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    started = page.evaluate("""async () => {
        const {createPagePreview, startPageUi, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const events = [];
        Object.defineProperty(document, 'readyState', {value: 'loading', configurable: true});
        try {
            startPageUi(createPagePreview(), () => events.push('old'));
            disposePageUi();
            startPageUi(createPagePreview(), () => events.push('current'));
        } finally {
            delete document.readyState;
        }
        document.dispatchEvent(new Event('DOMContentLoaded'));
        document.dispatchEvent(new Event('DOMContentLoaded'));
        return events;
    }""")
    assert started == ["current"]


def test_failed_shared_program_open_can_retry(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    requests = []

    def fail_first_pack(route):
        requests.append(route.request.url)
        if len(requests) == 1:
            route.fulfill(status=503, content_type="text/plain", body="transient")
        else:
            route.continue_()

    page.route("**/vir/*.virres", fail_first_pack)
    result = page.evaluate("""async () => {
        const { getBlueprintProgram } = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const attempts = await Promise.allSettled([getBlueprintProgram(), getBlueprintProgram()]);
        const recovered = await getBlueprintProgram();
        return [attempts.map(item => item.status), recovered === await getBlueprintProgram()];
    }""")
    assert result == [["rejected", "rejected"], True]
    assert len(requests) == 2


def test_vir_selector_disposes_a_pending_open(page, vir_client_site):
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
        const selector = await import('./selector.mjs');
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


def test_vir_selector_reports_missing_assets(page, vir_client_site):
    page.route("**/Commands/blueprint-vir.mjs", lambda route: route.abort())
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const { selectExternalMarkup } = await import('./selector.mjs');
        const entry = {externalMarkup: [{language: 'markdown', slot: '', raw: 'Do not bypass Lean'}]};
        try { await selectExternalMarkup(entry, [{display: 'source'}]); }
        catch (error) { return error.message; }
        return "unexpected fallback";
    }""")
    assert "blueprint-vir.mjs" in result


def test_vir_external_markup_matches_native_and_expected(page, vir_client_site):
    page.goto(vir_client_site)
    result = page.evaluate("""async () => {
        const client = await (await fetch('client.json')).json();
        const moduleUrl = new URL('./-verso-data/Commands/blueprint-vir.mjs', location.href);
        const { default: config } = await import('./-verso-data/Commands/blueprint-vir.mjs');
        const { createProgram } = await import(new URL(config.runtimeModule, moduleUrl));
        const { createExternalMarkupSelector, selectionInput } = await import('./selector.mjs');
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
                selection.preference.render(selection.markup, document.createElement('div'));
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
    # Cast's portal hook adds 23 Markdown modules including Unicode tables
    # and character references. Keep the JSON parser exclusion above.
    assert info["memberCount"] <= 112, info
    assert info["totalIrBytes"] <= 1_600_000, info
    assert info["totalGzipBytes"] <= 615_000, info
    assert info["packBytes"] <= 1_640_000, info
    assert info["packGzipBytes"] <= 575_000, info


def summary_declaration_link(page, full_name):
    trigger = page.locator(
        f'.bp_inline_preview_ref[data-bp-preview-key="Informal.LeanCodePreview.{full_name}"]'
    ).first
    return reveal_summary_trigger(trigger)


def test_cast_declarations_match_the_page_without_javascript(browser, page, external_markup_manifest):
    # Compare what the two renderers show, including links and badges. The
    # native hover payloads and Cast's token wrappers belong to their hosts.
    layout = r"""root => {
        const copy = root.cloneNode(true);
        copy.querySelectorAll(".hover-info, style").forEach(el => el.remove());
        // The text of a typeset formula also contains its visual glyphs.
        for (const math of copy.querySelectorAll(".katex")) {
            const tex = math.querySelector('annotation[encoding="application/x-tex"]');
            if (tex) math.replaceWith(tex.textContent);
        }
        for (const block of copy.querySelectorAll("br, p, li")) block.after(" ");
        const describe = el => {
            const attrs = ["class", "role", "aria-label", "href", "title", "data-kind"]
                .map(name => el.getAttribute(name));
            const leaf = el.matches("pre, .docstring, .extends, .inheritance");
            const content = leaf || !el.children.length
                ? el.textContent.replace(/\s+/g, " ").trim()
                : Array.from(el.children, describe);
            return [el.localName, attrs, content];
        };
        // Manual and Cast supply different wrappers. Compare the semantic
        // elements within each docstring as well as its visible text.
        const docstrings = Array.from(copy.querySelectorAll(".docstring"), doc =>
            Array.from(doc.querySelectorAll(
                "p, ul, ol, li, dl, dt, dd, blockquote, em, strong, pre, code, img, [data-verso-math-mode]"
            ), el => {
                if (el.matches(".bp_math, [data-verso-math-mode]"))
                    return ["math", el.classList.contains("display") ? "display" : "inline"];
                return [el.localName, el.getAttribute("start"), el.getAttribute("src")];
            }));
        const navigation = Array.from(copy.querySelectorAll(".docstring a, .docstring button, .docstring [data-bp-preview-key]"),
            el => [el.localName, el.getAttribute("href"), el.getAttribute("data-bp-preview-key")]);
        return [describe(copy), docstrings, navigation];
    }"""
    with serve_site(external_markup_manifest.parent.parent) as base_url:
        context = browser.new_context(java_script_enabled=False)
        try:
            native = context.new_page()
            native.goto(f"{base_url}/Code-Panels/")
            page.goto(f"{base_url}/Blueprint-Summary/", wait_until="networkidle")
            for name in (
                "previewExternalUnsafeDefinition", "PreviewStage", "PreviewFold",
                "PreviewFreyPackage", "docstringReferenceSource",
                "previewVersoDocstringedDefinition", "PreviewVersoDocstringedStructure",
            ):
                decl = f"PreviewRuntimeShowcase.CodePanelDecls.{name}"
                selector = f'.declaration.decl[data-decl="{decl}"]'
                expected = native.locator(selector).first.evaluate(layout)
                trigger = summary_declaration_link(page, decl)
                trigger.evaluate("el => el.scrollIntoView({block: 'center'})")
                trigger.hover()
                popup = page.locator("#bp-inline-preview-panel").locator(selector)
                popup.wait_for(state="visible", timeout=15000)
                assert popup.evaluate(layout) == expected, decl
                page.keyboard.press("Escape")
                expect(popup).to_be_hidden()
                page.mouse.move(2, 2)

            # No declaration link for an unresolved spelling. Ask the public
            # preview surface for the diagnostic panel via its owning node.
            missing = "PreviewRuntimeShowcase.CodePanelDecls.previewExternalMissing"
            expect(page.locator(
                f'[data-bp-preview-key="Informal.LeanCodePreview.{missing}"]'
            )).to_have_count(0)
            previews = json.loads(external_markup_manifest.read_text())["previews"]
            group = next(e for e in previews if e["key"] == "panel_external_missing--statement")
            [key] = group["leanCodePreviewKeys"]
            page.evaluate("""async previewKey => {
                const {blueprintPageRuntime: api} = await import('/-verso-data/blueprint-page-runtime.mjs');
                const surface = api.createPreviewSurface({id: 'missing-reader'});
                surface.showPreview({previewKey});
            }""", key)
            row = ".bp_external_decl_item:has(.bp_external_decl_missing)"
            expected = native.locator(row).filter(has_text=missing).first
            popup = page.locator("#missing-reader").locator(row)
            expect(popup).to_be_visible(timeout=15000)
            expect(popup.locator("code")).to_have_text(missing)
            for part in (".bp_external_decl_missing", ".bp_external_decl_stmt"):
                expect(popup.locator(part)).to_have_text(expected.locator(part).text_content())
        finally:
            context.close()


def test_decl_snippet_popup_renders_via_verso_cast_react_and_caches_chunks(page, external_markup_manifest):
    site_root = external_markup_manifest.parent.parent
    requests = []
    page_errors = []
    page.on("request", lambda request: requests.append(request.url))
    page.on("pageerror", lambda err: page_errors.append(str(err)))
    with serve_site(site_root) as base_url:
        page.route("**/blueprint-html-cache.json", lambda route: route.abort())
        page.goto(f"{base_url}/Blueprint-Summary/index.html", wait_until="networkidle")
        # Static-page budget: 0 VIR, 0 React host, 0 snippet chunk requests on initial read.
        assert not [u for u in requests if "/vir/" in u], requests
        assert not [u for u in requests if "blueprint-react-host.mjs" in u], requests
        assert not [u for u in requests if "/snippets/" in u], requests

        # Hover first external declaration -> lazy-loads VIR + React + 1 snippet chunk.
        first_decl = "PreviewRuntimeShowcase.CodePanelDecls.previewExternalTheorem"
        summary_declaration_link(page, first_decl).hover()

        panel = page.locator("#bp-inline-preview-panel")
        # Avoid repeated snapshots of the expanded summary while Firefox loads the popup.
        panel.wait_for(state="visible", timeout=15000)
        decl_root = panel.locator(f'.declaration.decl[data-decl="{first_decl}"]')
        decl_root.wait_for(state="visible", timeout=15000)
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

        # Verify live VersoCast portal token hover popovers (`Highlighter.codeExport`) inside the React popup.
        code_el = decl_root.locator('code.hl.lean[data-verso-hovers="true"]').first
        source_text_before = code_el.text_content()
        assert source_text_before and "previewExternalTheorem" in source_text_before
        portal_layer = panel.locator(".bp_preview_panel_portal")
        expect(portal_layer).to_have_count(1)
        portal_handle = portal_layer.element_handle()
        hoverable_tok = code_el.locator(".token[data-verso-token-index]").first
        expect(hoverable_tok).to_be_visible()
        hoverable_tok.hover()
        token_popover = portal_layer.locator('[data-verso-hover-popover="true"]').first
        expect(token_popover).to_be_visible(timeout=5000)
        expect(token_popover).to_have_attribute("data-verso-hover-portal", "pointer")
        expect(hoverable_tok).to_have_attribute("data-verso-hover-anchor", "true")
        # Portal keeps code.hl.lean textContent clean for source copy (no inline tooltip or style text).
        expect(decl_root.locator('[data-verso-hover-popover="true"]')).to_have_count(0)
        assert code_el.text_content() == source_text_before
        assert (token_popover.text_content() or "").strip() != ""
        # Layered Escape: 1st Escape dismisses the VersoCast portal hover while keeping the Blueprint popup open.
        page.keyboard.press("Escape")
        expect(portal_layer.locator('[data-verso-hover-popover="true"]')).to_have_count(0, timeout=5000)
        expect(panel.locator('[data-verso-hover-anchor="true"]')).to_have_count(0)
        expect(panel).to_be_visible()
        # Re-open hover and confirm moving out of the code element also closes the VersoCast token hover cleanly.
        panel.locator(".bp_preview_panel_title").hover()
        hoverable_tok.hover()
        expect(token_popover).to_be_visible(timeout=5000)
        panel.locator(".bp_preview_panel_title").hover()
        expect(portal_layer.locator('[data-verso-hover-popover="true"]')).to_have_count(0, timeout=5000)

        # Light-mode host stays light under OS dark emulation (Cast never forces color-scheme).
        page.emulate_media(color_scheme="dark")
        panel_bg = panel.evaluate("el => getComputedStyle(el).backgroundColor")
        nums = [int(n) for n in panel_bg.replace("rgba(", "").replace("rgb(", "").replace(")", "").split(",")[:3]]
        assert sum(nums) > 500, f"Light-mode Blueprint popup darkened unexpectedly under OS dark mode: {panel_bg}"
        page.emulate_media(color_scheme="light")

        # Hover second declaration in the same chunk (`PreviewStage`: inductive with constructors + Verso docstring)
        # -> 0 additional snippet fetches, renders `.bp_external_decl_section`, `.constructor`, and `.docs` via VersoCast.Manual.
        second_decl = "PreviewRuntimeShowcase.CodePanelDecls.PreviewStage"
        summary_declaration_link(page, second_decl).hover()
        stage_root = panel.locator(f'.declaration.decl[data-decl="{second_decl}"]')
        expect(stage_root).to_be_visible(timeout=10000)
        expect(stage_root.locator(".bp_external_decl_header_status")).to_have_count(1)
        expect(stage_root.locator(".bp_external_decl_header_status").first).to_have_attribute("title", re.compile(r"^complete: "))
        expect(stage_root.get_by_role("group", name="Constructors", exact=True)).to_be_visible()
        expect(stage_root.locator(".constructor").first).to_be_visible()
        expect(stage_root.locator(".docs .vir-verso-bare").first).to_be_visible()
        # Reusing the panel keeps the same portal layer DOM node and leaves no stale tooltips.
        assert portal_handle.evaluate("node => node === document.querySelector('#bp-inline-preview-panel .bp_preview_panel_portal')")
        expect(portal_layer.locator('[data-verso-hover-popover="true"]')).to_have_count(0)
        snippet_requests_after_second = [u for u in requests if "/snippets/" in u]
        assert len(snippet_requests_after_second) == 1, snippet_requests_after_second
        html_cache_requests_after_second = [u for u in requests if "blueprint-html-cache.json" in u]
        assert html_cache_requests_after_second == [], html_cache_requests_after_second

        # Clean teardown on pagehide with zero runtime errors and empty portal layer.
        page.evaluate("() => window.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: false }))")
        expect(portal_layer.locator('[data-verso-hover-popover="true"]')).to_have_count(0)
        assert not page_errors, page_errors


@pytest.mark.parametrize("failed_store", [None, "bodies", "snippets"])
def test_mixed_popup_uses_ordered_cast_rows(page, external_markup_manifest, failed_store):
    key = "panel_ordered_mixed--statement"
    previews = {e["key"]: e for e in json.loads(external_markup_manifest.read_text())["previews"]}
    group = previews[key]
    assert not group["declPopupItems"]
    overrides = dict(group.get("panelOverrides", []))
    rows = [overrides.get(k, previews[k]["declPopupItems"][0]) for k in group["leanCodePreviewKeys"]]
    assert group["codeOnlyPreview"]
    assert sorted(row["kind"] for row in rows) == ["inlineCode", "snippet"]
    assert all(row != previews[k]["declPopupItems"][0] for k, row in overrides.items())
    cache = json.loads(external_markup_manifest.with_name("blueprint-html-cache.json").read_text())
    keys = {key, *group["leanCodePreviewKeys"]}
    assert all(entry["key"] not in keys for entry in cache["entries"])

    requests = []
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("request", lambda req: requests.append(req.url))
    with serve_site(external_markup_manifest.parent.parent) as url:
        page.route("**/blueprint-html-cache.json", lambda route: route.abort())
        if failed_store:
            page.route(f"**/{failed_store}/*.json", lambda route: route.fulfill(status=404, body="missing"))
        page.goto(f"{url}/Code-Panels/index.html", wait_until="networkidle")
        page.locator(f'.bp_inline_preview_ref[data-bp-preview-key="{key}"]').first.hover()
        panel = page.locator("#bp-inline-preview-panel")
        items = panel.locator(".bp_code_hover_list > li")
        if failed_store:
            expect(panel.locator('[data-bp-preview-message="error"]')).to_contain_text(key, timeout=15000)
            expect(items).to_have_count(0)
        else:
            expect(items).to_have_count(2, timeout=15000)
            names = {"inlineCode": "panelInlineInMixed", "snippet": "previewExternalTheorem"}
            for index, row in enumerate(rows):
                item = items.nth(index)
                expect(item).to_contain_text(names[row["kind"]])
                badge = item.locator(".bp_external_decl_header_status")
                if row["kind"] == "snippet":
                    assert row["fields"]["badge"] == {"kind": "some", "value": "proved"}
                    expect(badge).to_have_text("✓")
                    expect(badge).to_have_attribute("title", re.compile(r"^complete:"))
                    link = row["fields"]["origin"]["value"]["href?"]
                    if link["kind"] == "some":
                        expect(item.locator("a.bp_code_origin")).to_have_attribute("href", link["value"])
                else:
                    expect(badge).to_have_count(0)
                # Both rows have a type for True. The initial theorem keyword
                # in an inline block has no tooltip.
                token = item.locator("[data-verso-token-index]").filter(has_text="True").first
                expect(token).to_be_visible()
                token.focus()
                page.keyboard.press("Enter")
                tooltip = panel.locator(".bp_preview_panel_portal [data-verso-hover-popover]")
                expect(tooltip).to_be_visible()
                page.keyboard.press("Escape")
                expect(tooltip).to_have_count(0)
                expect(panel).to_be_visible()

            # Dismissing and reopening the same group should reuse both stores.
            page.keyboard.press("Escape")
            expect(panel).to_be_hidden()
            page.mouse.move(0, 0)
            page.locator(f'.bp_inline_preview_ref[data-bp-preview-key="{key}"]').first.hover()
            expect(items).to_have_count(2, timeout=15000)
            for store in ("bodies", "snippets"):
                assert len([u for u in requests if f"/{store}/" in u]) == 1, requests
        assert any("/bodies/" in request for request in requests)
        assert any("/snippets/" in request for request in requests)
        assert not any("blueprint-html-cache.json" in request for request in requests)
        assert not errors, errors


@pytest.mark.parametrize("variant", ["original", "repeated", "missing_second_record"])
def test_code_only_preview_popup_keeps_the_whole_group(page, external_markup_manifest, variant):
    """A code-only group with declaration rows renders from chunks without fetching the HTML cache;
    a missing record after a valid one fails the whole group cleanly with a diagnostic."""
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

        page.route("**/blueprint-html-cache.json", lambda route: route.abort())
        if variant != "original":
            def change_group(route):
                manifest = route.fetch().json()
                group = next(e for e in manifest["previews"] if e["key"] == "panel_docstring_target--statement")
                keys = group["leanCodePreviewKeys"]
                if variant == "repeated":
                    keys.append(keys[0])
                else:
                    key = keys[1]
                    panel = next(e for e in manifest["previews"] if e["key"] == key)
                    row = dict(group.get("panelOverrides", [])).get(key, panel["declPopupItems"][0])
                    row["fields"]["locator"]["recordKey"] = "MissingRecord"
                route.fulfill(json=manifest)

            page.route("**/blueprint-manifest.json", change_group)

        trigger = page.locator('.bp_inline_preview_ref[data-bp-preview-key="panel_docstring_target--statement"]').first
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_be_visible(timeout=15000)
        if variant == "missing_second_record":
            message = panel.locator('.bp_preview_message[data-bp-preview-message="error"]')
            expect(message).to_be_visible(timeout=15000)
            expect(message).to_contain_text("Preview unavailable")
            expect(message).to_contain_text("panel_docstring_target--statement")
            expect(panel.locator("li.bp_external_decl_item")).to_have_count(0)
        else:
            expect(panel.locator("ul.bp_external_decl_list > li.bp_external_decl_item")).to_have_count(2, timeout=15000)
            declarations = panel.locator("li.bp_external_decl_item [data-decl]")
            for index, name in enumerate(["docstringReferenceTarget", "additionalCodeOnlyWitness"]):
                expect(declarations.nth(index)).to_have_attribute(
                    "data-decl", f"PreviewRuntimeShowcase.CodePanelDecls.{name}"
                )
                expect(declarations.nth(index)).to_be_visible()
            expect(panel.locator(".bp_external_decl_header_status")).to_have_count(2)
            expect(panel.locator('code.hl.lean .token[data-verso-token="true"]').first).to_be_visible()
        assert any("/snippets/" in u for u in requests), requests
        assert not any("blueprint-html-cache.json" in u for u in requests), requests
        assert not page_errors, page_errors


@pytest.mark.parametrize("failure", [None, "absent", "fetch"])
def test_code_group_uses_only_the_changed_occurrence_and_rich_fragment(page, external_markup_manifest, failure):
    key = "panel_ordered_mixed--statement"
    requests = []
    page.on("request", lambda req: requests.append(req.url))
    route_rich_code_group(page, key, failure)
    with serve_site(external_markup_manifest.parent.parent) as url:
        page.goto(f"{url}/Code-Panels/index.html", wait_until="networkidle")
        page.locator(f'.bp_inline_preview_ref[data-bp-preview-key="{key}"]').first.hover()
        panel = page.locator("#bp-inline-preview-panel")
        if failure:
            expect(panel.locator('[data-bp-preview-message="error"]')).to_contain_text(key, timeout=15000)
            expect(panel.locator(".bp_external_decl_item, .bp_inline_code_item")).to_have_count(0)
        else:
            expect(panel.locator(".bp_inline_code_item pre")).to_have_text("rich panel", timeout=15000)
            expect(panel.locator(".bp_external_decl_item")).to_contain_text("OccurrenceOnly")
            for mode, source in [("inline", "a^2"), ("display", "b^2")]:
                math = panel.locator(f".bp_inline_code_item .bp_math.{mode}")
                expect(math.locator(".katex")).to_have_count(1)
                expect(math.locator("annotation")).to_have_text(source)
        assert not any("/snippets/" in u or "/bodies/" in u for u in requests), requests


@pytest.mark.parametrize("failure", ["missing", "wrong_kind", "empty", "self", "blank", "override"])
def test_code_only_preview_bad_member_fails_as_a_group(page, external_markup_manifest, failure):
    """Fail before issuing any content requests for a structurally incomplete group."""
    site_root = external_markup_manifest.parent.parent
    page_errors: list[str] = []
    requests: list[str] = []
    page.on("pageerror", lambda err: page_errors.append(str(err)))
    page.on("request", lambda req: requests.append(req.url))

    parent_key = "panel_docstring_target--statement"
    with serve_site(site_root) as base_url:
        page.goto(f"{base_url}/Code-Panels/index.html", wait_until="networkidle")
        page.wait_for_selector("body[data-bp-inline-preview-bound='1']", timeout=10000)

        def break_group(route):
            manifest = route.fetch().json()
            entries = {entry["key"]: entry for entry in manifest["previews"]}
            group = entries[parent_key]
            keys = group["leanCodePreviewKeys"]
            if failure == "missing":
                manifest["previews"].remove(entries[keys[-1]])
            elif failure == "wrong_kind":
                entries[keys[-1]]["targetKind"] = "block"
            elif failure == "empty":
                keys.clear()
            elif failure == "self":
                keys.append(parent_key)
            elif failure == "blank":
                keys.append(" ")
            else:
                group["panelOverrides"] = [[keys[-1], {"kind": "invalid"}]]
            route.fulfill(json=manifest)

        page.route("**/blueprint-manifest.json", break_group)

        trigger = page.locator(f'.bp_inline_preview_ref[data-bp-preview-key="{parent_key}"]').first
        trigger.scroll_into_view_if_needed()
        trigger.hover()

        panel = page.locator("#bp-inline-preview-panel")
        expect(panel).to_be_visible(timeout=15000)
        expect(panel.locator('[data-bp-preview-message="error"]')).to_contain_text(parent_key, timeout=15000)
        expect(panel.locator("li.bp_external_decl_item")).to_have_count(0)
        assert not any("/snippets/" in u or "blueprint-html-cache.json" in u for u in requests)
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

        # Neither the controller nor manifest transport renders a typed body.
        loaded = page.evaluate("""async () => {
            const { blueprintPageRuntime } = await import('../-verso-data/blueprint-page-runtime.mjs');
            await blueprintPageRuntime.mountPageUi();
            return (await blueprintPageRuntime.dataApi.loadManifest()).length;
        }""")
        assert loaded > 0
        assert any("/vir/" in u for u in requests), requests
        assert not any("blueprint-react-host.mjs" in u for u in requests), requests
        assert not any("/snippets/" in u for u in requests), requests
        assert not page_errors, page_errors


def test_summary_preview_without_destination_accepts_a_cold_button_press(page, external_markup_manifest):
    with serve_site(external_markup_manifest.parent.parent) as base_url:
        page.goto(f"{base_url}/Blueprint-Summary/")
        page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
        trigger = reveal_summary_trigger(page.locator(
            '.bp_summary_preview_wrap[data-bp-preview-key="externalMarkup:custom_client_external_markdown"]'
        ).first)
        button = trigger.get_by_role("button")
        # No preceding hover or focus event, as with assistive technology activation.
        button.dispatch_event("click")
        main = page.locator("#bp-inline-preview-panel")
        expect(main.locator(".bp_external_markup_node")).to_be_visible(timeout=15000)
        expect(main).to_have_attribute("data-bp-inline-host", "summary")
        page.keyboard.press("Escape")
        expect(main).to_be_hidden()


def test_expanded_declaration_keeps_site_docstring_links(browser, server):
    # The adopted statement outside the declaration also contains this text.
    # Inspect the declaration body itself, before any client can hydrate it.
    context = browser.new_context(java_script_enabled=False)
    try:
        page = context.new_page()
        page.goto(f"{server}/Code-Panels/")
        docs = page.locator(
            '[data-decl="PreviewRuntimeShowcase.CodePanelDecls.docstringReferenceSource"] '
            '.bp_external_decl_body > .docstring'
        )
        docs.evaluate("""el => {
            for (let p = el.parentElement; p; p = p.parentElement)
                if (p instanceof HTMLDetailsElement) p.open = true;
        }""")
        expect(docs).to_be_visible()
        proof = docs.locator('[data-bp-preview-key="panel_proof_default--proof"]')
        expect(proof.get_by_role("link", name="a statement with a proof preview")).to_have_attribute(
            "href", "Code-Panels/#--informal-preview-panel_proof_default--statement"
        )
        expect(docs.get_by_role("link", name="a link without a preview")).to_have_count(1)
        button = docs.get_by_role("button", name="the Markdown source")
        expect(button).to_be_disabled()
        expect(button).to_be_visible()
        docs.get_by_role("link", name="the related definition").focus()
        page.keyboard.press("Tab")
        expect(button).not_to_be_focused()
        proof.get_by_role("link").click()
        assert page.evaluate("!!document.getElementById(decodeURIComponent(location.hash.slice(1)))")
    finally:
        context.close()


@pytest.mark.parametrize("where", ["native", "cast"])
def test_docstring_ref_without_destination_is_keyboard_accessible(page, external_markup_manifest, where):
    """The Markdown source has a preview and no destination on the generated site."""
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    with serve_site(external_markup_manifest.parent.parent) as base_url:
        main = page.locator("#bp-inline-preview-panel")
        if where == "native":
            page.goto(f"{base_url}/Code-Panels/")
            page.locator("body[data-bp-inline-preview-bound='1']").wait_for()
            container = page.locator("p").filter(has_text="An automatic title follows:").filter(
                has=page.locator(".bp_inline_preview_ref")
            ).first
            panel = main
        else:
            page.goto(f"{base_url}/Blueprint-Summary/")
            source = summary_declaration_link(
                page, "PreviewRuntimeShowcase.CodePanelDecls.docstringReferenceSource"
            ).locator("a").first
            source.focus()
            expect(main).to_be_visible(timeout=15000)
            container = main
            panel = page.locator("#bp-inline-preview-child-panel")

        link = container.get_by_role("link", name="the related definition")
        button = container.get_by_role("button", name="the Markdown source")
        expect(button).to_have_attribute("type", "button")
        link.focus()
        page.keyboard.press("Tab")
        expect(button).to_be_focused()
        expect(panel.locator(".bp_external_markup_node")).to_be_visible(timeout=15000)
        for key in ["Enter", "Space"]:
            page.keyboard.press(key)
            expect(panel).to_be_focused()
            expect(panel.locator(".bp_external_markup_node")).to_be_visible()
            page.keyboard.press("Escape")
            expect(panel).to_be_hidden()
            expect(button).to_be_focused()
        if where == "cast":
            expect(main).to_be_visible()
            page.keyboard.press("Escape")
            expect(main).to_be_hidden()
            expect(source).to_be_focused()
        assert not errors


def test_docstring_ref_inside_decl_popup_resolves_canonically_into_child_panel(
    page, external_markup_manifest
):
    """Cast and native HTML agree on docstring links, including quoted names."""
    site_root = external_markup_manifest.parent.parent
    page_errors: list[str] = []
    page.on("pageerror", lambda err: page_errors.append(str(err)))

    with serve_site(site_root) as base_url:
        page.route("**/blueprint-html-cache.json", lambda route: route.abort())
        page.goto(f"{base_url}/Code-Panels/")
        native = page.locator("p").filter(has_text="An automatic title follows:").filter(
            has=page.locator(".bp_inline_preview_ref")
        ).first
        targets = """refs => refs.map(ref => [
            ref.dataset.bpPreviewKey, ref.dataset.bpPreviewTitle, ref.querySelector("a")?.getAttribute("href")
        ])"""
        ordinary_link = "a link without a preview"
        destination = native.get_by_role("link", name=ordinary_link).get_attribute("href")
        neighbor_href = native.get_by_role("link", name="the related definition").get_attribute("href")
        assert neighbor_href
        assert destination
        native_targets = native.locator(".bp_inline_preview_ref").evaluate_all(targets)
        page.goto(f"{base_url}/Blueprint-Summary/index.html", wait_until="networkidle")
        page.wait_for_selector("body[data-bp-inline-preview-bound='1']", timeout=10000)

        summary_declaration_link(
            page, "PreviewRuntimeShowcase.CodePanelDecls.docstringReferenceSource"
        ).hover()

        main_panel = page.locator("#bp-inline-preview-panel")
        expect(main_panel).to_be_visible(timeout=15000)
        refs = main_panel.locator(".bp_inline_preview_ref")
        matches = main_panel.locator('[data-bp-preview-key="panel_docstring_target--statement"]')
        expect(matches).to_have_count(2)
        doc_ref = matches.first
        expect(doc_ref.locator("strong")).to_have_text("rendered premise")
        expect(doc_ref.locator(".katex")).to_be_visible()
        expect(matches.last.locator("code")).to_have_text("panel_docstring_target")
        assert [key for key, _, _ in native_targets] == [
            "panel_docstring_target--statement", "panel_proof_default--proof",
            "panel_docstring_target--statement", "«docstring-neighbor»--statement",
            "externalMarkup:custom_client_external_markdown",
        ]
        assert refs.evaluate_all(targets) == native_targets
        expect(main_panel.get_by_role("link", name=ordinary_link)).to_have_attribute("href", destination)
        expect(refs.filter(has_text=ordinary_link)).to_have_count(0)
        proof = refs.filter(has_text="a statement with a proof preview")
        expect(proof).to_have_attribute("data-bp-preview-key", "panel_proof_default--proof")
        proof.hover()
        expect(page.locator("#bp-inline-preview-child-panel")).to_contain_text(
            "Only the proof has visible content.", timeout=15000
        )
        neighbor = refs.filter(has_text="the related definition")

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

        page.keyboard.press("Escape")
        expect(child_panel).to_be_hidden()
        expect(main_panel).to_be_visible()
        neighbor.get_by_role("link").focus()
        expect(child_panel).to_contain_text("A related definition with punctuation in its label.")
        page.keyboard.press("Enter")
        expect(page).to_have_url(base_url + "/" + neighbor_href)
        assert not page_errors, page_errors


def test_page_startup_is_private_and_lazy(page, vir_client_site, vir_client_output_dir):
    data_dir = vir_client_output_dir / "-verso-data"
    assert not (data_dir / "api").exists()
    assert not (data_dir / "Commands" / "preview-runtime-render.mjs").exists()
    assert not (data_dir / "Commands" / "preview-runtime-chunks.mjs").exists()
    for retired in ("graph-api", "preview-api", "api-common", "data-api"):
        assert not (data_dir / f"blueprint-{retired}.mjs").exists()
    requests = []
    page.on("request", lambda request: requests.append(request.url))
    page.goto(f"{vir_client_site}/client.json")
    page.evaluate("""async () => {
        await import('./-verso-data/blueprint-page-runtime.mjs');
    }""")
    expect(page.locator("body")).to_have_attribute("data-bp-inline-preview-bound", "1")
    assert not [url for url in requests if "/api/" in url or "/vir/" in url or
                url.endswith(("blueprint-preview-api.mjs", "blueprint-manifest.json"))]


def test_vir_looks_up_sorted_preview_keys_in_place(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    # Lean compares Unicode scalar values. JavaScript would put 𝄞 before U+E000.
    keys = ["__proto__", "constructor", *(f"n{i:04}" for i in range(1025)), "\ue000", "𝄞"]
    targets = [keys[0], keys[1], keys[511], keys[-2], keys[-1], "absent", "🪕"]
    result = page.evaluate("""async ([keys, targets]) => {
        const {createPagePreview} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const reads = [0, 0];
        const rows = kind => keys.map(key => ({
            get key() { ++reads[kind]; return key; },
            get defaultPreview() { throw Error('unexpected default lookup'); },
            get sourceLocation() { throw Error('unexpected source metadata read'); },
            title: key, html: '<p>Body of ' + key + '</p>'
        }));
        const preview = createPagePreview({fetchJson: url => url.endsWith('manifest.json') ?
            {previews: rows(0)} : {entries: rows(1)}});
        await preview.mountPageUi();
        const surface = preview.createPreviewSurface({});
        const {panel} = surface;
        const results = [];
        for (const previewKey of targets) {
            reads.fill(0);
            await new Promise(onShown => surface.showPreview({previewKey, onShown}));
            results.push([panel.querySelector('.bp_preview_panel_body').textContent, ...reads]);
        }
        return results;
    }""", [keys, targets])
    for key, (text, manifest, fragments) in zip(targets, result, strict=True):
        assert 0 < manifest <= len(keys).bit_length()
        if key in keys:
            assert text == "Body of " + key
            assert 0 < fragments <= len(keys).bit_length()
        else:
            assert "Preview entry missing from manifest" in text
            assert fragments == 0


def test_surface_retries_manifest_only_on_new_demand(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const { createPagePreview } = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const key = 'native--statement';
        const calls = [];
        const preview = createPagePreview({
            fetchJson(url) {
                if (url.endsWith('blueprint-manifest.json')) {
                    calls.push('manifest');
                    if (calls.length === 1) throw Error('unavailable <b>temporarily</b>');
                    return {previews: [{key, title: 'Native', targetKind: 'block', sourceLocation: {ok: false}}]};
                }
                calls.push('fragment');
                return {entries: [{key, html: '<p>Native body</p>'}]};
            }
        });
        await preview.mountPageUi();
        const surface = preview.createPreviewSurface({roleClass: 'bp_probe_panel'});
        const {panel} = surface;
        const show = previewKey => new Promise(onShown => surface.showPreview({previewKey, onShown}));
        const text = () => panel.querySelector('.bp_preview_panel_body').textContent;
        const title = () => panel.querySelector('.bp_preview_panel_title').textContent;
        await show(key);
        const headings = [title()];
        const failed = text();
        await show('absent<b>key</b>');
        headings.push(title());
        const missing = text();
        if (!panel.querySelector('[data-bp-preview-message="error"]')) throw Error('missing error notice');
        const beforeHit = [...calls];
        await show(key);
        return {failed, missing, beforeHit, calls, body: text(), headings: [...headings, title()]};
    }""")
    assert result["headings"] == ["native--statement", "absent<b>key</b>", "Native"]
    assert "Preview manifest unavailable" in result["failed"]
    assert "unavailable <b>temporarily</b>" in result["failed"]
    assert "Preview entry missing from manifest" in result["missing"]
    assert "absent<b>key</b>" in result["missing"]
    assert result["beforeHit"] == ["manifest", "manifest"]
    assert result["calls"] == ["manifest", "manifest", "fragment"]
    assert result["body"] == "Native body"


@pytest.mark.parametrize("stage", ["manifest", "fragment"])
def test_shared_preview_failure_survives_a_retry_in_another_panel(page, vir_client_site, stage):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async stage => {
        const {createPagePreview} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const events = [];
        const api = createPagePreview({fetchJson(url) {
            const manifest = url.endsWith('blueprint-manifest.json');
            if (manifest === (stage === 'manifest')) {
                events.push('fetch');
                if (events.length === 1) throw Error('offline');
            }
            if (manifest) return {previews: ['a', 'b'].map(key => ({
                key, title: key, targetKind: 'block', sourceLocation: {ok: false}
            }))};
            return {entries: [{key: 'a', html: '<p>Recovered</p>'}]};
        }});
        await api.mountPageUi();
        const retry = stage === 'manifest' ? api.dataApi.loadManifest : api.dataApi.loadFragments;
        const show = previewKey => new Promise(resolve => {
            const surface = api.createPreviewSurface({});
            const {panel} = surface;
            surface.showPreview({previewKey, onShown() {
                events.push(previewKey);
                // Retry before the second surface handles the shared failure.
                if (previewKey === 'a') resolve(retry().then(rows => rows[0].key));
                else resolve(panel.querySelector('.bp_preview_panel_body').textContent);
            }});
        });
        const [key, message] = await Promise.all([show('a'), show('b')]);
        return {events, key, message};
    }""", stage)
    assert result["events"] == ["fetch", "a", "fetch", "b"]
    assert result["key"] == "a"
    assert "Could not load b" in result["message"]
    assert "offline" in result["message"]


def test_html_surface_uses_its_site_prelude(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    rendered = page.evaluate("""async () => {
        const { createPagePreview } = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const preview = createPagePreview({
            fetchJson: () => ({texPrelude: "site macros", previews: []})
        });
        await preview.dataApi.loadManifest();
        await preview.mountPageUi();
        const calls = [];
        window.katex = { render(input) { calls.push(input); } };
        const surface = preview.createPreviewSurface({});
        surface.show({heading: "Example", content: '<code class="bp_math inline" data-bp-tex-prelude-id="default">x</code>'});
        return calls;
    }""")
    assert rendered == ["site macros\nx"]


def test_page_ui_claims_one_site_until_disposed(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createPagePreview, startPageUi, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const first = createPagePreview();
        const second = createPagePreview();
        const panels = () => document.querySelectorAll('#bp-inline-preview-panel').length;
        const refused = async action => {
            try { await action(); return false; }
            catch (error) { return error.message.includes('another preview context'); }
        };
        const counts = [panels()];
        startPageUi(first);
        counts.push(panels());
        const lazy = await refused(second.mountPageUi);
        const mounting = first.mountPageUi();
        const pending = await refused(second.mountPageUi);
        const mountSignal = await mounting;
        counts.push(panels());
        first.hydrate(document);
        first.hydrate(document);
        counts.push(panels());
        const shared = mountSignal === await first.mountPageUi();
        const mounted = await refused(second.mountPageUi);
        const surface = await refused(() => second.createPreviewSurface({}));
        disposePageUi();
        counts.push(panels());
        const replacement = await second.mountPageUi();
        counts.push(panels());
        const stale = await refused(() => first.hidePreviewSurfaces());
        disposePageUi();
        counts.push(panels());
        return {counts, lazy, pending, shared, mounted, surface, stale,
                replaced: !!replacement && replacement !== mountSignal};
    }""")
    assert result == {
        "counts": [0, 0, 1, 1, 0, 1, 0],
        "lazy": True, "pending": True, "shared": True,
        "mounted": True, "surface": True, "stale": True, "replaced": True,
    }


def test_disposal_can_hand_the_document_to_another_site(page, vir_client_site):
    """Abort listeners run synchronously, before cleanup of the retiring page finishes."""
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createPagePreview, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const first = createPagePreview();
        const second = createPagePreview();
        const retired = await first.mountPageUi();
        let pending;
        first.pageSignal().addEventListener('abort', () => { pending = second.mountPageUi(); });
        disposePageUi();
        const current = await pending;
        const same = current === await second.mountPageUi();
        const live = !current.aborted;
        disposePageUi();
        return [retired.aborted, current !== retired, live, same, current.aborted];
    }""")
    assert result == [True] * 5


def test_program_disposal_prevents_claiming_the_document_again(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createPagePreview, startPageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const {disposeBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const first = createPagePreview();
        const second = createPagePreview();
        startPageUi(first);
        const signal = first.pageSignal();
        disposeBlueprintProgram();
        const rejected = async fn => {
            try { await fn(); return false; } catch { return true; }
        };
        return [signal.aborted, await rejected(() => startPageUi(second)),
                await rejected(second.mountPageUi), await rejected(second.pageSignal)];
    }""")
    assert result == [True] * 4


def test_failed_mount_releases_earlier_bindings_before_retry(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createPagePreview, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const preview = createPagePreview();
        // Throw after inserting both inline panels, before mount finishes.
        const state = () => document.querySelectorAll('.bp_inline_preview_panel').length;
        const append = document.body.appendChild;
        document.body.appendChild = function(node) {
            const added = append.call(this, node);
            if (node.id === 'bp-inline-preview-child-panel') throw Error('failed insertion');
            return added;
        };
        let rejected = false;
        try { await preview.mountPageUi(); } catch { rejected = true; }
        const failed = state();
        delete document.body.appendChild;
        await preview.mountPageUi();
        const mounted = state();
        disposePageUi();
        return {rejected, failed, mounted, retired: state()};
    }""")
    assert result == {
        "rejected": True, "failed": 0, "mounted": 2, "retired": 0,
    }


def test_dismissal_follows_mounted_surfaces_across_dom_moves(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createPagePreview} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const api = createPagePreview();
        await api.mountPageUi();
        const container = document.body.appendChild(document.createElement('div'));
        const surface = api.createPreviewSurface({parent: container});
        surface.show({heading: 'Before navigation', content: '<p>Visible</p>'});
        const copy = document.body.appendChild(surface.panel.cloneNode(true));
        container.remove();
        api.hidePreviewSurfaces();
        document.body.appendChild(container);
        return [surface.panel.hidden, surface.panel.textContent, copy.hidden];
    }""")
    assert result == [True, "", False]


def test_page_abort_precedes_cleanup_and_faults_do_not_skip_siblings(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        // Exercise the underlying Lean cleanup directly so the host cannot catch its error.
        const {getBlueprintProgram} = await import('./-verso-data/Commands/blueprint-vir-client.mjs');
        const {program} = await getBlueprintProgram();
        const controller = program.call('VersoBlueprint.PageUi.mountPage', {hydrate() {}});
        const events = [];
        const canvas = document.body.appendChild(document.createElement('div'));
        canvas.dataset.bpGraphRender = '1';
        canvas.innerHTML = '<svg><g class="node"></g></svg>';
        const trigger = canvas.querySelector('g');
        const first = controller.createSurface({canvas, requestFor() {
            events.push('trigger');
            return null;
        }});
        const second = controller.createSurface({});
        first.show({heading: 'first', content: 'first'});
        second.show({heading: 'second', content: 'second'});
        const fault = new Error('test cleanup failure');
        second.panel.querySelector('.bp_preview_panel_body').replaceChildren = () => {
            events.push([controller.signal.aborted, first.panel.hidden]);
            trigger.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
            throw fault;
        };
        trigger.dispatchEvent(new MouseEvent('mouseover', {bubbles: true}));
        const live = events.pop();
        let propagated = false;
        try { controller.dispose(); } catch (error) { propagated = error === fault; }
        controller.dispose();
        return {live, events, propagated, hidden: first.panel.hidden,
            empty: !first.panel.querySelector('.bp_preview_panel_body').hasChildNodes()};
    }""")
    assert result == {
        "live": "trigger", "events": [[True, False]], "propagated": True, "hidden": True, "empty": True,
    }


def test_named_hydrators_follow_page_context(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    calls = page.evaluate("""async () => {
        const {createPagePreview, startPageUi, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const first = createPagePreview();
        const second = createPagePreview();
        const calls = [];
        const root = document.createElement('div');
        // Slides can register while the page is still lazy.
        startPageUi(first);
        first.registerPreviewHydrator('slides', () => calls.push('first'));
        first.hydrate(root);
        disposePageUi();
        await second.mountPageUi();
        second.registerPreviewHydrator('links', () => calls.push('replaced'));
        second.registerPreviewHydrator('links', () => calls.push('second'));
        second.hydrate(root);
        disposePageUi();
        startPageUi(first);
        first.hydrate(root);
        disposePageUi();
        return calls;
    }""")
    assert calls == ["first", "second", "first"]


def test_failed_hydrator_preserves_other_callbacks_and_math(page, vir_client_site):
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async () => {
        const {createPagePreview, startPageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const preview = createPagePreview();
        startPageUi(preview);
        const calls = [];
        const diagnostics = [];
        console.log = (tag, event, payload) => {
            if (tag === '[bp-preview]' && event === 'hydrate.failed') diagnostics.push(payload);
        };
        window.katex = {render() { calls.push('math'); }};
        preview.registerPreviewHydrator('broken', () => { throw new Error('test failure'); });
        preview.registerPreviewHydrator('links', () => calls.push('links'));
        const root = document.createElement('div');
        root.innerHTML = '<code class="bp_math inline">x</code>';
        preview.hydrate(root, false);
        localStorage.setItem('bp-debug-preview', '1');
        preview.hydrate(root);
        return {calls, diagnostics};
    }""")
    assert result == {
        "calls": ["links", "links", "math"],
        "diagnostics": [{"name": "broken", "error": "test failure"}],
    }


def test_typed_chunk_cache_lifetime(page, vir_client_site, external_markup_manifest):
    """Exercise the actual Lean cache with repeated lookups of a generated prose body."""
    entry = next(row for row in json.loads(external_markup_manifest.read_text())["previews"]
                 if row["key"] == "group_peer_one--statement")
    chunk = external_markup_manifest.parent / "bodies" / entry["typedBody"]["chunkName"]
    page.goto(f"{vir_client_site}/client.json")
    result = page.evaluate("""async ([entry, body]) => {
        const {createPagePreview, disposePageUi} = await import('./-verso-data/Commands/page-ui-vir.mjs');
        const calls = [];
        const diagnostics = [];
        const log = console.log;
        console.log = (tag, event, payload) => {
            if (tag === '[bp-preview]' && event === 'chunk.loadFailed') diagnostics.push(payload);
            else log(tag, event, payload);
        };
        let fail, held, lastSignal;
        async function pause(request) {
            const started = Promise.withResolvers();
            const payload = Promise.withResolvers();
            held = {started, payload};
            const completed = request();
            await Promise.race([started.promise, completed.then(() => {
                throw Error('preview finished before the expected request');
            })]);
            await Promise.resolve();
            held = null;
            return {completed, release: payload.resolve};
        }
        const key = i => String(i).padStart(2, '0');
        const previews = Array.from({length: 12}, (_, i) => ({
            ...entry, key: key(i),
            typedBody: {...entry.typedBody, chunkName: 'bodies-' + i + '-' + entry.typedBody.revision + '.json'}
        }));
        const preview = createPagePreview({
            dataBaseUrl: 'https://example.org/site/-verso-data/',
            fetchJson(url, signal) {
                if (url.endsWith('/blueprint-manifest.json')) return {previews};
                if (!url.startsWith('/site/-verso-data/bodies/')) throw Error('wrong path ' + url);
                calls.push(Number(url.split('/').at(-1).split('-')[1]));
                lastSignal = signal;
                if (fail === 'network') throw Object.create(null);
                if (fail === 'decode') return {records: 'invalid'};
                if (held) {
                    held.started.resolve();
                    return held.payload.promise;
                }
                return body;
            }
        });
        function surface() {
            const view = preview.createPreviewSurface({});
            const {panel} = view;
            return async i => {
                await new Promise(onShown => view.showPreview({previewKey: key(i), onShown}));
                return Boolean(panel.querySelector('[data-bp-preview-message="error"]'));
            };
        }
        await preview.mountPageUi();
        const show = surface(), other = surface();
        const both = await pause(() => Promise.all([show(0), other(0)]));
        both.release(body);
        const first = await both.completed;
        for (const i of [1,2,3,4,5,6,7,0,8,0,1]) await show(i);
        const lru = calls.splice(0);
        fail = 'decode';
        const quiet = await show(9);
        const hidden = diagnostics.length;
        localStorage.setItem('bp-debug-preview', '1');
        fail = 'network';
        const network = await show(9);
        fail = 'decode';
        const malformed = await show(9);
        fail = null;
        const retry = await show(9);
        const pending = await pause(() => show(10));
        const old = lastSignal;
        disposePageUi();
        await preview.mountPageUi();
        const current = surface();
        const fresh = await current(10);
        let reads = 0;
        pending.release({get records() { reads++; return []; }});
        await current(10);
        disposePageUi();
        localStorage.removeItem('bp-debug-preview');
        console.log = log;
        return {first, lru, network, malformed, retry, calls, aborted: old.aborted, fresh, reads,
                quiet, hidden, diagnostics};
    }""", [entry, json.loads(chunk.read_text())])
    network, decode = result.pop("diagnostics")
    assert network["url"] == decode["url"] == f"/site/-verso-data/bodies/bodies-9-{entry['typedBody']['revision']}.json"
    assert network["error"] == "Unknown error"
    assert "must be an array" in decode["error"]
    assert result == {
        "first": [False, False], "lru": [*range(9), 1],
        "network": True, "malformed": True, "retry": False,
        "quiet": True, "hidden": 0,
        "calls": [9, 9, 9, 9, 10, 10], "aborted": True, "fresh": False, "reads": 0,
    }
