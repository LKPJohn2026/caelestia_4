#!/usr/bin/env bash
# caelestia4: tests for modules/caelestia/shot/shot.js: undo and redo of what is drawn on a screenshot, the geometry of
# the drawings, that "hide" covers all it should, and where the toolbar goes. Offline, nothing is drawn
# (tools/tests/shot-export does that).
# Without node it's skipped with a note (CI=true: a failure). Usage: tools/tests/shot-edit/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "shot-edit tests: OK"; exit 0
fi
node tools/tests/shot-edit/test.js
echo "shot-edit tests: OK"
