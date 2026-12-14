#!/usr/bin/env bash
# caelestia4: Send in the Review box, end to end, offline. See run.py. Exit: 0 passed, 1 failed, 2 could not run
set -u
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "review-send: the Caelestia plugin is not in $plugin"; exit 2; }
for tool in qs dbus-run-session python3; do
  command -v "$tool" >/dev/null || { echo "review-send: $tool is not installed"; exit 2; }
done
REVIEW_SEND_PLUGIN="$plugin" exec python3 -I "$(dirname "$0")/run.py"
