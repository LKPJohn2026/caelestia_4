#!/usr/bin/env bash
# caelestia4: the colour of text on the wallpaper (background.readableText), on the real widgets in Quickshell without a
# desktop. shell.qml puts the custom text, the digital clock and the Classic clock on a dark picture with a white block
# (tools/tests/native-colour's) and moves them about: the ink follows the part of the picture under each, a colour that
# reads there or was picked by hand stays, a mixed place or a video gets the halo, and the lock screen's copy has its ink
# at once. The ink also follows when the parallax slides the picture, and the halo is really put around the text (its item
# is looked for, not its pixels). The Python script that looks for a calm place (a stand-in here that writes down each run)
# runs only for that place, or for the colour when the brightness map can't be had: the switch off, or a picture Qt can't
# read. Background.qml and LockBackdrop.qml need a compositor, so only their text is looked at: that they tell the widgets
# which picture they show.
# What it looks like isn't tested: nothing is drawn. The maths: tools/tests/wallpaper-tone; the maps: native-colour.
#
# Isolation: a temporary copy of the shell with stubs/ over it, the offscreen Qt platform, env -i, a made-up HOME and
# runtime directory; no D-Bus. Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/wallpaper-ink/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs timeout; do
  command -v "$tool" >/dev/null || { echo "wallpaper-ink: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir && -e $plugin/Caelestia4/Native/qmldir ]] ||
  { echo "wallpaper-ink: no Caelestia plugin or native module in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-wallpaper-ink.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# Only the services these widgets use: many of the others need a compositor to load at all
keep=(Battery DateTime PresetLayout SystemInfo Translation WallpaperRegions WallpaperTone)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cp tools/tests/native-colour/fixtures/t1-block.png "$T/block.png"
echo "not a picture" >"$T/broken.png"
# The script's stand-in: one line for each run, and an answer (a bright spot, as the dominant colour)
cat >"$shell/scripts/images/least-busy-region-venv.sh" <<EOF
#!/usr/bin/env bash
for a; do case \$a in /*) echo "\$a" >>"$T/script.log" ;; esac; done
echo '{"center_x": 300, "center_y": 200, "dominant_color": "#ffffff"}'
EOF
: >"$T/script.log"

fail=0
out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  INK_DIR="$T" timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${WALLPAPER_INK_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'INK DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'INK DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15
fi
# A bad binding or a missing member in a file under test only warns
if grep -E '(WARN|ERROR).*(DesktopClock|AbstractBackgroundWidget|ClockWidget|CustomTextWidget|DailyClock|TextHalo|WallpaperTone)\.qml' <<<"$out" |
  sed "s#$T#T#g" | sed -n 1,20p | grep .; then
  echo "FAIL: a file under test warns"; fail=1
else echo "ok: no warning from the files under test"; fi

# Without these lines every widget falls back to the old colours, and nothing warns
says() { # FILE PROPERTY...: the item with the id wallpaper, which the widgets are given, has these properties
  local file=$II/modules/$1 item p; shift
  item=$(sed -n '/^ *id: wallpaper$/,/^ *}$/p' "$file")
  for p; do
    if grep -qE "^ *readonly property (string|bool) $p: ." <<<"$item"; then echo "ok: ${file##*/} says $p"
    else echo "FAIL: ${file##*/}: the wallpaper item has no $p, which the text on it needs"; fail=1; fi
  done
  grep -q '^ *wallpaperItem: wallpaper$' "$file" || { echo "FAIL: ${file##*/}: the widgets aren't given the wallpaper item"; fail=1; }
}
says caelestia/background/Background.qml wallpaperPath moving sliding
says ii/lock/LockBackdrop.qml wallpaperPath

[[ $fail -eq 0 ]] && echo "SMOKE OK" || exit 1
