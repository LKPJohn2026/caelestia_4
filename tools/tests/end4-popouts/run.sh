#!/usr/bin/env bash
# caelestia4: Caelestia's bar popouts opened from a preset's end-4 bar, run for real in Quickshell without a desktop.
# shell.qml builds the real pieces of both sides: Caelestia's popout wrapper (bar/popouts/ClipWrapper.qml with its
# Wrapper and Content) and its driver (drawers/BarPopoutDriver.qml) in a stand-in for the drawers window, and the end-4
# side's PopoutControl with real hover hooks on real bar items in a stand-in for the bar window. The two meet through
# the real ShellState. It checks, with the real timers and animations:
#   - the first hover right after start opens (the popout's Content does not exist yet: the name list answers);
#   - the geometry on every edge, open, closed and in the middle of the animation, and that the right and bottom ones
#     close (upstream's "x > 0 means open" would hold them open);
#   - a late "left" of the button the pointer came from does not close the next button's popout; the hand-off timer;
#   - the Wi-Fi password step: no other hover replaces it, no timer closes it, and what must end it does; its window
#     takes the keyboard as the step shows, for a moment, on either bar (how the compositor answers is not seen here);
#   - a real press on the bar (a button, a mouse area, the empty bar) ends the password step and still does its own
#     thing, once; an ordinary popout stays; of two parts of one item only the popout's own has its tooltip held back;
#   - a popout closed on purpose stays closed until the pointer has left the button; a part that goes away under a
#     resting pointer lets go, and what is there then takes over;
#   - a popout taller than the room stops at the screen's edge and scrolls; one on a dock's edge starts past the dock;
#   - an edge change (also top to bottom, the same bar): the popout closes on its old edge and none opens on the new one
#     before that close has finished;
#   - the island and a popout never together; both locks; Super+J; a monitor's drawers window going; the owner's
#     switch going off while a popout is open, and every tooltip free again then;
#   - the island and the lock also cut short a popout that is already closing;
#   - the tray, with real icons of stand-in apps (trayapps.cpp): a hover shows the end-4 tooltip and no popout; one menu an
#     icon, end-4's, by a right click, in the bar and behind the overflow button; a left click activates, as a right click
#     does where there is no menu, and closes the overflow popup; an item that is only a menu opens it by both; the same icon again, another icon, the
#     overflow button, a press elsewhere on the bar or outside it, Escape and the icon going all end it, and no popout of
#     Caelestia's is open beside it, nor the tooltip of any icon; an entry the app has turned off is grey and does nothing;
#   - the bar's app list, with real icons of stand-in apps and made-up windows: a right click on a pinned or a running
#     app opens the dock's menu for it and pins nothing; it opens away from the bar on all four edges; the same things end
#     it as end a tray icon's, and the pressed button still works; it closes when the app goes; and the dock's own menu is
#     as it was, with one row for a new window where the app has one of its own;
#   - the keyboard, which goes back to the window below when a focus grab ends or a popup's window goes (a stand-in for
#     Hyprland, stubs/testgrab): a press that closes one thing still clicks the icon under it, and what opens or stays open
#     keeps the keyboard, so that Escape closes it, also after a popup beside it went;
#   - the Caelestia bar coming back while a popout still closes, or is detached: its own popout opens on the left edge;
#   - the Caelestia bar's own geometry (not opened by the end-4 bar) is upstream's, number for number.
# Fails on a FAIL line, a run that does not finish, or a warning that names one of the files under test.
#
# Isolation as tools/tests/end4pc-load: a temporary copy of the shell under /var/tmp (submodules filled), the offscreen
# Qt platform (no compositor), env -i, a made-up HOME and runtime directory, a private D-Bus session. Nothing is
# dispatched and nothing of the real desktop is read.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/end4-popouts/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout g++ pkg-config; do
  command -v "$tool" >/dev/null || { echo "end4-popouts: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "end4-popouts: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-end4-popouts.XXXXXX) || exit 2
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
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As end4pc-load: only the services the files under test use (and what those need); the rest of qs.services needs a
# compositor (PanelWindow) to load at all. A service one of them starts using must be added here.
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus CalendarEvents DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
# end4pc-load's stand-ins for what would reach out or needs a compositor even to load (services, a notification's popup
# window, the ddcutil probe), then this test's own: the two detached panels the popout wrapper names (the settings
# pages and window info pull in windows of their own)
cp -R "$here/../end4pc-load/stubs/." "$shell/"
rm -rf -- "$shell/modules/caelestia/nexus" "$shell/modules/caelestia/windowinfo"
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
# The end-4 items' own popups (StyledPopup) are a PanelWindow, which offscreen has no backend for: in the copy only it
# becomes end4pc-load's stand-in (copied with its stubs above), as that test does
popup="$shell/modules/end4pc/widgets/StyledPopup.qml"
[[ $(grep -c 'component: PanelWindow {' "$popup") -eq 1 ]] ||
  { echo "FAIL: StyledPopup.qml no longer has exactly one 'component: PanelWindow {' (update run.sh)"; exit 1; }
sed -i 's/component: PanelWindow {/component: TestPanelWindow {/' "$popup"
# ... and without its two layer-shell lines, which fail the whole popup there (the tray's overflow popup is opened here).
# In their place it says when it goes: Hyprland moves the keyboard then (stubs/testgrab/Compositor.qml)
[[ $(grep -cE '^ +WlrLayershell\.(namespace|layer): ' "$popup") -eq 2 ]] ||
  { echo "FAIL: StyledPopup.qml no longer has exactly two WlrLayershell lines (update run.sh)"; exit 1; }
sed -i -E -e '/^ +WlrLayershell\.namespace: /d' -e 's/^( +)WlrLayershell\.layer: .*/\1Component.onDestruction: TestGrab.Compositor.layerGone()/' \
  -e 's/^import Quickshell$/&\nimport qs.testgrab as TestGrab/' "$popup"
# The focus grabs of the end-4 side do nothing without Hyprland: here a stand-in that takes and gives back the keyboard
mapfile -t grabs < <(grep -rl --include='*.qml' 'HyprlandFocusGrab {' "$shell/modules/end4pc")
[[ ${#grabs[@]} -gt 0 ]] || { echo "FAIL: no HyprlandFocusGrab in modules/end4pc (update run.sh)"; exit 1; }
sed -i -e 's/HyprlandFocusGrab {/TestGrab.HyprlandFocusGrab {/' -e 's/^import Quickshell\.Hyprland$/&\nimport qs.testgrab as TestGrab/' "${grabs[@]}"
# The network popout and the updates item start nmcli and the update check: here they find commands that do nothing,
# so the host's NetworkManager and package databases are never asked
mkdir -p "$T/bin"
for cmd in nmcli checkupdates pacman yay paru bluetoothctl notify-send uwsm-app; do
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/$cmd"; chmod +x "$T/bin/$cmd"
done

# The apps of the bar's app list. Two have a new-window action of their own: e4-run's starts the same command as the app
# itself, e4-two's has an argument more, as Firefox's. e4-term's action has a name of its own and is the app's very
# command, as Alacritty's "New Terminal"
app() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s %%U\n' "$1" "$1"; }
action() { printf '[Desktop Action %s]\nName=%s\nExec=%s\n' "$1" "$2" "$3"; }
mkdir -p "$home/.local/share/applications"
{ app e4-run; echo 'Actions=new-window;new-private-window;'; action new-window 'New Window' e4-run
  action new-private-window 'New Private Window' 'e4-run --private'; } >"$home/.local/share/applications/e4-run.desktop"
{ app e4-two; echo 'Actions=new-window;'; action new-window 'New Window' 'e4-two --new-window %U'; } \
  >"$home/.local/share/applications/e4-two.desktop"
{ app e4-pin; echo 'Actions=new-private-window;'; action new-private-window 'New Private Window' 'e4-pin --private'; } \
  >"$home/.local/share/applications/e4-pin.desktop"
{ app e4-term; echo 'Actions=New;'; action New 'New Terminal' e4-term; } | sed 's/ %U//' \
  >"$home/.local/share/applications/e4-term.desktop"

# The apps whose tray icons the shell shows here (started by shell.qml, on the private D-Bus)
read -ra flags <<<"$(pkg-config --cflags --libs Qt6Core Qt6DBus)"
g++ -std=c++20 -fPIC "$here/trayapps.cpp" "${flags[@]}" -o "$T/trayapps" || { echo "end4-popouts: trayapps.cpp didn't build"; exit 2; }

out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 TRAYAPPS="$T/trayapps" \
  dbus-run-session -- timeout 150 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${END4_POPOUTS_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
fail=0
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'POPOUTS DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'POPOUTS DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
# Any warning naming a file under test (a bad binding, a binding loop, a missing member) fails the test
under='modules/caelestia/bar/popouts/(ClipWrapper|Wrapper|PopoutNames)\.qml|modules/caelestia/drawers/BarPopoutDriver\.qml|modules/end4pc/bar/(PopoutControl|BarPressWatch|CaelestiaPopoutHover|BarGroup|SystemIcons|SysTray|SysTrayItem|UtilButtons|DocktoPanel)\.qml|modules/end4pc/widgets/DockContextMenu\.qml|@shell\.qml'
# (but not upstream's keyboard-focus binding for the password step: it names a layer-shell property, and the stand-in for
# the drawers window is a plain window)
if grep -E "(WARN|ERROR).*($under)" <<<"$out" | grep -v "Property 'WlrLayershell.keyboardFocus' does not exist on FloatingWindow" |
  sed "s#$T#T#g" | sed -n 1,30p | grep .; then
  echo "FAIL: a file under test warns"; fail=1
else echo "ok: no warning from the files under test"; fi

if [[ $fail -eq 0 ]]; then echo "end4-popouts tests: OK"; echo "SMOKE OK"; else echo "end4-popouts tests: FAILED"; fi
exit $fail
