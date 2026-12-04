#!/usr/bin/env bash
# caelestia4: tests for the assistant's Phase 3 options: Config.qml's defaults (computer use, the usage meter,
# hand-offs, dictation), their Nexus rows (registry/RegPanelsB.qml, pages/panels/AssistantPanel.qml), every reader's
# fallback, and that every string has its Vietnamese text (tools/i18n-missing.py --strict). Reads files only.
# Without node it's skipped with a note (CI=true: a failure, as with ci-lint's other tools).
# Usage: tools/tests/assistant-options/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "assistant-options tests: OK"; exit 0
fi

node tools/tests/assistant-options/test.js

# Every string of the shell and of Nexus has its Vietnamese text (vi_VN.json and caelestia-vi_VN.po)
if ! out=$(python3 -I tools/i18n-missing.py --strict 2>&1); then
  printf '%s\n' "$out"
  echo "FAIL: strings without Vietnamese (tools/i18n-missing.py --strict)"
  exit 1
fi
echo "ok: every string has its Vietnamese text"
echo "assistant-options tests: OK"
