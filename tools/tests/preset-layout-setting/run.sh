#!/usr/bin/env bash
# caelestia4: "Use its layout too" (background.usePresetLayout): a preset changes the look, its bar and dock come only
# with the setting on. The real End4PcState, Presets page, Preset bar page and preset-import.py, offscreen, each case in
# a made-up home of its own (shell.qml says what it prints):
#   - an end-4 user's config.json (panelFamily "ii" is end-4's default) never shows end-4's bar, not for a moment, and
#     turning the setting on with no preset applied doesn't either;
#   - a config an older version left with a preset's bar up starts with that bar, the Caelestia bar never showing, and
#     the setting is on; turned off, the Caelestia bar is there at once; turned on again, the preset's bar; neither
#     changes any other setting; the next preset and undo follow it, and presets off is the Caelestia bar;
#   - a preset applied on a new install leaves the Caelestia bar until the setting is turned on, and so does the next;
#   - an older version's config with presets off: the Caelestia bar, and the setting on for when they are on again;
#   - when preset-import.py can't say which it was, or doesn't come back, the Caelestia bar, never a screen left
#     without one; the setting turned on meanwhile is kept, and asks again;
#   - a config.json that is a link stays one, and the shell reads the answer through it;
#   - never both bars; the Preset bar page leads to the setting whenever the Caelestia bar is up.
# Usage: tools/tests/preset-layout-setting/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout python3; do
  command -v "$tool" >/dev/null || { echo "preset-layout-setting: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "preset-layout-setting: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-look.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell"
mkdir -p "$T/run"
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As in end4pc-load, whose stand-ins this takes too: only the services these files use
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus CalendarEvents DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network PresetLayout ResourceUsage SystemInfo TimerService Todo TrayService Translation WorkspacePresets)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/../end4pc-load/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

# python3 for the shell, first in its PATH: the real one, but for --settle-layout a case can make it slow to answer
# (a file settle-late in its home: the seconds), never answer (settle-hang), or fail once (settle-fail-once)
mkdir "$T/bin"
cat >"$T/bin/python3" <<SH
#!/bin/sh
case " \$* " in *" --settle-layout "*)
  [ -e "\$HOME/settle-hang" ] && exec sleep 40
  [ -e "\$HOME/settle-late" ] && sleep "\$(cat "\$HOME/settle-late")"
  [ -e "\$HOME/settle-fail-once" ] && { rm "\$HOME/settle-fail-once"; exit 1; } ;;
esac
exec $(command -v python3) "\$@"
SH
chmod +x "$T/bin/python3"

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

# in_home CASE COMMAND...: COMMAND with that case's home and nothing of the real one
in_home() {
  local home="$T/$1"; shift
  env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" \
    PRESET_IMPORT_PICTURES="$home/Pictures" PRESET_IMPORT_FACE="$home/.face" QT_QPA_PLATFORM=offscreen \
    QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 LOOK_OUT="$home/out" LOOK_STEPS="${steps:-}" "$@"
}
# A home with config.json CONFIG and two installed presets that bring a bar: a-first, and b-second
new_home() { # CASE CONFIG
  local home="$T/$1" p
  mkdir -p "$home"/{.config/illogical-impulse,.local/state,.cache,out}
  printf '%s\n' "$2" >"$home/.config/illogical-impulse/config.json"
  for p in a-first b-second; do
    mkdir -p "$home/.local/share/caelestia4/presets/$p"
    echo '{"mode": "dark"}' >"$home/.local/share/caelestia4/presets/$p/meta.json"
    printf '{"panelFamily": "ii", "background": {"widgets": {}}, "bar": {"layouts": {"leftLayout": ["workspaces"],
      "middleLayout": ["clockWidget"], "rightLayout": ["media"]}}, "dock": {"enable": true}}\n' \
      >"$home/.local/share/caelestia4/presets/$p/$p.json"
  done
}
preset() { in_home "$1" "$shell/scripts/presets/preset-import.py" "${@:2}" >"$T/$1/preset.log" 2>&1 || { bad "$1: preset-import ${*:2}"; cat "$T/$1/preset.log"; }; }
# The config as a version without the setting leaves it: without its two keys
older() {
  python3 -I - "$T/$1/.config/illogical-impulse/config.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
for k in ("usePresetLayout", "usePresetLayoutDecided"):
    d.get("background", {}).pop(k, None)
json.dump(d, open(p, "w"), indent=4)
PY
}
# start CASE STEPS: the shell on that home. $log: its LOOK lines
start() {
  local steps=$2 out status
  out=$(in_home "$1" dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
  [[ -n ${LOOK_DEBUG:-} ]] && printf '%s\n' "$out" | sed "s#$T#T#g"
  log=$(sed -n 's/^.*LOOK //p' <<<"$out")
  if ! grep -q '^DONE' <<<"$log" || grep '^FAIL' <<<"$log"; then
    bad "$1: the run did not finish well (qs exit $status)"
    grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15
  fi
  if grep -q '^shown=both' <<<"$log"; then bad "$1: both bars at once"; else ok "$1: never both bars"; fi
}
# at CASE STEP WANT...: each word of WANT is on that step's line
at() {
  local line w miss=""
  line=$(grep "^at=$2 " <<<"$log")
  for w in "${@:3}"; do [[ " $line " == *" $w "* ]] || miss+=" $w"; done
  if [[ -z $miss ]]; then ok "$1, $2: ${*:3}"; else bad "$1, $2: wanted$miss, got: ${line:-nothing}"; fi
}
# The bars that showed before the first step
at_start() { sed '/^at=start/q' <<<"$log" | sed -n 's/^shown=//p' | tr '\n' ' '; }
# same CASE STEP STEP: between the two the setting changed, and every other value there was is still the same (the shell's
# first write of a short file adds the defaults of what wasn't in it)
same() {
  if python3 -I - "$T/$1/out/$2.json" "$T/$1/out/$3.json" <<'PY'
import json, sys
a, b = (json.load(open(p)) for p in sys.argv[1:3])
was, now = (d["background"].pop("usePresetLayout", None) for d in (a, b))
def kept(x, y):
    return all(k in y and kept(v, y[k]) for k, v in x.items()) if isinstance(x, dict) and isinstance(y, dict) else x == y
sys.exit(0 if kept(a, b) and isinstance(was, bool) and was is not now else 1)
PY
  then ok "$1: from $2 to $3 the setting changed and nothing else did"
  else bad "$1: from $2 to $3 the setting didn't change, or something else did"; fi
}

# 1. An end-4 user installs this: their config.json, as end-4 writes it
new_home end4user '{"panelFamily": "ii", "bar": {"vertical": false, "cornerStyle": 0}, "background": {"wallpaperPath": ""}}'
start end4user tick
case " $(at_start)" in *" end4 "*) bad "end4user: end-4's bar showed at the start ($(at_start))" ;; *) ok "end4user: end-4's bar never showed at the start" ;; esac
at end4user start shown=caelestia setting=false row=off barpage=yes
at end4user 1-tick shown=caelestia

# 2. An older version left a preset's bar up
new_home inuse '{}'
preset inuse a-first
older inuse
start inuse tick,tick,next,undo,tick,next,off
case " $(at_start)" in *" caelestia "*) bad "inuse: the Caelestia bar showed at the start ($(at_start))" ;; *) ok "inuse: the Caelestia bar never showed at the start" ;; esac
at inuse start shown=end4 setting=true row=on
at inuse 1-tick shown=caelestia setting=false row=off barpage=yes
at inuse 2-tick shown=end4 setting=true row=on
same inuse start 1-tick
same inuse 1-tick 2-tick
at inuse 3-next shown=end4 setting=true
at inuse 4-undo shown=end4 setting=true
at inuse 5-tick shown=caelestia setting=false
at inuse 6-next shown=caelestia setting=false
at inuse 7-off shown=caelestia setting=false

# 3. A new install, and its first presets
new_home fresh '{}'
start fresh next,next,tick,off
at fresh start shown=caelestia setting=false row=off
at fresh 1-next shown=caelestia setting=false barpage=yes
at fresh 2-next shown=caelestia setting=false
at fresh 3-tick shown=end4 setting=true row=on
at fresh 4-off shown=caelestia setting=true

# 4. An older version left presets off, after a preset with a bar
new_home wasoff '{}'
preset wasoff a-first
preset wasoff --disable
older wasoff
start wasoff ""
at wasoff start shown=caelestia setting=true

# 5. The same as 2, but the question can't be answered (a folder where the script's lock file goes)
new_home noanswer '{}'
preset noanswer a-first
older noanswer
rm -f "$T/noanswer/.local/state/caelestia4/preset.lock"
mkdir "$T/noanswer/.local/state/caelestia4/preset.lock"
start noanswer ""
at noanswer start shown=caelestia

# 6. The same as 2, but the script never comes back: the Caelestia bar once the wait is over (End4PcState.askLimit)
new_home hung '{}'
preset hung a-first
older hung
touch "$T/hung/settle-hang"
start hung wait,wait,wait
case " $(at_start)" in *" end4 "*) bad "hung: end-4's bar showed with nothing decided ($(at_start))" ;; *) ok "hung: end-4's bar never showed with nothing decided" ;; esac
at hung 3-wait shown=caelestia

# 7. The setting turned on while the question is still open (a slow answer): the answer doesn't take it back
new_home early '{}'
echo 4 >"$T/early/settle-late"
start early tick,wait,wait,next
at early 1-tick setting=true row=on
at early 3-wait setting=true row=on
at early 4-next shown=end4 setting=true

# 8. The same as 2, but the script failed at the start. Turning the setting on (it reads off, nothing was decided) asks
#    again, and the preset's bar comes: never a row that is on with nothing happening
new_home retry '{}'
preset retry a-first
older retry
touch "$T/retry/settle-fail-once"
start retry tick
at retry start shown=caelestia setting=false
at retry 1-tick shown=end4 setting=true row=on

# 9. The setting turned on while the script can't answer at all stays on for the next start, which can
new_home never '{}'
mkdir -p "$T/never/.local/state/caelestia4/preset.lock"
start never tick
at never 1-tick shown=caelestia setting=true row=on
rmdir "$T/never/.local/state/caelestia4/preset.lock"
start never next
at never start setting=true row=on
at never 1-next shown=end4 setting=true

# 10. config.json is a link to a file kept elsewhere, closed to others: as 2, and it is still that link and that mode
new_home link '{}'
preset link a-first
older link
mkdir "$T/link/dotfiles"
mv "$T/link/.config/illogical-impulse/config.json" "$T/link/dotfiles/config.json"
chmod 600 "$T/link/dotfiles/config.json"
ln -s "$T/link/dotfiles/config.json" "$T/link/.config/illogical-impulse/config.json"
start link tick,next
at link start shown=end4 setting=true
at link 1-tick shown=caelestia setting=false
if [[ -L $T/link/.config/illogical-impulse/config.json && $(stat -c %a "$T/link/dotfiles/config.json") == 600 ]] \
  && grep -q usePresetLayoutDecided "$T/link/dotfiles/config.json"; then
  ok "link: config.json is still a link, and the file it points at has the decision and its mode"
else bad "link: $(ls -l "$T/link/.config/illogical-impulse/" "$T/link/dotfiles/" | sed "s#$T#T#g" | tr '\n' ' ')"; fi

# 11. What this shell itself writes for end-4's bar into an end-4 user's file (case 1) is no preset's bar to the
#     script, also when a preset was applied on it by a version from before presets set the bar
older end4user
python3 -I - "$T/end4user/.config/illogical-impulse/config.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
d["panelFamily"] = "ii"
json.dump(d, open(sys.argv[1], "w"))
PY
mkdir -p "$T/end4user/.local/state/caelestia4"
echo gone >"$T/end4user/.local/state/caelestia4/preset-current"
preset end4user --settle-layout
if python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); b = d["background"]
sys.exit(0 if "end4pc" in d and d["panelFamily"] == "caelestia" and b["usePresetLayout"] is False and b["usePresetLayoutDecided"] is True else 1)' \
  "$T/end4user/.config/illogical-impulse/config.json"; then
  ok "end4user: the shell's own end-4 bar settings are no preset's bar"
else bad "end4user: the shell's own end-4 bar settings were taken for a preset's bar"; fi

if [[ $fails -eq 0 ]]; then echo "preset-layout-setting tests: OK"; echo "SMOKE OK"; exit 0; fi
echo "preset-layout-setting tests: $fails FAILED"
exit 1
