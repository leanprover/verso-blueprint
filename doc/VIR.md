# VIR client support

`import VersoBlueprintVir` exposes VIR's resource values and export markers.
It does not acquire or initialize a browser runtime. Generated Blueprint sites
also publish a Lake-prepared Blueprint client program and its
matching runtime. Browser loading remains lazy: native previews do not start VIR.

The Lean integration consists of pure functions called from JavaScript.
It does not use VIR's experimental DOM, React or infoview APIs.
Use the package's pinned Lean toolchain; VIR source and runtime compatibility
must match. Lake acquires the exact precompiled runtime over HTTPS, requiring
`curl`. There is no local Wasm build or fallback runtime.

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

Applications own their published resources and call `dispose()` when finished.
The [VIR client guide](https://github.com/ejgallego/lean-vir/blob/1a7ce9a1110dcb79f175d9405fc102534d855c8f/docs/guides/EMBEDDED_RESOURCES.md)
describes the upstream API. This example is a repository fixture, not a document
generator or a replacement for `lake exe vbp build`.

## Manifest resolver

`VersoBlueprintRuntime.ManifestResolver` is a pure, document-independent resolver
for generated manifest entries, groups, declarations and source provenance. It
validates a manifest once into an immutable `PreparedManifest`, then answers
batches without rebuilding the index. Source metadata accepts a preview key,
a direct entry, or a render result carrying an entry/key. Direct entries take
precedence; fetching, load status, retries and browser object identity remain
host responsibilities.

`createPreviewData().resolveLabel` and `.resolveDeclaration` use this policy
through the site's shared VIR program. A data API prepares its manifest lazily,
once per cache revision, projecting only the lookup and group-join fields
(omitting graphs, assessments, rendered code, external-markup bodies, relations,
and sources). Queries request key-only results (`includeEntry: false`) and
reattach the original host entry and source-location objects without cloning
JSON payloads. Treat loaded manifests as immutable; use the existing
reset/setter methods to replace them.
Pending fetches and resolver preparation follow the current cache revision after
a reset, including warm-cache resets; obsolete completions cannot return a
previous manifest's entries or a spurious missing-label result.

Fetching, manifest and group decoding, and status/retry behavior remain
JavaScript for this slice. Raw manifest/cache loading and direct native
rendering (by preview key, explicit native block facet, or a node's published
default preview) do not start VIR. Non-direct label resolution, declaration
lookups, and source-metadata resolution require the matching generated-site
runtime served over HTTP. Direct Node file loading does not provide that browser
resource environment. The JSON campaign covers generated-data values, not
arbitrary cyclic objects or callbacks supplied by a JavaScript application.

Source-provenance policy also runs in Lean. It inspects only the requested input,
then may ask the host to fetch its manifest entry by key. An explicit optional
origin flag identifies the original direct/nested entry; the browser does not
repeat the classification policy. Lean normalizes source-document IDs and the
host fetches each distinct document once, preserving original reference and span
arrays. Direct entries without document IDs require no manifest fetch. This path
does not construct a full manifest index in VIR. Group/document loading remains
ordinary host-map access, not a second runtime or transport layer.

The fixture expectations, native reference campaign and real-browser consumer
and lifetime gates are:

```sh
lake build manifest-resolver-oracle
node tests/runtime_manifest_resolver_conformance.mjs .lake/build/bin/manifest-resolver-oracle
uv run --project tests/browser --extra test python -m pytest tests/browser/test_vir_manifest_resolver.py -q --browser chromium
```

The browser gate uses public VIR resources and runtime-owned opaque carriers;
it checks same-runtime recovery, immutable retained lookup, foreign/stale carrier
rejection and disposal, original object identity, source references, document
fetch retries, concurrent preparation and cache invalidation. There is no JavaScript selection fallback, private codec,
alternate loader or renderer.

## Generated-site external-markup selection

`createPreview().renderNode` uses the Lean selector when a native preview is
unavailable and the request supplies external-markup preferences. The generator
publishes the matching resources through `ResourceSet.forSite`; no test module
or example asset is needed by a production site. Builds prepare the program
through the resource library's `needs` declaration for
`+VersoBlueprintVir.Program:virResourcePack`.

`Commands/blueprint-vir-client.mjs` owns the single lazy program and its disposal.
Application bridges own argument encoding, result checks and JS object identity;
they use VIR's existing `program.call`, not a separate invocation framework.
The program is shared by concurrent calls and separate preview API instances on
the same site. It retains the program across bfcache
navigation and disposes it on non-retained `pagehide`, including when opening
is still pending. Asset-loading or execution failures return structured `label-resolution-failed`
or `external-markup-selection-failed` diagnostics from `renderNode`; there is
no JS policy fallback. Reload the page after repairing a failed asset load.

This changes resource publication and the external-fallback execution path,
not the native-preview path. Serve the complete generated output over HTTP.
It is an integration and deduplication change, not a performance claim.

## Runtime graph IDs

Creating a graph from runtime data uses the same program to call
`VersoBlueprint.HtmlId.encode : String → String`, which delegates to the existing
native `Informal.HtmlId.key`. The browser encodes the graph key once, then composes
its seven control IDs with browser-owned monotonic counters. No JSON encoding or
per-character/per-control VIR calls are needed for this export. Graphviz, DOT
options, DOM construction and layout remain in JavaScript.

The public graph APIs remain asynchronous. Pre-generated page graphs already
carry their native IDs and do not initialize VIR just to bind their controls.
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

For this VIR pin, production and the example invoke a supported `String → String`
export with ordinary JSON. Requests contain only normalized language/slot descriptors,
content-presence flags and renderer-availability flags. Results identify the
original attachment and preference by index. Raw source, provenance and
renderer functions never round-trip through Lean; JavaScript retains their
identity and uses VBP's existing host rendering helper.

String normalization remains in the JS adapter, using the existing browser
normalizers: ECMAScript trimming and Unicode lowercasing are not silently
replaced with Lean's string operations. There is no private object codec or
VBP-owned DOM binding. The source display is literal text, and the simple
callback is a callback example, not a Markdown/TeX renderer.

The publisher uses `writeBlueprintRuntimeModules` for the existing VBP host
modules and upstream `ResourceSet.forSite` for the matching VIR assets. Lake
declares the HTML/MJS example files and shared JSON cases as executable inputs.
The native publisher checks the expected selections; Chromium compares those
results with VIR execution and explicit expected fixtures, tests normalization,
callback identity/error recovery and disposal, and exercises the live controls
and manifest upload. Production render-node regressions cover the generated
shell, fallback precedence and diagnostics. The example uses the same adapter
and lazy program as generated pages; there is no duplicate JS selector.
