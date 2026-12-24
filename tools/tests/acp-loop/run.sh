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
# A fourth run (options.qml) checks Phase 3's usage meter, the session's _meta (ask and deny rules, bypass off) on
# new, load and resume, the restart when the computer-use options change, taint from outside (addTaint), and a stop and
# a new start while the first start still makes its folders (one agent, that answers).
# A fifth run (terminal.qml) checks the terminal hand-off (handOffToTerminal) and /load of a handed-off session, with
# a stub uwsm-app first on PATH (it only notes its argv) and the CLI's registry as files in the made-up HOME.
# A sixth run (hands.qml) checks computer use and the panic: panic.json, the hands box, the refusals (locked screen,
# outside text), no breach on a load's replay or a denied call, the breach that stops the agent, and panic() with the
# real agent-panic.py against the test's own processes, with stub notify-send, systemctl and hands-stop first on PATH.
# A seventh run (chat.qml) builds the sidebar's chat (AiChat.qml) with stub widgets and the real AssistantHandoff.qml
# and Dictation.qml: hand-offs pre-filled and tainting their send, /clipboard, /terminal, the usage pill, the computer
# use chips and the agent's actions, and the mic button against the stub voxtype (tools/tests/voxtype-stub).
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
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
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
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/services/acp/"{AcpClient.qml,acp.js,present.js} "$shell/services/acp/"
cp "$II/services/AppLauncher.qml" "$shell/services/" # the terminal hand-off starts uwsm-app through it
cp "$II/services/AssistantReview.qml" "$shell/services/" && cp -R "$II/services/team" "$shell/services/team" # Review, on an agent's reply
sed -e '/^pragma Singleton$/d' -e 's/^Singleton {$/Scope {/' "$II/services/acp/AcpClient.qml" > "$shell/services/acp/AcpHost.qml"
if grep -q '^pragma Singleton$' "$shell/services/acp/AcpHost.qml" || ! grep -q '^Scope {$' "$shell/services/acp/AcpHost.qml"; then
  echo "acp-loop: AcpClient.qml no longer has the pragma Singleton line and the 'Singleton {' root this test changes"; exit 2
fi
# Hyprlock (AcpClient's lockProgram): every copy looks for a fake lock program instead, a script under a name no other
# process has (a script's process name is its file's), so a hyprlock of the desktop running this test changes nothing
# here, and hands.qml starts and ends the fake one itself
fake_lock=c4fakelock
mkdir -p "$T/bin"
for name in systemctl systemd-run notify-send ydotool voxtype; do
  printf '#!/bin/sh\nexit 1\n' > "$T/bin/$name" && chmod 700 "$T/bin/$name" || exit 2
done
printf '#!/bin/sh\n# acp-loop: a stand-in for hyprlock, found by its process name\nwhile :; do sleep 1; done\n' \
  > "$T/bin/$fake_lock" && chmod 755 "$T/bin/$fake_lock" || exit 2
for f in "$shell/services/acp/AcpClient.qml" "$shell/services/acp/AcpHost.qml"; do
  sed -i 's/^\(    readonly property string lockProgram: \)"hyprlock"$/\1"'"$fake_lock"'"/' "$f"
  if ! grep -q "^    readonly property string lockProgram: \"$fake_lock\"\$" "$f"; then
    echo "acp-loop: AcpClient.qml no longer has the 'lockProgram: \"hyprlock\"' line this test changes"; exit 2
  fi
done
cp -R "$II/services/ai" "$shell/services/ai"
cp "$II/modules/common/functions/"{StringUtils,FileUtils,ObjectUtils}.qml "$shell/modules/common/functions/"
cp "$II/scripts/caelestia4/"{acp-relay.py,shell-mcp.py,settings.py,settings-catalogue.json} "$shell/scripts/caelestia4/"
cp tools/tests/acp-stub/stub-agent.py "$T/stub-agent.py" # in $T, so a process left behind is found by its command line
: > "$T/stub.log"

run_qs() { # run_qs ROOT SECONDS [VAR=VALUE...]: qs offscreen in the made-up home, its output on stdout
  local root=$1 secs=$2; shift 2
  env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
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
cp -R "$shell" "$guards"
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
cp -R "$shell" "$stops"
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

# Phase 3, the client's first slice (options.qml): the usage meter, the session's _meta, taint from outside
opts="$T/options"
cp -R "$shell" "$opts"
cp "$here/options.qml" "$opts/shell.qml"
rm -rf "$home/.local/state/quickshell/user/ai/acp" "$home/.config/caelestia" "$T/store" && mkdir "$T/store"
: > "$T/options-stub.log"
oout=$(run_qs "$opts" 240 STUB_LOG="$T/options-stub.log"); status=$?
[[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$oout" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$oout" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: options: /'
if ! grep -q 'OPTIONS DONE fails=0' <<<"$oout"; then
  fail=1
  if ! grep -q 'OPTIONS DONE' <<<"$oout"; then
    echo "FAIL: the options run did not finish (qs exit $status)"
    grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$oout" | grep -v 'Failed to start IPC server' \
      | sed "s#$T#T#g" | tail -15
  fi
fi
out+=$'\n'"$oout"

# Phase 3, the terminal hand-off (terminal.qml). uwsm-app is a stub first on PATH that notes its argv and folder in the
# stub log and runs nothing; the stub agent notes its own end there (STUB_NOTE_EXIT), so their order can be checked
term="$T/terminal"
cp -R "$shell" "$term"
cp "$here/terminal.qml" "$term/shell.qml"
mkdir -p "$T/bin"
cat > "$T/bin/uwsm-app" <<'STUB'
#!/usr/bin/env bash
# acp-loop's uwsm-app: notes {"_uwsm": argv, "cwd"} in $STUB_LOG and starts nothing
exec python3 -I -c 'import json, os, sys
with open(os.environ["STUB_LOG"], "a", encoding="utf-8") as f:
    f.write(json.dumps({"_uwsm": sys.argv[1:], "cwd": os.getcwd()}) + "\n")' "$@"
STUB
chmod 755 "$T/bin/uwsm-app"
if [[ $(PATH="$T/bin:$PATH" command -v uwsm-app) != "$T/bin/uwsm-app" ]]; then
  echo "acp-loop: the stub uwsm-app is not the first on PATH"; exit 2
fi
rm -rf "$home/.local/state/quickshell/user/ai/acp" "$home/.config/caelestia" "$home/.claude" "$T/store"
mkdir "$T/store"
: > "$T/terminal-stub.log"
tout=$(PATH="$T/bin:$PATH" run_qs "$term" 240 STUB_LOG="$T/terminal-stub.log" STUB_NOTE_EXIT=1); status=$?
[[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$tout" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$tout" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: terminal: /'
if ! grep -q 'TERMINAL DONE fails=0' <<<"$tout"; then
  fail=1
  if ! grep -q 'TERMINAL DONE' <<<"$tout"; then
    echo "FAIL: the terminal run did not finish (qs exit $status)"
    grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$tout" | grep -v 'Failed to start IPC server' \
      | sed "s#$T#T#g" | tail -15
  fi
fi
out+=$'\n'"$tout"

# Phase 3, computer use and the panic (hands.qml). notify-send, systemctl and hands-stop are stubs first on PATH that
# note their argv in the stub log ({"_notify"|"_systemctl"|"_hands_stop": argv}) and run nothing else (systemctl
# is-active: below); the real systemctl and notify-send are never reached. agent-panic.py runs for real: its pid and
# start-time guards keep it to the test's own agent, and its hands match is a random name only the test's own sleeper
# script has. The runtime folder starts empty, so the client must watch the stamp's folder again once it makes it
hands="$T/hands"
cp -R "$shell" "$hands"
cp "$here/hands.qml" "$hands/shell.qml"
cp "$II/scripts/caelestia4/"{agent-panic.py,team-workers.py,team-room.py} "$hands/scripts/caelestia4/"
for stub in notify-send:_notify systemctl:_systemctl hands-stop:_hands_stop; do
  cat > "$T/bin/${stub%%:*}" <<STUB
#!/usr/bin/env bash
# acp-loop's ${stub%%:*}: notes {"${stub#*:}": argv} in \$STUB_LOG and does nothing else
exec python3 -I -c 'import json, os, sys
with open(os.environ["STUB_LOG"], "a", encoding="utf-8") as f:
    f.write(json.dumps({"${stub#*:}": sys.argv[1:]}) + "\\n")' "\$@"
STUB
  chmod 755 "$T/bin/${stub%%:*}"
  if [[ $(PATH="$T/bin:$PATH" command -v "${stub%%:*}") != "$T/bin/${stub%%:*}" ]]; then
    echo "acp-loop: the stub ${stub%%:*} is not the first on PATH"; exit 2
  fi
done
# systemctl's is-active (the client asks before it offers "Start ydotool again") is noted as {"_is_active": argv}
# and answers active only while the file $STUB_LOG.ydotool-active exists (hands.qml makes it)
cat > "$T/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
# acp-loop's systemctl: notes {"_systemctl": argv} (or {"_is_active": argv}) in $STUB_LOG and does nothing else
exec python3 -I -c 'import json, os, sys
query = "is-active" in sys.argv[1:]
with open(os.environ["STUB_LOG"], "a", encoding="utf-8") as f:
    f.write(json.dumps({"_is_active" if query else "_systemctl": sys.argv[1:]}) + "\n")
sys.exit(0 if not query or os.path.exists(os.environ["STUB_LOG"] + ".ydotool-active") else 3)' "$@"
STUB
rm -rf "$home/.local/state/quickshell/user/ai/acp" "$home/.config/caelestia" "$home/.claude" "$T/store" \
  "$T/run/caelestia4-temp"
mkdir "$T/store"
: > "$T/hands-stub.log"
hout=$(PATH="$T/bin:$PATH" run_qs "$hands" 300 STUB_LOG="$T/hands-stub.log" STUB_NOTE_EXIT=1 \
  FAKE_LOCK="$T/bin/$fake_lock"); status=$?
[[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$hout" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$hout" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: hands: /'
if ! grep -q 'HANDS DONE fails=0' <<<"$hout"; then
  fail=1
  if ! grep -q 'HANDS DONE' <<<"$hout"; then
    echo "FAIL: the hands run did not finish (qs exit $status)"
    grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$hout" | grep -v 'Failed to start IPC server' \
      | sed "s#$T#T#g" | tail -15
  fi
fi
out+=$'\n'"$hout"

# Phase 3, the sidebar (chat.qml): the real AiChat.qml with stub widgets (stubs-chat/shell) and a stand-in for the
# Caelestia plugin's Tokens (stubs-chat/imports), the real AssistantHandoff.qml and Dictation.qml, the stub voxtype by
# its full path (and first on PATH, so no bare voxtype reaches the real one), and the hands run's stub systemctl first
# on PATH ("Start ydotool again"). agent-panic.py is not in this copy: the chip menu's panic runs nothing there
chat="$T/chat"
cp -R "$shell" "$chat"
cp -R "$here/stubs-chat/shell/." "$chat/"
cp "$here/chat.qml" "$chat/shell.qml"
# Two qualified fakes in this copy only. Record the controller's exact
# assignments at the dispatch boundary. team-http-loop checks both wires.
cp "$here/../review-send/stubs/services/KeyringStorage.qml" "$chat/services/"
sed -i '/^    id: root$/a\    property var recorded: []
s/httpQualified: false/httpQualified: true/
s/geminiQualified: false/geminiQualified: true/
 /if (!plan.ok) return plan;/a\        recorded = recorded.concat(plan.assignments); return { ok: true };
' "$chat/services/team/TeamController.qml"
cp "$II/services/"{AssistantHandoff.qml,Dictation.qml} "$chat/services/"
cp "$II/modules/common/functions/"{Fuzzy.qml,fuzzysort.js} "$chat/modules/common/functions/"
cp "$II/modules/caelestia/assistant/AiChat.qml" "$chat/modules/caelestia/assistant/"
cp -R "$II/modules/caelestia/assistant/chat" "$chat/modules/caelestia/assistant/" # its chips (ChipScroller, QuickChip)
mkdir -p "$chat/modules/caelestia/bar/components" # the dictation key's live name (agentStatus.js bindName)
cp "$II/modules/caelestia/bar/components/agentStatus.js" "$chat/modules/caelestia/bar/components/"
if [[ -e $chat/scripts/caelestia4/agent-panic.py ]]; then
  echo "acp-loop: agent-panic.py is in the chat run's copy"; exit 2
fi
cp tools/tests/voxtype-stub/voxtype "$T/bin/voxtype"
chmod 755 "$T/bin/voxtype"
mkdir -p "$T/vox" && : > "$T/vox/argv.log"
for tool in voxtype systemctl; do
  if [[ $(PATH="$T/bin:$PATH" command -v "$tool") != "$T/bin/$tool" ]]; then
    echo "acp-loop: the stub $tool is not the first on PATH"; exit 2
  fi
done
rm -rf "$home/.local/state/quickshell/user/ai/acp" "$home/.config/caelestia" "$home/.claude" "$T/store"
mkdir "$T/store"
: > "$T/chat-stub.log"
cout=$(PATH="$T/bin:$PATH" run_qs "$chat" 300 STUB_LOG="$T/chat-stub.log" VOXSTUB_DIR="$T/vox" \
  VOXSTUB_CMD="$T/bin/voxtype" QML_IMPORT_PATH="$here/stubs-chat/imports"); status=$?
[[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$cout" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$cout" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: chat: /'
if ! grep -q 'CHAT DONE fails=0' <<<"$cout"; then
  fail=1
  if ! grep -q 'CHAT DONE' <<<"$cout"; then
    echo "FAIL: the chat run did not finish (qs exit $status)"
    grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$cout" | grep -v 'Failed to start IPC server' \
      | sed "s#$T#T#g" | tail -15
  fi
fi
# The sidebar's own bindings fail as warnings of its file (but swipeView: end-4's mask names the tab view AiChat sits
# in, which this run does not build); the transcript is never logged
if grep -E 'WARN.*(AiChat|AssistantHandoff)\.qml' <<<"$cout" | grep -v 'ReferenceError: swipeView is not defined' \
  | sed "s#$T#T#g" | grep .; then
  echo "FAIL: the chat has warnings"; fail=1
fi
if grep -qF 'TRANSCRIPT words' <<<"$cout"; then echo "FAIL: the transcript is in the shell's output"; fail=1; fi
if grep -E '"--(type|paste|clipboard|output)|"setup"|"config"' "$T/vox/argv.log"; then
  echo "FAIL: the stub voxtype was called with an output mode, setup or config"; fail=1
fi
out+=$'\n'"$cout"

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
  cp -R "$shell" "$box"
  cp -R "$here/stubs-box/." "$box/"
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
