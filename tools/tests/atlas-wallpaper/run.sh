#!/usr/bin/env bash
# caelestia4: "Set as wallpaper" in a file manager.
#  1. scripts/caelestia4/set-wallpaper.sh gives the shell the file as one argument, from its own argument and from Atlas'
#     ATLAS_SELECTED_PATHS, whatever is in the name; without the shell switchwall.sh gets it. A file that can't be a
#     wallpaper, a name with a line break or a session without Hyprland: exit 1, one notification, nothing applied. A
#     file in a temporary folder is copied to the wallpaper folder first, and nothing there is ever replaced.
#  2. scripts/caelestia4/atlas-actions.sh writes Atlas' menu entry as its QSettings can read it, in the shell's
#     language, only when it changes, and leaves the user's own file alone. Its Exec line, run as Atlas does, starts 1.
#  3. scripts/colors/switchwall.sh takes CLIP.MP4 for a video. Thunar's action has the same labels as Atlas' entry.
# A fake HOME, a copy of the scripts, and a PATH of stubs and a few real tools only.
# Usage: tools/tests/atlas-wallpaper/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
ii="$repo/dots/.config/quickshell/ii"
tmp=$(mktemp -d)
# A picture in /tmp counts as one that goes away, so those that stay are in /dev/shm (the sandbox's own too)
pics=$(mktemp -d /dev/shm/c4-atlas.XXXXXX) gone=$(mktemp -d /tmp/c4-atlas.XXXXXX)
trap 'rm -rf -- "$tmp" "$pics" "$gone"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
is() { [[ "$2" == "$3" ]] && ok "$1" || bad "$1: got '$2', wanted '$3'"; } # is WHAT GOT WANTED

bin="$tmp/bin" home="$tmp/home" log="$tmp/calls" shell="$tmp/home/.config/quickshell/ii"
mkdir -p "$bin" "$home/.config/illogical-impulse" "$home/.config/caelestia" "$shell/scripts/caelestia4" "$shell/scripts/colors" "$shell/translations"
cp "$ii/scripts/caelestia4/"{set-wallpaper,atlas-actions,tr}.sh "$shell/scripts/caelestia4/"
cp "$ii"/translations/*.json "$shell/translations/"
for t in bash sh jq cat mv mkdir chmod dirname readlink realpath mktemp rm cp cmp tr grep timeout; do
  ln -s "$(command -v "$t")" "$bin/$t"
done
# Each call as one line: the name, then every argument between < and >
stub() { printf '#!/bin/sh\n{ printf "%%s" "%s"; for a; do printf " <%%s>" "$a"; done; echo; } >>"%s"\n%s\n' "$1" "$log" "${3:-}" >"$2"; chmod +x "$2"; }
stub qs "$bin/qs" '[ -z "${QS_FAILS:-}" ]'
stub notify-send "$bin/notify-send"
stub atlas "$bin/atlas"
stub switchwall "$shell/scripts/colors/switchwall.sh"
printf '#!/bin/sh\necho "%s"\n' "$pics/Pictures" >"$bin/xdg-user-dir"; chmod +x "$bin/xdg-user-dir"

run() { # run [NAME=VALUE ...] -- SCRIPT [ARG...]: in the fake session; the exit code in $code, the calls in $log
  local vars=()
  while [[ $1 != -- ]]; do vars+=("$1"); shift; done
  shift
  : >"$log"; code=0
  env -i PATH="$bin" HOME="$home" LANG=C.UTF-8 HYPRLAND_INSTANCE_SIGNATURE=x "${vars[@]}" "$bin/bash" "$@" >"$tmp/out" 2>&1 || code=$?
}
set_wall="$shell/scripts/caelestia4/set-wallpaper.sh" actions="$shell/scripts/caelestia4/atlas-actions.sh"
asked() { printf 'qs <-c> <ii> <ipc> <call> <wallpaper> <set> <%s>' "$1"; }

# 1a. The path arrives whole
# shellcheck disable=SC2016 # names, not code
for name in plain.png 'two  words.jpg' "it's \"quoted\".webp" '$(touch pwned).png' '50%F.png' '-n.png' 'Ảnh nền đẹp.JPG' 'clip.MP4'; do
  printf x >"$pics/$name"
  run -- "$set_wall" "$pics/$name"
  is "as an argument: $name" "$code $(cat "$log")" "0 $(asked "$pics/$name")"
  run ATLAS_SELECTED_PATHS="$pics/$name"$'\n'"$pics/plain.png" -- "$set_wall"
  is "from Atlas, the first of two: $name" "$code $(cat "$log")" "0 $(asked "$pics/$name")"
done
[[ -z $(find "$tmp" "$pics" "$gone" -name pwned) ]] && ok "no name ran as a command" || bad "a name ran as a command"
ln -s "$pics/plain.png" "$pics/link.png"
run -- "$set_wall" "$pics/link.png"
is "a link: the file it leads to" "$(cat "$log")" "$(asked "$pics/plain.png")"

# 1b. No shell
run QS_FAILS=1 -- "$set_wall" "$pics/two  words.jpg"
is "without the shell switchwall.sh gets it" "$code $(tail -n 1 "$log")" "0 switchwall <--image> <$pics/two  words.jpg>"

# 1c. Refused
printf x >"$pics/notes.txt"; printf x >"$pics/png"; mkdir "$pics/folder.png"; printf x >"$pics/a"$'\n'"b.png"
refused() { # refused WHAT: exit 1, one notification, nothing applied
  [[ $code -eq 1 && $(grep -c '^notify-send ' "$log") -eq 1 ]] && ! grep -qE '^(qs|switchwall) ' "$log" && ok "refused: $1" || bad "$1: exit $code, $(cat "$log")"
}
for name in notes.txt png folder.png missing.png $'a\nb.png'; do
  run -- "$set_wall" "$pics/$name"; refused "${name//$'\n'/ (line break) }"
done
run -- "$set_wall"; refused "nothing selected"
run HYPRLAND_INSTANCE_SIGNATURE= -- "$set_wall" "$pics/plain.png"; refused "a session without Hyprland"

# 1d. A file that goes away
walls="$pics/Pictures/Wallpapers"
printf one >"$gone/sea.png"
run -- "$set_wall" "$gone/sea.png"
is "a file in /tmp is copied" "$code $(cat "$log") $(cat "$walls/sea.png")" "0 $(asked "$walls/sea.png") one"
run -- "$set_wall" "$gone/sea.png"
is "the same file again: no second copy" "$(cat "$log") $(ls "$walls")" "$(asked "$walls/sea.png") sea.png"
printf two >"$gone/sea.png"
run -- "$set_wall" "$gone/sea.png"
is "another picture of that name gets a number" "$(cat "$log") $(cat "$walls/sea.png" "$walls/sea (2).png")" "$(asked "$walls/sea (2).png") onetwo"
printf three >"$gone/sea.png"; ln -s nowhere "$walls/sea (3).png"
run -- "$set_wall" "$gone/sea.png"
is "a dangling link is in the way: the next number" "$(cat "$log")" "$(asked "$walls/sea (4).png")"
is "nothing half copied stays" "$(find "$walls" -name '.copy-*')" ""
# xdg-user-dir answers the home folder itself for a folder nobody set
cp "$bin/xdg-user-dir" "$tmp/xdg"; printf '#!/bin/sh\necho "$HOME"\n' >"$bin/xdg-user-dir"
run -- "$set_wall" "$gone/sea.png"
is "no Pictures folder set: ~/Pictures/Wallpapers" "$(cat "$log")" "$(asked "$home/Pictures/Wallpapers/sea.png")"
cp "$tmp/xdg" "$bin/xdg-user-dir"
# shellcheck disable=SC2088 # as shell.json has it
printf '{"paths": {"wallpaperDir": "~/My walls"}}' >"$home/.config/caelestia/shell.json"
run -- "$set_wall" "$gone/sea.png"
is "the folder of the settings, ~ included" "$(cat "$log")" "$(asked "$home/My walls/sea.png")"
printf '{"paths": {"wallpaperDir": "%s"}}' "$gone" >"$home/.config/caelestia/shell.json"
run -- "$set_wall" "$gone/sea.png"
is "already in the wallpaper folder: used as it is" "$(cat "$log")" "$(asked "$gone/sea.png")"
printf x >"$tmp/file"; printf '{"paths": {"wallpaperDir": "%s/below"}}' "$tmp/file" >"$home/.config/caelestia/shell.json"
run -- "$set_wall" "$gone/sea.png"; refused "a folder that can't be made"

# 2. Atlas' entry
entry="$home/.local/share/atlas/actions/caelestia4-wallpaper.desktop"
printf '{"language":{"ui":"vi_VN"}}\n' >"$home/.config/illogical-impulse/config.json"
run -- "$actions"
label=$(jq -r '."Set as wallpaper"' "$ii/translations/vi_VN.json")
is "the label is in the shell's language" "$code $(grep '^Name' "$entry")" "0 Name=\"$label\""
is "every value is in quotes, no comment" "$(tail -n +2 "$entry" | grep -vE '^[A-Za-z0-9-]+="([^"\\]|\\")*"$')" ""
grep -q "^Exec.*%" "$entry" && bad "Exec has a % code" || ok "Exec has no % code"
before=$(stat -c %i:%y "$entry"); run -- "$actions"
is "a second run writes nothing" "$(stat -c %i:%y "$entry")" "$before"
run -- "$actions" ja_JP
is "the language the shell gives comes first" "$(grep '^Name' "$entry")" "Name=\"$(jq -r '."Set as wallpaper"' "$ii/translations/ja_JP.json")\""
jq '."Set as wallpaper" = "a\"b\\c\nExec=touch pwned"' "$ii/translations/vi_VN.json" >"$shell/translations/vi_VN.json"
run -- "$actions"
is "a label stays one plain value" "$(grep '^Name' "$entry") $(grep -c '^Exec' "$entry")" 'Name="abcExec=touch pwned" 1'
# As Atlas runs it: QSettings takes the outer quotes and the backslashes away, /bin/sh gets the rest
exec_line=$(sed -n 's/^Exec="\(.*\)"$/\1/p' "$entry" | sed 's/\\"/"/g')
run ATLAS_SELECTED_PATHS="$pics/two  words.jpg" -- -c "$exec_line"
is "its Exec line applies the file" "$code $(cat "$log")" "0 $(asked "$pics/two  words.jpg")"
: >"$entry"; run -- "$actions"
is "an emptied file stays empty" "$(cat "$entry")" ""
rm "$bin/atlas" "$entry"; run -- "$actions"
[[ $code -eq 0 && ! -e "$entry" ]] && ok "nothing without Atlas" || bad "it wrote an entry without Atlas ($code)"

# 3. The rest of the way
is_video() { bash -c "$(sed -n '/^is_video() {/,/^}/p' "$ii/scripts/colors/switchwall.sh")"'; is_video "$1"' x "$1"; }
is_video /a/CLIP.MP4 && is_video "/a/b c.Mov" && ! is_video /a/x.PNG && ! is_video /a/mp4 && ok "switchwall.sh: CLIP.MP4 is a video" ||
  bad "switchwall.sh: upper-case extensions"
python3 -I - "$ii" <<'PY' && ok "Thunar's action has the labels of Atlas' entry" || bad "Thunar's action"
import json, sys, xml.etree.ElementTree as E
ii = sys.argv[1]
action = [a for a in E.parse(ii + "/modules/caelestia/assets/apps/thunar/uca.xml").getroot() if "set-wallpaper.sh" in a.findtext("command")][0]
names = {n.get("{http://www.w3.org/XML/1998/namespace}lang", "en"): n.text for n in action.findall("name")}
want = {"en": "Set as wallpaper"}
for lang in ("vi_VN", "ja_JP", "ko_KR", "zh_CN", "zh_TW"):
    want[lang if lang[:2] == "zh" else lang[:2]] = json.load(open(f"{ii}/translations/{lang}.json"))["Set as wallpaper"]
assert names == want, names
assert action.find("image-files") is not None and action.find("video-files") is not None and action.find("other-files") is None
assert action.findtext("command").endswith("/set-wallpaper.sh %f")
PY
grep -q '^"$CFG/quickshell/ii/scripts/caelestia4/atlas-actions.sh"' "$repo/tools/install-main.sh" &&
  grep -q 'atlas-actions.sh"), E4.Translation.languageCode' "$ii/modules/caelestia/ServiceLoader.qml" &&
  ok "the installer and a change of language write the entry" || bad "nothing starts atlas-actions.sh"

if ((fails)); then echo "atlas-wallpaper tests: $fails FAILED"; exit 1; fi
echo "atlas-wallpaper tests: OK"
