#!/usr/bin/env bash
# caelestia4: translations stay text where they meet code.
#  1. scripts/caelestia4/hyprlock-strings.sh writes hyprlock's strings.conf: with a catalogue whose values carry a line
#     break and a label block, or $(...), backticks and quotes, every line is still one $str_... variable, and the
#     cmd[] line of hyprlock/layout-full.conf that uses $str_locked_at / $str_keyboard, run with sh as hyprlock would,
#     runs nothing of it. The real catalogues' strings come out unchanged, with the time where the language puts it.
#  1c-1f. The lock screen's cards in each language: the date (hyprlock/caelestia/date.sh), the weather's language and its
#     words for what wttr.in leaves in English, the line under the password field (check-capslock.sh), and the width
#     of a line in Japanese (media.sh, notifications.sh). Which catalogue a locale gets (tr.sh), and tr.py's agreement.
#  2. QML: no `bash -c` command has a translation (Tr.tr / Translation.tr / qsTr) pasted into it.
# A fake HOME and a copy of the scripts in a temporary directory, stub date, curl, playerctl and hyprctl; never runs
# hyprlock or touches the desktop.
# Usage: tools/tests/hyprlock-strings/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
ii="$repo/dots/.config/quickshell/ii"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

mkdir -p "$tmp/ii/scripts/caelestia4" "$tmp/ii/translations" "$tmp/home/.config/illogical-impulse" "$tmp/home/.config/hypr/hyprlock"
cp "$ii/scripts/caelestia4/"{tr.sh,tr.py,hyprlock-strings.sh} "$tmp/ii/scripts/caelestia4/"
cp "$ii"/translations/*.json "$tmp/ii/translations/"
conf="$tmp/home/.config/hypr/hyprlock/strings.conf"
strings() { # strings LANG: hyprlock-strings.sh in the fake HOME with language.ui = LANG
  printf '{"language":{"ui":"%s"}}\n' "$1" >"$tmp/home/.config/illogical-impulse/config.json"
  env -i PATH="$PATH" HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" bash "$tmp/ii/scripts/caelestia4/hyprlock-strings.sh"
}
value() { sed -n "s/^\$$1 = //p" "$conf"; }

# 1a. The real catalogues, unchanged (a text a catalogue doesn't have yet is the English one)
strings vi_VN
[[ "$(value str_password)" == "Nhập mật khẩu" && "$(value str_keyboard)" == "Bàn phím" ]] &&
  ok "the Vietnamese strings are written as they are" || bad "the Vietnamese strings changed: $(cat "$conf")"
for l in en_US vi_VN ja_JP ko_KR zh_CN zh_TW; do
  [[ -f "$ii/translations/$l.json" ]] || continue
  strings "$l"
  # shellcheck disable=SC2016 # jq's own $k
  want=$(jq -r '("Enter password", "Wrong password", "Locked at %1", "Keyboard") as $k | .[$k] // $k | sub(" */\\*keep\\*/$"; "") | sub("%1"; "%H:%M")' "$ii/translations/$l.json")
  [[ "$(value str_password; value str_fail; value str_locked_at; value str_keyboard)" == "$want" ]] &&
    ok "$l: the strings are written as they are, the time as %H:%M" || bad "$l: the strings changed: $(cat "$conf")"
done

# 1b. A hostile catalogue
python3 -I - "$tmp/ii/translations/xx_XX.json" "$tmp/home" <<'PY'
import json, sys
home = sys.argv[2]
json.dump({
    "Enter password": "Pw\nlabel {\n    text = cmd[update:0] touch " + home + "/pwned-newline\n}",
    "Locked at %1": '100% of %1: Locked $(touch "' + home + '/pwned-dollar") `touch ' + home + '/pwned-tick` at',
    "Keyboard": 'Kb" ; touch ' + home + '/pwned-quote ; echo "\\ <b>&#',
}, open(sys.argv[1], "w"))
PY
strings xx_XX
if grep -qvE '^(#.*|\$str_[a-z_]+ = [^$`"\\]*)$' "$conf"; then
  bad "strings.conf has a line that isn't one plain variable: $(grep -vE '^(#.*|\$str_[a-z_]+ = [^$`"\\]*)$' "$conf")"
else ok "every line of strings.conf is one variable with no \$ \` \" \\"; fi
[[ $(grep -c '^\$str_' "$conf") -eq 4 ]] && ok "four variables, no more" || bad "not four variables"
value str_keyboard | grep '&lt;b&gt;&amp;##' >/dev/null && ok "Pango's & < > escaped, # doubled for hyprlang" || bad "markup not escaped: $(value str_keyboard)"

# The cmd[] line as hyprlock runs it: hyprlang puts the variables in (## is a #), then sh -c
line=$(sed -n 's/^ *text = cmd\[update:0\] \(.*\$str_locked_at.*\)$/\1/p' "$repo/dots/.config/hypr/hyprlock/layout-full.conf")
[[ -n "$line" ]] || bad "layout-full.conf has no cmd[] line with \$str_locked_at (update this test)"
locked=$(value str_locked_at | sed 's/##/#/g') keyboard=$(value str_keyboard | sed 's/##/#/g')
line=${line//\$str_locked_at/$locked}
line=${line//\$str_keyboard/$keyboard}
line=${line//\$LAYOUT/us}
shown=$(cd "$tmp/home" && env -i PATH="$PATH" HOME="$tmp/home" sh -c "$line" 2>/dev/null) || true
[[ "$shown" =~ "100% of "[0-9]{2}:[0-9]{2}": Locked" ]] && ok "the time is where the translation has it, its other % kept" || bad "locked since: $shown"
if compgen -G "$tmp/home/pwned-*" >/dev/null; then bad "a translation ran in hyprlock's cmd[]: $(ls "$tmp/home")"
else ok "nothing in a translation runs in layout-full.conf's cmd[]"; fi

# 1c. The date under the clock, for a fixed day
mkdir -p "$tmp/bin" "$tmp/run" "$tmp/home/.config/quickshell" "$tmp/home/.local/state/caelestia"
ln -s "$tmp/ii" "$tmp/home/.config/quickshell/ii"
cp "$repo"/dots/.config/hypr/hyprlock/check-capslock.sh "$tmp/home/.config/hypr/hyprlock/"
cp -R "$repo/dots/.config/hypr/hyprlock/caelestia" "$tmp/home/.config/hypr/hyprlock/"
cat >"$tmp/bin/date" <<'SH'
#!/bin/sh
exec /usr/bin/date -d "2026-12-24 10:32" "$@"
SH
cat >"$tmp/bin/curl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$CURL_LOG"
printf '%s\n' "$WTTR"
SH
printf '#!/bin/sh\ncase "$1 $2" in "status ") echo Playing ;; "metadata title") echo "$TITLE" ;; esac\n' >"$tmp/bin/playerctl"
printf '#!/bin/sh\nprintf "capsLock: %%s\\nmain: yes\\n" "$CAPS"\n' >"$tmp/bin/hyprctl"
chmod +x "$tmp/bin/"*
use() { printf '{"language":{"ui":"%s"}}\n' "$1" >"$tmp/home/.config/illogical-impulse/config.json"; }
card() { # card SCRIPT [ENV=...]... [-- ARG]: one of hyprlock's scripts in the fake HOME, no locale set
  local script=$1 vars=(); shift
  while [[ $# -gt 0 && $1 != -- ]]; do vars+=("$1"); shift; done
  [[ $# -eq 0 ]] || shift
  env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" CURL_LOG="$tmp/curl.log" "${vars[@]}" \
    bash "$tmp/home/.config/hypr/hyprlock/$script" "$@"
}
# Made here, so the checks don't wait for the real catalogues: the words date.sh and the others look up
python3 -I - "$tmp/ii/translations" <<'PY'
import json, sys
for name, words in {
    "vi_VN": {"Thursday": "Thứ Năm", "Dec": "Thg 12"},
    "ja_JP": {"Thursday": "木曜日", "Overcast": "曇り", "Too many wrong passwords. Try again in %1 min.": "あと%1分"},
    "ko_KR": {"Thursday": "목요일", "Overcast": "흐림"},
    "zh_CN": {"Thursday": "星期四"},
    "zh_TW": {"Thursday": "星期四", "Overcast": "陰天"},
}.items():
    path = f"{sys.argv[1]}/{name}.json"
    try:
        catalogue = json.load(open(path))
    except OSError:
        catalogue = {}
    json.dump(catalogue | words, open(path, "w"), ensure_ascii=False)
PY
while read -r l want; do
  use "$l"; got=$(card caelestia/date.sh)
  [[ "$got" == "$want" ]] && ok "$l: the date is $got" || bad "$l: the date is $got, not $want"
done <<'DATES'
en_US THURSDAY • 24 DEC
vi_VN THỨ NĂM • 24 THG 12
ja_JP 12月24日 • 木曜日
ko_KR 12월 24일 • 목요일
zh_CN 12月24日 • 星期四
zh_TW 12月24日 • 星期四
DATES

# 1d. The weather: the language asked for, and an English answer in the shell's words
while read -r l asked want; do
  use "$l"; : >"$tmp/curl.log"
  got=$(card caelestia/weather.sh WTTR="+3°C|Overcast |Seoul, KR" | tail -1)
  grep -q -- "lang=$asked " "$tmp/curl.log" && [[ "$got" == *">$want · Seoul<"* ]] &&
    ok "$l: wttr.in asked for $asked, an English condition is $want" || bad "$l: weather: $(cat "$tmp/curl.log") -> $got"
done <<'WEATHER'
en_US en Overcast
ja_JP ja 曇り
ko_KR ko 흐림
zh_TW zh-tw 陰天
WEATHER
use zh_CN; : >"$tmp/curl.log"; got=$(card caelestia/weather.sh WTTR="+3°C|多云|北京")
grep -q -- "lang=zh-cn " "$tmp/curl.log" && [[ "$got" == *"多云 · 北京"* ]] && ok "zh_CN: wttr.in asked for zh-cn, its own words kept" || bad "zh_CN: weather: $got"

# 1e. The line under the password field
use ja_JP
[[ "$(card check-capslock.sh CAPS=no -- "(10 minutes left to unlock)")" == "あと10分" ]] && ok "a lockout in the shell's language" || bad "the lockout line"
[[ -z "$(card check-capslock.sh CAPS=no -- "Authentication failed")" ]] && ok "a wrong password: the field says it" || bad "a wrong password is said twice"
[[ "$(card check-capslock.sh CAPS=no -- "Account <x> expired")" == "Account &lt;x&gt; expired" ]] && ok "another message of PAM's is shown" || bad "another PAM message"
[[ -z "$(card check-capslock.sh CAPS=no -- "Successfully authenticated")" ]] && ok "the right password: nothing in English" || bad "the right password's message is shown"
# hyprlock keeps PAM's message until the next try: the minutes go down, and at 0 the Caps Lock line is back
lockout="The account is locked due to 3 failed logins."$'\n'"(10 minutes left to unlock)" since="$tmp/run/caelestia4-lock-pamfail"
card check-capslock.sh CAPS=no -- "$lockout" 3 >/dev/null
[[ -s "$since" ]] || bad "the lockout's start isn't kept"
printf '%s 3 10\n' "$(($(/usr/bin/date +%s) - 250))" >"$since"
[[ "$(card check-capslock.sh CAPS=no -- "$lockout" 3)" == "あと6分" ]] && ok "a lockout counts down" || bad "the lockout after 4 minutes"
printf '%s 3 10\n' "$(($(/usr/bin/date +%s) - 601))" >"$since"
[[ -z "$(card check-capslock.sh CAPS=no -- "$lockout" 3)" && -n "$(card check-capslock.sh CAPS=yes -- "$lockout" 3)" ]] && ok "a lockout that is over isn't shown" || bad "a lockout that is over"
[[ "$(card check-capslock.sh CAPS=no -- "$lockout" 4)" == "あと10分" ]] && ok "another try counts anew" || bad "the lockout after another try"
card check-capslock.sh CAPS=no -- "" >/dev/null; [[ ! -e "$since" ]] && ok "a new lock starts without the old count" || bad "the old count is kept"
[[ -n "$(card check-capslock.sh CAPS=yes -- "")" && -z "$(card check-capslock.sh CAPS=no -- "")" ]] && ok "Caps Lock as before" || bad "the Caps Lock line"

# 1f. A line holds half as many Japanese characters as Latin ones
# (sed -n 1p, not head -1: head is gone after the first line, and the script's next one would end it by SIGPIPE)
long=$(printf 'あ%.0s' {1..40})
got=$(card caelestia/media.sh TITLE="$long" | sed -n 1p); [[ "$got" == "<b>${long:0:16}…</b>" ]] && ok "media: cut to its width" || bad "media: $got"
got=$(card caelestia/media.sh TITLE="A & B" | sed -n 1p); [[ "$got" == "<b>A &amp; B</b>" ]] && ok "media: a short title whole" || bad "media: $got"
printf '[{"appName":"App","summary":"%s","time":0}]' "$long" >"$tmp/home/.local/state/caelestia/notifs.json"
got=$(card caelestia/notifications.sh | sed -n 2p); [[ "$got" == *"</span> ${long:0:17}…  <span"* ]] && ok "notifications: cut to its width" || bad "notifications: $got"

# 1f2. The values go in once, in both: a %2 in the first one stays what it is, a missing one too
use en_US
for run in 'bash -c "source \"\$0/tr.sh\"; tr_ \"%2: %1, %3\" \"a%2b\" \"c&%1\""' \
  'python3 -B -c "import sys; sys.path.insert(0, sys.argv[1]); from tr import tr; print(tr(\"%2: %1, %3\", \"a%2b\", \"c&%1\"))"'; do
  got=$(env -i PATH="/usr/bin:/bin" HOME="$tmp/home" bash -c "$run \"\$1\"" _ "$tmp/ii/scripts/caelestia4")
  [[ "$got" == "c&%1: a%2b, %3" ]] && ok "${run%% *}: the values go in once" || bad "${run%% *}: the values: $got"
done

# 1g. The catalogue for a locale: tr.sh (what the scripts use) and tr.py choose the same one
printf '{"language":{"ui":"auto"}}\n' >"$tmp/home/.config/illogical-impulse/config.json"
for f in "$tmp"/ii/translations/*.json; do n=$(basename "$f" .json); jq --arg n "$n" '. + {"which": $n}' "$f" >"$tmp/w" && cp "$tmp/w" "$f"; done
while read -r want vars; do
  # shellcheck disable=SC2086 # NAME=value words
  sh=$(env -i PATH="/usr/bin:/bin" HOME="$tmp/home" $vars bash -c 'source "$1"; tr_ which' _ "$tmp/ii/scripts/caelestia4/tr.sh")
  # shellcheck disable=SC2086
  py=$(env -i PATH="/usr/bin:/bin" HOME="$tmp/home" $vars python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); from tr import tr; print(tr("which"))' "$tmp/ii/scripts/caelestia4")
  [[ "$sh" == "$want" && "$py" == "$want" ]] && ok "$vars: $want" || bad "$vars: tr.sh $sh, tr.py $py, not $want"
done <<'LOCALES'
en_US LANG=en_US.UTF-8
vi_VN LANG=vi_VN
ja_JP LANG=ja_JP.UTF-8
ja_JP LANG=ja
ko_KR LANG=ko.UTF-8
zh_TW LANG=zh_HK.UTF-8
zh_CN LANG=zh_SG.UTF-8
zh_CN LANG=zh_CN.UTF-8@pinyin
vi_VN LANG=en_US.UTF-8 LC_ALL=vi_VN.UTF-8
ja_JP LANG=en_US.UTF-8 LANGUAGE=ja_JP:en
which LANG=C.UTF-8 LANGUAGE=ja
LOCALES

# 2. QML: a translation never inside a bash -c command
# The code after "-c" up to the next argument's comma, across lines: template literals and "..." + "..." joins
guard() {
  python3 -I - "$1" <<'PY'
import pathlib, re, sys
tr = re.compile(r"\b(Tr\.tr|Translation\.tr|qsTr)\(")


def script(text, i):
    """The code of the argument after "-c" (from i): its JS, with strings and nested `${...}` followed, up to the
    comma or ] that ends it. A translation anywhere in it is part of the shell code"""
    stack, j = [["code", 0]], i  # frames: code (with its bracket depth), a template literal, a quoted string
    while j < len(text):
        c, top = text[j], stack[-1]
        if top[0] == "tpl":
            if c == "\\": j += 1
            elif c == "`": stack.pop()
            elif text.startswith("${", j): stack.append(["code", 0]); j += 1
        elif top[0] in ('"', "'"):
            if c == "\\": j += 1
            elif c == top[0] or c == "\n": stack.pop()
        elif c in "\"'": stack.append([c, 0])
        elif c == "`": stack.append(["tpl", 0])
        elif c == "/" and text[i:j].rstrip()[-1:] in tuple("(,=:[!&|?{};"):  # a regex literal, as in .replace(/x/, "")
            m = re.compile(r"/(?:[^/\\\[\n]|\\.|\[(?:[^\]\\\n]|\\.)*\])*/").match(text, j)
            if m: j = m.end() - 1
        elif text.startswith("//", j):
            j = text.find("\n", j)
            if j < 0: break
        elif c in "([{": top[1] += 1
        elif c in ")]}":
            if top[1]: top[1] -= 1
            elif len(stack) > 1: stack.pop()  # the } of a ${...}
            else: break
        elif c == "," and top[1] == 0 and len(stack) == 1: break
        j += 1
    return text[i:j]


for f in sorted(pathlib.Path(sys.argv[1]).rglob("*.qml")):
    text = f.read_text(errors="replace")
    for m in re.finditer(r'"-c"\s*,', text):
        if tr.search(script(text, m.end())):
            print(f"{f}:{text.count(chr(10), 0, m.start()) + 1}")
PY
}
hits=$(guard "$ii")
[[ -z "$hits" ]] && ok "no translation pasted into a bash -c command in QML" || bad "a translation is pasted into bash -c: $hits"
# the guard itself, on a command split over lines as BooruImage.qml's was
mkdir -p "$tmp/qml"
printf '%s\n' 'x(["bash", "-c",' '    `a && notify-send '"'"'${Translation.tr("Done")}'"'"'`])' >"$tmp/qml/A.qml"
printf '%s\n' 'x(["bash", "-c", "a " +' '    Tr.tr("Done")])' 'y(["bash", "-c", '"'"'notify-send "$1"'"'"', "bash", Tr.tr("Done")])' >"$tmp/qml/B.qml"
[[ "$(guard "$tmp/qml" | sed 's|.*/||')" == $'A.qml:1\nB.qml:1' ]] &&
  ok "the guard finds a translation in a command over two lines, and leaves one passed as an argument" ||
  bad "the guard missed a split command or flagged an argument: $(guard "$tmp/qml")"
hits=$(grep -rnE 'runInTerminal\(`[^`]*\$\{(Tr\.tr|Translation\.tr|qsTr)\(' "$ii" --include='*.qml' || true)
[[ -z "$hits" ]] && ok "no translation pasted into a runInTerminal command" || bad "a translation is pasted into runInTerminal: $hits"

if ((fails)); then echo "hyprlock-strings tests: $fails FAILED"; exit 1; fi
echo "hyprlock-strings tests: OK"
