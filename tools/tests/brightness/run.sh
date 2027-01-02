#!/usr/bin/env bash
# caelestia4: where the shell offers brightness, and what it then moves. The real adapter
# (modules/caelestia/adapters/Brightness.qml), the real quick sliders (utilities/cards/Sliders.qml) and the real OSD
# (osd/Content.qml), offscreen, on made-up screens. ddcutil, brightnessctl and asdbctl are stand-ins that keep each light's
# level in a file: a monitor by its bus, the panel's backlight, and a light on the keyboard, which brightnessctl
# takes when it is given no class and there is no backlight. Checked:
#   laptop      a built-in panel and an outside screen without DDC: brightness is offered on the panel alone, with its
#               real level; a change for the outside screen moves nothing; the keys go on working with the focus there
#   desktop     two monitors with DDC, one of them with a maximum of 255, and a screen without: offered on the two, each
#               level written on its own monitor's scale; the keyboard's light never moves
#   incomplete  one display that ddcutil can't tell the connector of: the other one still has its brightness
#   nothing     a monitor whose level can't be read and a panel without a backlight: not offered
#   waking      a monitor with DDC that doesn't answer the first two readings (still waking at login, a busy bus):
#               it is read again and then has its brightness
#   apple       an Apple display, with asdbctl's own wording of the level ("brightness 45"): offered, and set
# Usage: tools/tests/brightness/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh): the stand-ins are first on PATH
# only while their folder is there, and the real brightnessctl and ddcutil move real lights
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout python3; do
  command -v "$tool" >/dev/null || { echo "brightness: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "brightness: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-bright.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As in terminal-choice: only the services these files use, with end4pc-load's stand-ins, but the real brightness adapter
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/../end4pc-load/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
adapter="$shell/modules/caelestia/adapters/Brightness.qml"
cp "$II/modules/caelestia/adapters/Brightness.qml" "$adapter" || exit 2
# No Hyprland here to say which screen has the focus: the test does, in the copy only
sed -i 's/Hypr\.monitorFor(m\.modelData)?\.focused/(m.modelData.name === Quickshell.env("T_FOCUS"))/' "$adapter"
# and no model on a made-up screen: the test names the Apple display
sed -i 's/(modelData?\.model\.startsWith("StudioDisplay") ?? false)/(modelData?.name === Quickshell.env("T_APPLE"))/' "$adapter"
grep -q 'T_APPLE' "$adapter" || { echo "brightness: the adapter knows an Apple display in another way, the test can't name one"; exit 2; }
grep -q 'T_FOCUS' "$adapter" || { echo "brightness: the adapter asks for the focused screen in another way, the test can't tell it"; exit 2; }

mkdir -p "$T/bin"
# A level file holds "<current> <maximum>"
cat >"$T/bin/ddcutil" <<'PY'
#!/usr/bin/env python3
import os, sys
d, args, bus = os.environ["T_DIR"], [], None
rest = sys.argv[1:]
with open(f"{d}/commands", "a") as f:
    f.write("ddcutil " + " ".join(rest) + "\n")
while rest:
    a = rest.pop(0)
    if a in ("-b", "--bus"):
        bus = rest.pop(0)
    elif a.startswith("--bus="):
        bus = a[6:]
    elif not a.startswith("-"):
        args.append(a)
if args == ["detect"]:
    sys.stdout.write(open(f"{d}/detect").read())
elif args == ["getvcp", "10"]:
    try:  # "fail-<bus>" holds how many readings this monitor still doesn't answer
        left = int(open(f"{d}/fail-{bus}").read())
        open(f"{d}/fail-{bus}", "w").write(str(left - 1))
        if left > 0:
            print("VCP 10 ERR")
            sys.exit(1)
    except FileNotFoundError:
        pass
    try:
        cur, top = open(f"{d}/bus-{bus}").read().split()
    except FileNotFoundError:
        print("VCP 10 ERR")
        sys.exit(1)
    print(f"VCP 10 C {cur} {top}")
elif args[:2] == ["setvcp", "10"] and len(args) == 3:
    top = open(f"{d}/bus-{bus}").read().split()[1]
    open(f"{d}/bus-{bus}", "w").write(f"{int(args[2])} {top}\n")
else:
    sys.exit(98)
PY
# As brightnessctl 0.5: the first device of the class, without a class the backlight's first, then the other lights
cat >"$T/bin/brightnessctl" <<'PY'
#!/usr/bin/env python3
import os, sys
d, args, cls = os.environ["T_DIR"], [], None
rest = sys.argv[1:]
with open(f"{d}/commands", "a") as f:
    f.write("brightnessctl " + " ".join(rest) + "\n")
while rest:
    a = rest.pop(0)
    if a in ("-c", "--class"):
        cls = rest.pop(0)
    elif a.startswith("--class="):
        cls = a[8:]
    elif not a.startswith("-"):
        args.append(a)
found = [c for c in ("backlight", "leds") if cls in (None, c) and os.path.exists(f"{d}/{c}")]
if not found:
    sys.exit(f"Failed to read any devices of class '{cls}'.")
light = f"{d}/{found[0]}"
cur, top = (int(v) for v in open(light).read().split())
op = args[0] if args else "info"
if op in ("g", "get"):
    print(cur)
elif op in ("m", "max"):
    print(top)
elif op in ("s", "set"):
    v = args[1]
    cur = round(top * int(v[:-1]) / 100) if v.endswith("%") else int(v)
    open(light, "w").write(f"{cur} {top}\n")
elif op in ("i", "info"):
    print(f"made-up,{found[0]},{cur},{round(100 * cur / top)}%,{top}")
else:
    sys.exit(98)
PY
# As asdbctl 1.1 (src/main.rs): "get" prints "brightness <level>", and nothing is there without such a display
cat >"$T/bin/asdbctl" <<'SH'
#!/bin/sh
echo "asdbctl $*" >>"$T_DIR/commands"
[ -e "$T_DIR/apple" ] || exit 127
case $1 in
  get) echo "brightness $(cat "$T_DIR/apple")" ;;
  set) echo "$2" >"$T_DIR/apple" ;;
esac
SH
chmod +x "$T"/bin/*

fails=0
same() { # same WHAT GOT WANTED
  if [[ $2 == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: '$2', not '$3'"; fails=$((fails + 1)); fi
}

# run_case NAME SCREENS WANTED MOVES FOCUS [APPLE]: one shell on these screens (names with spaces between). It waits until the
# row is shown on the WANTED ones alone (at most 12 s), then moves the sliders of MOVES ("NAME=0.5 ..."), or presses
# the brightness-up key once where that is "key". APPLE is the screen that is an Apple display. Its findings are in $out
run_case() {
  local c="$T/$1" x=0 s list=""
  mkdir -p "$c/run" "$c"/home/{.config,.local/state,.local/share,.cache}; chmod 700 "$c/run"
  # The bar's layout is decided already, or the shell would start preset-import.py --settle-layout, whose write can take
  # back a setting this test changes at that moment (tools/tests/preset-layout-setting has that setting itself)
  mkdir -p "$c/home/.config/illogical-impulse"
  echo '{"background": {"usePresetLayoutDecided": true}}' >"$c/home/.config/illogical-impulse/config.json"
  for s in $2; do
    list+="${list:+, }{\"name\": \"$s\", \"x\": $x, \"y\": 0, \"width\": 800, \"height\": 600, \"logicalDpi\": 96, \"logicalBaseDpi\": 96, \"dpr\": 1}"
    x=$((x + 800))
  done
  printf '{"synchronousWindowSystemEvents": false, "windowFrameMargins": false, "screens": [%s]}\n' "$list" >"$c/screens.json"
  out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$c/home" XDG_CONFIG_HOME="$c/home/.config" XDG_STATE_HOME="$c/home/.local/state" \
    XDG_CACHE_HOME="$c/home/.cache" XDG_DATA_HOME="$c/home/.local/share" XDG_RUNTIME_DIR="$c/run" T_DIR="$c" \
    T_WANT="$3" T_MOVES="$4" T_FOCUS="$5" T_APPLE="${6:-}" QT_QPA_PLATFORM="offscreen:configfile=$c/screens.json" \
    QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
    dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); local status=$?
  [[ -n ${BRIGHT_DEBUG:-} ]] && { printf '%s\n' "$out" | sed "s#$T#T#g"; cat "$c/commands"; }
  if ! grep -q 'BRIGHT DONE' <<<"$out"; then
    echo "FAIL: $1: the run did not finish (qs exit $status)"; fails=$((fails + 1))
    grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | sed "s#$T#T#g" | tail -15
  fi
}
said() { sed -n "s/^.*BRIGHT $1=//p" <<<"$out" | tail -1; }
level() { cat "$T/$1" 2>/dev/null; }
display() { # display NUMBER BUS [CONNECTOR]: a block as ddcutil detect --brief writes it
  printf 'Display %s\n   I2C bus:  /dev/i2c-%s\n' "$1" "$2"
  [[ -z ${3:-} ]] || printf '   DRM connector:           card1-%s\n' "$3"
  printf '   Monitor:             XXX:Made up:\n\n'
}

# The made-up screens: a built-in panel, two monitors and one more. Put together here, so that no connector name is written
# in the repo (tools/lint-monitors.sh); the adapter has to know a built-in panel by its kind of name
one=1 two=2
panel="eDP-$one" left="DP-$one" right="DP-$two" outside="HDMI-A-$one"
mkdir -p "$T"/{laptop,laptopkey,desktop,incomplete,nothing,waking,apple}
# ---- a laptop: the panel at 300 of 1000, and an outside screen that has no DDC
for c in laptop laptopkey; do
  printf 'Invalid display\n   I2C bus:  /dev/i2c-7\n   DRM connector:           card1-%s\n   Monitor:             XXX::\n\n' "$panel" >"$T/$c/detect"
  echo "300 1000" >"$T/$c/backlight"; echo "0 1" >"$T/$c/leds"
done
run_case laptop "$panel $outside" "$panel" "$outside=0.8" $panel
same "laptop: the quick sliders have brightness on the panel alone" "$(said rows)" "$panel:30%"
same "laptop: and so has the OSD" "$(said osd)" "$panel"
same "laptop: a change for the outside screen doesn't move the panel" "$(level laptop/backlight)" "300 1000"
same "laptop: nor the keyboard's light" "$(level laptop/leds)" "0 1"
run_case laptopkey "$panel $outside" "$panel" "$panel=0.5 key" $outside
same "laptop: the panel's slider, then the key with the focus on the outside screen, move the panel" "$(level laptopkey/backlight)" "600 1000"

# ---- a desktop: two monitors with DDC and a screen without; the only other light is the keyboard's
{ display 1 4 $left; display 2 5 $right; } >"$T/desktop/detect"
echo "51 255" >"$T/desktop/bus-4"; echo "50 100" >"$T/desktop/bus-5"; echo "1 1" >"$T/desktop/leds"
run_case desktop "$left $right $outside" "$left $right" "$left=0.5 $right=0.4 $outside=0.3" $left
same "desktop: the quick sliders have brightness on the two monitors with DDC" "$(said rows)" "$left:20% $right:50%"
same "desktop: and so has the OSD" "$(said osd)" "$left $right"
same "desktop: half of a maximum of 255 is 128" "$(level desktop/bus-4)" "128 255"
same "desktop: 40 % of a maximum of 100 is 40" "$(level desktop/bus-5)" "40 100"
same "desktop: a screen without DDC doesn't move the keyboard's light" "$(level desktop/leds)" "1 1"
same "desktop: each monitor is asked by its own bus, none without one" "$(grep -c -- '-b  ' "$T/desktop/commands")" "0"

# ---- one display without a connector, before the good one
{ display 1 4; display 2 5 $right; } >"$T/incomplete/detect"
echo "50 100" >"$T/incomplete/bus-4"; echo "70 100" >"$T/incomplete/bus-5"
run_case incomplete "$left $right" "$right" "" $left
same "incomplete: the display that ddcutil does describe has its brightness" "$(said rows)" "$right:70%"

# ---- nothing that can be set: a monitor that doesn't answer, a panel without a backlight
display 1 4 $left >"$T/nothing/detect"
echo "1 1" >"$T/nothing/leds"
run_case nothing "$left $panel" "" "$left=0.3 $panel=0.3" $left
same "nothing: brightness isn't offered" "$(said rows)" ""
same "nothing: nor in the OSD" "$(said osd)" ""
same "nothing: and the keyboard's light stays as it is" "$(level nothing/leds)" "1 1"

# ---- a monitor that doesn't answer at first
display 1 4 $left >"$T/waking/detect"
echo "50 100" >"$T/waking/bus-4"; echo 2 >"$T/waking/fail-4"
run_case waking "$left" "$left" "$left=0.8" $left
same "waking: a monitor that didn't answer twice has its brightness after all" "$(said rows)" "$left:50%"
same "waking: and it can be set" "$(level waking/bus-4)" "80 100"

# ---- an Apple display
: >"$T/apple/detect"; echo 45 >"$T/apple/apple"
run_case apple "$left $outside" "$left" "$left=0.8" $left $left
same "apple: the display has its brightness, at its real level" "$(said rows)" "$left:45%"
same "apple: and so has the OSD" "$(said osd)" "$left"
same "apple: and it can be set" "$(level apple/apple)" "80"

if [[ $fails -eq 0 ]]; then echo "brightness tests: OK"; echo "SMOKE OK"; exit 0; fi
echo "brightness tests: $fails FAILED"
exit 1
