#!/usr/bin/env bash
# caelestia4: tests for the layout of one workspace (dots/.config/hypr/hyprland/layouts.lua, Super+Y): run with a
# stand-in `hl` on a made-up home. What a press changes, writes and says, what a reload brings back, a state file with
# nonsense in it, the messages each layout takes for the width keys, and that keybinds.lua uses all of it, with
# fullscreen that ends when another window gets the focus, also for the pinch and for programs (input.lua). The notice is
# shown by a stub. Offline, never hyprctl.
# Without lua it's skipped with a note (CI=true: a failure). Usage: tools/tests/hypr-layouts/run.sh (from the repo root)
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
lua=$(command -v lua5.4 || command -v lua || true)
if [[ -z $lua ]]; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: lua is not installed"; exit 1; fi
  echo "skip: lua is not installed"; echo "hypr-layouts tests: OK"; exit 0
fi
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-hypr-layouts.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/home" "$T/bin"
fail=0
env -i PATH="$PATH" HOME="$T/home" "$lua" tools/tests/hypr-layouts/layouts.lua dots/.config/hypr || fail=1

printf '#!/bin/sh\nprintf "%%s|" "$@"\n' >"$T/bin/notify-send"
chmod +x "$T/bin/notify-send"
notice() { env -i PATH="$T/bin:$PATH" HOME="$T/home" LANG=C.UTF-8 dots/.config/quickshell/ii/scripts/caelestia4/hypr-notice.sh "$1"; }
for on in scrolling:on tiled:off; do
  if [[ $(notice "layout-${on%:*}") == "-a|Hyprland|-e|--|Scrolling layout is ${on#*:} for this workspace|"* ]]; then
    echo "ok: the notice that it is ${on#*:}, shown for a moment only"
  else echo "FAIL: the notice that it is ${on#*:}"; fail=1; fi
done
if ((fail)); then echo "hypr-layouts tests: FAILED"; exit 1; fi
echo "hypr-layouts tests: OK"
