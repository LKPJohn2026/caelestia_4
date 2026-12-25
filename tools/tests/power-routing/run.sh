#!/usr/bin/env bash
# caelestia4: every Shutdown and Restart of the shell goes through SessionCommands (modules/caelestia/adapters), which
# updates first when Update before shutting down is on: sessioncommands.js's reading of a command (node), and the wiring
# of every caller (static: Caelestia's session drawer, the island's session strip, the launcher's actions, end-4's
# Session.qml, which the lock screen uses). Also which buttons Hold to confirm covers (how a hold works is in
# tools/tests/hold-to-confirm). Offline, nothing runs. Without node the node half is skipped with a note
# (CI=true: a failure). Usage: tools/tests/power-routing/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"
else
  node tools/tests/power-routing/test.js
fi

ii=dots/.config/quickshell/ii
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

# No other way to power off or restart: SessionManager.exec( only in SessionCommands.qml, and no process started with a
# power command anywhere (execDetached, a Process command, systemd-run); comments don't count
hits=$({ grep -rnE 'SessionManager\.exec\(' --include='*.qml' "$ii"
  grep -rnE '(execDetached|command:|\.exec\(|Process)' --include='*.qml' "$ii" | grep -E "[\"'\`][^\"'\`]*\\b(poweroff|reboot)\\b"; } |
  grep -vE '^[^:]+:[0-9]+:\s*//' |
  grep -vE "^$ii/modules/caelestia/adapters/SessionCommands.qml:" | sort -u || true)
if [[ -z $hits ]]; then ok "no power-off or restart outside SessionCommands"; else bad "power-offs outside SessionCommands:"; echo "$hits"; fi

for f in modules/caelestia/session/Content.qml modules/end4pc/bar/DiSession.qml modules/caelestia/launcher/services/Actions.qml; do
  grep -q 'SessionCommands\.exec(' "$ii/$f" && ok "$f runs session commands through SessionCommands" || bad "$f doesn't use SessionCommands.exec"
done
for fn in poweroff reboot rebootToFirmware; do
  body=$(awk -v fn="$fn" '$0 ~ "function " fn "\\(" { on = 1 } on { print } on && /^    }/ { exit }' "$ii/modules/common/functions/Session.qml")
  grep -q 'SessionCommands\.power(' <<<"$body" && ok "Session.$fn() goes through SessionCommands" || bad "Session.$fn() doesn't use SessionCommands.power"
done
grep -q 'SessionCommands;' "$ii/modules/caelestia/ServiceLoader.qml" && ok "SessionCommands loads at start (the option's copy)" || bad "ServiceLoader doesn't load SessionCommands"
grep -q 'property bool updateBeforePowerOff: false' "$ii/modules/common/Config.qml" && ok "updates.updateBeforePowerOff defaults to off" || bad "updateBeforePowerOff isn't off by default"
# Hold to confirm: the buttons that end the session, no other one, and nothing but the hold or a plain click runs them
drawer=$ii/modules/caelestia/session/Content.qml strip=$ii/modules/end4pc/bar/DiSession.qml
held=$(awk '/^    SessionButton \{/ { id = "" } /^        id: / { id = $2 } /^        confirmHold: true$/ { print id }' "$drawer" | sort | xargs)
[[ $held == "firmware logout reboot shutdown" ]] && ok "the drawer holds log out, shut down, restart and the firmware restart" || bad "the drawer's held buttons: $held"
held=$(grep -oE '\{ icon: .*hold: true' "$strip" | grep -oE 'tr\("[A-Za-z]+"\)' | xargs)
[[ $held == "tr(Reboot) tr(Shutdown)" ]] && ok "the island's strip holds Reboot and Shutdown" || bad "the island's held buttons: $held"
grep -q 'property bool holdToConfirm: false' "$ii/modules/common/Config.qml" && ok "Hold to confirm defaults to off" || bad "holdToConfirm isn't off by default"
grep -q 'Toaster\.toast(' <<<"$(grep -A2 'function showHoldHint' "$ii/modules/caelestia/adapters/SessionCommands.qml")" && ok "a tap says to hold the button" || bad "SessionCommands.showHoldHint shows nothing"
# QML's JS: no ??= (not in Qt's V4 before 6.x everywhere this runs)
if grep -nE '\?\?=' "$ii/modules/caelestia/adapters/SessionCommands.qml" "$ii/modules/caelestia/adapters/sessioncommands.js"; then bad "??= in SessionCommands"; else ok "no ??="; fi

((fails == 0)) || { echo "power-routing tests: $fails FAILED"; exit 1; }
echo "power-routing tests: OK"
