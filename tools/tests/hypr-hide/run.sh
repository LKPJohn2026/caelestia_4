#!/usr/bin/env bash
# caelestia4: tests for dots/.config/hypr/hyprland/hidewindows.lua (Super+H): run with a stand-in `hl`, which windows
# go to special:hidden-<workspace> and back, pinned windows staying, other workspaces untouched, named workspaces and
# special ones. Offline: lua only, never hyprctl. Without lua it's skipped with a note (CI=true: a failure).
# Usage: tools/tests/hypr-hide/run.sh (from the repo root)
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
lua=$(command -v lua5.4 || command -v lua || true)
if [[ -z $lua ]]; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: lua is not installed"; exit 1; fi
  echo "skip: lua is not installed"; echo "hypr-hide tests: OK"; exit 0
fi
if "$lua" tools/tests/hypr-hide/hide.lua dots/.config/hypr/hyprland/hidewindows.lua; then
  echo "hypr-hide tests: OK"
else echo "hypr-hide tests: FAILED"; exit 1; fi
