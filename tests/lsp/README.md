# Rosetta integration acceptance

Maintainer checks for the design in [ROSETTA_API.md](../../doc/design/ROSETTA_API.md).
The standalone [`rosetta` package](https://github.com/ejgallego/rosetta) owns
protocol, mock/real-prover, and Verso bridge tests in its own repository CI.
Core `VersoBlueprint` imports only the pure data/rendering layer
(`Rosetta.Document` and `VersoRosetta`); live language-server execution lives in
the optional `VersoBlueprintRosettaAnalysis` library
(`VersoBlueprint.Rosetta.Analysis`).

## Compiled document and offline replay checks

VBP CI runs `lake exe rosetta-docs plan` and `tests/lsp/check_vbp_replay.py`:

```sh
scripts/lean-low-priority lake exe rosetta-docs plan /tmp/rosetta-plan.json
python3 tests/lsp/check_vbp_replay.py
```

`check_vbp_replay.py` creates downstream projects using standard
`Informal.PreviewManifest.blueprintMainWithPreviewData` (including a custom
`srcDir = "manual"` project and a sibling path dependency) and synthetic Bundle
rev 3 fixtures. It checks HTML and TeX replay, Blueprint query invariance,
shared-cache cross-checkout relocation, graft HTML ID uniqueness, and rejection
of invalid bundles, stale sources, decoy hijacks, symlink escapes, and language
mismatches.

## Live Isabelle/HOL Blueprint check

The live Isabelle/HOL Blueprint example exercises
`Informal.RosettaAnalysis.analyzeIsabelleBlueprint` (sharing one
`isabelle vscode_server` session across `"isabelle"` code panels + fact
references and `"isabelle-terms"` term references) and replays the saved bundle
into HTML and TeX via native `blueprintMainWithPreviewData --rosetta-bundle`:

```sh
python3 tests/lsp/check_isabelle_blueprint.py \
  --isabelle /path/to/Isabelle2025-2/bin/isabelle \
  --output /tmp/isabelle-blueprint
```
