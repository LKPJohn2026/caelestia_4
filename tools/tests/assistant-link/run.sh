#!/usr/bin/env bash
# caelestia4: tests for services/ai/link.js (which message is the final answer to which question, and when such a
# link stops holding) and services/team/plan.js (the review brief and the preview it is bound to). Offline, nothing but node. Without node it's skipped with a note (CI=true: a failure, as with
# ci-lint's other tools).
# Usage: tools/tests/assistant-link/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "assistant-link tests: OK"; exit 0
fi

node tools/tests/assistant-link/test.js
node tools/tests/assistant-link/plan.test.js
node tools/tests/assistant-link/pair.test.js
echo "assistant-link tests: OK"
