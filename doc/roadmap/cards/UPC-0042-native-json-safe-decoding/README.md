# UPC-0042 Native json-safe-v1 Decoding

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lean-vir
Last reviewed: 2026-12-15
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next lean-vir pin bump
Removal target: the `Informal.PreviewBody.Read` namespace and `readChunk` in `src/VersoBlueprint/PreviewBody.lean`
Related cards: none

## Summary

Derive a native decoder from `Lean.Json` for VIR's `json-safe-v1`
representation, the inverse of the `ToJsonSafe` writer that
`Vir.Interface.JsonSafeWriter.generate` derives.

## Impact

Blueprint writes typed prose bodies with a derived `json-safe-v1` encoder. The
browser decodes them with a derived VIR decoder. Grafts and Slides read the same
chunks natively, and lean-vir offers no native decoder: `JsonSafeDecoder`
decodes a `Js.Any` inside a VIR runtime only. Blueprint keeps a hand-written
reader for Verso's `Manual` blocks and inlines. It must track every constructor
and field name the writer emits.

## Roadmap Decision

Ask lean-vir for a native `FromJsonSafe` derivation, or for a native mode of
`JsonSafeDecoder.generate`, that accepts the same closed types as the writer.
Keep the local reader until then. Its round-trip test catches drift from the
writer.

## Reproduction Status

Covered by `tests/VersoBlueprintTests/BlueprintPreviewBody.lean`: every
generated chunk decodes with `readChunk` and re-encodes byte for byte.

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

- `src/VersoBlueprint/PreviewBody.lean` (`encodeChunk`, `Read`, `readChunk`)
- `.lake/packages/lean_vir/Vir/Compiler/Interface/JsonSafeDecoder.lean`

## Current Workaround

- `Informal.PreviewBody.Read` decodes `Manual` blocks and inlines by hand,
  failing on block extensions, which typed bodies never contain.
- Delete it and `readChunk`'s hand-written record reader once lean-vir derives
  the native decoder.
