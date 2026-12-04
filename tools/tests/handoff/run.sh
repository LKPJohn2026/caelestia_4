#!/usr/bin/env bash
# caelestia4: tests for services/ai/handoff.js (notification, crash and clipboard text into a fenced, capped pre-fill),
# the hand-off taint reasons in services/ai/turn.js and the "system" tier of the programs that drive the keyboard or
# mouse in services/ai/safety.js. Offline, nothing but node. Without node it's skipped with a note (CI=true: a
# failure, as with ci-lint's other tools).
# Usage: tools/tests/handoff/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "handoff tests: OK"; exit 0
fi

node tools/tests/handoff/test.js
echo "handoff tests: OK"
