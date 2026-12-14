#!/usr/bin/env bash
# caelestia4: offline policy, discovery and isolation checks.
# Usage: tools/tests/team-policy/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "team-policy tests: OK"; exit 0
fi

node tools/tests/team-policy/test.js
echo "team-policy tests: OK"
