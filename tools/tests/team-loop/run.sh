#!/usr/bin/env bash
# caelestia4: two fresh shells share an empty HOME. Keep Qt caches and
# Quickshell's own logs elsewhere so even a hidden room file fails the test.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.."
for tool in qs dbus-run-session timeout; do
    command -v "$tool" >/dev/null || { echo "team-loop: missing $tool"; exit 2; }
done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -m 700 "$tmp"/{home,run,cache,config,data,state,shell}
mkdir -p "$tmp/bin" || exit 2
for name in systemctl systemd-run notify-send ydotool voxtype; do
  printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/$name" && chmod 700 "$tmp/bin/$name" || exit 2
done
cp -R "$here/stubs/." "$tmp/shell/"
cp "$here/shell.qml" "$tmp/shell/"
mkdir "$tmp/shell/services"
cp -R dots/.config/quickshell/ii/services/team "$tmp/shell/services/"
mkdir -p "$tmp/shell/scripts/caelestia4"
cp "$here/helper.py" "$tmp/shell/scripts/caelestia4/team-workers.py"
cp dots/.config/quickshell/ii/scripts/caelestia4/agent-panic.py "$tmp/shell/scripts/caelestia4/"
# Hold only the pulse for the stalled-shell case. The driver resumes with a click.
sed -i '/^    id: root$/a\    property bool frozen: false
s/onTriggered: root.advance()/onTriggered: if (!root.frozen) root.advance()/' "$tmp/shell/services/team/TeamController.qml"
for phase in exercise reload; do
    status=0
    env -i PATH="$tmp/bin:$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" \
        XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" \
        XDG_CACHE_HOME="$tmp/cache" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 \
        TEAM_PHASE="$phase" dbus-run-session -- timeout 55 qs -p "$tmp/shell" --no-color >"$tmp/out" 2>&1 || status=$?
    if [[ $status != 0 ]] || ! grep -q 'TEAM DONE fails=0$' "$tmp/out" || grep -q 'FAIL ' "$tmp/out"; then
        cat "$tmp/out"
        echo "FAIL $phase (exit $status)"
        exit 1
    fi
    grep -E 'PASS |TEAM DONE' "$tmp/out" | sed 's/^.*qml: //'
    if [[ -n $(find "$tmp/home" -mindepth 1 -print -quit) ]]; then
        echo "FAIL $phase wrote to HOME"
        find "$tmp/home" -mindepth 1
        exit 1
    fi
done
echo "PASS empty HOME"
echo "SMOKE OK"
echo "team-loop tests: OK"
