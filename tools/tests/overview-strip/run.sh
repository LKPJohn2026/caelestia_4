#!/usr/bin/env bash
# caelestia4: tests for the workspace overview with the scrolling layout: which part of a workspace a tile shows
# (modules/caelestia/overview/strip.js), and where OverviewWindow.qml then puts the windows (its own expressions, run in
# node): a strip whole and in its order, and every other workspace exactly as before. Offline, nothing is drawn.
# Without node it's skipped with a note (CI=true: a failure). Usage: tools/tests/overview-strip/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "overview-strip tests: OK"; exit 0
fi
node tools/tests/overview-strip/test.js
echo "overview-strip tests: OK"
