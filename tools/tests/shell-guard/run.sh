#!/usr/bin/env bash
# caelestia4: the return to the last good version (scripts/caelestia4/shell-guard.sh), called as caelestia4-shell.service
# does, with SERVICE_RESULT set, on small stand-ins for the three folders in a made-up home (with a space and quotes in its
# path) and stub hyprctl, systemctl and pacman: no systemd, and nothing is waited for. Checked: three failures of a new
# version bring the good one back byte for byte and keep the new one; what doesn't count as a failure; what is never
# touched, with the right message once; a stop at every step leaves one whole version after the next start; how many
# copies stay; the unit's two lines, with the script and without it.
# Usage: tools/tests/shell-guard/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
script="$repo/dots/.config/quickshell/ii/scripts/caelestia4/shell-guard.sh"
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
check() { # check <what> <command...>
  local what=$1; shift
  if "$@" >/dev/null; then ok "$what"; else bad "$what"; fi
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
mkdir -p "$bin"
cat >"$bin/hyprctl" <<'SH'
#!/bin/sh
case "$1" in
  version) [ -z "$STUB_NO_HYPRLAND" ] ;;
  notify) shift 4; printf '%s\n' "$*" >>"$STUB_DIR/messages" ;;
  *) exit 98 ;;
esac
SH
cat >"$bin/systemctl" <<'SH'
#!/bin/sh
case "$*" in
  "--user show -p MainPID --value caelestia4-shell.service") echo 4242 ;;
  "--user show -p Job --value caelestia4-shell.service") echo "$STUB_JOB" ;;
  "--user is-active --quiet graphical-session.target") [ -z "$STUB_LOGOUT" ] ;;
  *) echo "systemctl $*" >>"$STUB_DIR/unexpected"; exit 98 ;;
esac
SH
cat >"$bin/pacman" <<'SH'
#!/bin/sh
[ "$*" = "-Q qt6-base" ] && echo "qt6-base ${STUB_QT:-6.10.1}-2"
SH
chmod +x "$bin"/*

guard() { # guard [VAR=value...] <command> [arg]
  local vars=()
  while [[ $1 == *=* ]]; do vars+=("$1"); shift; done
  env -i PATH="$bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_RUNTIME_DIR="$home/run" STUB_DIR="$home" "${vars[@]}" bash "$script" "$@" >>"$home/out" 2>&1
}
new_home() { # a home of its own for each case; version A is installed and starts
  n=$((${n:-0} + 1))
  home="$tmp/it's a \"home\" $n"
  ii="$home/.config/quickshell/ii" qml="$home/.local/lib/qt6/qml" state="$home/.local/state/caelestia4/shell-guard"
  mkdir -p "$home/run" "$home/.config/illogical-impulse"
  put_version A
  guard begin
}
put_version() { # as an install does it: the version in all three folders, with a file only it has
  rm -rf "$ii" "$qml/Caelestia" "$qml/Caelestia4"
  mkdir -p "$ii/services" "$ii/scripts/caelestia4" "$qml/Caelestia/lib" "$qml/Caelestia4"
  echo "ShellRoot {} // $1" >"$ii/shell.qml"
  echo "$1" >"$ii/services/only-$1.qml"
  cp "$repo/dots/.config/quickshell/ii/scripts/caelestia4/tr.sh" "$ii/scripts/caelestia4/"
  echo "lib $1" >"$qml/Caelestia/lib/libcaelestia.so"
  echo "native $1" >"$qml/Caelestia4/qmldir"
  echo '{"qt": "6.10.0"}' | tee "$qml/Caelestia/caelestia4-build.json" >"$qml/Caelestia4/caelestia4-build.json"
  find "$ii" "$qml" -type f -exec touch -d "2026-01-0$((RANDOM % 9 + 1)) 10:00:00.$RANDOM" {} +
}
fail_start() { guard begin; guard SERVICE_RESULT="${1:-exit-code}" ended; }
# (contents and times: what a copy must bring back)
tree() { (cd "$1" && find . -type f -printf '%p %T@ ' -exec sha256sum {} \; | sort); }
whole() { cat <(tree "$ii") <(tree "$qml/Caelestia") <([[ ! -d "$qml/Caelestia4" ]] || tree "$qml/Caelestia4"); }
messages() { cat "$home/messages" 2>/dev/null || true; }
failed() { find "$state" -maxdepth 1 -name 'failed-*' | sort; }
no_leftovers() { [[ -z "$(find "$home" -name '*.c4-*' -o -name swap -o -name good.new)" ]]; }

# ---- the return
new_home
a=$(whole)
guard good 4242
check "a version that ran is kept" test -f "$state/good/fingerprint"
put_version B
b=$(whole)
fail_start; fail_start signal
check "two failures change nothing" test "$(whole)" == "$b"
fail_start core-dump
check "the third brings the good version back, byte for byte, with its times" test "$(whole)" == "$a"
kept=$(jq -r .keptAs "$state/returned.json")
check "the new one is kept whole" test "$(cat <(tree "$kept/ii") <(tree "$kept/Caelestia") <(tree "$kept/Caelestia4"))" == "$b"
check "returned.json says so, not seen yet" jq -e '.seen == false and .by == "guard" and (.at | length > 10) and .from != .to' "$state/returned.json"
check "no message on the screen: the shell tells it itself" test -z "$(messages)"
check "nothing is left over" no_leftovers
guard status
check "status knows the return" grep -q ' version=good returned=20.* back=yes$' "$home/out"
guard seen
check "seen is noted" jq -e '.seen == true' "$state/returned.json"
guard begin
guard good 4242
check "the good version stays the good one" test ! -e "$state/previous"
# A newer version that runs ends the story
put_version C; guard begin; guard good 4242; : >"$home/out"; guard status
check "a newer good version: nothing to tell any more" grep -q ' version=good returned=20.* back=no$' "$home/out"
check "the good one before it is kept as the previous" test -f "$state/previous/ii/services/only-A.qml"
put_version D; guard begin; guard good 4242
check "two generations, no more" test "$(cd "$state" && echo good*/ previous*/ */ii/services/only-A.qml)" == "good/ previous/ */ii/services/only-A.qml"

# ---- what isn't a failure of a new version
new_home; a=$(whole); guard good 4242; put_version B; b=$(whole)
for _ in 1 2 3 4; do
  fail_start success; fail_start oom-kill; fail_start timeout
  guard STUB_NO_HYPRLAND=1 SERVICE_RESULT=exit-code ended
  guard STUB_LOGOUT=1 SERVICE_RESULT=exit-code ended
  guard STUB_JOB=77 SERVICE_RESULT=exit-code ended
done
check "restarts, logouts, a dead compositor and no memory count nothing" test ! -e "$state/fails" -a "$(whole)" == "$b"
fail_start; fail_start; put_version C; c=$(whole); fail_start; fail_start
check "another version starts from one again" test "$(whole)" == "$c"
new_home; a=$(whole); guard good 4242
for _ in 1 2 3 4 5; do fail_start; done
check "failures of a version that ran before swap nothing" test "$(whole)" == "$a" -a -z "$(failed)"
check "and say so once" test "$(messages)" == "fontsize:16 The shell doesn't start, though this version worked before. Log: journalctl --user -u caelestia4-shell -b"
# Both don't start (a library they share, say): systemd stops at the fifth start, so it has to be said by then
new_home; a=$(whole); guard good 4242; put_version B
for _ in 1 2 3 4; do fail_start; done
check "the good version's first failure after its return says nothing yet" test "$(whole)" == "$a" -a -z "$(messages)"
fail_start
check "the fifth start in all says that it doesn't start either" test "$(messages)" == "fontsize:16 The shell doesn't start, though this version worked before. Log: journalctl --user -u caelestia4-shell -b"
check "and nothing more is replaced" test "$(whole)" == "$a" -a "$(failed | wc -l)" -eq 1
new_home; guard good 4242; fail_start; fail_start; guard begin; guard good 4242; fail_start
check "a run in between starts the count again" test -z "$(messages)"

# ---- what is not marked as good
new_home
guard good 1; guard good "" || true; guard good "4242; touch x" || true
check "another process than the unit's marks nothing" test ! -e "$state/good"
put_version B; guard good 4242
check "files changed since the start: nothing is marked" test ! -e "$state/good"
new_home
mkdir -p "$ii/scripts/__pycache__"; echo x >"$ii/scripts/__pycache__/tr.pyc"; ln -s /nowhere "$ii/.qmlls.ini"
guard good 4242
check "Python's and Quickshell's own files don't make another version" test -f "$state/good/fingerprint"

# ---- where nothing may be touched, with the message once
refused() { # refused <what> <message>: four failures of version B
  local b; b=$(whole)
  fail_start; fail_start; fail_start; fail_start
  check "$1: nothing is touched" test "$(whole)" == "$b" -a -z "$(failed)" -a ! -e "$state/returned.json"
  check "$1: the message, once" test "$(messages)" == "fontsize:16 $2"
  check "$1: nothing is left over" no_leftovers
}
log="journalctl --user -u caelestia4-shell -b"
new_home; put_version B
refused "no good copy" "The shell doesn't start, and there is no good version to return to. Log: $log"
new_home; guard good 4242; put_version B
echo '{"updates": {"returnToLastGood": false}}' >"$home/.config/illogical-impulse/config.json"
refused "turned off" "The shell doesn't start. Log: $log"
new_home; guard good 4242; put_version B; mv "$ii" "$home/clone"; ln -s "$home/clone" "$ii"
refused "a linked folder" "The shell doesn't start. Log: $log"
check "a linked folder stays a link" test -L "$ii"
new_home; guard good 4242; put_version B
for f in "$state"/good/Caelestia*/caelestia4-build.json; do echo '{"qt": "6.9.3"}' >"$f"; done
refused "a copy for another Qt" "The shell doesn't start since the Qt update. Open a terminal and run: ~/.config/quickshell/ii/scripts/caelestia4/system-update.sh"
new_home; guard good 4242
for _ in 1 2 3; do guard begin; guard STUB_QT=6.11.0 SERVICE_RESULT=exit-code ended; done
check "the good version after a Qt update: it says why" test "$(messages)" == "fontsize:16 The shell doesn't start since the Qt update. Open a terminal and run: ~/.config/quickshell/ii/scripts/caelestia4/system-update.sh"
new_home; guard good 4242; put_version B; echo '{ broken' >"$home/.config/illogical-impulse/config.json"
a_ii=$(tree "$state/good/ii"); for _ in 1 2 3; do fail_start; done
check "a config.json that can't be read counts as on" test "$(tree "$ii")" == "$a_ii"
# In the shell's language, from the good copy
new_home; mkdir -p "$ii/translations"; cp "$repo/dots/.config/quickshell/ii/translations/vi_VN.json" "$ii/translations/"
echo '{"language": {"ui": "vi_VN"}, "updates": {"returnToLastGood": false}}' >"$home/.config/illogical-impulse/config.json"
guard begin; guard good 4242; put_version B; echo 'tr_() { ((' >"$ii/scripts/caelestia4/tr.sh"
for _ in 1 2 3; do fail_start; done
check "the message is in the shell's language, though the new version's texts are broken" test "$(messages)" == "fontsize:16 Shell không khởi động được. Nhật ký: $log"

# ---- stopped at any step: the next start finds one whole version, and what was replaced isn't lost
for at in copied-ii copied-Caelestia copied-Caelestia4 journal between-ii swapped-ii between-Caelestia swapped-Caelestia \
  between-Caelestia4 swapped-Caelestia4 swapped kept told; do
  new_home; a=$(whole); guard good 4242; put_version B; b=$(whole)
  fail_start; fail_start; guard begin
  (guard C4_GUARD_STOP_AT=$at SERVICE_RESULT=exit-code ended) 2>/dev/null && bad "$at: it wasn't stopped"
  guard begin
  now=$(whole)
  case $at in
    copied-*) check "stopped at $at: still the new version" test "$now" == "$b" -a -z "$(failed)" ;;
    *) check "stopped at $at: all of the good version, and the new one kept" test "$now" == "$a" -a -f "$(failed)/ii/services/only-B.qml" \
      -a -f "$(failed)/Caelestia/lib/libcaelestia.so" -a -f "$(failed)/Caelestia4/qmldir" -a -f "$state/returned.json" ;;
  esac
  check "stopped at $at: nothing is left over" no_leftovers
done
for at in saved-ii saved-Caelestia4 saved aged; do
  new_home; guard good 4242; put_version B; guard begin
  (guard C4_GUARD_STOP_AT=$at good 4242) 2>/dev/null && bad "$at: it wasn't stopped"
  guard begin; guard good 4242
  check "a copy stopped at $at is made again, with the one before it" test -f "$state/good/ii/services/only-B.qml" -a -f "$state/previous/ii/services/only-A.qml"
  check "a copy stopped at $at leaves nothing over" no_leftovers
done

# ---- an optional folder the good version ran without
new_home; rm -r "$qml/Caelestia4"; guard begin; guard good 4242; a=$(whole); put_version B
for _ in 1 2 3; do fail_start; done
check "a folder the good version didn't have goes with the new one" test "$(whole)" == "$a" -a ! -e "$qml/Caelestia4" -a -f "$(failed)/Caelestia4/qmldir"

# ---- by hand, and how many replaced versions stay
new_home; guard good 4242; put_version B; guard begin; guard good 4242; put_version C
guard restore
check "restore by hand: the last good version" test -f "$ii/services/only-B.qml"
check "it needs no notification" jq -e '.seen == true and .by == "hand"' "$state/returned.json"
guard restore previous
check "restore previous: the one before it" test -f "$ii/services/only-A.qml"
guard begin; guard good 4242
check "running, that is the good one again, and the other the previous" test -f "$state/good/ii/services/only-A.qml" -a -f "$state/previous/ii/services/only-B.qml"
for v in D E F; do put_version $v; guard restore; done
check "the newest two replaced versions stay" test "$(failed | wc -l)" -eq 2 -a -n "$(find "$state" -path '*failed*/only-F.qml')" -a -n "$(find "$state" -path '*failed*/only-E.qml')"
new_home; rc=0; guard restore || rc=$?
check "restore without a copy says so" test $rc -eq 1 -a -n "$(grep 'There is no last good version' "$home/out")"

# ---- the unit's lines
unit="$repo/dots/.config/systemd/user/caelestia4-shell.service"
for line in "ExecStartPre begin" "ExecStopPost ended"; do
  key=${line% *} command=${line#* }
  text=$(sed -n "s/^$key=-//p" "$unit")
  check "$key names the installed script" test "${text##* }" == "%h/.local/lib/caelestia4/shell-guard.sh"
  # as systemd reads it: $$ is one $, the quotes are its own
  text=${text//\$\$/\$}; code=${text#*\'}; code=${code%\'*}
  mkdir -p "$tmp/unit"; printf 'echo "$0 $*" >"%s/unit/ran"\n' "$tmp" >"$tmp/unit/guard.sh"
  check "$key without the script does nothing, and is no error" /bin/sh -c "$code" sh "$tmp/unit/missing"
  /bin/sh -c "$code" sh "$tmp/unit/guard.sh"
  check "$key runs it with $command" test "$(cat "$tmp/unit/ran")" == "$tmp/unit/guard.sh $command"
done
check "the installer puts it there" grep -q 'install -Dm755 .*/shell-guard.sh" "$HOME/.local/lib/caelestia4/shell-guard.sh"' "$repo/tools/uwsm-setup.sh"
check "no other systemctl command was used" test -z "$(find "$tmp" -name unexpected)"

((fails == 0)) && echo "shell-guard tests: OK" || { echo "shell-guard tests: $fails FAILED"; exit 1; }
