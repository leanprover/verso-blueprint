#!/usr/bin/env bash

set -euo pipefail

package_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$package_root"

./scripts/lean-low-priority lake test
./scripts/lean-low-priority lake lean tests/verification/N1cAxiomAudit.lean
./scripts/lean-low-priority lake build vbp
python3 tests/integration/check_source_schema.py
python3 tests/integration/check_native_reattachment.py
if command -v node >/dev/null; then
  node tests/integration/check_graph_contract.mjs
else
  echo "Skipping the browser graph contract check because Node.js is unavailable"
fi
python3 tests/integration/check_lean_run_external_markup.py
python3 tests/integration/check_embedded_asset_cache.py
python3 tests/integration/check_vbp_failure_protocol.py
