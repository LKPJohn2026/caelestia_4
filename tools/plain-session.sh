#!/usr/bin/env bash
# caelestia4: the plain "Hyprland" session on the login screen. Hyprland's package brings it beside "Hyprland
# (uwsm-managed)", and this setup has no shell in it: the shell, clipboard history and the rest are uwsm's units.
#   tools/plain-session.sh hide   takes /usr/share/wayland-sessions/hyprland.desktop away, and a NoExtract line in
#                                 /etc/pacman.conf keeps Hyprland's updates from bringing it back
#   tools/plain-session.sh show   takes that line out again and puts the entry back
# install.sh asks about it once: a "no" there, or "show" here, is remembered (KEEP below).
# Run as your user: it asks for sudo. uwsm itself needs a hyprland.desktop to start Hyprland: tools/uwsm-setup.sh puts
# one in ~/.local/share/wayland-sessions, where login screens don't look. Other accounts here that use Hyprland need
# their own (tools/uwsm-setup.sh, run by them) before it is hidden.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="${C4_ROOT:-}" # for the test: a folder instead of /
CONF="$ROOT/etc/pacman.conf"
SESSIONS="$ROOT/usr/share/wayland-sessions"
REGREET="$ROOT/var/lib/regreet/state.toml"
OWN="${XDG_DATA_HOME:-$HOME/.local/share}/wayland-sessions/hyprland.desktop"
KEEP="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4/keep-plain-session"
ENTRY=usr/share/wayland-sessions/hyprland.desktop
NOTE="# caelestia4 (tools/plain-session.sh): the login screen's Hyprland without the shell"
say() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
die() { echo "$*" >&2; exit 1; }
[[ "$(id -u)" -ne 0 ]] || die "Run as your user, not root."

tmp=$(mktemp)
trap 'rm -f -- "$tmp"' EXIT
left_out() { grep -qxF "$ENTRY" < <(pacman-conf --config "$1" NoExtract); }
# The new config replaces the old one only if pacman reads the same out of it but for that line (it takes an empty or a
# cut-off file without a word), and in one step: a full disk leaves the old one as it was. Its owner and mode stay
replace_conf() {
  local conf was now
  conf=$(readlink -f -- "$CONF")
  was=$(pacman-conf --config "$conf" | { grep -vxF "NoExtract = $ENTRY" || true; })
  now=$(pacman-conf --config "$tmp" | { grep -vxF "NoExtract = $ENTRY" || true; })
  [[ -n "$was" && "$was" == "$now" ]] || die "$CONF would have come out wrong: nothing was changed."
  sudo cp -p -- "$conf" "$conf.caelestia4-new"
  sudo cp -- "$tmp" "$conf.caelestia4-new" && sudo cmp -s -- "$tmp" "$conf.caelestia4-new" ||
    { sudo rm -f -- "$conf.caelestia4-new"; die "$CONF couldn't be written: nothing was changed."; }
  sudo mv -- "$conf.caelestia4-new" "$conf"
}

case "${1:-}" in
  hide)
    [[ -e "$SESSIONS/hyprland-uwsm.desktop" ]] || die "There is no \"Hyprland (uwsm-managed)\" entry in $SESSIONS: the plain one stays."
    [[ -e "$OWN" ]] || die "$OWN is missing, and uwsm would find no Hyprland to start: run tools/uwsm-setup.sh first."
    # SDDM's and LightDM's autologin: without the entry it names, it would stop at the login screen
    auto=$(grep -rlsiE '^[[:space:]]*(Session|autologin-session)[[:space:]]*=[[:space:]]*hyprland(\.desktop)?[[:space:]]*$' "$ROOT"/etc/sddm.conf "$ROOT"/etc/sddm.conf.d "$ROOT"/etc/lightdm || true)
    [[ -z "$auto" ]] || die "$auto logs in to the plain session by itself: set hyprland-uwsm there first."
    if ! left_out "$CONF"; then
      awk -v note="$NOTE" -v line="NoExtract = $ENTRY" '{ print } /^[[:space:]]*\[options\]/ && !done { print note; print line; done = 1 }' "$CONF" >"$tmp"
      left_out "$tmp" || die "$CONF has no [options] section, or pacman can't read it: nothing was changed."
      replace_conf
      say "$CONF: updates of Hyprland leave the plain session out"
    fi
    [[ ! -e "$SESSIONS/hyprland.desktop" ]] || sudo rm -f -- "$SESSIONS/hyprland.desktop"
    # ReGreet picks each account's last session, and nothing at all when that one is gone: a login then starts a bare
    # shell. The accounts that had the plain one get the other
    if grep -qs '= "Hyprland"$' "$REGREET"; then
      sudo sed -i '/^\[user_to_last_sess\]/,/^\[/s/= "Hyprland"$/= "Hyprland (uwsm-managed)"/' "$REGREET"
    fi
    rm -f -- "$KEEP"
    say "the login screen has only \"Hyprland (uwsm-managed)\" now (undo: tools/plain-session.sh show)"
    ;;
  show)
    # The line this script or the docs' earlier command made; one that names other files too is the user's
    awk -v note="$NOTE" -v entry="$ENTRY" '
      $0 == note { next }
      { l = $0; gsub(/[[:space:]]/, "", l) }
      l == "NoExtract=" entry { next }
      { print }' "$CONF" >"$tmp"
    ! left_out "$tmp" || die "a NoExtract line of your own, in $CONF or a file it includes, names $ENTRY: take it out there first."
    cmp -s "$tmp" "$CONF" || replace_conf
    # (the uwsm entry is of the same package: without it Hyprland isn't installed, and pacman wouldn't write over ours)
    if [[ -e "$SESSIONS/hyprland-uwsm.desktop" && ! -e "$SESSIONS/hyprland.desktop" ]]; then
      sudo install -m644 -- "$REPO/dots-extra/uwsm/hyprland.desktop" "$SESSIONS/hyprland.desktop"
    fi
    mkdir -p "$(dirname "$KEEP")" && : >"$KEEP"
    say "the login screen has the plain \"Hyprland\" again"
    ;;
  *) echo "Usage: $0 hide | show" >&2; exit 2 ;;
esac
