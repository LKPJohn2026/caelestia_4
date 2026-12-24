#!/usr/bin/env bash
# caelestia4: tests for the Hyprland config's layout (dots/.config/hypr): hyprland.lua run with a stand-in `hl` on a
# copy in a made-up home, for the load order (variables first, the custom/ files after the defaults, Nexus's shell
# overrides last), settings that moved coming from their new file, no file loaded twice, and the custom/ files made
# at login (custom/gaming.lua too) without touching one that exists, and the shell keys the preset bar and its dynamic
# island rely on (Super+M, Ctrl+Alt+Delete, Super+J). Offline: lua only, never hyprctl. Without lua
# it's skipped with a note (CI=true: a failure). Usage: tools/tests/hypr-config/run.sh (from the repo root)
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
lua=$(command -v lua5.4 || command -v lua || true)
if [[ -z $lua ]]; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: lua is not installed"; exit 1; fi
  echo "skip: lua is not installed"; echo "hypr-config tests: OK"; exit 0
fi
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-hypr-config.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/home/.config"
cp -R dots/.config/hypr "$T/home/.config/hypr"
mkdir -p "$T/home/.config/quickshell/ii"
cp -R dots/.config/quickshell/ii/translations "$T/home/.config/quickshell/ii/"
if (cd "$T" && env -i PATH="/usr/bin:/bin" HOME="$T/home" "$lua" "$OLDPWD/tools/tests/hypr-config/load.lua" "$T/home/.config/hypr"); then
  echo "hypr-config tests: OK"
else echo "hypr-config tests: FAILED"; exit 1; fi
