#!/usr/bin/env bash
# caelestia4: the bar's Network popout spinner (bar/popouts/Network.qml, utils/NetworkConnection.qml,
# components/controls/CircularIndicator.qml) built for real in Quickshell without a desktop, over a stub Nmcli
# (stubs/; no nmcli runs). shell.qml has the steps: every way a connect ends stops the spinner (once a saved profile
# NM failed with no-secrets left it spinning, redrawing the bar's window every frame, for hours).
# Then static checks: the saved-profile connect in NetworkConnection.qml passes a callback, never null; the stub has
# each Nmcli member the popout and NetworkConnection use, and the real Nmcli.qml still has them.
#
# Isolation: a temporary copy of the shell (the stub over it) under /var/tmp, the offscreen Qt platform (no
# compositor), env -i, a made-up HOME and runtime directory, a private D-Bus session.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/network-spinner/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "network-spinner: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "network-spinner: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-network-spinner.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# Only what the popout needs: the rest of qs.services needs a compositor (PanelWindow) to load at all
find "$shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml \
  ! -name RedrawWatch.qml -delete
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

fail=0
out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${NETWORK_SPINNER_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'SPIN DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'SPIN DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
if grep -E 'WARN.*(popouts/Network|NetworkConnection|CircularIndicator)\.qml' <<<"$out" | sed "s#$T#T#g"; then
  echo "FAIL: the popout, NetworkConnection or CircularIndicator has warnings"; fail=1
else echo "ok: no warning from Network.qml, NetworkConnection.qml or CircularIndicator.qml"; fi

# Static: the saved-profile connect gets a result callback (null there was the bug)
nc="$II/modules/caelestia/utils/NetworkConnection.qml"
if grep -q 'Nmcli.connectToNetwork(network.ssid, "", network.bssid, null)' <<<"$(grep -A6 'if (hasSavedProfile)' "$nc")"; then
  echo "FAIL: NetworkConnection.qml connects a saved profile with a null callback"; fail=1
else echo "ok: the saved-profile connect has a callback"; fi
# Every Nmcli member the popout and NetworkConnection use is in the stub and in the real Nmcli.qml
real="$II/modules/caelestia/adapters/Nmcli.qml" stub="$here/stubs/modules/caelestia/adapters/Nmcli.qml"
used=$(grep -ohE '\bNmcli\.[A-Za-z]+' "$II/modules/caelestia/bar/popouts/Network.qml" "$nc" | sort -u | sed 's/^Nmcli\.//')
for m in $used; do
  pat="(property [^:]*\b$m:|function $m\(|signal $m\(|alias $m:)"
  [[ $m == on* ]] && pat="signal $(sed -E 's/^on(.)/\L\1/' <<<"$m")\("
  grep -qE "$pat" "$real" || { echo "FAIL: the real Nmcli.qml has no $m"; fail=1; }
  grep -qE "$pat" "$stub" || { echo "FAIL: the stub Nmcli.qml has no $m"; fail=1; }
done
[[ $fail -eq 0 ]] && echo "ok: the stub and the real Nmcli.qml have each member used ($(wc -w <<<"$used"))"

if [[ $fail -eq 0 ]]; then echo "network-spinner tests: OK"; echo "SMOKE OK"
else echo "network-spinner tests: FAILED"; fi
exit $fail
