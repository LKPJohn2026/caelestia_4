#!/usr/bin/env bash
# caelestia4: the crash watch (services/CrashWatch.qml) run for real in Quickshell without a desktop: off means no
# process; turned on, it starts from now and reports nothing older; at a start it carries on from the stored time and
# runs the real crash-report.py (scripts/caelestia4) over a planted Quickshell crash folder, with stub coredumpctl,
# systemctl, journalctl and hyprctl; one notification by the exact notify-send argv; only an "ask" line from that
# notification's own process stages the bundle (redacted, fenced), once; the scripted report (stubs/fake) for the
# argv, the scope, the summary, markup in titles, the monitor warning, failed or unreadable reports, the limit of 5
# open notifications, their end after the life time, turning it off mid-report and the report's time limit.
# CrashWatchHost.qml is CrashWatch.qml made a plain type (only its pragma Singleton line and root type changed), so a
# shell start can be made more than once.
#
# Isolation: a temporary shell root holding copies of CrashWatch.qml, handoff.js, safety.js, crash-report.py and
# redact.py with stub Config, Directories, Translation and AssistantHandoff singletons (stubs/); the offscreen Qt
# platform, env -i, a made-up HOME and runtime directory, a private D-Bus session; PATH starting with the stubs, and
# the run refuses (exit 2) unless each stub is the one found. No notification reaches any server; nothing of the real
# home is read. The made-up monitor name and key are put together at run time.
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/crash-watch/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs python3 dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "crash-watch: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-crash-watch.XXXXXX) || exit 2
trap 'pkill -KILL -f "$T/" 2>/dev/null; rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$shell/services/ai" "$shell/modules" "$shell/scripts/caelestia4" "$T/bin" "$T/fake" "$T/cw" "$T/run" \
  "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$here/stubs/modules/." "$shell/modules/"
cp "$here"/stubs/services/*.qml "$shell/services/"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/services/CrashWatch.qml" "$shell/services/"
cp "$II/services/ai/handoff.js" "$II/services/ai/safety.js" "$shell/services/ai/"
cp "$II/scripts/caelestia4/crash-report.py" "$II/scripts/caelestia4/redact.py" "$shell/scripts/caelestia4/"
cp -R "$here/stubs/fake/." "$T/fake/"
cp "$here/stubs/state.py" "$T/state.py"
host="$shell/services/CrashWatchHost.qml"
sed -e '/^pragma Singleton$/d' -e 's/^Singleton {$/Scope {/' "$II/services/CrashWatch.qml" > "$host"
if grep -q '^pragma Singleton$' "$host" || ! grep -q '^Scope {$' "$host"; then
  echo "crash-watch: CrashWatch.qml no longer has the pragma Singleton line and the 'Singleton {' root"; exit 2
fi
cp "$here/stubs/bin/notify-send" "$T/bin/notify-send"
for name in coredumpctl systemctl journalctl hyprctl; do cp "$here/stubs/bin/tool" "$T/bin/$name"; done
chmod +x "$T"/bin/*
# Never a real notification, coredump list, unit list, journal or monitor list: each stub is the one found first
for name in notify-send coredumpctl systemctl journalctl hyprctl; do
  if [[ $(env -i PATH="$T/bin:$PATH" sh -c "command -v $name") != "$T/bin/$name" ]]; then
    echo "crash-watch: the stub $name is not first on PATH"; exit 2
  fi
done

# A Quickshell crash folder from a minute ago, with the sections that must never reach the bundle
monword="ZQMON$((RANDOM % 900 + 100))x" secret="sk-""ant-CWKEY$RANDOM$RANDOM"
crash="$home/.cache/quickshell/crashes/cwtest1"
mkdir -p "$crash"
{
  echo "===== Version Information ====="; echo "Quickshell: 0.0.0-test"; echo
  echo "===== System Information ====="; echo "Hostname: CWSYSMARK"; echo "Display: $monword"; echo
  echo "===== Environment (trimmed) ====="; echo "ANTHROPIC_API_KEY=$secret"; echo
  echo "===== Instance Information ====="; echo "Signal: 11 (SIGSEGV)"; echo
  echo "===== Stacktrace ====="; echo "#0 CWSTACKMARK in main"; echo
  echo "===== Log Tail ====="; echo "CWLOGMARK screen $monword file $home/notes.txt"
} > "$crash/report.txt"
touch -d "@$(( $(date +%s) - 60 ))" "$crash/report.txt"

out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" CW_DIR="$T/cw" CW_REAL="$shell/scripts" CW_FAKE="$T/fake" CW_STATE="$T/state.py" \
  CW_MONWORD="$monword" CW_SECRET="$secret" CW_HOME="$home" \
  QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 300 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${CRASH_WATCH_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
fail=0
grep -E "PASS |FAIL |NOTE " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
grep -q 'LOOP DONE fails=0' <<<"$out" || fail=1
if ! grep -q 'LOOP DONE' <<<"$out"; then
  echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
# Crash text, titles and the planted values are never in the shell's output
if grep -qF -e CWSTACKMARK -e CWLOGMARK -e CWSYSMARK -e "$secret" -e "$monword" -e 'Quickshell crashed' \
    -e 'caelestia4-foo' <<<"$out"; then
  echo "FAIL: crash text or a title is in the shell's output"; fail=1
else echo "ok: no crash text, title or planted value in the shell's output"; fi
# The real crash-report.py never asked coredumpctl for more than the list
if grep -E '^coredumpctl ' "$T/cw/tools.log" | grep -v '^coredumpctl \["list"' >/dev/null; then
  echo "FAIL: coredumpctl was asked for more than its list"; fail=1
else echo "ok: coredumpctl only listed"; fi
if grep -E 'WARN.*CrashWatch(Host)?\.qml' <<<"$out" | sed "s#$T#T#g"; then
  echo "FAIL: CrashWatch.qml has warnings"; fail=1
fi
# (up to 10 s: they are ending; one that was left would run for minutes)
for _ in {1..100}; do pgrep -f "$T/" >/dev/null || break; sleep 0.1; done
if pgrep -f "$T/" >/dev/null; then
  echo "FAIL: a stub process is left: $(pgrep -a -f "$T/" | sed "s#$T#T#g" | sed -n 1,3p)"; fail=1
else echo "ok: no stub process left"; fi

if [[ $fail -eq 0 ]]; then echo "crash-watch tests: OK"; echo "SMOKE OK"
else echo "crash-watch tests: FAILED"; fi
exit $fail
