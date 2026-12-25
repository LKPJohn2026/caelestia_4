#!/usr/bin/env bash
# caelestia4: tests for the choice of wallpapers: the pure functions in modules/caelestia/adapters/wallpaperlib.js
# (node) and how the shell uses them (static). Offline; no real time and no real chance in it.
# Without node it's skipped with a note (CI=true: a failure). Usage: tools/tests/wallpaper-library/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "wallpaper-library tests: OK"; exit 0
fi
node tools/tests/wallpaper-library/test.js
