#!/usr/bin/env bash
# tools/plain-session.sh in a folder of its own instead of / (C4_ROOT), with a sudo that only runs its command: hiding
# the plain "Hyprland" session, doing it again, bringing it back, and the cases where it has to leave things alone.
# Then hypr-notice.sh no-uwsm, with stubs for the dialog and hyprctl: "Log out" ends that session, nothing else does.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n "${C4_SANDBOX:-}" ]] || exec "$repo/tools/ci/sandbox.sh" "$(readlink -f "${BASH_SOURCE[0]}")" "$@"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
command -v pacman-conf >/dev/null || { echo "skipped: pacman-conf is not here (not Arch)"; exit 0; }

mkdir "$tmp/bin"
printf '#!/bin/sh\nexec "$@"\n' >"$tmp/bin/sudo"
chmod +x "$tmp/bin/sudo"
export PATH="$tmp/bin:$PATH" LANG=C.UTF-8 LC_ALL=C.UTF-8
unset XDG_DATA_HOME XDG_CONFIG_HOME
entry=usr/share/wayland-sessions/hyprland.desktop

# fresh NAME [LINE]: a system with both sessions, its pacman.conf with LINE under [options]
fresh() {
  root="$tmp/$1"
  export C4_ROOT="$root" HOME="$root/home"
  mkdir -p "$root/etc" "$root/usr/share/wayland-sessions" "$HOME/.local/share/wayland-sessions"
  touch "$root/$entry" "$root/usr/share/wayland-sessions/hyprland-uwsm.desktop" "$HOME/.local/share/wayland-sessions/hyprland.desktop"
  printf '# mine\n[options]\n%s\nArchitecture = x86_64\n[core]\nServer = https://example.invalid/$repo\n' "${2:-#NoExtract   =}" >"$root/etc/pacman.conf"
  chmod 640 "$root/etc/pacman.conf"
  cp -p "$root/etc/pacman.conf" "$root/before.conf"
}
plain() { "$repo/tools/plain-session.sh" "$@"; }
left_out() { grep -qxF "$entry" < <(pacman-conf --config "$C4_ROOT/etc/pacman.conf" NoExtract); }
same() { cmp -s "$C4_ROOT/etc/pacman.conf" "$C4_ROOT/before.conf"; }
refused() { ! plain "$1" >/dev/null 2>&1 && same && [[ -e "$C4_ROOT/$entry" ]]; }

fresh both "NoExtract = usr/share/doc/*"
check "hide works" plain hide
check "the entry is gone" test ! -e "$root/$entry"
check "the other one stays" test -e "$root/usr/share/wayland-sessions/hyprland-uwsm.desktop"
check "pacman leaves the file out" left_out
check "a NoExtract line of the user's stays" grep -qxF "NoExtract = usr/share/doc/*" "$root/etc/pacman.conf"
check "the repositories are still there" test "$(pacman-conf --config "$root/etc/pacman.conf" --repo-list)" = core
check "the file keeps its mode" test "$(stat -c %a "$root/etc/pacman.conf")" = 640
cp "$root/etc/pacman.conf" "$root/once.conf"
touch "$root/$entry"
check "hide again works" plain hide
check "hide again adds nothing" cmp "$root/etc/pacman.conf" "$root/once.conf"
check "hide again takes an entry that came back" test ! -e "$root/$entry"
check "show works" plain show
check "show gives the same pacman.conf as before" same
check "show puts the entry back" cmp "$root/$entry" "$repo/dots-extra/uwsm/hyprland.desktop"

check "show remembers it" test -e "$HOME/.local/state/caelestia4/keep-plain-session"
plain hide >/dev/null
check "hide forgets that" test ! -e "$HOME/.local/state/caelestia4/keep-plain-session"

# Nothing but a whole pacman.conf replaces the old one
fresh full
printf '#!/bin/sh\ncase "$1 $4" in "cp "*caelestia4-new) head -c 40 "$3" >"$4"; exit 1 ;; esac\nexec "$@"\n' >"$tmp/bin/sudo"
check "a disk that is full leaves pacman.conf as it was" refused hide
check "and no half of it beside it" test ! -e "$root/etc/pacman.conf.caelestia4-new"
printf '#!/bin/sh\nexec "$@"\n' >"$tmp/bin/sudo"
plain hide >/dev/null; cp -p "$root/etc/pacman.conf" "$root/before.conf"; chmod 000 "$root/etc/pacman.conf"
plain show >/dev/null 2>&1 && bad "show stops at a pacman.conf it can't read" || ok "show stops at a pacman.conf it can't read"
chmod 640 "$root/etc/pacman.conf"
check "and leaves it" same
fresh link; mv "$root/etc/pacman.conf" "$root/etc/real.conf"; ln -s real.conf "$root/etc/pacman.conf"
plain hide >/dev/null
check "a pacman.conf that is a link stays one" test -L "$root/etc/pacman.conf"
check "and what it leads to has the line" left_out

# ReGreet's memory of who picked what
fresh memory; mkdir -p "$root/var/lib/regreet"
printf 'last_user = "Hyprland"\n\n[user_to_last_sess]\na = "Hyprland"\nb = "Plasma (Wayland)"\n' >"$root/var/lib/regreet/state.toml"
plain hide >/dev/null
check "who last had the plain session gets the other one" grep -qxF 'a = "Hyprland (uwsm-managed)"' "$root/var/lib/regreet/state.toml"
check "nobody else's changes" bash -c 'grep -qxF "b = \"Plasma (Wayland)\"" "$1" && grep -qxF "last_user = \"Hyprland\"" "$1"' _ "$root/var/lib/regreet/state.toml"

fresh auto; mkdir -p "$root/etc/sddm.conf.d"; printf '[Autologin]\nUser=a\nSession=hyprland\n' >"$root/etc/sddm.conf.d/a.conf"
check "an autologin to the plain session is left alone" refused hide
fresh autouwsm; mkdir -p "$root/etc/sddm.conf.d"; printf '[Autologin]\nUser=a\nSession=hyprland-uwsm\n' >"$root/etc/sddm.conf.d/a.conf"
check "one to the right session is no hindrance" plain hide
fresh removed; plain hide >/dev/null; rm "$root/usr/share/wayland-sessions/hyprland-uwsm.desktop"; plain show >/dev/null
check "show makes no entry when Hyprland isn't installed" test ! -e "$root/$entry"

fresh docs "NoExtract   = $entry" # what docs/install.md had people do by hand
plain hide >/dev/null
check "a line made by hand is enough" same
plain show >/dev/null
check "show takes it out" bash -c '! grep -q NoExtract "$1"' _ "$root/etc/pacman.conf"

fresh nouwsm; rm "$root/usr/share/wayland-sessions/hyprland-uwsm.desktop"
check "without the uwsm session nothing is hidden" refused hide
fresh noown; rm "$HOME/.local/share/wayland-sessions/hyprland.desktop"
check "without uwsm's own entry nothing is hidden" refused hide
fresh nooptions; printf '[core]\nServer = https://example.invalid/$repo\n' >"$root/etc/pacman.conf"; cp "$root/etc/pacman.conf" "$root/before.conf"
check "a pacman.conf without [options] is left alone" refused hide
fresh shared "NoExtract = $entry usr/share/doc/*"; rm "$root/$entry"
check "show doesn't touch a line that names other files too" bash -c '! "$1" show' _ "$repo/tools/plain-session.sh"
check "and changes nothing" same

# The notice of the plain session
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/dialog"\necho "$ANSWER"\n' "$tmp" >"$tmp/bin/hyprland-dialog"
printf '#!/bin/sh\necho "$*" >>"%s/hyprctl"\n' "$tmp" >"$tmp/bin/hyprctl"
printf '#!/bin/sh\necho "$*" >>"%s/notify"\n' "$tmp" >"$tmp/bin/notify-send"
chmod +x "$tmp"/bin/*
notice() { : >"$tmp/hyprctl"; : >"$tmp/notify"; ANSWER=$1 bash "$repo/dots/.config/quickshell/ii/scripts/caelestia4/hypr-notice.sh" no-uwsm; }
notice "Log out"
check "the plain session's window names the right session" grep -q 'Hyprland (uwsm-managed)' "$tmp/dialog"
check "its Log out ends the session" grep -qxF "dispatch hl.dsp.exit()" "$tmp/hyprctl"
notice "Close"
check "its Close doesn't" test ! -s "$tmp/hyprctl"
notice ""
check "nor does closing the window" test ! -s "$tmp/hyprctl"
check "no notification is sent beside it" test ! -s "$tmp/notify"
sleep 4 # (it looks after 3 s whether the window is there)
check "nor a line of Hyprland's, once the window was answered" test ! -s "$tmp/hyprctl"
# A dialog that runs but gets no window, as in a virtual machine; then one that has it
printf '#!/bin/bash\nread -r -t 5 <> <(:)\n' >"$tmp/bin/hyprland-dialog"
notice "" || true
check "without a window Hyprland's own line says it" grep -q '^notify .*Started without uwsm' "$tmp/hyprctl"
printf '#!/bin/sh\n[ "$1" = clients ] && echo "title: Started without uwsm"; echo "$*" >>"%s/hyprctl"\n' "$tmp" >"$tmp/bin/hyprctl"
notice "" || true
check "with one it doesn't" bash -c '! grep -q "^notify" "$1"' _ "$tmp/hyprctl"

[[ $fails -eq 0 ]] && echo "plain-session tests: OK" || { echo "plain-session tests: FAILED ($fails)"; exit 1; }
