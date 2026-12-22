#!/usr/bin/env bash
# Run against an extracted source tree and, optionally, its release binary.
set -euo pipefail
src=${1:?expected Loaf source directory}
fail=0
if grep -q 'org.freedesktop.FileManager1' "$src/cpp/native.cpp"; then
    echo "Loaf claims Show in Folder" >&2
    fail=1
fi
handler=$(sed -n '/if (kind === "trash" && r && r.failed/,/if (r && r.reload_drives)/p' "$src/qml/main.qml")
if [[ $handler != *'window.toast("error"'* || $handler == *delete_items* || $handler == *askConfirm* ]]; then
    echo "Trash failure should report the error without offering permanent deletion" >&2
    fail=1
fi
if ! grep -q 'existing folder and its contents to the trash' "$src/qml/ConflictDialog.qml"; then
    echo "Replace should explain where the previous folder goes" >&2
    fail=1
fi

# Archive, transfer and eject must not discard filesystem flush errors.
if grep -Eq '^[[:space:]]*(crate::)?fsops::sync_filesystem\(.*\);$' "$src/src/"{core,drives}.rs; then
    echo "Unchecked filesystem flush" >&2
    fail=1
fi
if ! grep -q 'sync_filesystem(Path::new(&d.mount_point))' "$src/src/drives.rs"; then
    echo "Eject must flush the mounted volume before unmounting" >&2
    fail=1
fi

# Exercise the real native service registration in isolation. Skip unrelated
# startup tasks by substituting a minimal QML root after setup_engine.
if [[ -n ${2:-} ]]; then
    tmp=$(mktemp -d)
    trap 'rm -rf -- "$tmp"' EXIT
    printf 'import QtQuick\nItem {}\n' > "$tmp/root.qml"
    env -i PATH="$PATH" HOME="$tmp" XDG_RUNTIME_DIR="$tmp" LOAF_QML="$tmp/root.qml" \
        QT_QPA_PLATFORM=offscreen dbus-run-session -- bash -eu -c '
        export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"
        "$1" >"$HOME/log" 2>&1 &
        pid=$!
        trap "kill $pid 2>/dev/null || true; wait $pid || true" EXIT
        for ((i=0; i<100; i++)); do
            if dbus-send --session --print-reply --reply-timeout=1000 --dest=io.github.m_uvex.Loaf \
                    /io/github/m_uvex/Loaf org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1; then
                owner=$(dbus-send --session --print-reply --dest=org.freedesktop.DBus \
                    /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:org.freedesktop.FileManager1)
                [[ $owner == *"boolean false"* ]] || { echo "FileManager1 taken at runtime" >&2; exit 1; }
                exit 0
            fi
            sleep 0.1
        done
        echo "Loaf did not register its private service" >&2
        exit 1
    ' bash "$2"
fi
exit "$fail"
