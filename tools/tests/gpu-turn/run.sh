#!/usr/bin/env bash
# Tests for scripts/caelestia4/gpu-turn.py and its launcher, dots-extra/gpu-turn/gpu-turn: one heavy app at a time on the
# graphics card. checks.py says what is checked. Everything is a stand-in in a temporary folder (HOME, XDG_RUNTIME_DIR,
# notify-send, lms, Ollama's port, the watcher), so it needs no graphics card, game, model or desktop.
# Usage: tools/tests/gpu-turn/run.sh [WORD]     only the checks with WORD in their name
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh): it kills what it started, and
# Ollama's port is the real one
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
exec python3 -I "$(dirname "${BASH_SOURCE[0]}")/checks.py" "$@"
