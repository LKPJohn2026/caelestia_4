#!/usr/bin/env bash
# caelestia4: tests for services/ai/turn.js (one user turn of the AI chat: step and token caps, the estimate when a
# provider reports no usage, taint, stop, and whether a saved chat holds content from outside). Offline, nothing but
# node. Without node it's skipped with a note (CI=true: a failure, as with ci-lint's other tools).
# Usage: tools/tests/ai-turn/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "ai-turn tests: OK"; exit 0
fi

node tools/tests/ai-turn/test.js
echo "ai-turn tests: OK"
