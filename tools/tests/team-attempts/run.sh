#!/usr/bin/env bash
# caelestia4: tests for services/team/attempts.js (which decision belongs to which review attempt, when a click on
# one still counts, and what is known about an attempt's result). Offline, nothing but node. Without node it's
# skipped with a note (CI=true: a failure, as with ci-lint's other tools).
# Usage: tools/tests/team-attempts/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "team-attempts tests: OK"; exit 0
fi

node tools/tests/team-attempts/test.js
echo "team-attempts tests: OK"
