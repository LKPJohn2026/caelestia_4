#!/usr/bin/env bash
# caelestia4: the Nexus settings search (nexus/navpane/SearchIndex.qml) finds settings by words in English, Vietnamese,
# Japanese, Korean and both Chinese scripts, and settings' values read the same in the rows and in the results
# (nexus/common/SettingFormat.qml). Offline, nothing but node. Without node it's skipped with a note (CI=true: a
# failure, as with ci-lint's other tools).
# Usage: tools/tests/nexus-search/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "nexus-search tests: OK"; exit 0
fi

node tools/tests/nexus-search/test.js
echo "nexus-search tests: OK"
