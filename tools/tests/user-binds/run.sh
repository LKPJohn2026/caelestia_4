#!/usr/bin/env bash
# caelestia4: a shortcut in custom/keybinds.lua takes the place of the default on the same keys (hyprland/userbinds.lua).
# For each case a user's file and Nexus's changes are put in a copy of the Hyprland config, which is then loaded twice: by
# hyprland.lua with a stand-in for Hyprland (hypr.lua) that keeps the binds as Hyprland does, and by Nexus's list
# (nexus-keybinds.py). What runs on the keys must be what the case says, and what Nexus lists must be what runs (test.py).
# Offline: python3 and lua. Usage: tools/tests/user-binds/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
for tool in python3 lua; do
  command -v "$tool" >/dev/null && continue
  if [[ ${CI:-} == true ]]; then echo "FAIL: $tool is not installed"; exit 1; fi
  echo "skip: $tool is not installed"; echo "user-binds tests: OK"; exit 0
done
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-user-binds.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
python3 -I tools/tests/user-binds/test.py "$T"
