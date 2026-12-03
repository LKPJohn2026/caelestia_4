#!/usr/bin/env bash
# caelestia4: the agent backend (services/acp/AcpClient.qml) run for real in Quickshell without a desktop. The node
# tests (acp, acp-client) run the protocol and the decisions; this runs the client itself, with its Process, FileView
# and Timer objects, against the stub agent (tools/tests/acp-stub) under the real relay (acp-relay.py) and with the
# real shell-mcp.py and settings.py: the start and its mode, replies, thoughts, permission requests (No, Yes, withdrawn,
# "always" while tainted), Stop and a Stop the agent ignores, unknown requests, huge lines, sign-in and refusal, a
# bypass mode set by the agent, the shell's settings tool with and without the user's approval, the session index,
# load, resume and an unknown stored id, protocol version 2, the local-only policy, and a reload (shell.qml).
# A second run (guards.qml) checks the guards a review asked for: the adapter's exit-plan bypass options, a turn the
# agent moves to bypass itself, one request per tool call, an approval and a Stop at once, a deleted tool message
# asked about, the AI policy changed while the agent runs, the session's cap, a start mode that does not take, and a
# mode option with no category.
# A third run (stops.qml) uses a copy whose idle stop is cut from 20 minutes to IDLE_MS (a sed on the copied
# AcpClient.qml only) and a stub that sends notifications on its own: the idle stop and its line, none during a turn
# or an open question, a sign-in error that stops the agent, and a prompt too long for the relay's line cap.
#
# Isolation: a temporary shell root holding a copy of services/acp and services/ai with stub singletons (stubs/), the
# offscreen Qt platform (no compositor, no window), env -i, a made-up HOME and runtime directory, a private D-Bus
# session. AcpHost.qml is AcpClient.qml made a plain type (only its pragma Singleton line and root type changed), so
# the reload test can make one and destroy it as a shell reload does. The temporary folder is under /var/tmp, like
# ai-loop's.
# A second run builds the permission box (box.qml) with stub colours and controls (stubs-box/) and reads back what it
# shows; it needs the Caelestia plugin (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml) and is skipped, with a note,
# without it.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell. Prints "SMOKE OK" when all passed.
# Usage: tools/tests/acp-loop/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs python3 dbus-run-session timeout ps; do
  command -v "$tool" >/dev/null || { echo "acp-loop: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-acp-loop.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$shell/services/acp" "$shell/modules/common/functions" "$shell/scripts/caelestia4" "$T/run" "$T/store" \
  "$home"/{.config/illogical-impulse,.local/state/quickshell,.cache,.local/share}
chmod 700 "$T/run"
cp -r "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/services/acp/"{AcpClient.qml,acp.js,present.js} "$shell/services/acp/"
sed -e '/^pragma Singleton$/d' -e 's/^Singleton {$/Scope {/' "$II/services/acp/AcpClient.qml" > "$shell/services/acp/AcpHost.qml"
if grep -q '^pragma Singleton$' "$shell/services/acp/AcpHost.qml" || ! grep -q '^Scope {$' "$shell/services/acp/AcpHost.qml"; then
  echo "acp-loop: AcpClient.qml no longer has the pragma Singleton line and the 'Singleton {' root this test changes"; exit 2
fi
cp -r "$II/services/ai" "$shell/services/ai"
cp "$II/modules/common/functions/"{StringUtils,FileUtils,ObjectUtils}.qml "$shell/modules/common/functions/"
cp "$II/scripts/caelestia4/"{acp-relay.py,shell-mcp.py,settings.py,settings-catalogue.json} "$shell/scripts/caelestia4/"
cp tools/tests/acp-stub/stub-agent.py "$T/stub-agent.py" # in $T, so a process left behind is found by its command line
: > "$T/stub.log"

run_qs() { # run_qs ROOT SECONDS [VAR=VALUE...]: qs offscreen in the made-up home, its output on stdout
  local root=$1 secs=$2; shift 2
  env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" \
    STUB_AGENT="$T/stub-agent.py" STUB_STORE="$T/store" QT_QPA_PLATFORM=offscreen \
    QS_DISABLE_CRASH_HANDLER=1 "$@" dbus-run-session -- timeout "$secs" qs -p "$root" --no-color 2>&1
}

fail=0
out=$(run_qs "$shell" 240 STUB_LOG="$T/stub.log"); status=$?
[[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
grep -q 'LOOP DONE fails=0' <<<"$out" || fail=1
if ! grep -q 'LOOP DONE' <<<"$out"; then
  echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15
fi
# The guards, in a fresh home and store
guards="$T/guards"
cp -r "$shell" "$guards"
cp "$here/guards.qml" "$guards/shell.qml"
rm -rf "$home/.local/state/quickshell/user/ai/acp" "$home/.config/caelestia" "$T/store" && mkdir "$T/store"
: > "$T/guards-stub.log"
gout=$(run_qs "$guards" 300 STUB_LOG="$T/guards-stub.log"); status=$?
[[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$gout" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$gout" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: guards: /'
if ! grep -q 'GUARDS DONE fails=0' <<<"$gout"; then
  fail=1
  grep -q 'GUARDS DONE' <<<"$gout" || { echo "FAIL: the guards run did not finish (qs exit $status)"; grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$gout" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15; }
fi
out+=$'\n'"$gout"

# The stops: the idle stop shortened in this copy only
stops="$T/stops"
cp -r "$shell" "$stops"
cp "$here/stops.qml" "$stops/shell.qml"
idle_ms=3000
sed -i 's/^        interval: 20 \* 60 \* 1000$/        interval: '"$idle_ms"'/' "$stops/services/acp/AcpClient.qml"
if ! grep -q "^        interval: $idle_ms\$" "$stops/services/acp/AcpClient.qml"; then
  echo "acp-loop: AcpClient.qml no longer has the idle stop's 'interval: 20 * 60 * 1000' line this test changes"; exit 2
fi
rm -rf "$home/.local/state/quickshell/user/ai/acp" "$home/.config/caelestia" "$T/store" && mkdir "$T/store"
: > "$T/stops-stub.log"
sout=$(run_qs "$stops" 180 STUB_LOG="$T/stops-stub.log" IDLE_MS="$idle_ms"); status=$?
[[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$sout" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$sout" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: stops: /'
if ! grep -q 'STOPS DONE fails=0' <<<"$sout"; then
  fail=1
  grep -q 'STOPS DONE' <<<"$sout" || { echo "FAIL: the stops run did not finish (qs exit $status)"; grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$sout" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15; }
fi
out+=$'\n'"$sout"

# The agent's notifications and stderr carry the account's email and organisation (the stub's are fake): never logged
if grep -qF -e 'stub.user@example.invalid' -e 'Stub Org' <<<"$out"; then
  echo "FAIL: the stub's email or organisation is in the shell's output"; fail=1
else echo "ok: no email or organisation in the shell's output"; fi
# Every agent ended with its client (the stub, its relay, the child that ignores TERM)
sleep 1
if pgrep -f "$T/" >/dev/null; then
  echo "FAIL: a process of the test is left: $(pgrep -a -f "$T/" | sed "s#$T#T#g" | head -3)"; fail=1
  pkill -KILL -f "$T/"
else echo "ok: no agent process left"; fi
# A binding of the client that fails shows as a warning of its file
if grep -E 'WARN.*(AcpClient|AcpHost)\.qml' <<<"$out" | sed "s#$T#T#g"; then echo "FAIL: the client has warnings"; fail=1; fi

# The permission box, built with the installed Caelestia plugin
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
if [[ -e $plugin/Caelestia/qmldir ]]; then
  box="$T/box"
  cp -r "$shell" "$box"
  cp -r "$here/stubs-box/." "$box/"
  mkdir -p "$box/modules/caelestia/assistant/aiChat"
  cp "$II/modules/caelestia/assistant/aiChat/AcpPermissionBox.qml" "$box/modules/caelestia/assistant/aiChat/"
  cp "$here/box.qml" "$box/shell.qml"
  rm -rf "$home/.local/state/quickshell/user/ai/acp" "$T/store" && mkdir "$T/store"
  : > "$T/box-stub.log"
  out=$(run_qs "$box" 60 STUB_LOG="$T/box-stub.log" QML_IMPORT_PATH="$plugin")
  [[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
  grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: the permission box: /'
  grep -q 'BOX DONE fails=0' <<<"$out" || { echo "FAIL: the permission box"; grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | sed "s#$T#T#g" | tail -10; fail=1; }
  if grep -E 'WARN.*AcpPermissionBox\.qml' <<<"$out" | sed "s#$T#T#g"; then echo "FAIL: the permission box has warnings"; fail=1; fi
else
  echo "NOTE the Caelestia plugin is not in $plugin: the permission box was not built"
fi

if [[ $fail -eq 0 ]]; then echo "acp-loop tests: OK"; echo "SMOKE OK"; else echo "acp-loop tests: FAILED"; fi
exit $fail
