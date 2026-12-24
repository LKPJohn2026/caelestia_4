#!/usr/bin/env bash
# caelestia4: tests for dots/.config/hypr/hyprland/gaming.lua: the "game" tag rules against real game and app window
# classes and titles (rules.py), and the pointer hook for hyprwm/Hyprland#5992 run with a stand-in `hl` (hook.lua):
# where it moves the cursor, that it waits warp_delay, and that it does nothing for other windows, with warp_pointer
# off or while the screen is locked. Offline: lua and python3, never hyprctl. Without lua it's skipped with a note
# (CI=true: a failure). Usage: tools/tests/hypr-gaming/run.sh (from the repo root)
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
here=tools/tests/hypr-gaming
f=dots/.config/hypr/hyprland/gaming.lua
lua=$(command -v lua5.4 || command -v lua || true)
if [[ -z $lua ]]; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: lua is not installed"; exit 1; fi
  echo "skip: lua is not installed"; echo "hypr-gaming tests: OK"; exit 0
fi
fails=0
python3 -I "$here/rules.py" "$f" || fails=1
"$lua" "$here/hook.lua" "$f" || fails=1
((fails == 0)) || { echo "hypr-gaming tests: FAILED"; exit 1; }
echo "hypr-gaming tests: OK"
