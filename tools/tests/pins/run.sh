#!/usr/bin/env bash
# caelestia4: tests for modules/caelestia/shot/pins.js: where pinned pictures are, how large and how pale, and what is
# read back from the state file. Offline, nothing is drawn (tools/tests/pins-ui does that).
# Without node it's skipped with a note (CI=true: a failure). Usage: tools/tests/pins/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "pins tests: OK"; exit 0
fi
node tools/tests/pins/test.js
echo "pins tests: OK"
