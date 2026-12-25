#!/usr/bin/env bash
# caelestia4: tests for dots/.config/hypr/hyprland/gaming.lua: the "game" tag rules against real game and app window
# classes and titles (rules.py), and the pointer hook for hyprwm/Hyprland#5992 run with a stand-in `hl` (hook.lua):
# where it moves the cursor, that it waits warp_delay, and that it does nothing for other windows, with warp_pointer
# off or while the screen is locked; which windows it tags as native Steam games, against a made-up /proc (hook.lua);
# and which windows the shell mutes in the background (games.js). Offline: lua, python3 and node, never hyprctl. Without
# lua or node that part is skipped with a note (CI=true: a failure). Usage: tools/tests/hypr-gaming/run.sh (from the repo root)
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
here=tools/tests/hypr-gaming
f=dots/.config/hypr/hyprland/gaming.lua
fails=0
if command -v node >/dev/null; then
  node "$here/games.js" || fails=1
elif [[ "${CI:-}" == true ]]; then
  echo "FAIL: node is not installed"; fails=1
else
  echo "skip: node is not installed"
fi
lua=$(command -v lua5.4 || command -v lua || true)
if [[ -z $lua ]]; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: lua is not installed"; exit 1; fi
  echo "skip: lua is not installed"
else
  python3 -I "$here/rules.py" "$f" || fails=1
  "$lua" "$here/hook.lua" "$f" || fails=1
fi
((fails == 0)) || { echo "hypr-gaming tests: FAILED"; exit 1; }
echo "hypr-gaming tests: OK"
