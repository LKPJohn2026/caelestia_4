#!/usr/bin/env bash
# caelestia4: tests for services/acp/acp.js (ACP v1 as the sidebar speaks it to a coding agent: lines, routing, the
# session's turn, permission requests, modes with no bypass, taint, deny rules, the session index), on fixtures cut from
# a live probe of the Claude adapter. Offline, nothing but node. Without node it's skipped with a note (CI=true: a
# failure, as with ci-lint's other tools).
# Usage: tools/tests/acp/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "acp tests: OK"; exit 0
fi

node tools/tests/acp/test.js
echo "acp tests: OK"
