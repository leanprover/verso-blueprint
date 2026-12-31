#!/usr/bin/env bash

set -euo pipefail

package_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$package_root"

VBP_RUN_PDF_TESTS=0 ./scripts/lean-low-priority lake test
if [ "${VBP_RUN_PDF_TESTS:-0}" = "1" ]; then
  ./scripts/lean-low-priority lake lean tests/VersoBlueprintTests/BlueprintTexMacros.lean
fi
./scripts/lean-low-priority lake lean tests/verification/AssemblyAxiomAudit.lean
./scripts/lean-low-priority lake lean tests/verification/AxiomPolicyTests.lean
./scripts/lean-low-priority lake lean tests/verification/LeafValidationAxiomAudit.lean
./scripts/lean-low-priority lake build vbp
./scripts/lean-low-priority lake lean tests/integration/check_lake_library_ownership.lean
python3 tests/integration/check_source_schema.py
python3 tests/integration/check_metadata_commands.py
python3 tests/integration/check_native_reattachment.py
python3 tests/integration/check_split_package_policy.py
python3 tests/integration/check_frontier_site.py
if command -v node >/dev/null; then
  node tests/integration/check_graph_contract.mjs
  node tests/integration/check_realization_display_contract.mjs
else
  echo "Skipping the graph and realization display contract checks because Node.js is unavailable"
fi
python3 tests/integration/check_lean_run_external_markup.py
python3 tests/integration/check_embedded_asset_cache.py
python3 tests/integration/check_vbp_failure_protocol.py
python3 tests/integration/check_default_site.py
