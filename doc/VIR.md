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

The Infoview owns its React root. Its widgets render as children and leave
root hydration to the editor. The widget host checks every import at program
creation with `requireHostBindings`. The page checks bindings on first
use because its React provider loads on demand. Rebuild the page and widget
programs and both JavaScript hosts together when updating VIR or Cast.

The [widget RPC](../src/VersoBlueprint/Widget.lean) announces content IDs
before sending payloads. When the editor requests a bundle, VIR's
`Bundle.runtimePayload` supplies the descriptor and Wasm, and
`Bundle.programMembers` returns the IR files in load order. Blueprint selects
the graph or preview program and encodes the files for transport.

A JavaScript callback can throw any value. Live page callbacks preserve that
value through the native promise chain. The widget boundary and preview
stores convert it to readable text only when reporting a failure.
The [page scope](../src/VersoBlueprintVir/PageUi/Dom.lean) passes its signal
to VIR's `DomM.onSettled` so neither callback can enter Lean after
disposal. A live panel still checks that the result matches its current
selection. [UPC-0046](roadmap/cards/UPC-0046-vir-promise-lifetime/README.md)
records the lifetime tests.

## Which loader belongs in the editor?

Blueprint opens its own graph and preview programs from RPC data. Its
Infoview host bundles one copy of the VIR SDK. It does not load VIR's own
widget. [VIR #403](https://github.com/leanprover/lean-vir/pull/403) lets
clients that already embed that widget import its `prepareRuntime` export.

Keep the standalone import while VIR’s own widget would otherwise be unused.
In a comparison against the #403 source, externalizing `prepareRuntime`
reduced the Blueprint bundle from 188,801 to 61,394 bytes but introduced
a 330,001-byte widget dependency. Even minifying that dependency separately
gave a combined 242,097 bytes. These are uncompressed JavaScript sizes.

Revisit the decision if Blueprint embeds VIR's widget or VIR provides a
shared loader module without the widget UI. Count the modules the editor
actually loads. Sharing the loader still leaves the host responsible for
program identity, cancellation and disposal.

## Calling Lean from JavaScript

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

## Token documentation

In the main inline preview or its child, focus a highlighted token and press
Enter to read its documentation. The first Escape closes the tooltip and
keeps focus on the token. Another Escape dismisses the active preview.

The highlighter for each of these portals uses `VersoCast.Highlighting.createMarkdownHover`
with the page's math component. Cast parses the active token's Markdown, keeps
a bounded cache of parsed blocks, and shows unsupported or oversized input
verbatim. Links in a tooltip display their label and stay out of the tab order.
Declaration bodies keep their own navigable links. Cast surfaces without a
portal, including the relation panel, keep plain text because block elements
require a separate container. Native code hovers use Verso's renderer.

The popup supplies one Cast stylesheet for the whole tree. Nested Manual
blocks and token documentation reuse it.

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
`validateManualChunk` before indexing declarations. The ordinary Lean JSON
instances describe a different representation. Browser programs
use VIR’s generated `json-safe-v1` decoders on the provider’s JSON values.

A typed excerpt can contain Manual paragraph groups and tables, including
references and formulas in cells. Cast already renders both containers.
Grafts and Slides reuse Manual's native renderers from the same registry
that admits them. The generator checks the container payload, complete nonempty
table rows and nested children before choosing this path. A margin note inside a
paragraph group keeps the whole excerpt in the rendered-fragment store.
Index and table targets belong to the page that defined them. Typed tables
retain Manual’s internal traversal ID for native rendering, but omit the
authored and assigned tags. Native fragments omit the table’s DOM ID even
when rendered with the page state.

[Declaration markup](./DESIGN_RATIONALE.md#shared-rendering-plan) is shared
between the static page and Cast. `DeclRow.render` owns the list item,
including missing names and render errors. `DeclSnippet.Renderer` lays out
the captured declaration.
Supply the destination's highlighting, hover state and Manual block rendering
at the call site. A second signature is present only for a distinct narrow
layout.

A page mount owns two Lean caches, one for declarations and one for typed
bodies. The inline, child, relation and graph surfaces share them.
The main and child inline panels each bind a Cast renderer to a separate
portal so opening the same declaration twice keeps each hover in its panel.
A pending request serves all readers of that chunk. Each cache keeps eight
decoded chunks in order of recent use. Failed reads can be retried on the
next demand. Disposing the mount aborts its requests and releases both caches.
A custom `fetchJson(url, signal)` provider may use the optional signal to stop
work early. The lifetime guard also covers providers that ignore it.

Relation chips use `Informal.RelatedPanel.Row`. The native writer and VIR
decoder derive the same private `json-safe-v1` format. A shared table is
decoded once per mount. A failed read discards the whole table, preserving
row positions for a retry. Each chip supplies its own current position when
it opens. A row carries an optional `Informal.StatusKeyEntry`. The heading,
legend and browser project its symbol, CSS class and tooltip from that same
value.

A summary link carries the same lookup key as an inline reference. Both use
the inline panel, including for a first focus on a link inside the trigger.
A reference in that panel can open a child. At this depth, hovering or
focusing another reference preserves the child so its links remain usable.
Only activating a button without a destination replaces the child. Escape
still returns to the original trigger in the parent. Hover, focus and
activation on one trigger share a pending or visible selection. Passive
entry and delayed hides preserve focus in either affected panel. During
an explicit activation the focused trigger has the same protection until
the response arrives. Clicking text focuses the panel so moving the pointer
does not interrupt reading or text selection. Escape or an outside press
dismisses it. Moving focus outside both panels allows both to close.

Code status badges and source chips already have local content. On entry
`PageUi.Template` clones the element in the adjacent `<template>` into one
shared panel. Document listeners also cover content inserted after mount.
Native buttons use click for pointer, keyboard and assistive activation.
ArrowDown enters the first link even from a linked trigger. During lazy
startup, moving focus to another control cancels pending activation.
Escape cancels queued focus, hover and activation without consuming the
host's Escape. Keyboard focus inside the panel takes precedence over hover.
Hydration runs math and registered callbacks without scanning for triggers.

## Resource ownership

Applications own their published resources and call `dispose()` when finished.
The [VIR client guide](https://github.com/leanprover/lean-vir/blob/v4.37.1/docs/guides/EMBEDDED_RESOURCES.md)
describes the upstream API. This example is a repository fixture, not a document
generator or a replacement for `lake exe vbp build`.

## Page context and lifetime

Each page context captures its base URL and fetch provider once. A slide deck
imports the same page module. Concurrent readers share the in-flight request
for each file, and a failed fetch or decode leaves that file available for
retry. Creating a context has no DOM effects. Separate contexts can read
independent sites, but exactly one owns the document UI. Page startup or an
explicit mount claims it before any asynchronous work. Dispose the old UI
before mounting another site. `startPageUi` installs the listeners that load
VIR on demand. Calling `mountPageUi` directly starts the mount immediately.
Named preview hydrators belong to the context
that registered them. They run again when that context reclaims the document.
Lean skips hydration for transient status messages and requests math rendering
only for content that needs it. Hydration runs each named callback synchronously.
If a callback throws, the remaining callbacks still run. Enable `bp-debug-preview`
to see the callback name and error. Hydration does not await returned promises.

`Commands/page-ui-vir.mjs` keeps the bootstrap listeners, mount promise and
controller with the document claim. Releasing it detaches the claim before
firing abort listeners. If a listener starts another site, its mount gets
fresh state. Disposal removes the bootstrap and Reveal listeners and makes
queued events inert, even if the page never loaded VIR.

Each Lean mount owns a `DomScope`. Its listeners, requests, graph bindings and
hide timers share the mount's abort signal. Each hover interaction keeps
one cancellable delay through VIR's `AbortSignal.delay?`. Entering the panel,
pinning it or replacing the delay cancels the previous timer. Content arriving
after the pointer leaves preserves the scheduled hide. A failed mount releases its partial
bindings before a retry. Disposal aborts callbacks first, then releases
resources in reverse order, even when a cleanup throws.

The mount builds each panel once and holds its title, body, status and
close button directly. A relation uses its inner preview title and body so
changing the selected row preserves the list. Both inline panels own a Cast
portal outside the scrolling body. The mount removes its panels and portals
on failure or disposal.

Treat the returned entries as immutable.
Publish the manifest, HTML cache and program resources from the same build.

### Popup dismissal

Open panels and Cast tooltips share VIR's document stack. A single Escape
dismisses the top interaction. In a nested declaration preview this can be
the token tooltip, then the child panel, then the main panel. The next Escape
is available to the host. A panel returns keyboard focus to its trigger if
focus was inside. Outside presses walk down the stack until a layer keeps
the event inside. A pinned graph preview stays open while graph controls are
in use. Closing a panel over another trigger leaves it closed until the
reader moves the pointer back or focuses the trigger.

A top-level preview can be cancelled during its first request. A preview
opened from inside another panel joins the stack when it becomes visible.
Closing the containing panel first cancels the pending selection. Updating
an open panel preserves its position under any nested tooltip.
`hidePreviewSurfaces()` closes every surface registered by this mount,
including panels waiting on data or temporarily detached during a slide change.
Other elements with the same CSS classes are left alone.

### Placement

An anchored preview follows a DOM element. The surface positions the panel
on opening and uses VIR's `UI.observeGeometry` to follow both the trigger and
the panel through resizing and scrolling. A bounded preview also observes
its container, which can resize independently. Switching triggers, docking the
preview, closing it or disposing the page stops the previous observation.
The placement calculation in `VersoBlueprintRuntime.PopupPlacement` keeps
the current side when it still fits.

The graph legend and options sit inside the toolbar. CSS positions them
below all rows of controls, so they follow a wrapping toolbar without a
resize listener.

### Graphs and slides

Graphviz can finish layout after a page is disposed or a newer render starts.
Before writing the SVG, the canvas and group preview check that the page and
render are still current. The preview also checks which group is open.
At Graphviz's `end` event the controller checks ownership again, applies
zoom and binds the nodes before marking the canvas with `data-bp-graph-render`.

Changing graph views replaces the SVG. The page mounts a Lean preview surface
on the persistent canvas. Its listeners handle both ordinary nodes and groups.
Hovering a group previews the subgraph. Clicking the group or pressing Enter or
Space opens that view. Escape dismisses the preview until the pointer leaves
and reenters the node. Replaced SVGs can no longer select a view.
Changing the mode or placement updates the surface and its controls together.

Rendering the same block again reuses its bindings until the page is disposed.
Disposal cancels pending renders, unmounts the content and removes the panels.
VIR's `AbortSignal.unlessAborted` checks retained panel commands before they
can enter Lean. Render the block with the new context to draw a fresh SVG and
bind the controls. Replace the block too when switching to different graph data.

Slide grafts and preview popups use the same link hydrator. A graft without
`siteBase` keeps relative links. A popup outside a graft uses the deck's sole
explicit base if there is one. With no base or conflicting bases it keeps
relative links. Changing the order of the grafts cannot change the destination.
Lean marks single-page Blueprint fragments with the same `siteLinkAttrs`
helper for slide headings, inline references and relation rows. The Slides
hydrator resolves these links. Popup headings follow the matching anchor.
With a base, their fragment URLs and matching popup headings lead to the
Blueprint in a separate browsing context. Removing the base restores the
original fragment on rehydration. Literal deck fragments stay local.

Awaiting `VersoBlueprint.slides.hydrate(root)` waits for graph initialization.
A failed mount rejects that promise. Startup and Reveal callbacks report
failures to the console because the event dispatcher does not await them.

## Preview lookup

Page links, typed prose and declaration docstrings share the generator's
reference resolver. The link destination and the selected preview can differ.
For instance a statement can link to its own heading and show its proof on
hover. A node without a preview keeps its link. Explicit reference text
is preserved. With no explicit text, prose uses the node title and a
declaration docstring uses the label in code style. A docstring that
mentions a node absent from the site keeps its text without a link.

Graph variants pass the selected key to the same Lean resolver that displays
the body. The title, tooltip and destination come from that entry, so even
identical SVG captions can open distinct previews. If only a proof has a
preview, the popup title links to that proof. The ordinary theorem link
still goes to its statement. When the entry cannot load, the title shows
the requested key.

Every inline preview trigger carries one `data-bp-preview-key`. Two links to
the same body share that key. Placement, dismissal and focus follow the
active element, so leaving an earlier link cannot close the later one.

Traversal captures declaration docstrings before the site selects previews.
Generation resolves references in each shared snippet, including member
docstrings, then names the chunk from the final bytes. Static declaration
panels, Cast, grafts and Slides render the stored references directly.
Post-render steps see the same finalized lookup in `prepared.state`.
Standalone widgets read the original capture and keep the text alone.

The preview key selects a body. A reference can preview a proof while
showing the statement title and linking to the statement. The heading
reuses the link destination and display label. Only a different public
spelling, such as a compound name with an escaped component, needs a
label override. A single status determines the symbol, class and accessible
description. Summary links can use the entry's own heading.

`ResolvedReference.render` derives the trigger attributes and selects the
same element for native HTML and Cast. A destination gives a link. A
preview with no destination gives a button. A missing target leaves the
authored text with no trigger.
Focus opens a preview. Activating its button moves focus to the panel
only if the reader is still on the same trigger when the body arrives.
Escape restores the control that opened it.

The generator orders preview and fragment rows by Lean string order and
rejects duplicate or blank keys. VIR searches these arrays directly, comparing
keys in the same order even for Unicode characters outside the basic
multilingual plane. It skips the node, group and source document catalogs.

Lean builds source chips and their panel templates
during generation. The page controller displays the template directly, so
opening a source chip needs no manifest or fragment request. Native consumers
can still follow an entry's `sources` through `PreviewManifest.File.sourceDocument?`.
The entry's `sourceLocation` stays available for navigation.

`TypedPopup` looks up a group's ordered keys in the loaded manifest, applies
sparse occurrence changes and requests the required chunks concurrently.
A rich inline member can request its own fragment. The group fails as a unit
if a required member is unavailable.

Each site shares one promise per file. A successful load keeps the original
array. A failed fetch or missing array rejects that attempt for all callers.
The next demand can retry. Lean chooses the panel message from the attempt
that served the request. An external markup preview without a rendered
fragment can leave an existing panel in place.

Run the private data transport checks and exercise the real page, including
declaration links and their nested previews, with the following commands.

```sh
node --test tests/preview_runtime_data.test.mjs
uv run --project tests/browser --extra test python -m pytest tests/browser/test_vir_client.py tests/browser/test_vir_popup_lifetime.py -q --browser chromium
```

## Program lifetime and external-markup selection

The external-markup example exercises the Lean selector through VIR. Generated
sites publish matching resources through `ResourceSet.forSite`. No test module
or example asset is needed by a production site. Builds prepare the program
through the resource library's `needs` declaration for
`+VersoBlueprintVir.Program:virResourcePack`.

`Commands/blueprint-vir-client.mjs` owns lazy startup and disposal of the
shared program. Concurrent requests share a single startup attempt. A failed
startup can retry. A page retained in the back/forward cache keeps its
program. On final `pagehide`, the client aborts the program signal, then
releases the React host and finally the program. This lets the page UI unmount
React roots and Cast portals while both are available. Program disposal is
terminal, including during startup. Serve the full generated output over HTTP.

## Graph runtime

Lean generates graph controls, legends and their associated HTML IDs in
`Commands/Graph/Render.lean`. Both the document and Slides call `renderGraphs`
in `Commands/graph.mjs` to bind those blocks. Each block keeps one live renderer.
Revisiting a slide can ask it to refresh without binding a second set of controls.
The page signal also covers startup while the document is still loading.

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
