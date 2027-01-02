#!/usr/bin/env bash
# caelestia4: every file under modules/end4pc (the end-4-pC bar foundations, the horizontal bar and its frame, the
# vertical bar, the dock, the dynamic island) built for real in Quickshell without a desktop: shell.qml creates each singleton, a
# WorkspaceModel, each widget and each bar item, loads every layout id through BarControl's map in both bars, and
# drives the switch (End4PcState.barActive, and a turn to the vertical bar and back) through the config. Fails on a
# FAIL line, a run that does not finish, a QML error, or any warning that names a file under modules/end4pc. Without a compositor the bars' and dock's layer-shell windows are stand-ins (below).
# The dock's pin write goes through for real: the made-up HOME has an installed preset named in preset-current, and
# after the run its pin store (dock-pins.json) must hold exactly the cleaned pins shell.qml set.
#
# Isolation: a temporary copy of the shell (submodules filled, the stub over it) under /var/tmp, the offscreen Qt platform (no
# compositor), env -i, a made-up HOME and runtime directory, a private D-Bus session. No Hyprland signature, so the
# Hyprland services see no compositor and nothing is dispatched.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/end4pc-load/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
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
# "Use its layout too" is on and decided, as where a preset's bar is in use: the bar comes up with panelFamily alone, and
# the shell doesn't start preset-import.py --settle-layout over the settings this test sets (tools/tests/preset-layout-setting
# has the setting itself)
mkdir -p "$home/.config/illogical-impulse"
echo '{"background": {"usePresetLayout": true, "usePresetLayoutDecided": true}}' >"$home/.config/illogical-impulse/config.json"
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# A linked worktree or fresh clone has the shapes submodule empty (MaterialShape needs it): fill the copy from the
# pinned commit, as compile-check does
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# Only the services the end4pc files use (and what those need): the rest of qs.services needs a compositor
# (PanelWindow) to load at all. A service an end4pc file starts using must be added here.
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus CalendarEvents DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
# stubs/: the stand-in window, and services that would reach out (Weather: a stub, so no request to wttr.in;
# Hyprsunset: no hyprctl through a shell; Caelestia's Brightness adapter: no ddcutil probe of the display buses)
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
# The same for the bars' windows (horizontal and vertical) and the island's expanded panel, one PanelWindow each (the
# stand-in copied next to them). The frame has no window of its own (frame/FrameEdge.qml is drawn in Caelestia's
# exclusion windows)
for f in modules/end4pc/bar/Bar.qml modules/end4pc/verticalBar/VerticalBar.qml modules/end4pc/bar/IslandPanel.qml; do
  if [[ $(grep -c 'PanelWindow' "$shell/$f") -ne 1 ]] || ! grep -qE '(component|component [A-Za-z]+): PanelWindow \{' "$shell/$f"; then
    echo "FAIL: $f no longer has exactly one PanelWindow component (update run.sh)"; exit 1
  fi
  sed -i -E 's/: PanelWindow \{/: TestPanelWindow {/' "$shell/$f"
  cp "$here/stubs/modules/end4pc/widgets/TestPanelWindow.qml" "$(dirname "$shell/$f")/"
done
# The dock's window is its Variants delegate, written as a bare "PanelWindow {" line: exactly one
f=modules/end4pc/dock/Dock.qml
if [[ $(grep -c 'PanelWindow' "$shell/$f") -ne 1 ]] || ! grep -qE '^[[:space:]]+PanelWindow \{$' "$shell/$f"; then
  echo "FAIL: $f no longer has exactly one 'PanelWindow {' delegate (update run.sh)"; exit 1
fi
sed -i -E 's/^([[:space:]]+)PanelWindow \{$/\1TestPanelWindow {/' "$shell/$f"
cp "$here/stubs/modules/end4pc/widgets/TestPanelWindow.qml" "$(dirname "$shell/$f")/"
# Passwordless sudo: never the state of the PC the test runs on (shell.qml plays one)
sed -i 's#"/run/caelestia4-sudo"#"/nonexistent"#' "$shell/modules/caelestia/adapters/PasswordlessSudo.qml"
# An installed library preset, named as the one in use: the dock's pin write (DockPins) keeps pins for it
mkdir -p "$home/.local/share/caelestia4/presets/e4pc-testpreset" "$home/.local/state/caelestia4"
echo '{"mode": "dark"}' >"$home/.local/share/caelestia4/presets/e4pc-testpreset/meta.json"
echo e4pc-testpreset >"$home/.local/state/caelestia4/preset-current"
# and applied from the library (preset-import writes the name here too then; a folder given by path leaves it out)
echo e4pc-testpreset >"$home/.local/state/caelestia4/preset-current-library"

# Installed apps whose windows go by another name than their desktop file: one app, two files of one program, and a game
# whose file's name cannot be a pin
mkdir -p "$home/.local/share/applications"
for app in e4pc-notes:org.e4pc.Notes e4pc-edit-a:E4pcEdit e4pc-edit-b:E4pcEdit "E4pc Game:e4pcgame"; do
  printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nStartupWMClass=%s\n' "${app%%:*}" "${app#*:}" \
    >"$home/.local/share/applications/${app%%:*}.desktop"
done

fail=0
# Every file under modules/end4pc is built by shell.qml: a new one must be added there, or it would go untested
# Only code counts: string literals and // comments are removed first, so a name that is merely mentioned in a check
# message or a note does not pass for a component that is built
code=$(sed -E -e "s/\"([^\"\\\\]|\\\\.)*\"//g" -e "s/'([^'\\\\]|\\\\.)*'//g" -e 's#//.*$##' "$here/shell.qml")
missing=""
while IFS= read -r f; do
  name=$(basename "$f" .qml)
  grep -qE "(^|[^[:alnum:]_])[EMSWBVFD]\.$name([^[:alnum:]_]|\$)" <<<"$code" || missing+=" $name"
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
# The pin write shell.qml made (DockPins.setPins, then unpinning kitty) reached the pin store for the preset in use,
# cleaned: no path, no shell text, no repeat. Read with python's json, so the check is on the data and not its spacing
want='{"version": 1, "presets": {"e4pc-testpreset": ["org.kde.dolphin"]}}'
got=$(python3 -I -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))))' \
  "$home/.local/state/caelestia4/dock-pins.json" 2>&1)
if [[ $got == "$want" ]]; then echo "ok: the dock's pin change is kept for the preset in use (preset-import --set-pins)"
else echo "FAIL: the pin store after the run: $got (wanted $want)"; fail=1; fi
# Any warning naming an end4pc file (a bad binding, a missing member, a type error) fails the test
if grep -E '(WARN|ERROR).*modules/end4pc/' <<<"$out" | sed "s#$T#T#g" | sed -n 1,30p | grep .; then
  echo "FAIL: a file under modules/end4pc warns"; fail=1
else echo "ok: no warning from a file under modules/end4pc"; fi

if [[ $fail -eq 0 ]]; then echo "end4pc-load tests: OK"; echo "SMOKE OK"; else echo "end4pc-load tests: FAILED"; fi
exit $fail
