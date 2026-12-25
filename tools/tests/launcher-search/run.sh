#!/usr/bin/env bash
# caelestia4: the launcher's mixed list without a shell: launcher/services/unified.js in node (which name matches a typed
# text, what counts as a sum or a conversion, the order of the kinds). Offline. The list itself runs for real in
# tools/tests/launcher-list. Without node it's skipped with a note (CI=true: a failure).
# Usage: tools/tests/launcher-search/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "launcher-search tests: OK"; exit 0
fi
node tools/tests/launcher-search/test.js
echo "launcher-search tests: OK"
