#!/usr/bin/env bash
# caelestia4: tests for scripts/images/image-search.sh (Super+Shift+A): the picture goes to Google Lens from a page only
# this user can read, never over a public file host, and nothing of it stays. Offline: browser, curl and magick are stubs.
# Usage: tools/tests/image-search/run.sh
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
script=$PWD/dots/.config/quickshell/ii/scripts/images/image-search.sh
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-image-search.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T"/{bin,run,home/.config/illogical-impulse}; chmod 700 "$T/run"
config=$T/home/.config/illogical-impulse/config.json
fails=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
# the picture unchanged, so the page's bytes can be compared
stub magick '[[ -z "${SLOW:-}" ]] || { touch "$OUT/converting"; exec sleep 5; }; echo "$*" >> "$OUT/converted"; cp -- "$1" "${!#}"'
stub xdg-settings 'echo browser.desktop'
stub xdg-open 'echo "xdg-open $*" >> "$OUT/opened"'
stub notify-send 'printf "%s\n" "$*" >> "$OUT/notified"'
stub curl 'echo "$*" >> "$OUT/uploaded"; [[ -n "${NO_UPLOAD:-}" ]] || echo "{\"files\": [{\"url\": \"https://files.example/a.jpg\"}]}"'
stub uwsm-app 'echo "$*" >> "$OUT/opened"
page=${!#}; page=${page#file://}
[[ -z "${BROWSER_STAYS:-}" ]] || sleep 3
[[ -f $page ]] && { cp -- "$page" "$OUT/page.html"; stat -c %a "$page" "$(dirname "$page")" > "$OUT/modes"; } || true'

# shellcheck disable=SC2034 # out and status are read by check's eval
search() { # search <case> [VAR=value ...] -- args: sets out, status
  out=$T/$1; mkdir -p "$out"; shift
  local vars=(); while [[ $1 != -- ]]; do vars+=("$1"); shift; done; shift
  env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" OUT="$out" CAELESTIA4_SEARCH_PAGE_LIFE=2 \
    "${vars[@]}" "$script" "$@" >/dev/null 2>&1; status=$?
}
picture() { head -c 5000 /dev/urandom > "$T/picture"; }

picture; cp "$T/picture" "$T/keep"
search lens -- --remove "$T/picture"
check "opened in the default browser" '[[ $(<"$out/opened") == "-- browser.desktop file://$T/run/caelestia4-search."*"/search.html" ]]'
check "posted to Lens as its own form does" 'grep -q "action=\"https://lens.google.com/v3/upload\".*name=\"encoded_image\"" "$out/page.html"'
check "the page holds the picture" 'grep -o "atob(\"[^\"]*" "$out/page.html" | cut -c7- | base64 -d | cmp -s - "$T/keep"'
check "the page is this user's alone" '[[ $(tr "\n" " " < "$out/modes") == "600 700 " ]]'
check "no upload anywhere else" '[[ ! -e $out/uploaded ]]'
check "the temporary picture is removed" '[[ ! -e $T/picture ]]'
check "the whole picture is used" '! grep -q -- -crop "$out/converted"'
check "nothing stays behind" '[[ -z $(ls -A "$T/run") ]]'

picture; search crop -- --remove --crop 30x40+5+6 "$T/picture"
check "only the chosen region is used" 'grep -q -- "^$T/picture -crop 30x40+5+6 +repage " "$out/converted"'

echo '{"search": {"imageSearch": {"imageSearchEngineBaseUrl": "https://lens.google.com/uploadbyurl?url="}}}' > "$config"
picture; search default -- "$T/picture"
check "the address every install has saved means Lens too" '[[ -e $out/page.html && ! -e $out/uploaded ]]'
check "a picture that isn't temporary stays" '[[ -e $T/picture ]]'

echo '{"search": {"imageSearch": {"imageSearchEngineBaseUrl": "https://search.example/?u="}}}' > "$config"
picture; search other -- "$T/picture"
# The script doesn't wait for the browser there, so its stub may still be starting
for _ in {1..400}; do [[ -s $out/opened ]] && break; sleep .05; done
check "another address gets the picture's link" '[[ $(<"$out/opened") == "-- browser.desktop https://search.example/?u=https://files.example/a.jpg" ]]'
picture; search other-stays BROWSER_STAYS=1 -- "$T/picture"
check "and nothing waits for that browser to close" '[[ -z $(ls -A "$T/run") ]]'
picture; search other-fails NO_UPLOAD=1 -- "$T/picture"
check "a failed upload opens nothing and says so" '[[ $status -ne 0 && ! -e $out/opened && -s $out/notified ]]'
echo '{"search": {"imageSearch": {"imageSearchEngineBaseUrl": "https://lens.google.com.example/?u="}}}' > "$config"
picture; search lookalike -- "$T/picture"
check "a look-alike of Lens's address isn't Lens" '[[ -e $out/uploaded ]]'

rm -f -- "$config"
: > "$T/picture"; search empty -- --remove "$T/picture"
check "an empty picture opens nothing and says so" '[[ $status -ne 0 && ! -e $out/opened && -s $out/notified ]]'
check "and is removed too" '[[ ! -e $T/picture ]]'
picture; search nowhere XDG_RUNTIME_DIR="$T/none" -- --remove "$T/picture"
check "no temporary folder: said, and the picture is removed" '[[ $status -ne 0 && -s $out/notified && ! -e $T/picture ]]'
check "nothing stays behind after failures" '[[ -z $(ls -A "$T/run") ]]'

stopped() { # stopped <case> <file to wait for> [VAR=value ...]: TERM once that file is there
  out=$T/$1; mkdir -p "$out"; local until=$out/$2 pid; shift 2; picture
  env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" OUT="$out" CAELESTIA4_SEARCH_PAGE_LIFE=5 \
    "$@" "$script" --remove "$T/picture" >/dev/null 2>&1 &
  pid=$!
  for _ in {1..400}; do [[ -e $until ]] && break; sleep .05; done
  kill -TERM "$pid"; wait "$pid" 2>/dev/null
}
stopped stopped modes A=1
check "stopped early, the page goes too" '[[ -z $(ls -A "$T/run") ]]'
stopped stopped-sooner converting SLOW=1
check "stopped while the picture is read, both go" '[[ -z $(ls -A "$T/run") && ! -e $T/picture ]]'

[[ $fails -eq 0 ]] && echo "image-search tests: OK" || { echo "image-search tests: FAILED"; exit 1; }
