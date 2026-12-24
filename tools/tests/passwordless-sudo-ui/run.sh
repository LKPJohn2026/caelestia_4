#!/usr/bin/env bash
# caelestia4: Passwordless sudo in the shell, without a desktop, root or sudo. The real adapter
# (modules/caelestia/adapters/PasswordlessSudo.qml) reads a made-up state folder, and pkexec and sudo are stubs that play
# the root helper (tools/tests/passwordless-sudo tests the real one). Checks:
#   - the state file is seen when it comes after the shell, when it is replaced and when it goes; a garbled one is off
#   - a timed grant ends by itself at its second even with the file still there, and the time left counts down; nothing
#     runs while it is off or on until restart
#   - turning on is pkexec with the helper, "on" and one of the four choices, as arguments; a dismissed dialog says
#     nothing, each failure says why; another time chosen while it is on is one toast, not an end and a start
#   - turning off is sudo -n with the helper, and says something only when it is still on after a failure
#   - a toast for each start and end, whoever did it, none at a shell start with it off; no way to turn it on over IPC
#   - Nexus > Updates asks sudo again when a grant starts and ends, late enough: sudo still accepts it in its last second;
#     and it says what a power-off installs meanwhile
#   - the bar's icon, its popout, the quick toggle and its panel, built for real and pressed
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/passwordless-sudo-ui/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "passwordless-sudo-ui: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "passwordless-sudo-ui: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-sudo-ui.XXXXXX) || exit 2
pids=()
# quit <case...>: each shell is asked to quit: killing dbus-run-session would leave its shell running
quit() {
  local c
  for c in "$@"; do [[ ! -e $T/$c.log ]] || ipc "$c" test quit >/dev/null; done
  for _ in {1..100}; do [[ -n $(jobs -rp) ]] || break; sleep .1; done
  [[ ${#pids[@]} -eq 0 ]] || kill "${pids[@]}" 2>/dev/null
  wait 2>/dev/null
}
# The parts (below) ask their own shells to quit. Stopped half way, there is no time for that: a part and what it started
# (each has $T in its command line) are ended at once, and no second signal keeps the folder from being removed
cleanup() {
  trap '' HUP INT TERM
  local part; for part in $(jobs -rp); do kill -KILL "$part"; done
  pkill -KILL -f "$T/" 2>/dev/null
  wait 2>/dev/null; rm -rf -- "$T"
}
trap cleanup EXIT
shell=$T/shell
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
cp "$here/shell.qml" "$shell/shell.qml"
# A PanelWindow needs a compositor even to load: the files on the way that name one get end4pc-load's stand-in, in the
# copy only (none of these windows is made here)
for f in services/Idle.qml modules/caelestia/adapters/NotifData.qml modules/caelestia/components/containers/StyledWindow.qml; do
  sed -i -E 's/^([[:space:]]*)PanelWindow \{/\1TestPanelWindow {/' "$shell/$f"
  cp "$here/../end4pc-load/stubs/modules/end4pc/widgets/TestPanelWindow.qml" "$shell/$(dirname "$f")/"
done
# The adapter's two places, in the copy only: made-up ones, by case
adapter=$shell/modules/caelestia/adapters/PasswordlessSudo.qml
sed -i -e 's#"/run/caelestia4-sudo"#Quickshell.env("T_STATE")#' \
  -e 's#"/usr/local/lib/caelestia4/passwordless-sudo.stamp"#Quickshell.env("T_STAMP")#' "$adapter"
if grep -q '"/run/\|passwordless-sudo.stamp"' "$adapter"; then
  echo "FAIL: the adapter's paths changed (update run.sh)"; exit 1
fi
# shellcheck disable=SC2034  # (used in check's strings)
H=/usr/local/lib/caelestia4/passwordless-sudo

check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fi; } # (the FAIL lines are counted at the end)

# PATH is this folder alone: a command the shell starts that isn't here can't run at all
mkdir -p "$T/bin"
for cmd in bash sh cat mv rm sleep date dbus-daemon mktemp sed grep tail; do ln -s "$(command -v "$cmd")" "$T/bin/$cmd"; done
stub() { printf '#!/usr/bin/env -S bash\n%s\n' "$2" | sed "1s#.*#\#!$(command -v bash)#" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
stub id 'echo x >>"$T_CASE/ids"; echo 4242'
# The helper as pkexec and sudo run it. The file $T_CASE/rc holds the exit code they give (none: 0, and it does its work)
stub pkexec 'printf "%s\n" "$#" "$@" >"$T_CASE/pkexec"
rc=$(cat "$T_CASE/rc" 2>/dev/null || echo 0)
f=$T_STATE/state-4242
[[ $rc -eq 0 || $rc -eq 4 ]] && rm -f "$f"  # (the older grant goes first; 4: found out after that)
sleep .4
[[ $rc -eq 0 ]] || exit "$rc"
now=$(date +%s); [[ $3 == restart ]] && until=0 || until=$((now + $3))
echo "{\"id\":\"p$now$RANDOM\",\"since\":$now,\"until\":$until}" >"$f.new"; mv "$f.new" "$f"'
# sudo's listing (update-sudo-state.sh): the grant's rule, $T_STATE/rule with its last second in it (0: none), as sudo
# reads NOTAFTER: that whole second still counts
stub sudo 'if [[ "$1 $2 $3" == "-n -k -ll" ]]; then
  echo x >>"$T_CASE/asked"
  end=$(cat "$T_STATE/rule" 2>/dev/null) || end=1
  [[ $end -eq 0 || $(date +%s) -le $end ]] || { echo "sudo: a password is required" >&2; exit 1; }
  printf "Sudoers entry: /run/caelestia4-sudo/rules/uid-4242\n    Options: !authenticate\n"; exit 0
fi
printf "%s\n" "$#" "$@" >"$T_CASE/sudo"
rc=$(cat "$T_CASE/rc" 2>/dev/null || echo 0)
[[ $rc -eq 0 ]] || exit "$rc"
rm -f "$T_STATE/state-4242"'

qs=$(command -v qs)
# with <case> <command...>: in that case's folders
with() {
  local c=$T/$1; shift
  env -i PATH="$T/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 HOME="$c/home" XDG_CONFIG_HOME="$c/home/.config" XDG_STATE_HOME="$c/home/.local/state" \
    XDG_CACHE_HOME="$c/home/.cache" XDG_DATA_HOME="$c/home/.local/share" XDG_RUNTIME_DIR="$c/run" T_CASE="$c" T_STATE="$c/state" \
    T_STAMP="$c/lib/stamp" UI="${UI:-}" UPDATES="${UPDATES:-}" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 "$@"
}
folders() { mkdir -p "$T/$1"/{run,state,lib,home/.config,home/.local/state,home/.local/share,home/.cache}; chmod 700 "$T/$1/run"; }
up() {
  with "$1" "$(command -v dbus-run-session)" -- "$(command -v timeout)" 90 "$qs" -p "$shell" --no-color >"$T/$1.log" 2>&1 &
  pids+=($!)
}
ipc() { local c=$1; shift; with "$c" "$qs" -p "$shell" ipc call "$@" 2>&1; }
# seen <case> <pattern>: in the log since the last mark, within 20 s (it is there in a moment, but on a busy machine)
declare -A mark
since() { tail -n "+$((${mark[$1]:-0} + 1))" "$T/$1.log" 2>/dev/null; }
now_on() { mark[$1]=$(wc -l <"$T/$1.log"); }
seen() { for _ in {1..400}; do grep -q -- "$2" <<<"$(since "$1")" && return 0; sleep .05; done; return 1; }
unseen() { ! grep -q -- "$2" <<<"$(since "$1")"; }
toasts() { since "$1" | grep -c "TOAST"; }
# state <case> <seconds from now, or 0> [id]: written as the helper does
state() {
  local n u=0; n=$(date +%s); [[ $2 == 0 ]] || u=$((n + $2))
  echo "{\"id\":\"${3:-g$n}\",\"since\":$((n - 1)),\"until\":$u}" >"$T/$1/state/.new"; mv "$T/$1/state/.new" "$T/$1/state/state-4242"
}

# Three parts that share nothing but the copy of the shell and the stubs, side by side: most of each is waiting. A part
# starts the shells of its own cases and asks them to quit
part_state() {
# ---- the state file
folders a; folders early; state early 600; touch "$T/early/lib/stamp"
up a; up early
if ! seen a UP || ! seen early UP; then
  echo "FAIL: the shell doesn't start"; sed "s#$T#T#g" "$T/a.log" | tail -15; return
fi
check "one that is on already is seen, and told" 'seen early "TOAST Passwordless sudo is on | Until " && seen early "STATE active=true left=10 min"'
check "it is set up: the stamp" 'seen early "INSTALLED true"'
sleep 2.5
check "off: nothing runs, nothing is told" '[[ $(wc -l <"$T/a/ids") -eq 1 ]] && [[ $(since a | grep -c NOW) -le 1 ]] && unseen a TOAST && unseen a STATE.active=true'
touch "$T/a/lib/stamp"
check "set up while the shell runs" 'seen a "INSTALLED true"'
now_on a; state a 0
check "a grant that comes later, until restart" 'seen a "STATE active=true left=- until=Until restart" && seen a "TOAST Passwordless sudo is on | Until restart | lock_open"'
now_on a; sleep 2
check "until restart: no clock runs" 'unseen a NOW'
rm -f "$T/a/state/state-4242"
check "and ended elsewhere" 'seen a "STATE active=false" && seen a "TOAST Passwordless sudo is off | sudo asks for your password again | lock"'
now_on a; state a 62
check "a timed one: rounded up" 'seen a "STATE active=true left=2 min until=Until "'
check "and it counts down" 'seen a "STATE active=true left=1 min"'
check "in one or two steps, not every second" '[[ $(since a | grep -c NOW) -le 4 ]]'
now_on a; state a 7205
check "replaced by another: one toast, no end" 'seen a "left=3 h" && seen a "TOAST Passwordless sudo is on" && [[ $(toasts a) -eq 1 ]]'
now_on a; state a 2
check "over at its end, with the file still there" 'seen a "STATE active=false" && seen a "TOAST Passwordless sudo is off" && [[ -e $T/a/state/state-4242 ]]'
now_on a; sleep 1.5
check "and quiet after it" 'unseen a "NOW\|TOAST\|STATE"'
state a 0; seen a "STATE active=true"; now_on a
echo '{"id":"x","since":1' >"$T/a/state/state-4242"
check "a garbled state is off" 'seen a "STATE active=false"'
for bad in '' 'null' ' []' '7' '{"id":"","since":1,"until":0}' '{"id":"x","since":1}' '{"id":"x","since":1,"until":"9999999999"}' \
  '{"id":"x","since":9,"until":-1}' '{"id":"x","since":9,"until":8}' '{"id":"x","since":1,"until":1.5}' '{"id":5,"since":1,"until":0}'; do
  check "off: ${bad:-an empty file}" '[[ $(ipc a test parse "$bad") == null ]]'
done
rm -rf "$T/a/state" "$T/a/lib/stamp"
check "the setup removed" 'seen a "INSTALLED false"'
now_on a; mkdir "$T/a/state"; touch "$T/a/lib/stamp"; seen a "INSTALLED true"; sleep .3; state a 0
check "and done again in a terminal" 'seen a "STATE active=true"'
now_on a; rm -rf "$T/a/state" "$T/a/lib"; seen a "INSTALLED false"; seen a "STATE active=false"
mkdir "$T/a/state" "$T/a/lib"; touch "$T/a/lib/stamp"; ipc a test look; now_on a; state a 0
check "and with its folder gone too, once looked at" 'seen a "STATE active=true"'
rm -f "$T/a/state/state-4242"; seen a "STATE active=false"

# ---- on and off
check "the choices" '[[ $(ipc a test labels) == "15 min|1 h|4 h|Until restart" ]]'
now_on a; ipc a test on 3600
check "on: the helper through pkexec, as arguments" 'seen a "BUSY false" && [[ $(paste -sd" " "$T/a/pkexec") == "3 $H on 3600" ]]'
check "and it shows" 'seen a "STATE active=true left=1 h" && [[ $(toasts a) -eq 1 ]]'
now_on a; ipc a test on 14400
check "another time while it is on: one toast, no end" 'seen a "BUSY false" && seen a "left=4 h" && seen a TOAST && sleep .5 && [[ $(toasts a) -eq 1 ]] && unseen a "sudo is off"'
rm -f "$T/a/pkexec"; ipc a test on 60; ipc a test on '900; id'; sleep .3
check "nothing but the four choices" '[[ ! -e $T/a/pkexec ]]'
now_on a; echo 126 >"$T/a/rc"; ipc a test on 900
check "a dismissed dialog says nothing, and the grant stays" 'seen a "BUSY false" && sleep .4 && [[ $(toasts a) -eq 0 ]] && [[ $(ipc a passwordlessSudo isActive) == true ]]'
now_on a; echo 1 >"$T/a/rc"; ipc a passwordlessSudo disable
check "off that fails while it is still on: said, with the command" 'seen a "TOAST Couldn.t turn off passwordless sudo | Run this in a terminal: sudo $H off"'
now_on a; echo 4 >"$T/a/rc"; ipc a test on 900
check "another rule wins (4): why, and the old grant did end" 'seen a "TOAST Passwordless sudo is off" && seen a "TOAST Couldn.t turn on passwordless sudo | Another sudo rule"'
for pair in "3:This account" "127:The password wasn.t accepted" "1:Failed (exit code 1)"; do
  now_on a; echo "${pair%%:*}" >"$T/a/rc"; ipc a test on 900
  check "a failure (${pair%%:*}) says why" 'seen a "TOAST Couldn.t turn on passwordless sudo | ${pair#*:}" && [[ $(toasts a) -eq 1 ]]'
done
now_on a; echo 1 >"$T/a/rc"; ipc a passwordlessSudo disable
check "off that fails when it had ended already: nothing said" 'seen a "BUSY false" && sleep .3 && [[ $(toasts a) -eq 0 ]]'
rm -f "$T/a/rc"; state a 0; seen a "STATE active=true"; now_on a; ipc a passwordlessSudo disable
check "off: the helper through sudo -n" 'seen a "TOAST Passwordless sudo is off" && [[ $(paste -sd" " "$T/a/sudo") == "3 -n $H off" ]]'
check "over IPC: whether it is on, and off, never on" '[[ $(ipc a passwordlessSudo isActive) == false ]] && [[ $(with a "$qs" -p "$shell" ipc show | sed -n "/target passwordlessSudo/,/^target/p" | grep -c function) -eq 2 ]]'
}

part_updates() {
# ---- what Nexus > Updates is told of the rules, once it has asked
folders updates; touch "$T/updates/lib/stamp"
UPDATES=1; up updates; UPDATES=
check "no grant: sudo asks for the password" 'seen updates "INSTALLED true" && seen updates CHECKED && unseen updates "TEMPORARY true"'
now_on updates; echo "$(($(date +%s) + 8))" >"$T/updates/state/rule"; state updates 8
check "a grant: sudo is asked again" 'seen updates "TEMPORARY true"'
check "a power-off uses it, and the page says so" '[[ $(ipc updates test powerOff) == "On for the shell"*"while passwordless sudo is on: repo and AUR updates install"* ]]'
check "its time is up, the rule not taken away yet: seen too" 'seen updates "STATE active=false" && seen updates "TEMPORARY false"'
check "and a power-off installs nothing again" '[[ $(ipc updates test powerOff) == "On, but repo upgrades need a password here"* ]]'
rm -f "$T/updates/state/state-4242" "$T/updates/state/rule"; sleep 1
now_on updates; state updates 0; sleep 1; echo 0 >"$T/updates/state/rule"
check "the rule a moment after the state: seen" 'seen updates "TEMPORARY true"'
sleep 2.5; now_on updates; : >"$T/updates/asked"; rm -f "$T/updates/state/rule" "$T/updates/state/state-4242"
check "turned off: seen at once, and sudo asked no more than that" 'seen updates "TEMPORARY false" && sleep 2.5 && [[ $(wc -l <"$T/updates/asked") -eq 1 ]]'
}

part_ui() {
# ---- what is on screen
folders ui
UI=1; up ui; UI=
check "the interface builds" 'seen ui UP && [[ $(ipc ui test bar) == "false "* ]]'
check "no toggle before it is set up" '[[ $(ipc ui test toggle) == "false false false true" ]]'
touch "$T/ui/lib/stamp"; seen ui "INSTALLED true"
check "the toggle, once it is" '[[ $(ipc ui test toggle) == "true "* && $(ipc ui test lit) == "false lock Passwordless sudo is off"* ]]'
ipc ui test press left
check "off: a click opens the panel, and lights nothing" '[[ $(ipc ui test toggle) == "true true false true" && $(ipc ui test lit) == "false "* && ! -e $T/ui/pkexec ]]'
ipc ui test choose "4 h"
check "a time chosen: the drawer and the panel close, then the password" 'seen ui "left=4 h" && [[ $(ipc ui test toggle) == "true false false false" && $(paste -sd" " "$T/ui/pkexec") == "3 $H on 14400" ]]'
check "on: lit, and it says until when" '[[ $(ipc ui test lit) == "true lock_open Passwordless sudo is on · Until "* ]]'
check "the bar's icon, with the time left" '[[ $(ipc ui test bar) == "true lock_open|4 h" ]]'
check "the popout" '[[ $(ipc ui test popout) == "true true true" ]]'
ipc ui test press right
check "a right-click: the panel, for another time" '[[ $(ipc ui test toggle) == "true true "* ]]'
now_on ui; ipc ui test press left
check "a click while it is on: off" 'seen ui "STATE active=false" && [[ $(paste -sd" " "$T/ui/sudo") == "3 -n $H off" && $(ipc ui test lit) == "false "* ]]'
check "the bar's icon and the popout go" '[[ $(ipc ui test bar) == "false "* && $(ipc ui test popoutOpen) == false ]]'
now_on ui; state ui 0
check "until restart: the icon alone" 'seen ui "STATE active=true" && [[ $(ipc ui test bar) == "true lock_open" ]]'
now_on ui; ipc ui test popoutOff
check "the popout's button: off" 'seen ui "STATE active=false"'
check "the panel's choices" '[[ $(ipc ui test panel "15 min") == 900 && $(ipc ui test panel "Until restart") == restart ]]'
}

start_part() { # start_part <part> <case...>
  local part=$1; shift
  (trap 'quit "$@"' EXIT; "part_$part"; echo "$part" >>"$T/finished") >"$T/part-$part" 2>&1 &
}
start_part state a early
start_part updates updates
start_part ui ui
wait
cat "$T/part-state" "$T/part-updates" "$T/part-ui"
fails=$(cat "$T/part-state" "$T/part-updates" "$T/part-ui" | grep -c '^FAIL: ')
[[ $(wc -l <"$T/finished") -eq 3 ]] || { echo "FAIL: a part did not finish (these did: $(paste -sd' ' "$T/finished"))"; fails=$((fails + 1)); }

files='PasswordlessSudo[A-Za-z]*\.qml|SystemUpdates\.qml|UpdatesPage\.qml|StatusIcons\.qml|cards/Toggles\.qml'
# (but not of the state file taken away between Quickshell's look whether it is there and its opening it, which it calls an
# unknown failure: that is the grant's end, and what it does is checked above)
gone='Read of .*/state/state-4242 failed: Unknown failure when opening file'
if grep -hE "(WARN|ERROR).*($files)" "$T"/*.log | grep -v "$gone" | sed "s#$T#T#g" | sort -u | grep .; then
  echo "FAIL: a file under test warns"; fails=$((fails + 1))
else echo "ok: no warning from the files under test"; fi

if [[ $fails -eq 0 ]]; then echo "passwordless-sudo-ui tests: OK"; echo "SMOKE OK"; exit 0; fi
[[ -z ${SUDO_UI_DEBUG:-} ]] || cat "$T"/*.log
grep -hE 'ERROR|caused by|is not a type' "$T"/*.log | sed "s#$T#T#g" | sort -u | tail -15
echo "passwordless-sudo-ui tests: $fails failed"; exit 1
