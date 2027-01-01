#!/usr/bin/env bash
# The packages of a CI job (lint: .github/workflows/lint.yml, qml: .github/workflows/qml.yml), in its
# archlinux:base-devel container, as root; tools/ci/local.sh uses it for the same container on your computer, so both
# get the same tools. Not for a real machine: it upgrades the whole system, so it refuses to run anywhere else. Also in
# another container (a distrobox is one, with your home folder in it): GitHub or local.sh has to have made it.
#   - every pacman command is tried 3 times, 30 s apart (mirrors fail now and then); pacman 7's download sandbox is
#     turned off only if this kernel or container can't give it Landlock
#   - lint: what tools/ci-lint.sh and its tests run, and nothing of the desktop. Some are in the image already; they are
#     named here so that this doesn't depend on it
#   - qml: Quickshell's depends and makedepends, read from packaging/caelestia4-quickshell/PKGBUILD (not copied here),
#     the Caelestia plugin's (tools/build-caelestia-plugin.sh and its CMake: libqalculate, aubio, lm_sensors, cmake,
#     ninja, pkgconf; ccache, which only the workflow and local.sh use), the pinned libcava and M3Shapes builds'
#     (tools/ci/build-pinned-deps.sh: meson, fftw, iniparser) and the tests' (tools/ci-qml.sh: sway as a headless
#     compositor, dbus, rsync, python for acp-loop, jq)
#   - the user "builder" (makepkg refuses root; the tests run as a normal user), owning the checkout
# Usage: tools/ci/arch-deps.sh lint|qml
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2

[[ ${GITHUB_ACTIONS:-} == true || ${C4_CI_LOCAL:-} == 1 ]] && [[ $(id -u) -eq 0 && -f /etc/arch-release ]] &&
  [[ -e /.dockerenv || -e /run/.containerenv ]] ||
  { echo "arch-deps: only for the CI container (made by GitHub Actions or tools/ci/local.sh; root, Arch)" >&2; exit 2; }
job=${1:-}
[[ $# -eq 1 && ($job == lint || $job == qml) ]] || { echo "usage: $0 lint|qml" >&2; exit 2; }

nosandbox=()
log=$(mktemp)
trap 'rm -f "$log"' EXIT
pm() { # pm ARGS...: pacman, 3 tries; without its sandbox when Landlock is missing
  local attempt
  for attempt in 1 2 3; do
    if pacman --noconfirm "${nosandbox[@]}" "$@" 2>&1 | tee "$log"; then return 0; fi # pipefail: pacman's status
    if [[ ${#nosandbox[@]} -eq 0 ]] && grep -qiE 'landlock|sandbox' "$log"; then
      echo "::warning::pacman's sandbox is not available here, running it with --disable-sandbox"
      nosandbox=(--disable-sandbox); continue
    fi
    echo "::warning::pacman $* failed (attempt $attempt of 3)"
    [[ $attempt -lt 3 ]] && sleep 30
  done
  return 1
}

if [[ $job == lint ]]; then
  # lua is Arch's own, the one its Hyprland reads the config with
  pkgs=(git python python-gobject jq nodejs lua shellcheck gettext sudo # sudo: visudo
        iproute2 util-linux procps-ng                                   # ip, unshare and setpriv, pgrep and pkill
        python-pillow                                                   # the pictures of tests/wallpaper-index
        rsync                                                           # tests/install-safe runs the installer whole
        zbar imagemagick)                                               # scan-qr reads real QR codes
else
  mapfile -t qs_deps < <(
    # shellcheck disable=SC1091,SC2154 # the PKGBUILD sets depends and makedepends
    source packaging/caelestia4-quickshell/PKGBUILD && printf '%s\n' "${depends[@]}" "${makedepends[@]}")
  [[ ${#qs_deps[@]} -gt 0 ]] || { echo "arch-deps: no depends read from the PKGBUILD" >&2; exit 1; }
  extra=(cmake ninja pkgconf libqalculate aubio lm_sensors # the plugin
         ccache                                            # its unchanged objects (.github/workflows/qml.yml)
         fish gettext                                      # its translations (scripts/trs.fish runs msgfmt)
         meson fftw iniparser                              # libcava (tools/ci/build-pinned-deps.sh)
         sway dbus rsync git libcap python jq)             # the tests (libcap: setcap, below; python: acp-loop's stub agent)
  pkgs=("${qs_deps[@]}" "${extra[@]}")
fi
echo "installing: ${pkgs[*]}"
pm -Syu --needed "${pkgs[@]}"

if [[ $job == qml ]]; then
  # Arch rolls: what this run had
  pacman -Q qt6-base qt6-declarative qt6-shadertools sway
  pacman -Qq | grep '^wlroots' | xargs -r pacman -Q

  # sway is installed with cap_sys_nice, which the runner's container may not grant: exec then fails with "Operation
  # not permitted". The test compositor needs no realtime priority, so the capability goes (only in this container)
  if command -v setcap >/dev/null && [[ -n $(getcap /usr/bin/sway 2>/dev/null) ]]; then
    setcap -r /usr/bin/sway && echo "arch-deps: dropped sway's file capability"
  fi
else
  pacman -Q "${pkgs[@]}"
fi

id builder >/dev/null 2>&1 || useradd -m builder
chown -R builder: "$PWD"
echo "arch-deps: OK ($job)"
