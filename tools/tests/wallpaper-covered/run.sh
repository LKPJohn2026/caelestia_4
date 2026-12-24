#!/usr/bin/env bash
# caelestia4: tests for the video wallpaper's "windows cover the screen" auto-pause: the pure geometry in
# modules/caelestia/adapters/coverage.js (node) and how Hypr.qml uses it (static). Offline, never hyprctl.
# Without node it's skipped with a note (CI=true: a failure). Usage: tools/tests/wallpaper-covered/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "wallpaper-covered tests: OK"; exit 0
fi
node tools/tests/wallpaper-covered/test.js
