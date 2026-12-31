#!/usr/bin/env bash
# caelestia4: One heavy app at a time, the shell's side, without a desktop, a graphics card or systemd. Three parts:
#   1. In Quickshell, offscreen: the real adapter (modules/caelestia/adapters/GpuTurn.qml), the real starter
#      (modules/caelestia/OneHeavyApp.qml) and the real Nexus > Power & idle page, with a stand-in systemctl that writes
#      down what it is asked, and a state file that the test writes as the watcher would. shell.qml checks: off by
#      default, and then nothing is read; the switch starts and stops the unit, once each, the last choice wins and a
#      start that fails isn't repeated; no state file, an old one, half a one, one that isn't as agreed and a good one;
#      who has the card and who waits, with a name that tries markup and line breaks; each line about the fans, and the
#      setup command when the root part is missing; that the page closed reads nothing.
#   2. scripts/caelestia4/settings.py (the settings command of agents) describes both switches and refuses to change them.
#   3. tools/uwsm-setup.sh in a made-up home, with stand-ins for uwsm and systemctl: gpu-turn is installed, a file of
#      that name that isn't ours stays as it is, the watcher's unit is copied and started again where it runs, never
#      enabled. The launcher and the unit it installs are stand-ins here (the real ones have their own tests,
#      tools/tests/gpu-turn and gpu-turn-watch).
# Isolation: a temporary copy of the shell, the offscreen Qt platform, env -i, a made-up HOME and runtime directory, a
# private D-Bus. Run by tools/ci-qml.sh (QMLRUN); prints "SMOKE OK" when all passed.
# Usage: tools/tests/gpu-turn-ui/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout python3; do
  command -v "$tool" >/dev/null || { echo "gpu-turn-ui: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "gpu-turn-ui: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-gpu-turn-ui.XXXXXX") || exit 2
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { # check WHAT GOT WANT
  if [[ $2 == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: '$2', not '$3'"; fail=1; fi
}

# ---- 1. the shell
shell=$T/shell
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
cp "$here/shell.qml" "$shell/shell.qml"
# A PanelWindow needs a compositor even to load: end4pc-load's stand-in, in the copy only (none of them is made here)
for f in services/Idle.qml modules/caelestia/adapters/NotifData.qml modules/caelestia/components/containers/StyledWindow.qml; do
  sed -i -E 's/^([[:space:]]*)PanelWindow \{/\1TestPanelWindow {/' "$shell/$f"
  cp "$here/../end4pc-load/stubs/modules/end4pc/widgets/TestPanelWindow.qml" "$shell/$(dirname "$f")/"
done
# The root part's stamp, in the copy only: a made-up place
adapter=$shell/modules/caelestia/adapters/GpuTurn.qml
sed -i 's#"/usr/local/lib/caelestia4/fans-full.stamp"#Quickshell.env("T_STAMP")#' "$adapter"
if grep -q '"/usr/\|"/run/' "$adapter"; then echo "FAIL: the adapter names another place of the system"; fail=1; fi
mkdir -p "$T/bin"
# What it is asked, a line each; slow and failing when the test says so
cat >"$T/bin/systemctl" <<'STUB'
#!/bin/sh
echo "$*" >>"$T_DIR/systemctl.log"
[ ! -e "$T_DIR/slow" ] || sleep 0.3
[ ! -e "$T_DIR/fail" ] || { echo "Failed to start $4: Unit $4 not found." >&2; exit 5; }
STUB
chmod +x "$T/bin/systemctl"
# The update check, in the copy only: it says that it was asked. It must not be while the fans' switch is off
cat >"$shell/modules/caelestia/utils/scripts/system.py" <<'STUB'
#!/bin/sh
echo "$*" >>"$T_DIR/updates.log"
echo '{}'
STUB
chmod +x "$shell/modules/caelestia/utils/scripts/system.py"

qs_case() { # qs_case NAME [CONFIG]: one shell, with its own home; its log is $T/NAME/log
  local c=$T/$1
  mkdir -p "$c"/{run,home/.config/illogical-impulse,home/.local/state,home/.local/share,home/.cache}; chmod 700 "$c/run"
  : >"$c/systemctl.log"
  [[ -z ${2:-} ]] || printf '%s\n' "$2" >"$c/home/.config/illogical-impulse/config.json"
  env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$c/home" XDG_CONFIG_HOME="$c/home/.config" XDG_STATE_HOME="$c/home/.local/state" \
    XDG_CACHE_HOME="$c/home/.cache" XDG_DATA_HOME="$c/home/.local/share" XDG_RUNTIME_DIR="$c/run" T_DIR="$c" T_CASE="$1" \
    T_STAMP="$c/lib/fans-full.stamp" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 QML_IMPORT_PATH="$plugin" \
    dbus-run-session -- timeout 150 qs -p "$shell" --no-color >"$c/log" 2>&1
  local status=$?
  grep -oE '(ok|FAIL): .*' "$c/log"
  grep -q 'GPUTURN DONE fails=0' "$c/log" || { echo "FAIL: $1: not all passed (qs exit $status)"; fail=1
    grep -E 'ERROR|caused by|is not a type|rror:' "$c/log" | sed "s#$T#T#g" | sort -u | tail -15; }
}

# A state from before the shell, which it must not read while the switch is off
mkdir -p "$T/whole/run/caelestia4/gpu-turn"
printf '{"v":1,"at":%s,"holder":null,"heavy":[],"waiting":[],"ollama":"open","fans":{"state":"off","gpu":[0,2],"board":[0,3],"why":""}}\n' \
  "$(date +%s)" >"$T/whole/run/caelestia4/gpu-turn/state.json"
qs_case whole
qs_case started '{"caelestia": {"games": {"oneHeavyApp": true}}}'
check "the fans' switch off: no update check is started for the setup command" "$(cat "$T/started/updates.log" 2>/dev/null)" ""
check "on, for its folder: it is (so the check above sees one)" "$([[ -s $T/whole/updates.log ]] && echo asked)" asked

# The one warning there may be: the start that the test lets fail, said once
warned=$(cat "$T"/*/log | grep -E '(WARN|ERROR).*(GpuTurn|OneHeavyApp|PowerPage)' | sed "s#$T#T#g" | sort -u)
check "the files under test warn only of the start that failed" "$(grep -vc 'OneHeavyApp: systemctl --user start caelestia4-gpu-turn.service failed (5)' <<<"$warned")" 0
[[ $warned != *$'\n'* ]] || { echo "$warned"; }
check "and say what systemd said" "$(grep -c 'Unit caelestia4-gpu-turn.service not found' <<<"$warned")" 1

# ---- 2. an agent can read both switches and change neither
home=$T/agent
mkdir -p "$home/.config/illogical-impulse"
echo '{"caelestia": {"games": {"oneHeavyApp": false, "fansFull": false}}}' >"$home/.config/illogical-impulse/config.json"
before=$(<"$home/.config/illogical-impulse/config.json")
settings() { env -i PATH="$PATH" HOME="$home" LC_ALL=C.UTF-8 CAELESTIA4_SETTINGS_WAIT=0 python3 -I "$II/scripts/caelestia4/settings.py" "$@" 2>&1; }
for key in oneHeavyApp fansFull; do
  out=$(settings describe "e4:caelestia.games.$key"); check "settings.py knows e4:caelestia.games.$key" "$?" 0
  [[ $out == *"power"* ]] || { echo "FAIL: its page isn't named: $out"; fail=1; }
  for how in "set e4:caelestia.games.$key true" "reset e4:caelestia.games.$key"; do
    read -ra words <<<"$how"
    out=$(settings "${words[@]}"); status=$?
    check "$how: refused" "$status" 1
    check "$how: as a protected option, with the page to change it on" "$(grep -c 'it is protected.*Change it in Nexus (Super+I), page power' <<<"$out")" 1
  done
done
check "the file is as it was" "$(<"$home/.config/illogical-impulse/config.json")" "$before"
check "the fans' switch needs the first one" "$(settings describe e4:caelestia.games.fansFull | grep -c 'requires: *e4:caelestia.games.oneHeavyApp = true')" 1

# ---- 3. tools/uwsm-setup.sh, from a made-up clone: the tool itself, what it copies, and stand-ins for the launcher and
# the watcher's unit, which are made elsewhere
clone=$T/clone
mkdir -p "$clone/tools" "$clone/dots/.config/quickshell/ii/scripts/caelestia4" "$clone/dots-extra/gpu-turn" "$T/tools" "$T/stubs"
cp tools/uwsm-setup.sh tools/lib-require-dot-config.sh "$clone/tools/"
cp -R dots/.config/uwsm dots/.config/systemd dots/.config/xdg-terminals.list "$clone/dots/.config/"
cp -R dots-extra/uwsm "$clone/dots-extra/"
cp "$II/scripts/caelestia4/shell-guard.sh" "$clone/dots/.config/quickshell/ii/scripts/caelestia4/"
printf '#!/bin/sh\n# caelestia4: a stand-in for the launcher, version 2\nexec "$@"\n' >"$clone/dots-extra/gpu-turn/gpu-turn"
printf '[Unit]\nDescription=a stand-in for the watcher\n' >"$clone/dots/.config/systemd/user/caelestia4-gpu-turn.service"
for name in bash sed grep install mkdir cat basename dirname readlink realpath rm rmdir env; do
  ln -s "$(command -v "$name")" "$T/tools/$name"
done
for name in uwsm uwsm-app; do printf '#!/bin/sh\n' >"$T/stubs/$name"; done
# shellcheck disable=SC2016 # (the stand-in's own variables)
printf '#!/bin/sh\necho "$@" >>"$LOG"\n' >"$T/stubs/systemctl"
chmod +x "$T/stubs/"*
setup() { # setup HOME: 0 when it ran through
  mkdir -p "$1"
  : >"$T/setup.log"
  env -i PATH="$T/stubs:$T/tools" HOME="$1" LOG="$T/setup.log" bash "$clone/tools/uwsm-setup.sh" >"$T/setup.out" 2>&1 || { tail -5 "$T/setup.out"; return 1; }
}
installed() { [[ -f $1/.local/bin/gpu-turn && -x $1/.local/bin/gpu-turn ]] && cmp -s "$clone/dots-extra/gpu-turn/gpu-turn" "$1/.local/bin/gpu-turn" && echo yes; }

h=$T/h1
setup "$h"; check "a new home: the setup runs through" "$?" 0
check "gpu-turn is installed, and can be run" "$(installed "$h")" yes
check "the watcher's unit is copied" "$(cmp -s "$clone/dots/.config/systemd/user/caelestia4-gpu-turn.service" "$h/.config/systemd/user/caelestia4-gpu-turn.service" && echo yes)" yes
check "one that runs is started again" "$(grep -cx -- '--user try-restart caelestia4-gpu-turn.service' "$T/setup.log")" 1
check "it is never enabled or started" "$(grep 'gpu-turn' "$T/setup.log" | grep -vcx -- '--user try-restart caelestia4-gpu-turn.service')" 0
check "after the units were read again" "$(grep -n 'daemon-reload\|try-restart' "$T/setup.log" | tail -1 | grep -c try-restart)" 1

printf '#!/bin/sh\n# caelestia4: a stand-in for the launcher, version 1\n' >"$h/.local/bin/gpu-turn"
setup "$h"; check "an older one of ours is replaced" "$(installed "$h")" yes

h=$T/h2
mkdir -p "$h/.local/bin"
printf '#!/bin/sh\necho "another program with the same name"\n' >"$h/.local/bin/gpu-turn"
other=$(<"$h/.local/bin/gpu-turn")
setup "$h"; check "another program's gpu-turn: the setup runs through" "$?" 0
check "and that file stays as it is" "$(<"$h/.local/bin/gpu-turn")" "$other"
check "which the setup says" "$(grep -c "kept $h/.local/bin/gpu-turn" "$T/setup.out")" 1

# Where mv is there, the new one comes by rename and nothing is left beside it
ln -s "$(command -v mv)" "$T/tools/mv"
h=$T/h3
mkdir -p "$h/.local/bin"
printf '#!/bin/sh\n# caelestia4: a stand-in for the launcher, version 1\n' >"$h/.local/bin/gpu-turn"
setup "$h"; check "with mv: replaced" "$(installed "$h")" yes
check "and nothing else is left in ~/.local/bin" "$(ls -A "$h/.local/bin")" gpu-turn

rm "$clone/dots-extra/gpu-turn/gpu-turn"
h=$T/h4
setup "$h"; check "a clone without the launcher: the setup still runs through" "$?" 0
check "and installs none" "$([[ -e $h/.local/bin/gpu-turn ]] && echo there)" ""

if [[ $fail -eq 0 ]]; then echo "gpu-turn-ui tests: OK"; echo "SMOKE OK"; else echo "gpu-turn-ui tests: FAILED"; fi
exit $fail
