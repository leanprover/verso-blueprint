# UPC-0030 Composable `InlineLean` Block Elaboration and Highlight Serialization

Status: open
Kind: upstream-api
Priority: high
Origin: upstream-verso
Last reviewed: 2026-12-06
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: forked `InlineLean` elaboration, highlighting, message capture, and `highlightDeduplicationTable` quoting loop in `src/VersoBlueprint/Lean.lean`
Related cards: UPC-0024

## Summary

Expose a composable `InlineLean` command-block elaboration and highlighting helper in `Verso.Genre.Manual.InlineLean` returning structured elaboration results (`Highlighted`, before/after `Environment`, parsed commands, messages, and info trees), together with a public `quoteHighlightViaSerialization` helper for Verso's `highlightDeduplicationTable` protocol.

## Impact

Blueprint needs to elaborate literate Lean code blocks while also inspecting newly defined declarations, checking `sorry` usage, and recording `SourceData` associations. Because `Verso.Genre.Manual.InlineLean` only exposes the final `CodeBlockExpander`, Blueprint forks ~340 LOC of Verso's internal command-elaboration loop, stream capture, highlighting, message reporting, and highlight deduplication protocol in `src/VersoBlueprint/Lean.lean`. That fork drifts on every Lean/Verso toolchain update (async elaboration, `pp.tagAppFns`, `InfoTree` propagation) and currently has to skip analysis in the LSP server (`shouldAnalyze := !inServer`).

## Roadmap Decision

Track upstream in `verso`. Keep the local `Lean.lean` block expander until `Verso.Genre.Manual.InlineLean` exposes composable block elaboration and highlight quoting.

## Reproduction Status

Confirmed directly in `src/VersoBlueprint/Lean.lean` (L62–405), which mirrors `Verso.Genre.Manual.InlineLean`'s `Command.State` loop, `Parser.parseCommand`, `IO.FS.withIsolatedStreams`, `highlightIncludingUnparsed`, `saveOutputs`, `reportMessages`, and `highlightDeduplicationTable` quoting.

## Preliminary Analysis

- Blueprint's literate Lean code blocks differ from plain `VersoManual.InlineLean` blocks only in what they extract *from* the elaborated commands (defined declarations, statement/proof `sorry` attribution, and Blueprint node associations) and the enclosing Blueprint block wrapper.
- Every other step — setting up `Command.State`, parsing commands, capturing stdout/stderr, running `SubVerso.Highlighting.highlightIncludingUnparsed`, reporting messages, and serializing into `highlightDeduplicationTable` — is identical to `Verso.Genre.Manual.InlineLean`.
- Having access to the elaborated `Environment` and command `Syntax`/`InfoTree`s from a shared upstream helper would also let Blueprint replace its brittle raw-syntax `splitRefsByAssignPos` (`:=` splitting) with elaborated declaration inspection.

## Scope Boundary

- Owns composable `InlineLean` block elaboration/highlighting and public highlight-dedup quoting in `Verso.Genre.Manual.InlineLean`.
- Does not own mapping `VersoCodeBlock` positions back to original `.lean` source lines (`UPC-0024`).

## Expected Behavior

- `Verso.Genre.Manual.InlineLean` provides a public `DocElabM` helper that elaborates a Lean code block and returns the highlighted code, parsed command syntax, before/after environments, captured messages/outputs, and info trees.
- `Verso.Genre.Manual.InlineLean` exports a public `quoteHighlightViaSerialization` (or equivalent) helper so downstream expanders do not reimplement `highlightDeduplicationTable` internals.

## Evidence

- `src/VersoBlueprint/Lean.lean` (L62–405)

## Current Workaround

- `src/VersoBlueprint/Lean.lean` maintains a ~340 LOC fork of `VersoManual.InlineLean`'s elaboration, highlighting, message handling, and deduplication-table quoting logic.
- Delete the forked command-elaboration, highlighting, and `highlightDeduplicationTable` code in `src/VersoBlueprint/Lean.lean` once upstream `Verso.Genre.Manual.InlineLean` exposes composable block elaboration.
