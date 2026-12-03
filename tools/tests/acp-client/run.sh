#!/usr/bin/env bash
# caelestia4: tests for the sidebar's side of the agent backend: services/acp/present.js (the agent's argv and the
# relay's around it, which agent the AI policy allows, the text of each message, the private files) and static checks
# of AcpClient.qml, AcpPermissionBox.qml and the hooks in AiChat.qml and AiMessage.qml. Offline, nothing but node and
# sh. Without node it's skipped with a note (CI=true: a failure, as with ci-lint's other tools).
# Usage: tools/tests/acp-client/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "acp-client tests: OK"; exit 0
fi

node tools/tests/acp-client/test.js
echo "acp-client tests: OK"
