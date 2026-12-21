#!/usr/bin/env bash
# caelestia4: tests for session restore (dots/.config/hypr/hyprland/session.lua) with specialws.lua's app workspaces:
# run with a stand-in `hl` on a saved session in a made-up state folder. A window saved on an app workspace that isn't
# its own (Brave on special:music) is restored to a regular workspace, the apps' own stay on theirs, the scratchpad
# keeps whatever was saved there, and a workspace shown by an app's window rule during the restore is hidden again. Nothing is saved while the shell updates before a shutdown.
# Offline: lua only, never hyprctl. Without lua it's skipped with a note (CI=true: a failure).
# Usage: tools/tests/hypr-restore/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
lua=$(command -v lua5.4 || command -v lua || true)
if [[ -z $lua ]]; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: lua is not installed"; exit 1; fi
  echo "skip: lua is not installed"; echo "hypr-restore tests: OK"; exit 0
fi
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-hypr-restore.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/home/.config" "$T/state/caelestia4" "$T/run/caelestia4-power-off"
if env -i PATH="/usr/bin:/bin" HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/state" XDG_RUNTIME_DIR="$T/run" \
    "$lua" tools/tests/hypr-restore/restore.lua "$PWD/dots/.config/hypr"; then
  echo "hypr-restore tests: OK"
else echo "hypr-restore tests: FAILED"; exit 1; fi
