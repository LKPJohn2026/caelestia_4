#!/usr/bin/env bash
# caelestia4: the launcher's list, run for real in Quickshell without a desktop: the real launcher/Content.qml with its
# search field, AppList.qml, its rows and its sources (shell.qml), over made-up .desktop files, windows and settings. A
# text without a prefix keeps one state and shows apps, windows, settings, files and sums at once; Enter does what the
# first or the selected row says; what changes while the list is shown (a window, the installed apps, the files' late
# answer) moves no selection; the process that lists files ends with the launcher; every prefix goes the way it went; with
# the mixed list off it is the list of apps it was. No qalc process for a plain text.
# Isolation: a temporary copy of the shell, the offscreen Qt platform (no compositor), env -i, a made-up HOME and runtime
# directory, a private D-Bus, stub services (stubs/) and stub commands first on PATH.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/launcher-list/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "launcher-list: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "launcher-list: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-launcher-list.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T"/{run,bin} "$home"/{.config,.local/state/caelestia,.cache,.local/share/applications}
# The bar's layout is decided already, or the shell would start preset-import.py --settle-layout, whose write can take
# back a setting this test changes at that moment (tools/tests/preset-layout-setting has that setting itself)
mkdir -p "$home/.config/illogical-impulse"
echo '{"background": {"usePresetLayoutDecided": true}}' >"$home/.config/illogical-impulse/config.json"
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# Only the services the launcher uses (and what those need): the rest of qs.services needs a compositor to load at all.
# One that it starts using must be added here
keep=(AppSearch Emojis HyprlandConfig LauncherSearch SystemInfo Todo Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
# end4pc-load's stand-ins for two files behind Caelestia's shared services: a notification's popup window, which needs a
# compositor even to load, and the ddcutil probe
for f in NotifData Brightness; do
  cp "$here/../end4pc-load/stubs/modules/caelestia/adapters/$f.qml" "$shell/modules/caelestia/adapters/" || exit 2
done
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
app() { # app ID NAME
  printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nIcon=x\n' "$2" > "$home/.local/share/applications/$1.desktop"
}
app firefox Firefox
app fire-safety "Fire Safety"
app code "Visual Studio Code"
app filer "File Roller"
app notes "Notes"
app clock "Đồng hồ"
# Exchange rates from 2020 (Qalculate goes by the file's time), so that its warning about old ones comes on every machine
mkdir -p "$home/.local/share/qalculate"
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' "<Cube><Cube time='2020-01-02'>" "<Cube currency='USD' rate='2.0'/>" '</Cube></Cube>' \
  > "$home/.local/share/qalculate/eurofxref-daily.xml"
touch -d 2020-01-02 "$home/.local/share/qalculate/eurofxref-daily.xml"
mkdir -p "$home/Documents/fire" "$home/Documents/deep/er"
touch "$home/Documents/Fire plan.pdf" "$home/Documents/deep/er/campfire.mp3" "$home/fire-outside.txt"
# Commands that must not reach the system; each call is noted
for name in qalc nmcli hyprctl notify-send wl-copy uwsm-app cliphist systemctl; do
  printf '#!/bin/sh\necho "%s $*" >> "%s/commands"\n' "$name" "$T" > "$T/bin/$name"; chmod +x "$T/bin/$name"
done
: > "$T/commands"

out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_DATA_DIRS="$T/none" XDG_RUNTIME_DIR="$T/run" COMMANDS="$T/commands" QT_QPA_PLATFORM=offscreen \
  QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 150 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${LAUNCHER_LIST_DEBUG:-} ]] && printf '%s\n' "$out" | sed "s#$T#T#g"
fail=0
grep -E "PASS |FAIL |NOTE " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'LIST DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'LIST DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
# A warning that names a file under test (a bad binding, a missing member) fails the test
if grep -E '(WARN|ERROR).*(modules/caelestia/launcher/|navpane/SearchIndex|services/LauncherSearch)' <<<"$out" |
  sed "s#$T#T#g" | sed -n 1,20p | grep .; then
  echo "FAIL: a file of the launcher warns"; fail=1
else echo "ok: no warning from the launcher's files"; fi

if [[ $fail -eq 0 ]]; then echo "launcher-list tests: OK"; echo "SMOKE OK"; else echo "launcher-list tests: FAILED"; fi
exit $fail
