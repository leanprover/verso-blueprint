# Rosetta integration acceptance

This is maintainer tooling for the design in
[current integration guide](../../doc/design/ROSETTA_API.md).
The independent [`rosetta` package](https://github.com/ejgallego/rosetta)
imports Lean and Std, with no package dependencies. Its separate `verso/`
package supplies the Verso bridge. Both are experimental; the Blueprint core
does not import either library by default.

Build and run the deterministic checks from this worktree:

```sh
scripts/lean-low-priority lake build @rosetta/rosetta-spike
python3 tests/lsp/run_spike.py --output /tmp/rosetta-mock
```

Add explicitly selected language servers to exercise real projects:

```sh
python3 tests/lsp/run_spike.py --output /tmp/rosetta-real \
  --rust-command rust-analyzer \
  --rocq-command /path/to/opam-switch/bin/coq-lsp
```

The runner copies the entire standalone package unit into a content-addressed
output directory and runs its own `lake test` driver there. Protocol tests,
the mock peer, and real-server fixture projects are owned by the core package.
The servers never modify tracked fixtures. The runner records exact sources and their hash,
Lean toolchain, selected server versions, raw JSON results, and stderr. The
runner invokes Lake through `scripts/lean-low-priority`.
Python is needed only for this experiment and the mock server.

The mock checks run without either foreign server. They cover UTF-16, CRLF,
empty and cross-fragment ranges, generated source, multiple definition targets,
semantic-token validation, diagnostic replacement/staleness, unversioned data,
server-specific error codes, concurrent requests answered in reverse order,
unsupported server requests, chatty-server deadlines, cancellation, late
responses, server death, encoding rejection, and forced shutdown.

The lifecycle checks additionally cover blocked stdin, pre-cancellation,
zero deadlines, outbound/pending capacity, stderr retention, stale handles and
in-flight replies across edits and close/reopen, mismatched query URIs,
unbound document requests, malformed envelopes, oversized/partial frames,
concurrent/repeated close, SIGTERM-resistant servers, and descendants retaining
stdio after their leader exits. These process-group checks currently target
Unix; the recorded validation platform is Linux. See the
[lifecycle contract and limits](../../doc/design/archive/rosetta/PARLEY_LIFECYCLE_REVIEW.md).
They now match structured `ClientError` constructors, preserve server codes and
absent/null/nested error data, distinguish successful null results, and exercise
typed action-plus-cleanup failures. See the
[current API and migration guide](https://github.com/ejgallego/rosetta/blob/main/doc/API.md).

The real checks query both an authored-block position and a named-reference
probe in the same project scope. They retrieve available semantic tokens,
analyze an unsaved invalid fragment, map its diagnostics to authored source,
and clear the error by restoring the document. A detached Rust file provides a
separate project-membership experiment. Rust compiler checks are disabled to
isolate native language-server diagnostics. Rocq completion data is recorded
separately from diagnostics.

The protocol mode tests server interactions separately from the authored-document
workflow below. See its historical [results and limits](../../doc/design/archive/rosetta/VERSO_LSP_SPIKE.md).

## Compiled document and offline rendering experiment

`Rosetta` is a library in the independent `rosetta` Lake package; its aggregate
import is `import Rosetta`. `VersoRosetta` is a separate package/library whose aggregate import
registers the experimental Manual code block and role. The core imports only
Lean/Std; the bridge imports Verso and never VBP. VBP consumes the bridge as a
pinned Git dependency from `ejgallego/rosetta`, selecting `subDir = "verso"`.

Rosetta's own CI builds/tests its packages, checks import isolation, and builds
fresh pinned Git consumers. Those checks live in `tests/check_packages.py` in
the standalone repository. VBP's runner resolves the actual package directory
from its Lake manifest, records the pinned URL/revision and source snapshot,
and exercises its Blueprint-specific generator boundary.

VBP CI also runs `lake exe rosetta-docs plan` and checks that the five authored
requests survive collection unchanged inside the Blueprint node. This path
compiles both documents without starting a language server. The fixture imports
Rosetta's optional `RosettaProverProfiles` library for rust-analyzer
readiness/native diagnostics and coq-lsp document completion with
current-version push diagnostics. Project scaffolding remains fixture-owned.

The offline CLI test creates a downstream project with a Rosetta-enabled
generator and a synthetic saved bundle. It checks HTML and TeX, compares
Blueprint queries with the baseline, and verifies that invalid bundles fail
before the generator writes output:

```sh
python3 tests/lsp/check_vbp_replay.py
```

The real-server fixture separately compiles/collects the same requests from plain Verso and a
Blueprint node, analyzes once, and renders from the saved bundle:

```sh
scripts/lean-low-priority lake build @rosetta/Rosetta @verso-rosetta/VersoRosetta rosetta-docs
python3 tests/lsp/run_spike.py --output /tmp/rosetta-docs \
  --rust-command rust-analyzer \
  --rocq-command /path/to/opam-switch/bin/coq-lsp \
  --documents
```

It also validates snapshots, rejects changed request text and duplicate
identities, checks TeX content, runs `vbp check` on the saved Blueprint site, and
compares labels/work-queue/stats with an unenriched baseline. The core analyzer
uses unsaved overlays in explicitly registered project files; only the fixture
runner creates the temporary Rust/Rocq project scaffolding.

To check browser behavior and save desktop/mobile screenshots using the existing
browser-test environment:

```sh
uv run --project tests/browser --extra test python tests/lsp/check_docs_browser.py \
  /tmp/rosetta-docs/documents
```

The pages require no live language server. The browser check verifies exact
source text, hovers, local navigation, authored diagnostic lines, escaped hover
markup, mobile overflow, unique IDs for repeated inclusions, cross-page links,
and hover-table loading on nested pages. A separate `navigation` document reuses
the exact compiled requests on definition and reference pages and includes a
code request twice. No additional analysis is needed for repeated occurrences.

Bundles use revision 2; regenerate older output. Context provenance records
caller-supplied profile/server evidence without checking external project
freshness. Replay matches exact authored URIs as well as text and identity.
The [integration guide](../../doc/design/ROSETTA_API.md) describes current scope;
[historical reports](../../doc/design/archive/rosetta/README.md) preserve the experiments.

## Consumer-only acceptance with pinned provers

For a consumer-only run after Rosetta's own protocol suite has passed:

```sh
python3 tests/lsp/run_spike.py --output /tmp/blueprint-rosetta \
  --rust-command /path/to/pinned/rust-analyzer \
  --rocq-command /path/to/pinned/coq-lsp --documents-only
uv run --project tests/browser --extra test python tests/lsp/check_docs_browser.py \
  /tmp/blueprint-rosetta/documents
```

`--documents-only` verifies the server, Rust compiler/Cargo and Rocq executable
versions and SHA-256 hashes against Rosetta's `tests/real_provers/pins.json`,
records those identities, and skips the standalone protocol build. Compiler
tools default to siblings of the resolved server executables; use
`--rustc-command`, `--cargo-command` and `--rocq-prover-command` to select
other explicit locations. The shared verified tool environment controls `PATH`
and `RUSTC` throughout live analysis. The tested pair is rust-analyzer 1.89.0
and coq-lsp 0.2.4 with Rocq 9.1.0. The compiled five-request plan is analyzed
once across three contexts and replayed into plain Verso, Blueprint and
repeated multi-page occurrences. Rust uses native diagnostics with cargo check
disabled. `coq-lsp` provides hover/definition data and diagnostics but no
semantic-token highlighting; its processing-complete status does not mean an
erroneous document is valid.

This repository is a library, so root `vbp discover` has no production
generator. The acceptance runner builds through `lake exe rosetta-docs render`
and audits those saved artifacts using `vbp check` and `vbp query`. It compares
Blueprint labels, work queue and statistics against an unenriched baseline. The
browser check covers Rust and Rocq hovers, escaped markup, authored diagnostic
locations, source preservation, repeated IDs, nested-page hover assets,
cross-page links and desktop/mobile layout without starting a language server.
