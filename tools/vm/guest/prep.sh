#!/usr/bin/env bash
# caelestia4 VM guest (tools/vm/vm.sh), as root, before the install: the system updated now, so that the reboot after
# it loads the new kernel's modules (the installer's own pacman -Syu then has nothing to do).
set -euo pipefail
pacman -Syu --noconfirm --needed git base-devel jq
# makepkg builds with every CPU (Arch's default is one job for plain make)
printf 'MAKEFLAGS="-j%s"\n' "$(nproc)" >/etc/makepkg.conf.d/c4vm.conf
