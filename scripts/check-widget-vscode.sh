#!/usr/bin/env bash

set -euo pipefail

package_root="$(cd "$(dirname "$0")/.." && pwd -P)"

exec node "$package_root/tests/integration/check_widget_vscode.mjs" "$@"
