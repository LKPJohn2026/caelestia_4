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
# An eighth run builds the permission box (box.qml) with stub colours and controls (stubs-box/) and reads back what it
# shows; it needs the Caelestia plugin (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml) and is skipped, with a note,
# without it.
# The runs share nothing and mostly wait, so all of them run at once, and are reported in the order above. Each has a
# folder of its own: its shell, home, runtime folder, the agent's store, stub programs and logs.
#
# Isolation: temporary shell roots holding a copy of services/acp and services/ai with stub singletons (stubs/), the
# offscreen Qt platform (no compositor, no window), env -i, a made-up HOME and runtime directory, a private D-Bus
# session. AcpHost.qml is AcpClient.qml made a plain type (only its pragma Singleton line and root type changed), so
# the reload test can make one and destroy it as a shell reload does. The temporary folder is under /var/tmp, like
# ai-loop's.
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
# Ended early (a time limit), it leaves none of the runs behind: each has $T in its command line
trap 'pkill -KILL -f "$T/" 2>/dev/null; rm -rf -- "$T"' EXIT

# ---- The shell every run starts from a copy of
base="$T/base"
mkdir -p "$base/services/acp" "$base/modules/common/functions" "$base/scripts/caelestia4"
cp -R "$here/stubs/." "$base/"
cp "$II/services/acp/"{AcpClient.qml,acp.js,present.js} "$base/services/acp/"
cp "$II/services/AppLauncher.qml" "$base/services/" # the terminal hand-off starts uwsm-app through it
cp "$II/services/AssistantReview.qml" "$base/services/" && cp -R "$II/services/team" "$base/services/team" # Review, on an agent's reply
sed -e '/^pragma Singleton$/d' -e 's/^Singleton {$/Scope {/' "$II/services/acp/AcpClient.qml" > "$base/services/acp/AcpHost.qml"
if grep -q '^pragma Singleton$' "$base/services/acp/AcpHost.qml" || ! grep -q '^Scope {$' "$base/services/acp/AcpHost.qml"; then
  echo "acp-loop: AcpClient.qml no longer has the pragma Singleton line and the 'Singleton {' root this test changes"; exit 2
fi
cp -R "$II/services/ai" "$base/services/ai"
cp "$II/modules/common/functions/"{StringUtils,FileUtils,ObjectUtils}.qml "$base/modules/common/functions/"
cp "$II/scripts/caelestia4/"{acp-relay.py,shell-mcp.py,settings.py,settings-catalogue.json} "$base/scripts/caelestia4/"
cp tools/tests/acp-stub/stub-agent.py "$T/stub-agent.py" # in $T, so a process left behind is found by its command line

# part NAME: the folder $T/NAME of one run, with a copy of the shell (NAME.qml as its shell.qml), an empty home, runtime
# folder and store, and the stub programs every run finds first on PATH. What a run has of its own is added after it
part() {
  local p="$T/$1" name f
  mkdir -p "$p"/{run,store,bin} "$p/home"/{.config/illogical-impulse,.local/state/quickshell,.cache,.local/share}
  chmod 700 "$p/run"
  cp -R "$base" "$p/shell"
  cp "$here/$1.qml" "$p/shell/shell.qml"
  : > "$p/stub.log"
  for name in systemctl systemd-run notify-send ydotool voxtype; do
    printf '#!/bin/sh\nexit 1\n' > "$p/bin/$name" && chmod 700 "$p/bin/$name" || exit 2
  done
  # Hyprlock (AcpClient's lockProgram): every copy looks for a fake lock program instead, a script under a name no other
  # process has (a script's process name is its file's, cut at 15 characters), so a hyprlock of the desktop running this
  # test changes nothing here. The name is this run's alone: hands.qml starts and ends its fake one while the others run
  local fake_lock="c4lk$$${1:0:3}"
  fake_locks[$1]="$p/bin/$fake_lock"
  printf '#!/bin/sh\n# acp-loop: a stand-in for hyprlock, found by its process name\nwhile :; do sleep 1; done\n' \
    > "$p/bin/$fake_lock" && chmod 755 "$p/bin/$fake_lock" || exit 2
  for f in "$p/shell/services/acp/AcpClient.qml" "$p/shell/services/acp/AcpHost.qml"; do
    sed -i 's/^\(    readonly property string lockProgram: \)"hyprlock"$/\1"'"$fake_lock"'"/' "$f"
    if ! grep -q "^    readonly property string lockProgram: \"$fake_lock\"\$" "$f"; then
      echo "acp-loop: AcpClient.qml no longer has the 'lockProgram: \"hyprlock\"' line this test changes"; exit 2
    fi
  done
}
declare -A fake_locks

# first_on_path NAME PROGRAM...: the PROGRAMs the run NAME finds are its stubs, never the real ones
first_on_path() {
  local bin="$T/$1/bin" tool; shift
  for tool in "$@"; do
    if [[ $(PATH="$bin:$PATH" command -v "$tool") != "$bin/$tool" ]]; then
      echo "acp-loop: the stub $tool is not the first on PATH"; exit 2
    fi
  done
}

# start NAME SECONDS [VAR=VALUE...]: the run NAME in the background, qs offscreen in its made-up home; its output goes to
# $T/NAME/out and its exit status to $T/NAME/status
start() {
  local p="$T/$1" secs=$2; shift 2
  {
    env -i PATH="$p/bin:$PATH" LANG=C.UTF-8 HOME="$p/home" XDG_CONFIG_HOME="$p/home/.config" \
      XDG_STATE_HOME="$p/home/.local/state" XDG_CACHE_HOME="$p/home/.cache" XDG_DATA_HOME="$p/home/.local/share" \
      XDG_RUNTIME_DIR="$p/run" STUB_AGENT="$T/stub-agent.py" STUB_STORE="$p/store" STUB_LOG="$p/stub.log" \
      QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 "$@" \
      dbus-run-session -- timeout "$secs" qs -p "$p/shell" --no-color > "$p/out" 2>&1
    echo $? > "$p/status"
  } &
}

# report NAME WORD PREFIX: a finished run's PASS, FAIL and NOTE lines, and a failure unless it came to its
# "WORD DONE fails=0" line. Its output is left in $got and added to $out
fail=0 out="" got=""
report() {
  got=$(<"$T/$1/out")
  out+=$'\n'"$got"
  [[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$got" | sed "s#$T#T#g"
  grep -E "PASS |FAIL |NOTE " <<<"$got" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e "s/^PASS /ok: $3/"
  if ! grep -q "$2 DONE fails=0" <<<"$got"; then
    fail=1
    if ! grep -q "$2 DONE" <<<"$got"; then
      echo "FAIL: the $1 run did not finish (qs exit $(<"$T/$1/status"))"
      grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$got" | grep -v 'Failed to start IPC server' \
        | sed "s#$T#T#g" | tail -15
    fi
  fi
}

# ---- What each run has of its own
part shell
# While the file $STUB_LOG.slow-mv is there (shell.qml makes it), a file takes a moment to get to its place
printf '#!/bin/sh\n[ ! -e "$STUB_LOG.slow-mv" ] || sleep 0.7\nexec /usr/bin/mv "$@"\n' > "$T/shell/bin/mv" && chmod 755 "$T/shell/bin/mv" || exit 2
part guards

# The stops: the idle stop shortened in this copy only
part stops
idle_ms=3000
sed -i 's/^        interval: 20 \* 60 \* 1000$/        interval: '"$idle_ms"'/' "$T/stops/shell/services/acp/AcpClient.qml"
if ! grep -q "^        interval: $idle_ms\$" "$T/stops/shell/services/acp/AcpClient.qml"; then
  echo "acp-loop: AcpClient.qml no longer has the idle stop's 'interval: 20 * 60 * 1000' line this test changes"; exit 2
fi

# Phase 3, the client's first slice (options.qml): the usage meter, the session's _meta, taint from outside
part options

# Phase 3, the terminal hand-off (terminal.qml). uwsm-app is a stub first on PATH that notes its argv and folder in the
# stub log and runs nothing; the stub agent notes its own end there (STUB_NOTE_EXIT), so their order can be checked
part terminal
cat > "$T/terminal/bin/uwsm-app" <<'STUB'
#!/usr/bin/env bash
# acp-loop's uwsm-app: notes {"_uwsm": argv, "cwd"} in $STUB_LOG and starts nothing
exec python3 -I -c 'import json, os, sys
with open(os.environ["STUB_LOG"], "a", encoding="utf-8") as f:
    f.write(json.dumps({"_uwsm": sys.argv[1:], "cwd": os.getcwd()}) + "\n")' "$@"
STUB
chmod 755 "$T/terminal/bin/uwsm-app"
first_on_path terminal uwsm-app

# Phase 3, computer use and the panic (hands.qml). notify-send, systemctl and hands-stop are stubs first on PATH that
# note their argv in the stub log ({"_notify"|"_systemctl"|"_hands_stop": argv}) and run nothing else (systemctl
# is-active: below); the real systemctl and notify-send are never reached. agent-panic.py runs for real: its pid and
# start-time guards keep it to the test's own agent, and its hands match is a random name only the test's own sleeper
# script has. The runtime folder starts empty, so the client must watch the stamp's folder again once it makes it
part hands
cp "$II/scripts/caelestia4/"{agent-panic.py,team-workers.py,team-room.py} "$T/hands/shell/scripts/caelestia4/"
# The script kills the agent as fast as it can, on a busy machine before the stub agent has noted the answer to the
# request that was open, and hands.qml looks for that answer. So this copy first waits until it is noted (10 s at most;
# an answer that is never sent still fails there)
python3 -I - "$T/hands/shell/scripts/caelestia4/agent-panic.py" <<'PY' || exit 2
import sys
path, start = sys.argv[1], "    folder = runtime_dir()\n    try:\n        epoch = invalidate(folder)\n"
text = open(path, encoding="utf-8").read()
if text.count(start) != 1:
    sys.exit("acp-loop: agent-panic.py starts in another way now: put the wait elsewhere")
wait = """    import json as _json, time as _time
    def _noted():
        with open(os.environ["STUB_LOG"], encoding="utf-8") as f:
            for line in f:
                try:
                    if _json.loads(line)["result"]["outcome"]["outcome"] == "cancelled":
                        return True
                except (ValueError, KeyError, TypeError):
                    pass
        return False
    for _ in range(200):
        if _noted():
            break
        _time.sleep(0.05)
"""
open(path, "w", encoding="utf-8").write(text.replace(start, wait + start))
PY
for stub in notify-send:_notify hands-stop:_hands_stop; do
  cat > "$T/hands/bin/${stub%%:*}" <<STUB
#!/usr/bin/env bash
# acp-loop's ${stub%%:*}: notes {"${stub#*:}": argv} in \$STUB_LOG and does nothing else
exec python3 -I -c 'import json, os, sys
with open(os.environ["STUB_LOG"], "a", encoding="utf-8") as f:
    f.write(json.dumps({"${stub#*:}": sys.argv[1:]}) + "\\n")' "\$@"
STUB
done
# systemctl's is-active (the client asks before it offers "Start ydotool again") is noted as {"_is_active": argv}
# and answers active only while the file $STUB_LOG.ydotool-active exists (hands.qml makes it)
cat > "$T/hands/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
# acp-loop's systemctl: notes {"_systemctl": argv} (or {"_is_active": argv}) in $STUB_LOG and does nothing else
exec python3 -I -c 'import json, os, sys
query = "is-active" in sys.argv[1:]
with open(os.environ["STUB_LOG"], "a", encoding="utf-8") as f:
    f.write(json.dumps({"_is_active" if query else "_systemctl": sys.argv[1:]}) + "\n")
sys.exit(0 if not query or os.path.exists(os.environ["STUB_LOG"] + ".ydotool-active") else 3)' "$@"
STUB
chmod 755 "$T/hands/bin/"{notify-send,hands-stop,systemctl}
cp "$T/terminal/bin/uwsm-app" "$T/hands/bin/"
first_on_path hands notify-send systemctl hands-stop uwsm-app

# Phase 3, the sidebar (chat.qml): the real AiChat.qml with stub widgets (stubs-chat/shell) and a stand-in for the
# Caelestia plugin's Tokens (stubs-chat/imports), the real AssistantHandoff.qml and Dictation.qml, the stub voxtype by
# its full path (and first on PATH, so no bare voxtype reaches the real one), and the hands run's stub systemctl and
# notify-send first on PATH ("Start ydotool again"). agent-panic.py is not in this copy: the chip menu's panic runs
# nothing there
part chat
chat="$T/chat/shell"
cp -R "$here/stubs-chat/shell/." "$chat/"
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
cp "$T/hands/bin/"{notify-send,hands-stop,systemctl,uwsm-app} "$T/chat/bin/"
cp tools/tests/voxtype-stub/voxtype "$T/chat/bin/voxtype"
chmod 755 "$T/chat/bin/voxtype"
mkdir -p "$T/vox" && : > "$T/vox/argv.log"
first_on_path chat voxtype systemctl

# The permission box, built with the installed Caelestia plugin
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
box=
if [[ -e $plugin/Caelestia/qmldir ]]; then
  part box
  box="$T/box/shell"
  cp -R "$here/stubs-box/." "$box/"
  mkdir -p "$box/modules/caelestia/assistant/aiChat"
  cp "$II/modules/caelestia/assistant/aiChat/AcpPermissionBox.qml" "$box/modules/caelestia/assistant/aiChat/"
fi

# ---- All of them at once, then each one's result in turn
start shell 240
start guards 300
start stops 180 IDLE_MS="$idle_ms"
start options 240
start terminal 240 STUB_NOTE_EXIT=1
start hands 300 STUB_NOTE_EXIT=1 FAKE_LOCK="${fake_locks[hands]}"
start chat 300 VOXSTUB_DIR="$T/vox" VOXSTUB_CMD="$T/chat/bin/voxtype" QML_IMPORT_PATH="$here/stubs-chat/imports"
[[ -z $box ]] || start box 60 QML_IMPORT_PATH="$plugin"
wait

report shell LOOP ""
report guards GUARDS "guards: "
report stops STOPS "stops: "
report options OPTIONS "options: "
report terminal TERMINAL "terminal: "
report hands HANDS "hands: "
report chat CHAT "chat: "
# The sidebar's own bindings fail as warnings of its file (but swipeView: end-4's mask names the tab view AiChat sits
# in, which this run does not build); the transcript is never logged
if grep -E 'WARN.*(AiChat|AssistantHandoff)\.qml' <<<"$got" | grep -v 'ReferenceError: swipeView is not defined' \
  | sed "s#$T#T#g" | grep .; then
  echo "FAIL: the chat has warnings"; fail=1
fi
if grep -qF 'TRANSCRIPT words' <<<"$got"; then echo "FAIL: the transcript is in the shell's output"; fail=1; fi
if grep -E '"--(type|paste|clipboard|output)|"setup"|"config"' "$T/vox/argv.log"; then
  echo "FAIL: the stub voxtype was called with an output mode, setup or config"; fail=1
fi

# The agent's notifications and stderr carry the account's email and organisation (the stub's are fake): never logged
if grep -qF -e 'stub.user@example.invalid' -e 'Stub Org' <<<"$out"; then
  echo "FAIL: the stub's email or organisation is in the shell's output"; fail=1
else echo "ok: no email or organisation in the shell's output"; fi
# Every agent ended with its client (the stub, its relay, the child that ignores TERM)
# (up to 10 s: they are ending; one that was left would run for minutes)
for _ in {1..100}; do pgrep -f "$T/" >/dev/null || break; sleep 0.1; done
if pgrep -f "$T/" >/dev/null; then
  echo "FAIL: a process of the test is left: $(pgrep -a -f "$T/" | sed "s#$T#T#g" | sed -n 1,3p)"; fail=1
  pkill -KILL -f "$T/"
else echo "ok: no agent process left"; fi
# A binding of the client that fails shows as a warning of its file
if grep -E 'WARN.*(AcpClient|AcpHost)\.qml' <<<"$out" | sed "s#$T#T#g"; then echo "FAIL: the client has warnings"; fail=1; fi

if [[ -n $box ]]; then
  got=$(<"$T/box/out")
  [[ -n ${ACP_LOOP_DEBUG:-} ]] && printf "%s\n" "$got" | sed "s#$T#T#g"
  grep -E "PASS |FAIL " <<<"$got" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: the permission box: /'
  grep -q 'BOX DONE fails=0' <<<"$got" || { echo "FAIL: the permission box"; grep -E 'ERROR|caused by|is not a type|rror:' <<<"$got" | sed "s#$T#T#g" | tail -10; fail=1; }
  if grep -E 'WARN.*AcpPermissionBox\.qml' <<<"$got" | sed "s#$T#T#g"; then echo "FAIL: the permission box has warnings"; fail=1; fi
else
  echo "NOTE the Caelestia plugin is not in $plugin: the permission box was not built"
fi

if [[ $fail -eq 0 ]]; then echo "acp-loop tests: OK"; echo "SMOKE OK"; else echo "acp-loop tests: FAILED"; fi
exit $fail
