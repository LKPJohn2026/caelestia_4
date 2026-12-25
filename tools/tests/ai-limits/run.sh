#!/usr/bin/env bash
# caelestia4: the AI limits in the bar, without the real programs, a sign-in or a network.
#   test.py: scripts/caelestia4/ai-limits.py against stand-ins for claude and codex: what it runs, what it makes of their
#            answers (also broken, huge, hostile and missing ones), that it never passes on anything else of them, and
#            that nothing it started stays behind
#   test.js: the rules (modules/caelestia/adapters/ailimits.js) on a made-up clock
# Usage: tools/tests/ai-limits/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
python3 -I tools/tests/ai-limits/test.py
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"
else
  node tools/tests/ai-limits/test.js
fi
echo "ai-limits tests: OK"
