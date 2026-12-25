#!/usr/bin/env bash
# caelestia4: the calendar's own events (services/CalendarEvents.qml), run for real in Quickshell without a desktop, with
# a clock the test sets and stub notify-send and mv that write down how they were called. Checked: a typed event is
# saved, reminded of once at its time and never again, also after a restart; the title is in the notification's body
# alone, with its markup and backslashes escaped; the day is named when it isn't today; a day's own event written down
# before eight is told at eight, what was written down late isn't; several at once are one; none with reminders
# off; a file that can't be read is moved aside and never written over, also when it can't be moved; holidays by region
# and by language. (The arithmetic itself: tools/tests/calendar.)
# Usage: tools/tests/calendar-events/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs python3 dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "calendar-events: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-calendar.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/shell/services" "$T/bin"
cp -R "$here/stubs/modules" "$T/shell/"
cp "$here"/stubs/services/*.qml "$II/services/CalendarEvents.qml" "$T/shell/services/"
cp -R "$II/services/calendar" "$T/shell/services/"
cp "$here/shell.qml" "$T/shell/"
# One line for a call, its arguments between |; mv does its work unless CE_STUCK is set
cat >"$T/bin/notify-send" <<'SH'
#!/bin/sh
{ printf notify; printf '|%s' "$@"; echo; } >>"$CE_LOG"
SH
cat >"$T/bin/mv" <<SH
#!/bin/sh
[ -z "\$CE_STUCK" ] && exec $(command -v mv) "\$@"
echo "mv" >>"\$CE_LOG"; exit 1
SH
chmod +x "$T"/bin/*
for name in notify-send mv; do
  [[ $(env -i PATH="$T/bin:$PATH" sh -c "command -v $name") == "$T/bin/$name" ]] ||
    { echo "calendar-events: the stub $name is not first on PATH"; exit 2; }
done

fail=0
check() { if [[ "$2" == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: got '$2', want '$3'"; fail=1; fi; }
said() { sed -n "s/^.*qml: SAYS $1 *//p" <<<"$out"; }
file="$T/home/state/calendar-events.json"
mkdir -p "$T/home/state" "$T/run"; chmod 700 "$T/run"
run() { # run <case> [VAR=value...]
  local case=$1; shift
  : >"$T/log"
  out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/home/.cache" \
    QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 CE_LOG="$T/log" CE_FILE="$file" CE_CASE="$case" "$@" \
    dbus-run-session -- timeout 120 qs -p "$T/shell" --no-color 2>&1)
  if ! grep -q 'LOOP DONE' <<<"$out"; then echo "FAIL: $case did not finish"; tail -15 <<<"$out"; fail=1; fi
  if grep -E 'WARN.*(TypeError|ReferenceError|Unable to assign|Binding loop)' <<<"$out"; then echo "FAIL: $case has warnings"; fail=1; fi
}
titles() { python3 -I -c 'import json, sys
d = json.load(open(sys.argv[1])); print(d["version"], *sorted(e["title"] for e in d["events"]))' "$file"; }

run first
check "what add says" "$(said add)" "title  "
check "all of a day's events, in order" "$(said events)" "08:00past|14:00dentist <b>& D:\\new"
check "each is told once, at its time, the title only in the body" "$(cat "$T/log")" \
"notify|-a|Calendar|--|Reminder · 14:00|dentist &lt;b&gt;&amp; D:\\\\new
notify|-a|Calendar|--|Reminder · today|tomorrow
notify|-a|Calendar|--|Reminder · 09:00 – 10:00|last"
check "deleted" "$(said removed)" "tomorrow 0"
check "and put back, once" "$(said restored)" 1
check "the file" "$(titles)" "1 dentist <b>& D:\\new last past tomorrow"

# One that waited while the computer was off for more than a day, and what isn't an event
python3 -I - "$file" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["events"] += [{"id": "late", "date": "2026-04-20", "time": "10:00", "end": "", "title": "late", "remindedAt": 0}, {"id": 3}, None]
json.dump(d, open(sys.argv[1], "w"))
PY
run again
check "nothing again after a restart, nothing a day late; four at once are one" "$(cat "$T/log")" "notify|-a|Calendar|--|4 events are due|"
check "all of them are marked" "$(said marked)" true
check "what isn't an event was left out" "$(titles)" "1 a b c d dentist <b>& D:\\new last late past tomorrow"

rm "$file"
run off CE_MINUTES=-1
check "reminders off: nothing is due" "$(said due)" Infinity
check "turned on again, it is told" "$(cat "$T/log")" "notify|-a|Calendar|--|Reminder · 14:00|quiet"

rm "$file"
run morning
check "a day's own event written down before eight is told at eight, one after eight isn't" "$(sed -n 1p "$T/log")" "notify|-a|Calendar|--|Reminder · today|flowers"
check "a day ahead, and late after midnight: with the day" "$(sed 1d "$T/log")" \
"notify|-a|Calendar|--|Reminder · 2026-04-27 · 14:00|doctor
notify|-a|Calendar|--|Reminder · 2026-04-27 · 23:00|train"
check "a Vietnamese time of the day" "$(said clock)" "14:00khám"

for text in '{"version": 1, "events": [' '{"version": 2, "events": []}' '[]'; do
  rm -f "$T"/home/state/*
  printf '%s' "$text" >"$file"
  run broken
  kept=$(find "$T/home/state" -name 'calendar-events.json.broken-*')
  check "a file that can't be read ($text) is kept as it was" "$(cat "$kept")" "$text"
  check "and named in one notification" "$(sed 's/broken-[0-9]*-[0-9]*/broken-X/' "$T/log")" \
    "notify|-a|Calendar|--|Calendar|The calendar file couldn't be read. It was kept as calendar-events.json.broken-X, and a new one was started"
  check "a new file is begun" "$(said after)/$(titles)" "/1 new"
done
rm -f "$T"/home/state/*
printf 'mine' >"$file"
run stuck CE_STUCK=1
check "one that can't be moved is never written over" "$(cat "$file")/$(said add)" "mine/file 0"
check "and only the move was tried" "$(cat "$T/log")" mv

rm -f "$T"/home/state/*
run holidays LC_TIME=vi_VN.UTF-8
check "the system's region" "$(said auto)" "VN hungKings"
check "none" "$(said none)" 0
check "names, and lunar dates" "$(said language)" "VN Tet: day 2 1/3 Lunar date: 1/6 (leap month)"
check "a day as a screen reader says it" "$(said spoken)" "2026-09-02, National Day"
run holidays
check "another region" "$(said auto)" ""
check "the shell's language" "$(said language)" "VN Tet: day 2 1/3 Lunar date: 1/6 (leap month)"

if [[ $fail -eq 0 ]]; then echo "calendar-events tests: OK"; echo "SMOKE OK"
else echo "calendar-events tests: FAILED"; fi
exit $fail
