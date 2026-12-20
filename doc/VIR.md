# VIR client support

`import VersoBlueprintVir` exposes VIR's resource values and export markers.
It does not acquire or initialize a browser runtime. Generated Blueprint sites
also publish a Lake-prepared Blueprint client program and its
matching runtime. Reading a static page does not require VIR. Interactive
features such as graph controls and popups start the program on demand.
Lean manages the page UI through `DomM`. Declaration previews load the React
host lazily and use verso-cast to render Lean content. The browser and
Infoview hosts use the React bindings from the same pinned VIR dependency.
Run `lake build` before `npm run build:react-host` and `npm run build:widget-host`
to make that dependency available locally.

The small example below calls a pure Lean function from JavaScript.
Use the package's pinned Lean toolchain; VIR source and runtime compatibility
must match. Lake acquires the exact precompiled runtime over HTTPS, requiring
`curl`. There is no local Wasm build or fallback runtime.

## Math rendering

The static page and detached previews share the DOM renderer in
`Commands/preview-runtime-hydration.mjs`. Cast supplies formula leaves for
the page and editor. The page renders HTML and MathML, while the editor uses
MathML alone. Every formula gets fresh macro state. An explicit prelude,
including the empty string, wins over a loaded manifest. Only a client with
neither source uses the enclosing page's macro table. Named page macros
stay local to that page.

Detached consumers should load the source manifest or supply its `texPrelude`
directly. The HTML cache no longer carries project macros. Slides uses the
manifest to seed the deck's inline table, so offline rendering still works.

After editing the shared renderer, run `npm run build:react-host` for the
browser host and standalone `static-web/math.js` script, and
`npm run build:widget-host` for the editor. Static pages still render math
without starting VIR or downloading React.

## Page UI

`VersoBlueprintVir.PageUi.Dom` holds the helpers page code shares: attribute and
field access, `domFn0Void`, `domFn1Void` and their siblings to hand Lean actions to
JavaScript, VIR's `DomM.onSettled` to handle a promise, and `HostBridge.resolvePreviewAsync`
to look a key up in the preview cache. Use them rather than VIR's `Js.Function`
and `Js.Promise` calls directly.

VIR checks the compiled code a page module imports only when it packages the
program, so an editor or a build of one module can pass while packaging fails.
`lake build` packages it, as `VersoBlueprint` needs its resources. To check page
code alone, build the packaging target:

```bash
scripts/lean-low-priority lake build VersoBlueprintVir.Program:virResourcePack
```

## Runtime regression

The example exports `VersoBlueprintVirClientTests.Program.title : String → String`.
Its asset library declares the ordinary Lake prerequisite:

```lean
needs := #[`+VersoBlueprintVirClientTests.Program:virResourcePack]
```

The resource module uses VIR directly:

```lean
public import Vir.Resources.Assets

public def resources : Vir.Resources.ResourceSet :=
  include_vir_assets (modules := #[VersoBlueprintVirClientTests.Program])
```

The publisher calls `resources.forSite`, writes the returned files, and supplies
the returned runtime/program URLs to JavaScript's `createProgram`. No generated
build paths, manifest rewrites or VBP runtime wrapper are needed.

From this repository's checkout:

```sh
lake exe vir-client-example _out/vir-client-example
```

Run the focused regression through the existing browser harness:

```sh
uv run --project tests/browser --extra test python -m pytest tests/browser/test_vir_client.py -q --browser chromium
```

The fixture builds and serves the example using the usual worktree output paths.
The test reads only the published output, calls the real Wasm interpreter,
compares empty/ASCII/Unicode inputs against native Lean, and checks rejection,
recovery and disposal. The same fixture also publishes the application example
below. It uses the repository's existing Playwright dependencies and a Chromium
browser; no widget, React or npm dependencies are involved.

## Native readers for published chunks

Blueprint derives the native `json-safe-v1` reader beside its writer from the
same Lean type. Use `Informal.PreviewBody.readChunk` for prose and
`VersoBlueprint.DeclSnippet.readDeclChunk` for declarations. Apply
`validateManualChunk` before indexing declarations. The ordinary JSON instances
used by checkpoints describe a different representation. Browser programs
continue to decode the published chunks with `Js.FromJsonSafe`.

## Resource ownership

Applications own their published resources and call `dispose()` when finished.
The [VIR client guide](https://github.com/leanprover/lean-vir/blob/v4.37.1/docs/guides/EMBEDDED_RESOURCES.md)
describes the upstream API. This example is a repository fixture, not a document
generator or a replacement for `lake exe vbp build`.

## Manifest resolver

`VersoBlueprintRuntime.ManifestPolicy` owns the pure, dependency-free selection
and source-provenance policy shared by both `VersoBlueprintRuntime.ManifestResolver`
(the native JSON oracle) and the browser VIR program (`VersoBlueprintVir.Program`).
Keeping `Lean.Json` and `Std.HashMap` out of `VersoBlueprintVir.Program` reduces
the published `.irpkg` package set substantially and avoids JSON parsing inside
the Wasm interpreter.

The private preview store invokes this policy for label and declaration lookups
through the shared VIR program. Lean queries the host Map directly by key
and asks for candidates only when that key is insufficient. The first such
request indexes canonical and authored labels together for that manifest.
Lean selects the target kind and gives a canonical default priority over the
first matching authored alias. The loader still rejects duplicate canonical
defaults. Lean reads only the candidates for the requested label or
declaration and returns a
typed lookup result whose `key` reattaches the original host entry and
source-location objects without cloning.

Each page context captures its base URL and fetch provider once. A slide deck
imports the same page module. Concurrent readers share the in-flight request
for each file, and a failed fetch or decode leaves that file available for
retry. Creating a context has no DOM effects. Separate contexts can read
independent sites, but exactly one owns the document UI. Page startup or an
explicit mount claims it before any asynchronous work. Dispose the old UI
before mounting another site. Treat the returned entries as immutable.
Publish the manifest, HTML cache and program resources from the same build.

Awaiting `VersoBlueprint.slides.hydrate(root)` waits for graph initialization.
A failed mount rejects that promise. Startup and Reveal callbacks report
failures to the console because the event dispatcher does not await them.

The browser indexes previews and source documents. Lean builds the node
and group catalogs during generation. Preview lookup skips both catalogs.
Lean also owns assessment and realization decoding.

A code-only group needs no parent HTML fragment. When a group uses the
fragment renderer,
`VersoBlueprint.Manifest.codeGroup` reads member keys in order and requires
a canonical code entry and body before accepting an override. The result
contains references to the original HTML strings. The group fails as a unit
on the first invalid member. Direct single-fragment reads and rendering can
still skip VIR. Code-only composition, non-direct label resolution, declaration
lookups, and source-metadata resolution require the matching generated-site
runtime served over HTTP. Direct Node file loading does not provide that browser
resource environment. The JSON campaign covers generated-data values, not
arbitrary cyclic objects or callbacks supplied by a JavaScript application.

Source-provenance policy also runs in Lean via a typed `program.call` boundary
(no JSON serialization). The browser probes own-property `manifestEntry` presence
explicitly and passes only structural markers and document IDs; Lean classifies
the direct/nested/resolved entry and normalizes document IDs, then the host
fetches each distinct document once while preserving original entry, reference,
and span object identities. Direct entries without document IDs require no
manifest fetch. Source-document loading remains ordinary host-map access, not a
second runtime or transport layer.

The fixture expectations, native reference campaign and real-browser consumer
and lifetime gates are:

```sh
lake build manifest-resolver-oracle
node tests/runtime_manifest_resolver_conformance.mjs .lake/build/bin/manifest-resolver-oracle
uv run --project tests/browser --extra test python -m pytest tests/browser/test_vir_manifest_resolver.py -q --browser chromium
```

The browser gate replays the full native oracle campaign through the
private preview stores used by generated pages and the published VIR resources.
It checks native/browser parity, original host object identity, source
provenance and deferred-fetch / mutation snapshotting, document fetch retries,
isolation between sites during shared startup, idle prewarm failure recovery,
disposal, and large-manifest responsiveness. There is no JavaScript selection
fallback, private codec, alternate loader or renderer.

## Program lifetime and external-markup selection

The external-markup example exercises the Lean selector through VIR. Generated
sites publish matching resources through `ResourceSet.forSite`. No test module
or example asset is needed by a production site. Builds prepare the program
through the resource library's `needs` declaration for
`+VersoBlueprintVir.Program:virResourcePack`.

`Commands/blueprint-vir-client.mjs` owns the single lazy program, opt-in idle
pre-warming (`prewarmBlueprintProgram`), and disposal. It handles `pagehide`
and runs callbacks registered via `registerBeforeProgramDispose` in reverse
order. This lets the page UI unmount React roots and Cast portals while the
program is live. The client then disposes the React host and the VIR program.
Application bridges own argument encoding, result checks and JS object identity;
they use VIR's existing `program.call`, not a separate invocation framework.
The page shares the program across concurrent requests. It retains it across
back/forward cache navigation and disposes it on non-retained `pagehide`,
including while opening. A failed startup can be retried. Explicit disposal
remains terminal. Serve the complete generated output over HTTP.


## Runtime graph IDs

Creating a graph from runtime data uses the same program to call
`VersoBlueprint.HtmlId.encode : String → String`, which delegates to the existing
native `Informal.HtmlId.key`. The browser encodes the graph key once, then composes
its seven control IDs with browser-owned monotonic counters. No JSON encoding or
per-character/per-control VIR calls are needed for this export. Graphviz, DOT
options, DOM construction and layout remain in JavaScript.

The graph runtime reads pre-generated IDs directly. Pages and slides share
`Commands/graph.mjs`, which mounts the page UI for graph interactions.
The graph module exposes rendering functions directly to the slide runtime.
Runtime graph keys must contain valid Unicode scalar values: a JS string with a
lone UTF-16 surrogate is rejected before the call rather than silently replaced
by the UTF-8 boundary. Ordinary Unicode, astral characters and empty strings are
covered by native/browser encoder tests; empty graph-data keys remain invalid
under the graph schema.

## External-markup application example

The published `index.html` is an interactive external-markup preview. It uses
the included sample or a generated `blueprint-manifest.json` selected from your
filesystem. The visible, searchable list includes authored names, facets,
titles and attachment counts, including nodes with no external markup. Select
a name to see its available language/slot pairs, then choose a language, source
slot and display method. Serve the output directory over HTTP, rather than
opening it as a `file:` URL.

The policy is `VersoBlueprint.ExternalMarkup.select`, available through
`import VersoBlueprintVir.ExternalMarkup`. It selects the first matching
attachment in preference order, skips native preferences, and preserves the
existing missing-markup/missing-renderer failure precedence. The caller handles
the native-preview path before requesting external-markup fallback.

The example invokes `VersoBlueprint.ExternalMarkup.selectMarkup`
directly through VIR's typed `program.call` boundary (no JSON serialization).
Requests contain only normalized language/slot descriptors, content-presence flags
and renderer-availability flags. Results identify the original attachment and
preference by index. Raw source, provenance and renderer functions never
cross the VIR boundary. The example's `selector.mjs` handles string
normalization and preserves the selected objects. The example displays
the selected source as literal text or invokes its own callback.

The publisher uses `writeBlueprintRuntimeModules` for the existing VBP host
modules and upstream `ResourceSet.forSite` for the matching VIR assets. Lake
declares the HTML/MJS example files and shared JSON cases as executable inputs.
The native publisher checks the expected selections; Chromium compares those
results with VIR execution and explicit expected fixtures, tests normalization,
callback identity/error recovery and disposal, and exercises the live controls
and manifest upload. Only the example ships this adapter.
