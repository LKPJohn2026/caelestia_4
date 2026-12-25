#!/usr/bin/env bash
# caelestia4: tests for scripts/images/screenshot.sh (the region selector's screenshot, Ctrl+Print, one that was drawn on):
# what is copied, what is saved and where, the notification and its buttons, and failures. Every command that would touch a
# desktop is a stub that writes down its arguments; the notification's stub answers at once with the button the case wants.
# Usage: tools/tests/screenshot/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
ii=$PWD/dots/.config/quickshell/ii
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-screenshot.XXXXXX")
trap 'chmod -R u+w "$T"; rm -rf -- "$T"' EXIT
mkdir -p "$T"/{bin,run,home/.config/illogical-impulse}; chmod 700 "$T/run"
config=$T/home/.config/illogical-impulse/config.json
fails=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
# Each argument on a line of its own; the pictures are copied unchanged, so their bytes can be compared
stub magick 'printf "%s\n" "$@" >>"$OUT/magick"; [[ -z ${BROKEN:-} ]] || exit 1; to=${!#}; cat -- "$1" >"${to#PNG:}"'
stub grim 'printf "%s\n" "$@" >>"$OUT/grim"; [[ -z ${BROKEN:-} ]] || exit 1; printf screen >"${!#}"'
stub hyprctl '[[ "$*" == "activeworkspace -j" ]] && echo "{\"monitor\": \"TEST-7\"}"'
stub xdg-user-dir 'echo "${PICTURES:-$HOME}"'
stub wl-copy '[[ -z ${NO_CLIPBOARD:-} ]] || exit 1; echo "$*" >>"$OUT/copied-as"; cat >"$OUT/copied"'
stub uwsm-app 'printf "%s\n" "$@" >"$OUT/opened.part"; mv "$OUT/opened.part" "$OUT/opened"'
stub xdg-open 'printf "direct\n%s\n" "$@" >"$OUT/opened.part"; mv "$OUT/opened.part" "$OUT/opened"'
# The text as the real one sends it: it undoes backslashes there (printf %b does nearly the same)
stub notify-send 'set -- "${@:1:$#-1}" "$(printf %b "${!#}")"; printf "%s\n" "$@" >>"$OUT/notified"; echo "${PRESS:-}"; echo x >>"$OUT/times"'

# shellcheck disable=SC2034 # out and status are read by check's eval
shoot() { # shoot <case> [VAR=value ...] -- args: sets out, status
  out=$T/$1; mkdir -p "$out"; shift
  local vars=(); while [[ $1 != -- ]]; do vars+=("$1"); shift; done; shift
  (cd "$T/home" && env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" OUT="$out" "${vars[@]}" \
    "$ii/scripts/images/screenshot.sh" "$@") >"$out/said" 2>&1; status=$?
}
arrived() { for _ in {1..400}; do [[ -s $1 ]] && return 0; sleep .05; done; return 1; } # what the notification's own process does
settings() { printf '%s' "$1" >"$config"; }
picture() { head -c 5000 /dev/urandom >"$T/run/image-TEST-7"; cp "$T/run/image-TEST-7" "$T/keep"; }
# shellcheck disable=SC2034
only() { files=("$1"/* "$1"/.[!.]*); saved=${files[0]}; [[ ${#files[@]} -eq 1 && -f $saved ]]; } # exactly one file, no hidden one
shopt -s nullglob
ends() { [[ $(tail -n $(($# - 1)) "$1") == "$(printf '%s\n' "${@:2}")" ]]; } # ends FILE LINE...: its last lines are these
crop=(--crop 30x40+5+6)

picture; shoot copied -- "${crop[@]}" "$T/run/image-TEST-7"
check "without a folder: the region goes to the clipboard as a picture" '[[ $status -eq 0 && $(<"$out/copied-as") == "--type image/png" ]] && cmp -s "$out/copied" "$T/keep"'
check "it is cut out as asked" '[[ $(tr "\n" " " <"$out/magick") == "$T/run/image-TEST-7 -crop 30x40+5+6 +repage PNG:$T/run/"* ]]'
check "no file and no notification" '[[ ! -e $out/notified && -z $(ls -A "$T/run") ]]'

picture; shoot saved -- "${crop[@]}" --save "$T/shots/new" "$T/run/image-TEST-7"; arrived "$out/times"
check "with a folder: one file there, the clipboard has the same" 'only "$T/shots/new" && cmp -s "$saved" "$T/keep" && cmp -s "$out/copied" "$T/keep"'
check "its name says when" '[[ $saved =~ /screenshot-[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}\.[0-9]{2}\.[0-9]{2}\.png$ ]]'
check "it is as readable as any other file" '[[ $(stat -c %a "$saved") == "$(printf %o $((0666 & ~$(umask))))" ]]'
check "the temporary picture is removed" '[[ -z $(ls -A "$T/run") ]]'
check "one notification, with the picture, its path and three buttons" '[[ $(wc -l <"$out/times") -eq 1 ]] && grep -qxF "string:image-path:$saved" "$out/notified" && ends "$out/notified" -A "open=Open" -A "folder=Show in folder" -A "path=Copy path" -- "Screenshot saved" "$saved"'
check "it leaves the history with its popup, and shows its buttons and the path as it is" 'grep -qx -- -e "$out/notified" && grep -qx boolean:x-caelestia4-expand:true "$out/notified" && grep -qx boolean:x-caelestia4-plain:true "$out/notified"'

# A name that a shell would run
evil="$T/shots/a \$(touch pwned) \`touch pwned\` 'c' \"; touch pwned"
picture; shoot evil PRESS=open -- "${crop[@]}" --save "$evil" "$T/run/image-TEST-7"; arrived "$out/opened"
check "a folder's name is only a name" 'only "$evil" && [[ -z $(find "$T" -name pwned) ]]'
check "Open opens the file, as one argument" 'ends "$out/opened" -- xdg-open "$saved"'
picture
# shellcheck disable=SC2088 # the script expands it
shoot home -- "${crop[@]}" --save "~/My shots" "$T/run/image-TEST-7"
check "~ is the home folder" 'only "$T/home/My shots"'
picture; shoot dash PRESS=folder -- "${crop[@]}" --save "-r x" "$T/run/image-TEST-7"; arrived "$out/opened"
check "a relative folder is in the home folder, also with a dash" 'only "$T/home/-r x"'
check "Show in folder opens it" '[[ $(tail -1 "$out/opened") == "$T/home/-r x" ]]'
picture; shoot path PRESS=path -- "${crop[@]}" --save "$T/shots/path one" "$T/run/image-TEST-7"; arrived "$out/times"
for _ in {1..400}; do [[ $(wc -l <"$out/copied-as") -eq 2 && -s $out/copied ]] && break; sleep .05; done
check "Copy path copies the path as text" 'only "$T/shots/path one" && [[ $(tail -1 "$out/copied-as") == "--type text/plain" && $(<"$out/copied") == "$saved" ]]'
rm "$T/bin/uwsm-app"
if ! command -v uwsm-app >/dev/null; then
  picture; shoot bare PRESS=open -- "${crop[@]}" --save "$T/shots/bare" "$T/run/image-TEST-7"; arrived "$out/opened"
  check "without uwsm-app xdg-open runs by itself" 'only "$T/shots/bare" && ends "$out/opened" direct "$saved"'
fi
stub uwsm-app 'printf "%s\n" "$@" >"$OUT/opened"'

picture; shoot backslash -- "${crop[@]}" --save "$T/shots/new\\table\\101" "$T/run/image-TEST-7"; arrived "$out/times"
check "a backslash in a folder's name is said as it is" 'only "$T/shots/new\\table\\101" && [[ $(tail -1 "$out/notified") == "$saved" ]]'

# Two at the same time: a clock that stands still
stub date 'echo 2026-12-25_10.00.00'
for i in 1 2 3; do picture; shoot "same$i" -- "${crop[@]}" --save "$T/shots/same" "$T/run/image-TEST-7"; done
check "three in one second are three files" '[[ $(ls "$T/shots/same" | tr "\n" " ") == "screenshot-2026-12-25_10.00.00-2.png screenshot-2026-12-25_10.00.00-3.png screenshot-2026-12-25_10.00.00.png " ]]'
rm "$T/bin/date"

# Ctrl+Print
shoot screen PICTURES="$T/home/Bilder" -- --screen; arrived "$out/times"
check "the screen: taken once, of the monitor Hyprland names" '[[ $(grep -c . "$out/grim") -eq 3 && $(head -2 "$out/grim" | tr "\n" " ") == "-o TEST-7 " ]]'
check "into Pictures/Screenshots, and the same on the clipboard" 'only "$T/home/Bilder/Screenshots" && [[ $saved == */Screenshot_* && $(<"$saved") == screen && $(<"$out/copied") == screen ]]'
shoot unset -- --screen
check "Pictures that isn't set is ~/Pictures" 'only "$T/home/Pictures/Screenshots"'
settings '{"screenSnip": {"savePath": "~/Set here"}}'
shoot set -- --screen; arrived "$out/times"
check "with \"Save screenshots to\" set, it goes there" 'only "$T/home/Set here"'

settings '{"screenSnip": {"savePath": "~/Quiet", "notify": false}}'
shoot quiet -- --screen
check "the notification switched off: saved, and nothing said" 'only "$T/home/Quiet" && [[ $status -eq 0 && ! -e $out/notified ]]'
rm "$config"

# Drawn on (modules/caelestia/shot)
picture; shoot drawn -- --drawn copy "$T/run/image-TEST-7"
check "drawn on, copy: the whole picture to the clipboard, no file, nothing said" '[[ $status -eq 0 && $(<"$out/copied-as") == "--type image/png" && ! -e $out/notified && -z $(ls -A "$T/run") ]] && cmp -s "$out/copied" "$T/keep" && [[ $(tr "\n" " " <"$out/magick") == "$T/run/image-TEST-7 -strip PNG:$T/run/"* ]]'
picture; shoot drawn2 PICTURES="$T/home/Drawn" -- --drawn save "$T/run/image-TEST-7"; arrived "$out/times"
check "save: a file where Ctrl+Print puts one, not the clipboard" '[[ $status -eq 0 && ! -e $out/copied && -z $(ls -A "$T/run") ]] && only "$T/home/Drawn/Screenshots" && cmp -s "$saved" "$T/keep" && ends "$out/notified" -- "Screenshot saved" "$saved"'
settings '{"screenSnip": {"savePath": "~/Set $(touch pwned)"}}'
picture; shoot drawn3 -- --drawn copy "$T/run/image-TEST-7"; arrived "$out/times"
check "copy, with \"Save screenshots to\" set: both, as a region" 'only "$T/home/Set \$(touch pwned)" && cmp -s "$out/copied" "$saved" && [[ $status -eq 0 && -z $(find "$T" -name pwned) ]]'
: >"$T/home/no-folder"; settings '{"screenSnip": {"savePath": "~/no-folder/x"}}'
picture; shoot drawn4 -- --drawn save "$T/run/image-TEST-7"
check "it can't be saved: said, a failure, and the clipboard is left alone" '[[ $status -ne 0 && -s $out/notified && ! -e $out/copied && -z $(ls -A "$T/run") ]]'
rm "$config"
picture; shoot drawn5 NO_CLIPBOARD=1 -- --drawn copy "$T/run/image-TEST-7"
check "it can't be copied: said, a failure" '[[ $status -ne 0 && -z $(ls -A "$T/run") ]] && ends "$out/notified" "Couldn'"'"'t copy the screenshot"'
picture; shoot drawn6 -- --drawn burn "$T/run/image-TEST-7"
check "anything else is refused" '[[ $status -eq 2 && ! -e $out/magick ]]'

# Failures
# shellcheck disable=SC2034
failed="Couldn't take the screenshot" unread="The picture couldn't be read" unsaved="The picture couldn't be saved to"
picture; shoot broken BROKEN=1 -- "${crop[@]}" --save "$T/shots/broken" "$T/run/image-TEST-7"
check "a picture that can't be read: said" '[[ $status -ne 0 ]] && ends "$out/notified" "$failed" "$unread"'
check "and nothing is left or copied" '[[ -z $(ls -A "$T/shots/broken") && -z $(ls -A "$T/run") && ! -e $out/copied ]]'
shoot blind BROKEN=1 -- --screen
check "a screen that can't be taken: said" '[[ $status -ne 0 && -s $out/notified && ! -e $out/copied ]]'
: >"$T/shots/file"
picture; shoot nowhere -- "${crop[@]}" --save "$T/shots/file/x" "$T/run/image-TEST-7"
check "a folder that can't be made: said" '[[ $status -ne 0 ]] && ends "$out/notified" "$failed" "$unsaved $T/shots/file/x"'
picture; shoot nowhere2 -- "${crop[@]}" --save "$T/shots/file/a\\new" "$T/run/image-TEST-7"
check "also with a backslash" 'ends "$out/notified" "$failed" "$unsaved $T/shots/file/a\\new"'
check "the clipboard has the picture all the same" 'cmp -s "$out/copied" "$T/keep" && [[ -z $(ls -A "$T/run") ]]'
picture; shoot nonsense -- --crop "1x1+0+0;touch pwned" "$T/run/image-TEST-7"
check "a region that is none is refused" '[[ $status -ne 0 && ! -e $out/magick && -z $(find "$T" -name pwned) ]]'

# Who runs it
check "Ctrl+Print runs it, once" '[[ $(grep -c "\"CTRL + Print\"" dots/.config/hypr/hyprland/keybinds.lua) -eq 1 ]] && grep -q "\"CTRL + Print\", hl.dsp.exec_cmd(qsScripts .. \"/images/screenshot.sh --screen\")" dots/.config/hypr/hyprland/keybinds.lua'
# shellcheck disable=SC2034 # read by check's eval
copy=$(sed -n '/case ScreenshotAction.Action.Copy:/,/case ScreenshotAction.Action.Edit:/p' "$ii/modules/common/utils/ScreenshotAction.qml")
check "the region selector gives it a list, not a shell script" '[[ $copy == *"/images/screenshot.sh"* && $copy != *bash* ]]'

[[ $fails -eq 0 ]] && echo "screenshot tests: OK" || { echo "screenshot tests: FAILED"; exit 1; }
