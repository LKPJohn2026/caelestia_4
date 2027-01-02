#!/usr/bin/env bash
# caelestia4: what the shell does to saved networks, in Quickshell without a desktop or NetworkManager. The real Nmcli
# adapter, Nexus pages (Add network, Saved networks, a network's page) and bar popouts run over a stand-in nmcli
# (./nmcli) that keeps its profiles in a file; shell.qml works them and looks at the profiles after. Checked:
#   - Add network deletes nothing it didn't make: not by leaving the page, not by failing, not when the network is saved
#     already; the saved profile stays until the new one has worked, and its own settings are kept
#   - Forget, Disconnect, IPv4 and "Connect automatically" act on the network's own profile, also when its name isn't the
#     network's and a VPN, a wired or another Wi-Fi profile has that name; the switch leaves the password alone
#   - a network's page forgets nothing while the connected profile is still another network's
#   - names with ":" and "\" are read as they are
#   - a wrong password in the bar's popout, or a slow network, costs no saved profile
#   - Add network connects with a copy that isn't bound to a router or an adapter that is gone; a second Enter starts no
#     second attempt; a network's page follows its profile when a copy replaces it
#   - a password refused at once in the popout ends the wait for its connection, and empties nothing typed after it
#   - a saved network connects by its own profile, also one bound to a weaker access point; a typed password binds none.
#     One bound to an access point or adapter that is gone gives way to another profile, or is freed, for good only if it
#     connects then
#   - the list of networks moving to another access point of the same name loses no password question and closes no
#     page; a network that takes long is not called failed meanwhile, and a connect is answered once, after every try
#   - NetworkManager starting the old profile again between two typed passwords doesn't cost the right one; a start that
#     was ended for a mistyped password, or for a page that was left, comes back
#   - a network that isn't saved is asked for its password before the current connection ends: in the bar's popout, and
#     in Nexus on "Add network" with the name filled in as the access point has it, a saved hidden one still hidden. So is
#     one whose profile was deleted outside the shell
#
# Isolation: a temporary copy of the shell, the offscreen Qt platform, env -i, a made-up HOME and runtime directory, no
# D-Bus. Run by tools/ci-qml.sh (QMLRUN); it needs this fork's Quickshell and the Caelestia plugin. Prints "SMOKE OK"
# when all passed.
# Usage: tools/tests/network-profiles/run.sh        Exit: 0 passed, 1 failed, 2 could not run
# NETWORK_PROFILES_ONLY=TEXT runs only the cases with TEXT in their name, and does not pass; NETWORK_PROFILES_DEBUG=1
# prints the shell's whole log
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs python3 timeout; do
  command -v "$tool" >/dev/null || { echo "network-profiles: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "network-profiles: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-network-profiles.XXXXXX") || exit 2
trap 'rm -rf -- "$T"' EXIT
shell=$T/shell
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
cp "$here/shell.qml" "$shell/shell.qml"
# A PanelWindow needs a compositor even to load: end4pc-load's stand-in, in the copy only (none of them is made here)
for f in services/Idle.qml modules/caelestia/adapters/NotifData.qml modules/caelestia/components/containers/StyledWindow.qml; do
  sed -i -E 's/^([[:space:]]*)PanelWindow \{/\1TestPanelWindow {/' "$shell/$f"
  cp "$here/../end4pc-load/stubs/modules/end4pc/widgets/TestPanelWindow.qml" "$shell/$(dirname "$f")/"
done
home=$T/home
mkdir -p "$home"/{.config/caelestia,.local/state,.cache,.local/share} "$T"/{run,bin,nm}; chmod 700 "$T/run"
echo '{"appearance": {"anim": {"durations": {"scale": 0}}}}' >"$home/.config/caelestia/shell.json"
cp "$here/nmcli" "$T/bin/"
echo '{"profiles": [], "aps": [], "active": {}, "trying": ""}' >"$T/nm/world.json"; : >"$T/nm/log"

env -i PATH="$T/bin:$PATH" C4_NM="$T/nm" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 QML_IMPORT_PATH="$plugin" \
  NETWORK_PROFILES_ONLY="${NETWORK_PROFILES_ONLY:-}" \
  timeout 420 qs -p "$shell" --no-color >"$T/log" 2>&1
status=$?
[[ -n ${NETWORK_PROFILES_DEBUG:-} ]] && sed "s#$T#T#g" "$T/log"
grep -oE '(ok|FAIL): .*' "$T/log"
fail=0
grep -q 'PROFILES DONE fails=0' "$T/log" || { echo "FAIL: not all passed (qs exit $status)"; fail=1; }
# (the binding loop is the popout's closing animation, which has nothing to do with the profiles)
if grep -E '(WARN|ERROR).*(Nmcli|NetworkConnection|WirelessPassword|pages/network/[A-Za-z]*)\.qml' "$T/log" | grep -v 'Binding loop' | sed "s#$T#T#g" | sort -u | grep .; then
  echo "FAIL: the network pages, the popout or Nmcli warn"; fail=1
else echo "ok: no warning from them"; fi
if [[ $fail -ne 0 ]]; then
  grep -E 'ERROR|caused by|is not a type|rror:' "$T/log" | sed "s#$T#T#g" | sort -u | tail -15
  exit 1
fi
echo "SMOKE OK"
