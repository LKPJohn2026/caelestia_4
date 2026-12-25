#!/usr/bin/env bash
# caelestia4: tests for scripts/images/shot.sh, the files behind pinned pictures and drawing on a screenshot: what is cut out and copied, that nothing
# half done or temporary stays, and that it empties no folder but its own. magick, wl-copy, wl-paste and notify-send are
# stubs that write down their arguments.
# Usage: tools/tests/shot-script/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
script=$PWD/dots/.config/quickshell/ii/scripts/images/shot.sh
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-shot-script.XXXXXX") || exit 1
trap 'rm -rf -- "${T:?}"' EXIT
mkdir -p "$T"/{bin,run,home}; chmod 700 "$T/run"
shots=$T/run/caelestia4-temp/shots
fails=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
# Each argument on a line of its own; the pictures are copied unchanged, so their bytes can be compared. SLOW: says that it
# has begun, and never ends
stub magick 'printf "%s\n" "$@" >>"$OUT/magick"
if [[ $1 == identify ]]; then [[ -z ${NO_PICTURE:-} ]] || exit 1; printf 30x40; exit; fi
to=${!#}; to=${to#PNG:}
[[ -z ${SLOW:-} ]] || { echo half >"$to"; echo $$ >"$OUT/began.part"; mv "$OUT/began.part" "$OUT/began"; exec sleep 1000; }
[[ -z ${BROKEN:-} ]] || { echo half >"$to"; exit 1; }
cat -- "$1" >"$to"'
stub wl-copy '[[ -z ${BROKEN:-} ]] || exit 1; echo "$*" >>"$OUT/copied-as"; cat >"$OUT/copied"'
stub wl-paste 'if [[ $1 == --list-types ]]; then printf "%s\n" text/plain ${TYPES:-}; else echo "$*" >"$OUT/pasted-as"; cat "$T_CLIPBOARD"; fi'
stub notify-send 'printf "%s\n" "$@" >>"$OUT/notified"'

# shellcheck disable=SC2034 # out and status are read by check's eval
shot() { # shot <case> [VAR=value ...] -- args: sets out, status
  out=$T/case-$1; mkdir -p "$out"; shift
  local vars=(); while [[ $1 != -- ]]; do vars+=("$1"); shift; done; shift
  (cd "$T/home" && exec env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" OUT="$out" \
    T_CLIPBOARD="$T/keep" "${vars[@]}" "$script" "$@") >"$out/said" 2>"$out/errors" & job=$!
  [[ -n ${background:-} ]] || { wait "$job"; status=$?; }
}
picture() { mkdir -p "$(dirname "$1")"; head -c 5000 /dev/urandom >"$1"; cp "$1" "$T/keep"; }
# shellcheck disable=SC2317,SC2329 # called in check's eval
lines() { [[ $(<"$1") == "$(printf '%s\n' "${@:2}")" ]]; } # lines FILE LINE...: it holds exactly these

src=$T/run/image-TEST-7
picture "$src"; shot crop -- crop "$src" 30x40+5+6 "$shots/a.png"
check "crop: exactly this command" 'lines "$out/magick" "$src" -crop 30x40+5+6 +repage -strip "PNG:$shots/a.png.part" identify -format %wx%h "PNG:$shots/a.png.part[0]"'
check "the picture is there, whole and only for this user" 'cmp -s "$shots/a.png" "$T/keep" && [[ $(stat -c %a "$shots/a.png") == 600 && $(stat -c %a "$shots") == 700 ]]'
check "it says its size, and the picture of the screen is gone" '[[ $status -eq 0 && $(<"$out/said") == 30x40 && ! -e $src && $(ls -A "$shots") == a.png ]]'

evil="$T/run/a 'b' \"c\" \$(touch pwned) \`touch pwned\`;touch pwned"
picture "$evil"; shot evil -- crop "$evil" 30x40+5+6 "$shots/b.png"
check "a name is only a name" '[[ $status -eq 0 && ! -e $evil && $(head -1 "$out/magick") == "$evil" && -z $(find "$T" -name pwned) ]] && cmp -s "$shots/b.png" "$T/keep"'
rm -- "${shots:?}"/{a,b}.png

picture "$src"; shot broken BROKEN=1 -- crop "$src" 30x40+5+6 "$shots/a.png"
check "a picture that can't be cut out: nothing stays, and it is said" '[[ $status -eq 1 && ! -e $src && -z $(ls -A "$shots") && ! -s $out/said ]] && grep -qx "Couldn.t pin the picture" "$out/notified"'
picture "$src"; shot none NO_PICTURE=1 -- crop "$src" 30x40+5+6 "$shots/a.png"
check "also when what came out is no picture" '[[ $status -eq 1 && ! -e $src && -z $(ls -A "$shots") ]]'
n=0
for geometry in "30x40" "30x40+5+6;touch pwned" "-1x4+5+6" ""; do
  picture "$src"; shot "nonsense$((n += 1))" -- crop "$src" "$geometry" "$shots/a.png"
  check "no region: \"$geometry\"" '[[ $status -eq 2 && ! -e $out/magick && -z $(ls -A "$shots") ]]'
done
rm -f -- "$src"

# Stopped half way: by the shell's end
picture "$src"; background=1 shot stopped SLOW=1 -- crop "$src" 30x40+5+6 "$shots/a.png"
until [[ -e $out/began ]]; do kill -0 "$job" 2>/dev/null || break; sleep .02; done
kill -TERM "$job"
wait "$job"
# shellcheck disable=SC2034 # read by check's eval
status=$?
check "stopped by a signal: nothing stays, magick neither" '[[ $status -ne 0 && ! -e $src && -z $(ls -A "$shots") ]] && ! kill -0 "$(<"$out/began")" 2>/dev/null'

# What was drawn on
drawn="$T/run/out '1' \$(touch pwned).ppm"
picture "$drawn"; shot png -- png "$drawn" "$shots/a.png"
check "png: the whole picture, nothing about it in the file" 'lines "$out/magick" "$drawn" -strip "PNG:$shots/a.png.part" identify -format %wx%h "PNG:$shots/a.png.part[0]"'
check "its size is said, and the first file is gone" '[[ $status -eq 0 && $(<"$out/said") == 30x40 && ! -e $drawn && -z $(find "$T" -name pwned) ]] && cmp -s "$shots/a.png" "$T/keep"'
rm -- "${shots:?}/a.png"
picture "$drawn"; shot png2 BROKEN=1 -- png "$drawn" "$shots/a.png"
check "it can't be read: nothing stays, and it is said" '[[ $status -eq 1 && ! -e $drawn && -z $(ls -A "$shots") && -s $out/notified ]]'
picture "$src"; shot take -- take "$src" "$shots/edit-1.png"
check "take: moved, as it is" '[[ $status -eq 0 && ! -e $src && ! -e $out/magick ]] && cmp -s "$shots/edit-1.png" "$T/keep"'
rm -- "${shots:?}/edit-1.png"
shot take2 -- take "$src" "$shots/edit-1.png"
check "one that is gone: said" '[[ $status -eq 1 && -s $out/notified && -z $(ls -A "$shots") ]]'

picture "$T/clipboard"; shot clip TYPES="image/png" -- clip "$shots/c.png"
check "clip: the clipboard's picture, and its size" '[[ $status -eq 0 && $(<"$out/said") == 30x40 && $(<"$out/pasted-as") == "--type image/png" ]] && cmp -s "$shots/c.png" "$T/keep"'
shot text -- clip "$shots/d.png"
check "no picture there: exit 3, quietly" '[[ $status -eq 3 && ! -e $out/notified && ! -e $shots/d.png ]]'
shot fake TYPES="image/png" NO_PICTURE=1 -- clip "$shots/d.png"
check "something else called a picture: said, and not kept" '[[ $status -eq 1 && -s $out/notified && $(ls -A "$shots") == c.png ]]'

picture "$shots/e 'f' \$(touch pwned).png"; shot copy -- copy "$shots/e 'f' \$(touch pwned).png"
check "copy: the file as a picture" '[[ $status -eq 0 && $(<"$out/copied-as") == "--type image/png" && -z $(find "$T" -name pwned) ]] && cmp -s "$out/copied" "$T/keep"'
shot gone -- copy "$shots/nothing.png"
check "a file that is gone: said" '[[ $status -eq 1 && ! -e $out/copied ]] && grep -qx "Couldn.t copy the screenshot" "$out/notified"'

touch "$shots"/{a.png,b.png,pins.json,.hidden,-rf}; picture "$shots/x y.png"; mkdir "$shots/folder"; ln -s "$T/keep" "$shots/link"
shot clean -- clean "$shots" pins.json "x y.png" b.png nothing.png
check "clean: only the named files stay (a folder isn't touched)" '[[ $status -eq 0 && $(ls -A "$shots" | LC_ALL=C sort | tr "\n" "|") == "b.png|folder|pins.json|x y.png|" && -e $T/keep ]]'
check "and says which of them have something in them" '[[ $(<"$out/said") == "x y.png" ]]'
mkdir -p "$T/home/shots" "$T/home/caelestia4-temp"; touch "$T/home/shots/precious"; ln -s "$T/home/shots" "$T/home/caelestia4-temp/shots"
n=0
for dir in "$T/home/shots" "$T/home" "$T/home/caelestia4-temp/shots" "$shots/../../../home/shots" "caelestia4-temp/shots" "" "/"; do
  shot "wrong$((n += 1))" -- clean "$dir"
  check "any other folder is refused: \"${dir#"$T"}\"" '[[ $status -eq 2 && -e $T/home/shots/precious && -e $shots/b.png ]]'
done
mv "$shots" "$T/away"; shot nothing -- clean "$shots"
check "no folder yet: nothing to do" '[[ $status -eq 0 && ! -e $shots ]]'
shot what -- frobnicate
check "an unknown word" '[[ $status -eq 2 ]]'

[[ $fails -eq 0 ]] && echo "shot-script tests: OK" || { echo "shot-script tests: FAILED"; exit 1; }
