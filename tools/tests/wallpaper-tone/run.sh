#!/usr/bin/env bash
# caelestia4: tests for text on the wallpaper (services/wallpaperTone.js): which part of the picture is under a widget,
# and which ink can be read there. In node, offline, nothing is drawn. The brightness maps themselves, and the service
# that keeps them, are tested in tools/tests/native-colour.
# Without node it's skipped with a note (CI=true: a failure). Usage: tools/tests/wallpaper-tone/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "wallpaper-tone tests: OK"; exit 0
fi
node tools/tests/wallpaper-tone/test.js
echo "wallpaper-tone tests: OK"
