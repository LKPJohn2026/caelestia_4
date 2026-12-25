#!/usr/bin/env bash
# caelestia4 hyprlock: notifications card (Caelestia's lock shows the notification list too).
# Reads the shell's notification store (Caelestia's Notifs: $XDG_STATE_HOME/caelestia/notifs.json; end-4's old one as
# a fallback):
# a count, then the newest few as "app · summary   HH:MM". Only app and summary, never the body: anyone at the
# screen can read it.
source "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/ii/scripts/caelestia4/tr.sh" 2>/dev/null || _tr_catalogue() { _tr_file=""; }
_tr_catalogue
exec python3 -I - "${_tr_file:-}" "${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/notifs.json" "${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/notifications/notifications.json" <<'EOF'
import html, json, sys, time, unicodedata

SHOW = 4      # newest notifications listed
WIDTH = 42    # columns per line before "…" (a Japanese, Korean or Chinese character takes two)

from datetime import datetime

def when_ms(n):
    t = n.get("time", 0)
    if isinstance(t, (int, float)):  # end-4: epoch ms
        return t
    try:  # Caelestia: ISO date string
        return datetime.fromisoformat(str(t).replace("Z", "+00:00")).timestamp() * 1000
    except ValueError:
        return 0

try:
    with open(sys.argv[1]) as f:
        catalogue = json.load(f)
except (OSError, ValueError):
    catalogue = {}

def tr(text, *args):
    text = str(catalogue.get(text) or text).removesuffix("/*keep*/").strip()
    for i, arg in enumerate(args, 1):
        text = text.replace(f"%{i}", str(arg))
    return text

notifs = []
for path in sys.argv[2:]:
    try:
        with open(path) as f:
            notifs = json.load(f)
        break
    except Exception:
        continue

notifs = sorted((n for n in notifs if isinstance(n, dict)), key=when_ms, reverse=True)
if not notifs:
    print(f'<span alpha="70%">{tr("No notifications")}</span>')
    sys.exit()

# The shell's own scripts send English names with notify-send -a (Strings.qml has the same list)
SENDERS = {
    "Wallpaper switcher": tr("Wallpaper switcher"),
    "Recorder": tr("Recorder"),
    "Presets": tr("Presets"),
    "Shell": tr("Shell"),
    "QR code": tr("QR code"),
}

def columns(s):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 0 if unicodedata.combining(c) else 1 for c in s)

def cut(s, n):
    s = " ".join(str(s or "").split())
    if columns(s) <= n:
        return s
    while s and columns(s) > n - 1:
        s = s[:-1]
    return s + "…"

print(f"<b>{tr('%1 notifications', len(notifs))}</b>")
for n in notifs[:SHOW]:
    name = str(n.get("appName") or "")
    app = cut(SENDERS.get(name, name) or tr("Application"), 16)
    summary = cut(n.get("summary"), WIDTH - columns(app) - 3)
    when = time.strftime("%H:%M", time.localtime(when_ms(n) / 1000))
    print(f'<span alpha="70%">{html.escape(app)} ·</span> {html.escape(summary)}  <span alpha="50%">{when}</span>')
if len(notifs) > SHOW:
    print(f'<span alpha="50%">{tr("and %1 more", len(notifs) - SHOW)}</span>')
EOF
