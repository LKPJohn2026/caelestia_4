#!/usr/bin/env bash
# caelestia4: tests for Phase 3's key binds and bar indicator (part H): the five binds in the repo's keybinds.lua as
# Nexus reads them (nexus-keybinds.py with its Lua dump, on a copy of dots/.config/hypr in a made-up home; the panic
# pair is one shortcut, so a remap moves both), the IPC and shortcut wiring of KeybindBridge.qml, and what the bar's
# privacy group shows (modules/caelestia/bar/components/agentStatus.js). Offline: node, python3 and lua, never
# hyprctl or the running shell. Without node or lua it's skipped with a note (CI=true: a failure). The shortcuts and
# the IPC target run for real in tools/tests/agent-binds-loop (QML).
# Usage: tools/tests/agent-binds/run.sh (from the repo root)
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

lua=$(command -v lua || command -v lua5.4 || true)
for need in node python3 "${lua:-lua}"; do
  if ! command -v "$need" >/dev/null; then
    if [[ "${CI:-}" == true ]]; then echo "FAIL: $need is not installed"; exit 1; fi
    echo "skip: $need is not installed"; echo "agent-binds tests: OK"; exit 0
  fi
done
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-agent-binds.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
# nexus-keybinds.py runs `lua`: the one found, by that name, first on PATH
mkdir -p "$T/bin" "$T/home/.config"
ln -s "$lua" "$T/bin/lua"
env -i PATH="$T/bin:$(dirname "$(command -v node)"):$(dirname "$(command -v python3)"):/usr/bin:/bin" \
  HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" LANG=C.UTF-8 AGENT_BINDS_TMP="$T" \
  node tools/tests/agent-binds/test.js
echo "agent-binds tests: OK"
