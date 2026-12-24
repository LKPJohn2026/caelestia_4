#!/usr/bin/env bash
# Tests for tools/i18n-missing.py: a copy of it runs on a small fake tree under a temporary directory. First every way a
# text is written (QML, C++, shell, Python, Lua binds, data files) is found with its place, then --strict names each
# kind of missing or broken translation and passes sound ones.
# Usage: tools/tests/i18n-missing/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tool="$here/../../i18n-missing.py"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

qml="$tmp/dots/.config/quickshell/ii"
hypr="$tmp/dots/.config/hypr"
plugin="$tmp/third_party/caelestia-shell/plugin/src/Caelestia"
mkdir -p "$tmp/tools/i18n" "$qml"/{translations,scripts/caelestia4,services/ai,modules/common,modules/nexus,modules/ii/cheatsheet} \
  "$hypr"/{hyprland,custom,hyprlock} "$plugin/I18n"
cp "$tool" "$tmp/tools/"
run() { python3 -I "$tmp/tools/i18n-missing.py" "$@"; }

cat >"$qml/modules/Bar.qml" <<'QML'
Text { text: Translation.tr("Battery") }
Text { text: Tr.tr("Wallpaper") }
Text { text: Tr.trCtx("Open", "menu") }
// Text { text: Tr.tr("Only in a comment") }
QML
cat >"$qml/modules/nexus/Page.qml" <<'QML'
Text { text: Tr.tr("Nexus only") }
QML
cat >"$qml/scripts/caelestia4/job.sh" <<'SH'
echo "$(tr_ "Job done")"
SH
cat >"$qml/modules/common/Config.qml" <<'QML'
property list<var> agents: [{
    "login": "Battery",
}]
QML
cat >"$qml/services/ai/safety.js" <<'JS'
const WHY = {
    root: "runs as root",
};
JS
cat >"$qml/modules/ii/cheatsheet/periodic_table.js" <<'JS'
const elements = [{ name: 'Promethium', symbol: 'Pm' }, { name: '', symbol: '' }];
JS

# catalogues LANG END4_JSON PO: write both, the .po with its header
catalogues() {
  printf '%s\n' "$2" >"$qml/translations/$1.json"
  printf 'msgid ""\nmsgstr ""\n"Language: %s\\n"\n"Content-Type: text/plain; charset=UTF-8\\n"\n"Plural-Forms: nplurals=1; plural=0;\\n"\n\n%s\n' \
    "$1" "$3" >"$tmp/tools/i18n/caelestia-$1.po"
}
entry() { # entry TEXT TRANSLATION [CONTEXT]
  [[ -z ${3:-} ]] || printf 'msgctxt "%s"\n' "$3"
  printf 'msgid "%s"\nmsgstr "%s"\n\n' "$1" "$2"
}
json='{"Battery": "Pin", "Job done": "Xong", "runs as root": "chạy bằng root"}'
po="$(entry Wallpaper "Hình nền"; entry Open "Mở" menu; entry "Nexus only" "Chỉ Nexus"; entry Promethium Prometi "chemical element")"

# 1. Everything translated: --strict passes
catalogues vi_VN "$json" "$po"
if out=$(run --strict) && [[ $out == *"end-4: 3 strings, 0 missing"* && $out == *"Caelestia: 4 strings, 0 missing"* ]]; then
  ok "all translated: counts, exit 0"
else
  bad "all translated: $out"
fi

# 2. One of each missing: a plain run exits 0, --strict exits 1 and names them
catalogues vi_VN '{"Battery": "Pin", "runs as root": "chạy bằng root"}' "${po/$'msgctxt "menu"\nmsgid "Open"'/$'msgid "Gone"'}"
if out=$(run) && [[ $out == *"end-4: 3 strings, 1 missing"* && $out == *"Caelestia: 4 strings, 1 missing"* ]]; then
  ok "missing: counts without --strict, exit 0"
else
  bad "missing: $out"
fi
rc=0
out=$(run --strict) || rc=$?
if [[ $rc -eq 1 && $out == *"missing: end4: 'Job done'"* && $out == *"missing: caelestia: 'Open' (context 'menu')"* && $out != *Gone* ]]; then
  ok "missing: --strict exits 1 and lists them"
else
  bad "missing: --strict gave $rc: $out"
fi
if out=$(run --stale) && [[ $out == *"stale: caelestia (line "*"): 'Gone'"* ]]; then ok "--stale"; else bad "--stale: $out"; fi

# 3. --json has the same with their places; --under counts only that folder
run --json "$tmp/out.json" >/dev/null
if python3 -I - "$tmp/out.json" <<'PY'
import json, sys
got = json.load(open(sys.argv[1]))
assert got == {"vi_VN": [
    {"category": "caelestia", "text": "Open", "context": "menu", "plural": "",
     "places": ["dots/.config/quickshell/ii/modules/Bar.qml:3"]},
    {"category": "end4", "text": "Job done", "context": "", "plural": "",
     "places": ["dots/.config/quickshell/ii/scripts/caelestia4/job.sh:1"]}]}, got
PY
then ok "--json"; else bad "--json"; fi
if out=$(run --strict --under "$qml/modules/nexus") && [[ $out == *"Caelestia: 1 strings, 0 missing"* && $out == *"end-4: 0 strings"* ]]; then
  ok "--under with --strict"
else
  bad "--under: $out"
fi

# 4. --strict names each kind of broken translation
broken() { # broken NAME LANG JSON PO TEXT
  catalogues "$2" "$3" "$4"
  local rc=0
  out=$(run "$2" --strict) || rc=$?
  if [[ $rc -eq 1 && $out == *"$5"* ]]; then ok "broken: $1"; else bad "broken: $1 gave $rc: $out"; fi
}
broken "a placeholder too many" vi_VN "${json/Pin/Pin %1}" "$po" "placeholders differ: 'Battery'"
broken "a line break too many" vi_VN "${json/Pin/Pin\\nmới}" "$po" "line breaks differ: 'Battery'"
broken "a tag too many" vi_VN "${json/Pin/<b>Pin</b>}" "$po" "tags differ: 'Battery'"
broken "a space at the end" vi_VN "${json/Pin/Pin }" "$po" "spaces around it differ: 'Battery'"
broken "/*keep*/ before the end" vi_VN "${json/Pin/\/*keep*\/ Pin}" "$po" "/*keep*/ goes at the very end"
broken "/*keep*/ in a .po" vi_VN "$json" "${po/Hình nền/Hình nền\/*keep*\/}" "here it would be shown"
broken "a key twice in the JSON" vi_VN "${json/\{/\{\"Battery\": \"Pin\", }" "$po" "written 2 times"
broken "an entry twice in the .po" vi_VN "$json" "$po"$'\n\n'"$(entry Wallpaper "Hình nền")" "written twice: 'Wallpaper'"
broken "an empty JSON text" vi_VN "${json/Pin/}" "$po" "missing: end4: 'Battery'"
broken "only /*keep*/" vi_VN "${json/Pin/\/*keep*\/}" "$po" "missing: end4: 'Battery'"
broken "an empty .po text" vi_VN "$json" "${po/Hình nền/}" "missing: caelestia: 'Wallpaper'"
broken "a fuzzy .po text" vi_VN "$json" "${po/msgid \"Wallpaper\"/$'#, fuzzy\nmsgid "Wallpaper"'}" "missing: caelestia: 'Wallpaper'"
broken "an obsolete .po text" vi_VN "$json" "${po/$'msgid "Wallpaper"\nmsgstr'/$'#~ msgid "Wallpaper"\n#~ msgstr'}" "missing: caelestia: 'Wallpaper'"
broken "broken quotes in the .po" vi_VN "$json" "${po/Hình nền/Hình \" nền}" "broken quotes"
broken "broken JSON" vi_VN "{" "$po" "vi_VN.json: "
broken "kana in Vietnamese" vi_VN "${json/Pin/バッテリー}" "$po" "not vi_VN text"
for pair in "ja_JP Pin_điện" "ja_JP 배터리" "ja_JP 电池" "ko_KR 電池" "ko_KR バッテリー" "zh_CN 電池" "zh_CN バッテリー" "zh_TW 电池" "zh_TW 體溫适" "zh_TW 배터리"; do
  read -r l text <<<"$pair"
  broken "$text in $l" "$l" "{\"Battery\": \"$text\"}" "" "not $l text"
done
catalogues vi_VN "$json" "$po"
sed -i 's/Language: vi_VN/Language: ja_JP/' "$tmp/tools/i18n/caelestia-vi_VN.po"
if ! out=$(run --strict) && [[ $out == *"header has no 'Language: vi_VN'"* ]]; then ok "broken: another language's header"; else bad "header: $out"; fi

# 5. Each language's own text passes, rare element names included; --all needs all five
i=0
while read -r l battery done_ root wall open nexus pm; do
  catalogues "$l" "{\"Battery\": \"$battery /*keep*/\", \"Job done\": \"$done_\", \"runs as root\": \"$root\"}" \
    "$(entry Wallpaper "$wall"; entry Open "$open" menu; entry "Nexus only" "$nexus"; entry Promethium "$pm" "chemical element")"
  if out=$(run "$l" --strict); then ok "sound: $l"; else bad "sound: $l: $out"; fi
  i=$((i + 1))
  rc=0; out=$(run --all --strict) || rc=$?
  [[ $i -lt 5 && $rc -eq 0 ]] && bad "--all passes with $i of 5 languages"
done <<'LANGS'
ja_JP バッテリー 完了 root権限で実行 壁紙 開く Nexusのみ プロメチウム
ko_KR 배터리 완료 root로_실행 배경화면 열기 Nexus만 프로메튬
zh_CN 电池 已完成 以root身份运行 壁纸 打开 仅Nexus 钷
zh_TW 電池 已完成 以root身分執行 桌布 開啟 僅Nexus 鉕
vi_VN Pin Xong chạy_bằng_root Nền Mở Nexus Prometi
LANGS
if [[ $rc -eq 0 ]]; then ok "--all: the five languages"; else bad "--all: $out"; fi

# 6. msgfmt is needed in CI only
mkdir "$tmp/bin"
ln -s "$(command -v python3)" "$tmp/bin/python3"
if out=$(PATH="$tmp/bin" CI='' "$tmp/bin/python3" -I "$tmp/tools/i18n-missing.py" --strict) && [[ $out == *"skip: msgfmt"* ]] \
  && ! out=$(PATH="$tmp/bin" CI=true "$tmp/bin/python3" -I "$tmp/tools/i18n-missing.py" --strict) && [[ $out == *"msgfmt (gettext) is not installed"* ]]; then
  ok "without msgfmt: skipped locally, a failure in CI"
else
  bad "without msgfmt: $out"
fi

# 7. No catalogue: everything counts as missing
rm "$qml/translations/vi_VN.json" "$tmp/tools/i18n/caelestia-vi_VN.po"
rc=0
out=$(run --strict) || rc=$?
if [[ $rc -eq 1 && $out == *"3 strings, 3 missing"* && $out == *"4 strings, 4 missing"* ]]; then ok "no catalogue: --strict exits 1"; else bad "no catalogue: $rc: $out"; fi

# 8. Every way a text is written
cat >"$qml/modules/Forms.qml" <<'QML'
Text { text: Translation.tr('single "quotes"') }
Text { text: Translation.tr(`backtick \u{1F33F} \ud83c\udf3f`).arg(1) }
Text { text: E4.Translation.tr(
    // a remark, "in quotes"
    "on its own line\n\"%1\"") }
Text { text: Tr.trN("%n file", "%n files", n) }
Text { text: Tr.trCtxN("note", "notes", Math.max(1, list.length), "count label") }
Text { property var t: [Tr.mark("marked"), Tr.markCtx("marked", "ctx"), Tr.markN("%n a", "%n as", 0), Tr.markCtxN("%n b", "%n bs", 0, "ctx")] }
Text { text: Tr.tr(entry.title) } // Tr.tr("the mark's text") again
Repeater { model: ["Mo", "Tu"]; Text { text: Translation.tr(modelData) } }
QML
cat >"$qml/services/Translation.qml" <<'QML'
Singleton { function units(d) { return root.tr("%1 d").arg(d); } }
QML
cat >"$plugin/I18n/Units.qml" <<'QML'
QtObject { property string gib: Tr.tr("%1 GiB") }
QML
cat >"$plugin/toast.cpp" <<'CPP'
QString mark(const QString& text);
toast(mark(u"split over "
           u"two lines"_s, { name }), util::i18n::markN(u"%n issue."_s, u"%n issues."_s, issues));
return markCtx(u"a number"_s, u"expected type"_s);
CPP
cat >"$qml/scripts/caelestia4/forms.sh" <<'SH'
tr_ 'single'; tr_ "a \"b\" \$5"
# tr_ "not this one"
python3 - <<'PY'
print(tr("embedded python"))
PY
SH
cat >"$qml/scripts/caelestia4/hyprlock-strings.sh" <<'SH'
line() { printf '%s' "$(tr_ "$2")"; }
    line str_password "Enter password"
SH
cat >"$qml/scripts/caelestia4/tool.py" <<'PY'
def tr(text, *args): return module.tr(text, *args)
print(tr("in Python "
         "over two lines", 1))
PY
cat >"$tmp/tools/greetd-gen.py" <<'PY'
print(tr("Welcome back!"))
PY
cat >"$hypr/hyprland/keybinds.lua" <<'LUA'
hl.bind("SUPER + Tab", f(), { description = "Shell: Switch windows" })
-- hl.bind("SUPER + X", f(), { description = "Shell: Commented out" })
for i = 1, 4 do
    local arrowkey = { "Left", "Right", "Up", "Down" }
    hl.bind("SUPER + " .. arrowkey[i], f({ a = arrowkey[i] }),
        { description = "Window: Focus " .. arrowkey[i] })
end
for i = 1, 2 do
    local keydirs = { "Up", "Down" }
    local descdir = { "left", "right" }
    hl.bind("SUPER + SHIFT + Page_" .. keydirs[i], f(), {description = "Window: Send " .. descdir[i]})
end
for i = 1, 10 do
    hl.bind("SUPER + " .. (i % 10), function()
        f(i)
    end, { description = "Workspace: Focus " .. i })
end
LUA
cat >"$hypr/hyprland/resizer.lua" <<'LUA'
hl.bind("SUPER + P", function() end, { description = "Window: Reset (55% x 70%)" })
LUA
cat >"$hypr/custom/keybinds.lua" <<'LUA'
hl.bind("CTRL+SUPER+Slash", f(), {description = "Edit user keybinds"} )
LUA
rc=0
out=$(run --strict --json "$tmp/out.json") || rc=$?
[[ $out == *"can't be read"* ]] && bad "forms: $out"
if python3 -I - "$tmp/out.json" <<'PY'
import json, sys
got = {(x["category"], x["context"], x["text"], x["plural"]) for x in json.load(open(sys.argv[1]))["vi_VN"]}
want = {("end4", "", x, "") for x in (
    "Battery", "Job done", "runs as root", 'single "quotes"', "backtick \U0001f33f \U0001f33f", 'on its own line\n"%1"',
    "Mo", "Tu", "single", 'a "b" $5', "embedded python", "Enter password", "in Python over two lines", "Welcome back!", "%1 d")}
want |= {("caelestia", c, x, p) for c, x, p in (
    ("", "Wallpaper", ""), ("menu", "Open", ""), ("", "Nexus only", ""), ("chemical element", "Promethium", ""),
    ("", "%n file", "%n files"), ("count label", "note", "notes"), ("", "marked", ""), ("ctx", "marked", ""),
    ("", "%n a", "%n as"), ("ctx", "%n b", "%n bs"), ("", "%1 GiB", ""), ("", "split over two lines", ""),
    ("", "%n issue.", "%n issues."), ("expected type", "a number", ""),
    ("keybind category", "Shell", ""), ("keybind category", "Window", ""), ("keybind category", "Workspace", ""),
    ("keybind: Shell", "Switch windows", ""), ("keybind: Window", "Focus <Direction>", ""),
    ("keybind: Window", "Send left", ""), ("keybind: Window", "Send right", ""),
    ("keybind: Workspace", "Focus <Number>", ""), ("keybind: Window", "Reset (55% x 70%)", ""),
    ("keybind", "Edit user keybinds", ""))}
for x in sorted(want - got): print("not found:", x)
for x in sorted(got - want): print("found, not a text:", x)
sys.exit(got != want)
PY
then ok "forms: every way a text is written"; else bad "forms"; fi

# 9. A text that can't be read fails, and says where
unreadable() { # unreadable FILE LINE
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "$2" >"$1"
  local rc=0
  out=$(run --strict) || rc=$?
  if [[ $rc -eq 1 && $out == *"not read: ${1#"$tmp"/}:1"* ]]; then ok "unreadable: $2"; else bad "unreadable: $2: $out"; fi
  rm "$1"
}
unreadable "$qml/modules/Bad.qml" 'Text { text: Translation.tr(name) }'
# shellcheck disable=SC2016 # QML and bash texts, as written
unreadable "$qml/modules/Bad.qml" 'Text { text: Translation.tr(`Hi ${name}`) }'
unreadable "$qml/modules/Bad.qml" 'Text { text: Tr.tr("Hi " + name) }'
unreadable "$qml/modules/Bad.qml" 'Text { text: Tr.tr(on ? "On" : "Off") }'
unreadable "$qml/modules/Bad.qml" 'Text { text: Tr.trCtx(name, "ctx") }'
# shellcheck disable=SC2016
unreadable "$qml/scripts/caelestia4/bad.sh" 'tr_ "Hi $name"'
unreadable "$qml/scripts/caelestia4/bad.py" 'print(tr(f"Hi {name}"))'
unreadable "$plugin/bad.cpp" 'toast(mark(name));'
unreadable "$hypr/hyprland/rules.lua" 'local t = title_patterns({ "Battery", "Wallpaper" }) -- Wallpaper is in the .po'
unreadable "$hypr/hyprland/bad.lua" 'hl.bind("SUPER + B", f(), { description = name })'

if ((fails)); then
  echo "i18n-missing tests: $fails FAILED"
  exit 1
fi
echo "i18n-missing tests: OK"
