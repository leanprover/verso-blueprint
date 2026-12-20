# UPC-0042 Native json-safe-v1 Decoding

Status: resolved
Kind: upstream-api
Priority: medium
Origin: upstream-lean-vir
Last reviewed: 2026-12-20
Owner: none
Issue: none linked
PR: [lean-vir#353](https://github.com/leanprover/lean-vir/pull/353)
Upstream timing: available in v4.37.1
Removal target: the `Informal.PreviewBody.Read` namespace and handwritten `readChunk` in `src/VersoBlueprint/PreviewBody.lean`
Related cards: none

## Summary

Derive a native decoder from `Lean.Json` for VIR's `json-safe-v1`
representation, the inverse of the `ToJsonSafe` writer that
`Vir.Interface.JsonSafeWriter.generate` derives.

## Resolution

VIR #353 provides `Vir.Interface.JsonSafeReader.generate`. Blueprint derives
native readers beside the writers for prose chunks, declaration rows and
declaration chunks. The native prose path uses the generated reader. The
declaration tests check byte-for-byte re-encoding and semantic validation.

Graft and Slides still read cached declaration HTML. Removing it requires
replaying occurrence overrides with `PreviewManifest.renderFacetCode` and
checking that rendered hovers reuse published IDs, including in mixed groups.
This is a separate rendering change.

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
- `tests/VersoBlueprintTests/DeclSnippet.lean` (declaration round trips)
- `src/VersoBlueprint/PreviewBody.lean` (`encodeChunk`, `readChunk`)
- `src/VersoBlueprint/DeclSnippet.lean` (`encodeDeclChunk`, `readDeclChunk`)
