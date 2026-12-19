# UPC-0042 Native json-safe-v1 Decoding

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lean-vir
Last reviewed: 2026-12-19
Owner: none
Issue: none linked
PR: [lean-vir#353](https://github.com/leanprover/lean-vir/pull/353)
Upstream timing: next lean-vir pin bump
Removal target: the `Informal.PreviewBody.Read` namespace and `readChunk` in `src/VersoBlueprint/PreviewBody.lean`
Related cards: none

## Summary

Derive a native decoder from `Lean.Json` for VIR's `json-safe-v1`
representation, the inverse of the `ToJsonSafe` writer that
`Vir.Interface.JsonSafeWriter.generate` derives.

## Impact

Blueprint writes typed prose and declaration snippets with derived encoders.
The pinned browser decoder consumes `Js.Any`. Native grafts and Slides still
use a handwritten reader for prose and cached HTML for declarations. The
prose reader must track each constructor and field name the writer emits.

## Roadmap Decision

At a compatible VIR pin, generate native readers for `ManualBodyChunk` and
`ManualDeclChunk` with `Vir.Interface.JsonSafeReader.generate`. Replace
the handwritten prose decoder and retain the byte-for-byte round-trip test.
Validate decoded declarations with `validateManualChunk` before indexing them
with `Informal.DeclSnippet.Lookup.ofChunks`. Resolve canonical rows from the
manifest and render occurrence overrides with `PreviewManifest.renderFacetCode`.

Before dropping declaration fragments, confirm that regenerated hovers reuse
the published IDs and that inline panels still render in mixed groups. A
persisted hover contains raw HTML while a newly rendered hover can be a
structured tree with the same markup.

## Reproduction Status

The upstream reader at `1b31e236` passed a separate-process trial using only
published site data. The trial retained the inline fragment and hover table
and removed declaration fragments and occurrence overrides. Expanded and
compact nodes matched for a mixed group, an adopted docstring, an ordinary
statement and a missing declaration. Deck HTML and hover JSON matched the
control. The trial used the current writer and the upstream reader modules.

## Scope Boundary

- Owns native decoding of `json-safe-v1` values produced by the derived writer.
- Does not own the browser decoder, the chunk store layout or Blueprint's
  rendering of decoded blocks.

## Expected Behavior

- A derived native decoder reads every value the derived writer produced for
  the same type, including constructor payloads, `Option`, `Nat` and `Int`
  strings, pairs, `Name` and opaque structures with private constructors such
  as `InternalId`.
- Decoding failures name the field path.

## Evidence

- `tests/VersoBlueprintTests/BlueprintGraft.lean` (occurrence replay)
- `tests/VersoBlueprintTests/BlueprintPreviewBody.lean` (prose round trips)
- `src/VersoBlueprint/PreviewBody.lean` (`encodeChunk`, `Read`, `readChunk`)
- `.lake/packages/lean_vir/Vir/Compiler/Interface/JsonSafeDecoder.lean`

## Current Workaround

- `Informal.PreviewBody.Read` decodes `Manual` blocks and inlines by hand,
  failing on block extensions, which typed bodies never contain.
- Delete it and `readChunk`'s hand-written record reader once lean-vir derives
  the native decoder.
