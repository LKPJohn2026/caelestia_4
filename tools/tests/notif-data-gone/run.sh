#!/usr/bin/env bash
# caelestia4: a notification popup that outlives its NotifData, built for real in Quickshell without a desktop: the
# popup (modules/caelestia/notifications/Notification.qml) with a stub NotifData (stubs/modules) that has the real
# lock, unlock and close. Passes when no binding or handler of Notification.qml warns once its notification is
# destroyed under a live popup (the host logged a burst of "Cannot read property ... of null"; the exact host order
# is unconfirmed). The popup's own end (unlock, close, destroy) is only a no-warning check, not a reproduction.
# Then a static check: the popup list's delegate (Content.qml) has its safety net for a notification gone mid-removal.
#
# Isolation: a temporary copy of the shell (the stubs over it) under /var/tmp, the offscreen Qt platform (no
# compositor, no window), env -i, a made-up HOME and runtime directory, a private D-Bus session.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/notif-data-gone/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "notif-data-gone: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "notif-data-gone: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-notif-data-gone.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# Only the services the popup uses: the rest of qs.services needs a compositor (PanelWindow) to load at all
find "$shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml \
  ! -name AssistantHandoff.qml -delete
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

fail=0
out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${NOTIF_DATA_GONE_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'GONE DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'GONE DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
if grep -E 'WARN.*Notification\.qml' <<<"$out" | sed "s#$T#T#g" | sed -n 1,20p | grep .; then
  echo "FAIL: Notification.qml warns once its notification is gone"; fail=1
else echo "ok: no warning from Notification.qml"; fi

# Static: the delegate's safety net (presence only): it ends its removal if its notification is destroyed mid-way
wrapper=$(sed -n '/^    component NotifWrapper: Item {$/,/^    }$/p' "$II/modules/caelestia/notifications/Content.qml")
if grep -q 'onModelDataChanged' <<<"$wrapper" && grep -q 'wrapper.ListView.delayRemove = false' <<<"$wrapper"; then
  echo "ok: Content.qml's delegate has its safety net for a notification gone mid-removal"
else echo "FAIL: Content.qml's NotifWrapper does not end delayRemove when modelData turns null"; fail=1; fi

if [[ $fail -eq 0 ]]; then echo "notif-data-gone tests: OK"; echo "SMOKE OK"; else echo "notif-data-gone tests: FAILED"; fi
exit $fail
