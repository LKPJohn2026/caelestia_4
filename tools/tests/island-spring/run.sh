#!/usr/bin/env bash
# caelestia4: the dynamic island's spring (modules/end4pc/bar/spring.js) in node, with the numbers IslandMorph.qml uses:
# the same path at any refresh rate, how far opening passes the card, closing that never passes the pill, a turn half
# way that keeps the speed, and that it always comes to rest. Offline, no clock. (tools/tests/end4pc-load turns the real
# shape round.) Without node it's skipped with a note (CI=true: a failure). Usage: tools/tests/island-spring/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "island-spring tests: OK"; exit 0
fi
node tools/tests/island-spring/test.js
echo "island-spring tests: OK"
