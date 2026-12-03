#!/usr/bin/env bash
# Tests for the assistant's pure tool code in services/ai: every *.test.js in this folder is run by node.
#   tools.test.js     tools.js: the tool definitions and the list each API format is sent, against a frozen copy of
#                     the tables Ai.qml used to hold
#   openai.test.js    openaiTools.js: streamed tool calls and the history sent back, with streams recorded from Ollama
#   strategy.test.js  OpenAiApiStrategy.qml's functions run with openaiTools.js on those streams
#   ollama.test.js    ollama.js and scripts/ai/show-installed-ollama-models.sh against stub curl and ollama commands
# Offline, nothing but node (and bash, jq for the listing script). Without node it's skipped with a note (CI=true: a failure, as with ci-lint's
# other tools).
# Usage: tools/tests/ai-tools/run.sh
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if ! command -v node >/dev/null; then
  if [[ ${CI:-} == true ]]; then
    echo "FAIL: node is not installed"
    echo "ai-tools tests: FAILED"
    exit 1
  fi
  echo "skip: node is not installed"
  echo "ai-tools tests: OK"
  exit 0
fi

shopt -s nullglob
tests=("$here"/*.test.js)
if [[ ${#tests[@]} -eq 0 ]]; then
  echo "FAIL: no *.test.js in $here"
  echo "ai-tools tests: FAILED"
  exit 1
fi
for t in "${tests[@]}"; do
  node "$t"
done
echo "ai-tools tests: OK"
