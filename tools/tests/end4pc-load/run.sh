#!/usr/bin/env bash
# caelestia4: every file under modules/end4pc (the end-4-pC bar foundations, the horizontal bar and its frame) built
# for real in Quickshell without a desktop: shell.qml creates each singleton, a WorkspaceModel, each widget and each
# bar item, loads every layout id through BarContent's map, and drives the switch (End4PcState.barActive) through the
# config. Fails on a FAIL line, a run that does not finish, a QML error, or any warning that names a file under
# modules/end4pc. Without a compositor the bar's and frame's layer-shell windows are stand-ins (below).
#
# Isolation: a temporary copy of the shell (submodules filled, the stub over it) under /var/tmp, the offscreen Qt platform (no
# compositor), env -i, a made-up HOME and runtime directory, a private D-Bus session. No Hyprland signature, so the
# Hyprland services see no compositor and nothing is dispatched.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/end4pc-load/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "end4pc-load: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "end4pc-load: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-end4pc-load.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# A linked worktree or fresh clone has the shapes submodule empty (MaterialShape needs it): fill the copy from the
# pinned commit, as compile-check does
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# Only the services the end4pc files use (and what those need): the rest of qs.services needs a compositor
# (PanelWindow) to load at all. A service an end4pc file starts using must be added here.
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
# stubs/: the stand-in window, and services that would reach out (Weather: a stub, so no request to wttr.in)
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
# StyledPopup's popup window is a PanelWindow, which offscreen has no backend for: in the copy only, it becomes the
# stand-in (stubs/modules/end4pc/widgets/TestPanelWindow.qml). Exactly one, so a second PanelWindow is noticed here
popup="$shell/modules/end4pc/widgets/StyledPopup.qml"
if [[ $(grep -c 'component: PanelWindow {' "$popup") -ne 1 ]] ||
  grep -q 'PanelWindow' <<<"$(grep -v 'component: PanelWindow {' "$popup")"; then
  echo "FAIL: StyledPopup.qml no longer has exactly one 'component: PanelWindow {' (update run.sh)"; exit 1
fi
sed -i 's/component: PanelWindow {/component: TestPanelWindow {/' "$popup"
# The same for the bar's window and the frame's strips, one PanelWindow each (the stand-in copied next to them)
for f in modules/end4pc/bar/Bar.qml modules/end4pc/frame/ScreenFrame.qml; do
  if [[ $(grep -c 'PanelWindow' "$shell/$f") -ne 1 ]] || ! grep -qE '(component|component [A-Za-z]+): PanelWindow \{' "$shell/$f"; then
    echo "FAIL: $f no longer has exactly one PanelWindow component (update run.sh)"; exit 1
  fi
  sed -i -E 's/: PanelWindow \{/: TestPanelWindow {/' "$shell/$f"
  cp "$here/stubs/modules/end4pc/widgets/TestPanelWindow.qml" "$(dirname "$shell/$f")/"
done

fail=0
# Every file under modules/end4pc is built by shell.qml: a new one must be added there, or it would go untested
# Only code counts: string literals and // comments are removed first, so a name that is merely mentioned in a check
# message or a note does not pass for a component that is built
code=$(sed -E -e "s/\"([^\"\\\\]|\\\\.)*\"//g" -e "s/'([^'\\\\]|\\\\.)*'//g" -e 's#//.*$##' "$here/shell.qml")
missing=""
while IFS= read -r f; do
  name=$(basename "$f" .qml)
  grep -qE "(^|[^[:alnum:]_])[EMSWBF]\.$name([^[:alnum:]_]|\$)" <<<"$code" || missing+=" $name"
done < <(find "$II/modules/end4pc" -name '*.qml' | sort)
if [[ -z $missing ]]; then echo "ok: shell.qml builds every file under modules/end4pc"
else echo "FAIL: shell.qml does not build:$missing"; fail=1; fi
out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${END4PC_LOAD_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'LOAD DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'LOAD DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
# Any warning naming an end4pc file (a bad binding, a missing member, a type error) fails the test
if grep -E '(WARN|ERROR).*modules/end4pc/' <<<"$out" | sed "s#$T#T#g" | head -30 | grep .; then
  echo "FAIL: a file under modules/end4pc warns"; fail=1
else echo "ok: no warning from a file under modules/end4pc"; fi

if [[ $fail -eq 0 ]]; then echo "end4pc-load tests: OK"; echo "SMOKE OK"; else echo "end4pc-load tests: FAILED"; fi
exit $fail
