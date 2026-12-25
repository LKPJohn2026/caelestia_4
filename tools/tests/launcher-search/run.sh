#!/usr/bin/env bash
# caelestia4: the launcher's mixed list without a shell: launcher/services/unified.js in node (which name matches a typed
# text, what counts as a sum or a conversion, the order of the kinds), and scripts/caelestia4/launcher-files.py, which
# finds the files, over pipes on a made-up tree in a temporary folder. Offline. The list itself runs for real in
# tools/tests/launcher-list. Without node its part is skipped with a note (CI=true: a failure).
# Usage: tools/tests/launcher-search/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if command -v node >/dev/null; then node tools/tests/launcher-search/test.js
elif [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1
else echo "skip: node is not installed"; fi
python3 -I tools/tests/launcher-search/files_test.py
echo "launcher-search tests: OK"
