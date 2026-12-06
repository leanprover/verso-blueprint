# UPC-0031 Manual TeX Preamble Injection Hook and Clean TeX Output

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-verso
Last reviewed: 2026-12-06
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: `src/VersoBlueprint/TeX/Cleanup.lean` and the post-emit `patchFile` call in `src/VersoBlueprint/PreviewManifest.lean`
Related cards: UPC-0002, UPC-0007

## Summary

Provide a structured TeX preamble-injection hook in `Verso.Genre.Manual.emitTeX` (beyond flat `usePackages` strings), avoid emitting stray line-leading `$$` display-math fences and padded blank lines inside `LeanVerbatim`/`FileVerbatim` environments, and make diagnostic decoration macros (`\errorDecorate`, `\warningDecorate`, `\infoDecorate`) configurable without post-hoc string rewriting of `main.tex`.

## Impact

Blueprint currently post-processes `tex/main.tex` on disk after `Verso.Genre.Manual.emitTeX` finishes (`~190 LOC` in `src/VersoBlueprint/TeX/Cleanup.lean`). That string patcher must locate `\n\begin{document}` and `\n\title{` boundaries to splice project `tex_prelude` definitions and `\IfPackageLoadedTF` math-package guards, strip leading `$$` lines outside four hardcoded verbatim environments, trim blank edge lines in verbatim blocks, and exact-string-replace Verso's `\coloredwave` diagnostic macros. Any template tweak in Verso's TeX emitter silently breaks or disables those rewrites.

## Roadmap Decision

Track upstream in `verso`. Keep `TeX/Cleanup.lean` until `Verso.Genre.Manual.emitTeX` exposes structured preamble insertion and clean TeX output options.

## Reproduction Status

Confirmed directly in `src/VersoBlueprint/TeX/Cleanup.lean` (L1–168) and exercised by `tests/VersoBlueprintTests/BlueprintTeXCleanup.lean` and the LuaLaTeX PDF regressions in `tests/VersoBlueprintTests/BlueprintTexMacros.lean`.

## Preliminary Analysis

- `Verso.Genre.Manual` extensions can only declare `usePackages : List String` and `preamble : List String` per visited extension node; there is no document-level TeX preamble hook for ordered project-wide macro chunks (which must still be emitted even on math-free pages or when macros come from `RenderModel`).
- `TeX/Cleanup.lean` also works around three Verso TeX output issues: line-leading `$$` artifacts, blank edge lines inside `LeanVerbatim`/`FileVerbatim`, and `\coloredwave` diagnostic macro definitions that fail or clutter PDF builds.
- Because patching operates on flat `main.tex` text, it had to explicitly guard against `\title{` appearing after `\begin{document}` and cannot distinguish literal prose/comments starting with `$$` outside four hardcoded verbatim environment names.

## Scope Boundary

- Owns `Verso.Genre.Manual.emitTeX` preamble-hook support and clean TeX emission (display-math fences, verbatim padding, diagnostic macro opt-out).
- Does not own HTML/KaTeX page-level preludes (`UPC-0007`) or HTML pipeline extension hooks (`UPC-0002`).

## Expected Behavior

- `Verso.Genre.Manual.emitTeX` (or `Config`) accepts ordered preamble chunks inserted cleanly in the LaTeX preamble before `\title{}` / `\begin{document}`.
- Verso's TeX output does not emit stray line-leading `$$` fences or extra blank lines at the edges of `LeanVerbatim`/`FileVerbatim`, and allows disabling or overriding `\coloredwave` diagnostic decorations cleanly.

## Evidence

- `src/VersoBlueprint/TeX/Cleanup.lean` (L1–168)
- `src/VersoBlueprint/PreviewManifest.lean` (L2788–2793)
- `tests/VersoBlueprintTests/BlueprintTeXCleanup.lean`

## Current Workaround

- `PreviewManifest.lean` calls `Informal.TeX.Cleanup.patchFile cfg.toConfig projectPreludeChunks` immediately after `emitTeX`.
- `TeX/Cleanup.lean` rewrites `tex/main.tex` in place via substring splitting and exact string replacement.
- Delete `src/VersoBlueprint/TeX/Cleanup.lean` and the post-emit `patchFile` call once Verso exposes structured TeX preamble hooks and clean TeX output.
