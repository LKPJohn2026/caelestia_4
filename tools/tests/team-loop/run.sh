#!/usr/bin/env bash
# caelestia4: two fresh shells share an empty HOME. Keep Qt caches and
# Quickshell's own logs elsewhere so even a hidden room file fails the test.
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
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
cp dots/.config/quickshell/ii/scripts/caelestia4/team-room.py "$tmp/shell/scripts/caelestia4/" # the real room log command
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
    # The room's log on disk: private, only under the state folder, and holding the posts, never an answer, the
    # question or the brief. The reload phase reads it and writes nothing
    rooms="$tmp/state/caelestia4/rooms"
    n=$(find "$rooms" -name '*.jsonl' | wc -l)
    if [[ $phase == exercise ]]; then first=$n; sum=$(cat "$rooms"/*.jsonl | sha256sum); fi
    if [[ $n -lt 1 || $n -ne $first || $(cat "$rooms"/*.jsonl | sha256sum) != "$sum" ]]; then
        echo "FAIL $phase room logs: $n files (after exercise: $first), or changed by the reload"; exit 1
    fi
    if [[ $(stat -c %a "$rooms") != 700 ]] || [[ -n $(find "$rooms" -name '*.jsonl' ! -perm 600) ]]; then
        echo "FAIL $phase room log modes"; exit 1
    fi
    if ! grep -q 'Simulated reply from fake-a' "$rooms"/*.jsonl || grep -Eiq 'allow|deny|Question|second-opinion|read-brief|"first"' "$rooms"/*.jsonl; then
        echo "FAIL $phase room log content"; exit 1
    fi
    if [[ -n $(find "$tmp/state" -mindepth 1 ! -path "$tmp/state/caelestia4" ! -path "$rooms" ! -path "$rooms/*" -print -quit) ]]; then
        echo "FAIL $phase wrote to the state folder outside the rooms"; find "$tmp/state" -mindepth 1; exit 1
    fi
    echo "PASS $phase room logs private, posts only ($n rooms)"
    if [[ -n $(find "$tmp/home" -mindepth 1 -print -quit) ]]; then
        echo "FAIL $phase wrote to HOME"
        find "$tmp/home" -mindepth 1
        exit 1
    fi
done
echo "PASS empty HOME"
echo "SMOKE OK"
echo "team-loop tests: OK"
