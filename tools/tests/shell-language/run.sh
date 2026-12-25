#!/usr/bin/env bash
# caelestia4: one language for the whole shell, in Quickshell without a desktop.
#  1. ServiceLoader keeps general.language (shell.json) and end-4's language.ui (config.json) the same: a language once
#     picked for the end-4 parts alone is taken over, and so is a later edit of either by hand; a nonsense one is put back
#  2. services/Translation.qml and DateTime.qml write dates, times and lengths of time in the chosen language's order
#  3. scripts/caelestia4/tr.sh finds the same catalogue for a locale (zh_HK reads zh_TW, es_ES reads es_MX, ...)
# Isolation: a temporary copy of the shell, the offscreen Qt platform, env -i, a made-up HOME and runtime directory, a
# private D-Bus session. end4pc-load's stand-ins for the services that would reach out (no weather request is made).
# Needs this fork's Quickshell and the Caelestia plugin built from this tree (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml).
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job. Prints "SMOKE OK" when all passed.
# Usage: tools/tests/shell-language/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout jq; do
  command -v "$tool" >/dev/null || { echo "shell-language: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "shell-language: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-shell-language.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home" fail=0
mkdir -p "$T/run" "$home"/{.config/caelestia,.config/illogical-impulse,.local/state,.cache,.local/share}
chmod 700 "$T/run"

# 3. tr.sh, with a made-up catalogue per language that says its own name
mkdir -p "$T/tr/scripts/caelestia4" "$T/tr/translations"
cp "$II/scripts/caelestia4/tr.sh" "$T/tr/scripts/caelestia4/"
for l in en_US vi_VN ja_JP ko_KR zh_CN zh_TW es_MX; do echo "{\"x\": \"$l\"}" >"$T/tr/translations/$l.json"; done
tr_case() { # tr_case WANT UI [VAR=value...]
  local want=$1 ui=$2 got
  shift 2
  echo "{\"language\": {\"ui\": \"$ui\"}}" >"$home/.config/illogical-impulse/config.json"
  got=$(env -i PATH="$PATH" HOME="$home" "$@" bash -c 'set -euo pipefail; source "$1"; tr_ x' _ "$T/tr/scripts/caelestia4/tr.sh")
  if [[ $got == "$want" ]]; then echo "ok: tr.sh: $ui $* reads $want"
  else echo "FAIL: tr.sh: $ui $*: got $got, wanted $want"; fail=1; fi
}
tr_case vi_VN auto LANG=vi_VN.UTF-8
tr_case ja_JP auto LANG=ja
tr_case zh_TW auto LANG=zh_HK.UTF-8
tr_case zh_CN auto LANG=zh_SG
tr_case es_MX auto LANG=es_ES.UTF-8
tr_case x auto LANG=sv_SE.UTF-8
tr_case x auto LANG=C.UTF-8 LANGUAGE=ja
tr_case ko_KR auto LANG=vi_VN.UTF-8 LANGUAGE=ko:vi
tr_case vi_VN auto LANG=sv_SE.UTF-8 LANGUAGE=sv:vi
tr_case en_US en_US LANG=vi_VN.UTF-8
tr_case x ../../x LANG=vi_VN.UTF-8
rm "$home/.config/illogical-impulse/config.json"
got=$(env -i PATH="$PATH" HOME="$home" LANG=ja_JP.UTF-8 bash -c 'set -euo pipefail; source "$1"; tr_ x' _ "$T/tr/scripts/caelestia4/tr.sh")
if [[ $got == ja_JP ]]; then echo "ok: tr.sh: without config.json, in a script with set -e"
else echo "FAIL: tr.sh without config.json: got $got, wanted ja_JP"; fail=1; fi

# 1 and 2. The shell copy with only what ServiceLoader and the two services need
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus CalendarEvents DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/../end4pc-load/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
# ServiceLoader's start-up block wakes services that need a desktop or the network: only its sync stays
python3 -I - "$shell/modules/caelestia/ServiceLoader.qml" <<'PY' || { echo "FAIL: ServiceLoader's Component.onCompleted changed (update run.sh)"; exit 1; }
import re, sys
text = open(sys.argv[1]).read()
new, n = re.subn(r"    Component\.onCompleted: \{\n.*?^    \}\n", "    Component.onCompleted: syncEnd4()\n", text, flags=re.M | re.S)
open(sys.argv[1], "w").write(new)
sys.exit(n != 1)
PY
echo '{}' >"$home/.config/caelestia/shell.json"
echo '{"language": {"ui": "ja_JP"}}' >"$home/.config/illogical-impulse/config.json"
run() { # run VAR=value...: the shell, with these languages
  local out status
  out=$(env -i PATH="$PATH" "$@" HOME="$home" XDG_CONFIG_HOME="$home/.config" \
    XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
    XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
    dbus-run-session -- timeout 60 qs -p "$shell" --no-color 2>&1); status=$?
  grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /'
  if ! grep -q 'LANGUAGE DONE fails=0' <<<"$out"; then
    fail=1
    grep -q 'LANGUAGE DONE' <<<"$out" || { echo "FAIL: the run did not finish (qs exit $status)"; tail -15 <<<"$out" | sed "s#$T#T#g"; }
  fi
}
run LANG=vi_VN.UTF-8
# Both files on disk say the same at the end
got=$(jq -r .general.language "$home/.config/caelestia/shell.json") ui=$(jq -r .language.ui "$home/.config/illogical-impulse/config.json")
if [[ $got == en_US && $ui == en_US ]]; then echo "ok: shell.json and config.json both hold the language"
else echo "FAIL: on disk: general.language=$got language.ui=$ui"; fail=1; fi
# The system's languages mixed: dates are LC_TIME's as a whole, never Japanese names in a French order
echo '{}' >"$home/.config/caelestia/shell.json"
echo '{}' >"$home/.config/illogical-impulse/config.json"
run MIXED=1 LANG=fr_FR.UTF-8 LANGUAGE=fr:en LC_TIME=ja_JP.UTF-8
((fail == 0)) && { echo "shell-language tests: OK"; echo "SMOKE OK"; }
exit "$fail"
