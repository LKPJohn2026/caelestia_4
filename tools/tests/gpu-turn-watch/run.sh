#!/usr/bin/env bash
# Tests for scripts/caelestia4/gpu-turn-watch.py, which watches for heavy apps on the graphics card, and its systemd unit
# (dots/.config/systemd/user/caelestia4-gpu-turn.service). No card, game, Hyprland, Ollama or systemd is needed: checks.py
# says what stands in for them. Usage: tools/tests/gpu-turn-watch/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
exec python3 -I "$(dirname "${BASH_SOURCE[0]}")/checks.py"
