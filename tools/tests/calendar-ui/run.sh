#!/usr/bin/env bash
# caelestia4: the calendars used with a mouse and a keyboard, without a desktop (shell.qml): the dashboard's day opens in
# a card of the same size, takes an event, says what is wrong and closes with Escape; holidays, lunar dates and week
# numbers; the desktop widget's day, its three sizes, a drag that begins on a day, that a click beside the open day's line
# leaves the keyboard with the line (a Backspace took the widget off the desktop), and that a locked screen shows no
# title and opens nothing; the end-4 bar's clock card. (The dates: tools/tests/calendar; the file and the reminders:
# tools/tests/calendar-events.)
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/calendar-ui/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "calendar-ui: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "calendar-ui: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-calendar-ui.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell=$T/shell home=$T/home
mkdir -p "$T/run" "$T/bin" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R dots/.config/quickshell/ii "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
cp "$here/shell.qml" "$shell/shell.qml"
# A PanelWindow needs a compositor even to load: end4pc-load's stand-in, in the copy only (none of these is shown here)
while IFS= read -r f; do
  sed -i -E 's/^([[:space:]]*(component: )?)PanelWindow \{/\1TestPanelWindow {/' "$f"
  cp tools/tests/end4pc-load/stubs/modules/end4pc/widgets/TestPanelWindow.qml "$(dirname "$f")/"
done < <(grep -rlE '^[[:space:]]*(component: )?PanelWindow \{' "$shell" --include='*.qml')
# PATH is this folder alone: a command the shell starts that isn't here can't run at all
for cmd in sh bash cat mkdir mv rm; do ln -s "$(command -v "$cmd")" "$T/bin/$cmd"; done
out=$(env -i PATH="$T/bin" LANG=C.UTF-8 HOME="$home" XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  QT_QPA_PLATFORM=offscreen QT_STYLE_OVERRIDE=Fusion QT_QUICK_CONTROLS_STYLE=Basic QS_DISABLE_CRASH_HANDLER=1 QML_IMPORT_PATH="$plugin" \
  "$(command -v dbus-run-session)" --dbus-daemon="$(command -v dbus-daemon)" -- "$(command -v timeout)" 200 "$(command -v qs)" -p "$shell" --no-color 2>&1)
[[ -n ${CALENDAR_UI_DEBUG:-} ]] && printf '%s\n' "$out"
fail=0
grep -E 'PASS |FAIL ' <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /' -e 's/^FAIL /FAIL: /'
grep -q 'LOOP DONE fails=0' <<<"$out" || fail=1
grep -q 'LOOP DONE' <<<"$out" || { echo "FAIL: the run did not finish"; grep -E 'ERROR|caused by' <<<"$out" | tail -12; }
# A warning that names one of the files this is about, or a line after it that does (a binding loop's)
if grep -E 'WARN' -A1 <<<"$out" | grep -E '(Calendar|CalendarDay|CalendarWidget|CalendarWidgetDay|CalendarEvents|CalendarDayRows|ClockWidgetPopup)\.qml'; then
  echo "FAIL: warnings"; fail=1
fi
if [[ $fail -eq 0 ]]; then echo "calendar-ui tests: OK"; echo "SMOKE OK"
else echo "calendar-ui tests: FAILED"; fi
exit $fail
