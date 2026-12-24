#!/usr/bin/env bash
# caelestia4: tests for the scales in Nexus > Display: only ones Hyprland takes at the screen's resolution (check.js).
# Offline: node on the page's text. Without node it's skipped with a note (CI=true: a failure).
# Usage: tools/tests/display-scale/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "display-scale tests: OK"; exit 0
fi
if node tools/tests/display-scale/check.js dots/.config/quickshell/ii/modules/caelestia/nexus/pages/DisplayPage.qml; then
  echo "display-scale tests: OK"
else echo "display-scale tests: FAILED"; exit 1; fi
