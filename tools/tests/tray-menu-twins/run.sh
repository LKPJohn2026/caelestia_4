#!/usr/bin/env bash
# caelestia4: two tray icons with the same id each open their own menu, run for real in Quickshell without a desktop.
# Chromium and Electron apps all call their tray icon "chrome_status_icon_1" (two code editors or chat apps, say,
# both with an empty title). Caelestia's tray menu popouts were named after the icon's id, so with two such apps one
# name stood for two menus: hovering either icon made both active, one drawn over the other, on Caelestia's own bar and
# on a preset's end-4 bar alike (owner's report, 2026-12-31). The end-4 bar opens none of them any more: a tray icon there
# has one menu, end-4's, by a right click (the owner's choice, 2027-01-01).
# The icons here are real programs (end4-popouts' trayapps.cpp: a StatusNotifierItem with a com.canonical.dbusmenu menu,
# built here) on the test's private D-Bus, and the Quickshell under test is their watcher. shell.qml builds Caelestia's
# real popout wrapper (Content, TrayMenu), Caelestia's real bar and the end-4 bar's real tray.
# Caelestia's own bar, for every hover: exactly one menu is active, its entries are the hovered icon's own, and the
# popout takes its size from that one.
#   - an icon whose id no other has: as before, and its popout's name is still "traymenu-<id>";
#   - an id with spaces, quotes, "${", "%1" and the like;
#   - two icons with one id, then three; after pinning changed the order;
#   - one of three quits while another one's menu is open: that menu stays, alone;
#   - one quits while its own menu is open: no other program's menu shows in its place;
#   - a new one after that: it gets a name of its own, never that of one that left, and the one that stayed keeps its.
# A preset's end-4 bar, for every icon: a hover opens no popout of Caelestia's (one asked for by name is seen), and a right
# click opens exactly one menu, end-4's, with that icon's own entries; the same click closes it.
#   - ids as above, two icons with one id, then three;
#   - after pinning moved other icons off the bar, and the twins themselves behind the overflow button and back;
#   - one quits while another one's menu is open, or its own, and a new one comes: as on Caelestia's bar, and its own menu
#     closes with it.
# Fails on a FAIL line, a run that does not finish, or a warning that names one of the files under test.
#
# Isolation as tools/tests/end4-popouts: a temporary copy of the shell under /var/tmp (submodules filled), the offscreen
# Qt platform (no compositor), env -i, a made-up HOME and runtime directory, a private D-Bus session. Nothing is
# dispatched and nothing of the real desktop is read: its tray is on another bus.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell, the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml), and g++ with Qt's D-Bus headers for the icon program.
# Prints "SMOKE OK" when all passed. TRAY_TWINS_DEBUG=1: all the shell says.
# Usage: tools/tests/tray-menu-twins/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout g++ pkg-config; do
  command -v "$tool" >/dev/null || { echo "tray-menu-twins: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "tray-menu-twins: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-tray-twins.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T/run" "$T/bin" "$home"/{.config,.local/state,.cache,.local/share}
# "Use its layout too" is on and decided, as where a preset's bar is in use: the bar comes up with panelFamily alone, and
# the shell doesn't start preset-import.py --settle-layout over the settings this test sets (tools/tests/preset-layout-setting
# has the setting itself)
mkdir -p "$home/.config/illogical-impulse"
echo '{"background": {"usePresetLayout": true, "usePresetLayoutDecided": true}}' >"$home/.config/illogical-impulse/config.json"
chmod 700 "$T/run"

# The icon program
read -ra flags <<<"$(pkg-config --cflags Qt6Core Qt6DBus)"
read -ra libs <<<"$(pkg-config --libs Qt6Core Qt6DBus)"
g++ -std=c++20 -fPIC "${flags[@]}" "$here/../end4-popouts/trayapps.cpp" "${libs[@]}" -o "$T/trayapps" ||
  { echo "tray-menu-twins: the icon program does not build"; exit 2; }

cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As end4-popouts: only the services the files under test use (and what those need); the rest of qs.services needs a
# compositor (PanelWindow) to load at all. A service one of them starts using must be added here.
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus CalendarEvents DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
# The stand-ins of end4pc-load and end4-popouts (what would reach out or needs a compositor even to load; the two
# detached panels the popout wrapper names), then this test's own: the monitor's brightness, as Caelestia's bar types it
cp -R "$here/../end4pc-load/stubs/." "$shell/"
rm -rf -- "$shell/modules/caelestia/nexus" "$shell/modules/caelestia/windowinfo"
cp -R "$here/../end4-popouts/stubs/." "$shell/"
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
# The end-4 items' own popups (StyledPopup) are a PanelWindow, which offscreen has no backend for: in the copy only it
# becomes end4pc-load's stand-in, without its two layer-shell lines, as end4-popouts does (the tray's overflow popup)
popup="$shell/modules/end4pc/widgets/StyledPopup.qml"
[[ $(grep -c 'component: PanelWindow {' "$popup") -eq 1 ]] ||
  { echo "FAIL: StyledPopup.qml no longer has exactly one 'component: PanelWindow {' (update run.sh)"; exit 1; }
sed -i 's/component: PanelWindow {/component: TestPanelWindow {/' "$popup"
[[ $(grep -cE '^ +WlrLayershell\.(namespace|layer): ' "$popup") -eq 2 ]] ||
  { echo "FAIL: StyledPopup.qml no longer has exactly two WlrLayershell lines (update run.sh)"; exit 1; }
sed -i -E '/^ +WlrLayershell\.(namespace|layer): /d' "$popup"
# Commands the bar's other items would start find ones that do nothing
for cmd in nmcli checkupdates pacman yay paru bluetoothctl notify-send hyprctl; do
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/$cmd"; chmod +x "$T/bin/$cmd"
done

out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  TRAYAPPS="$T/trayapps" dbus-run-session -- timeout 280 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${TRAY_TWINS_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
fail=0
grep -E "PASS |FAIL |SEEN " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'TWINS DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'TWINS DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
# Any warning naming a file under test (a bad binding, a binding loop, a missing member) fails the test
under='modules/caelestia/bar/popouts/(Content|TrayMenu|PopoutNames)\.qml|modules/caelestia/bar/components/(Tray|TrayItem)\.qml|modules/end4pc/bar/(PopoutControl|SysTray|SysTrayItem|SysTrayMenu|SysTrayMenuEntry)\.qml|@shell\.qml'
# (but not what a menu says of its entries while its program quits under it: "Cannot read property ... of null" from
# the delegates on their way out. Any app that quits with its menu open does that, with an id of its own too)
gone="(TrayMenu|Content)\\.qml\\[[0-9]+:-1\\]: TypeError: Cannot read property '[A-Za-z]+' of null"
if grep -E "(WARN|ERROR).*($under)" <<<"$out" | grep -vE "$gone" | sed "s#$T#T#g" | sed -n 1,30p | grep .; then
  echo "FAIL: a file under test warns"; fail=1
else echo "ok: no warning from the files under test"; fi

if [[ $fail -eq 0 ]]; then echo "tray-menu-twins tests: OK"; echo "SMOKE OK"; else echo "tray-menu-twins tests: FAILED"; fi
exit $fail
