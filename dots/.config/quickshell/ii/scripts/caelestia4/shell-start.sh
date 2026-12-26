#!/bin/sh
# caelestia4: starts the shell (caelestia4-shell.service; the unit falls back to a plain `qs -c ii` if this file is
# missing). Everything is decided here, at start, from /sys and the installed files: nothing about one PC is written down.
# Opt-out: CAELESTIA4_EGL_VENDOR=off (in ~/.config/uwsm/env-hyprland.d) keeps glvnd's default vendor list; auto is the default.
# Test hooks: CAELESTIA4_TEST_SYS (for /sys), CAELESTIA4_TEST_VENDORD (glvnd vendor dirs), CAELESTIA4_TEST_LIBDIRS (lib
# dirs), CAELESTIA4_TEST_PLATFORMD (EGL external platform dirs); CAELESTIA4_SHELL_START_DRYRUN=1 prints the chosen variables instead of starting qs (tools/tests/egl-vendor).
_sys=${CAELESTIA4_TEST_SYS:-/sys}

# Qt Multimedia (FFmpeg) probes its hardware decoders the first time it is used, and VDPAU/VA-API open $DISPLAY. When
# Xwayland has died (it can on resume, NVIDIA explicit sync), Hyprland still holds :0's socket with a full backlog,
# so XOpenDisplay never returns and the shell hangs at start (only the dock shows). So Qt is given one that doesn't get
# there: CUDA, which only NVIDIA's driver has, otherwise VA-API (FFmpeg opens a DRM render node before it tries X).
export QT_FFMPEG_DECODING_HW_DEVICE_TYPES=vaapi QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=vaapi
[ -d "$_sys/module/nvidia" ] && export QT_FFMPEG_DECODING_HW_DEVICE_TYPES=cuda QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=cuda

# EGL: libglvnd loads every vendor in egl_vendor.d at the first EGL call, and Mesa's pulls in gallium and LLVM (about
# 30 MB), but on Wayland the shell only ever uses the vendor of the GPU the compositor renders on. When that GPU is
# NVIDIA (every card is NVIDIA, or it is the first device of AQ_DRM_DEVICES, which Hyprland renders on), only NVIDIA's
# vendor is listed. Not when the loaded kernel module differs from the installed libEGL_nvidia (a driver update before
# the reboot), nor without egl-wayland's platform file, which NVIDIA's EGL needs for Wayland: NVIDIA's EGL fails then,
# and Mesa's fallback is what keeps the shell up. A value the user set wins.
# Programs the shell starts itself inherit it; apps don't (uwsm-app starts them from its own unit's environment).
_nv_card() { [ "$(cat "$_sys/class/drm/$1/device/vendor" 2>/dev/null)" = 0x10de ]; }
_nv_driver_matches() {
    _ver=$(cat "$_sys/module/nvidia/version" 2>/dev/null) && [ -n "$_ver" ] || return 1
    # shellcheck disable=SC2086 # the default list is split and globbed on purpose
    for _l in ${CAELESTIA4_TEST_LIBDIRS:-/usr/lib /usr/lib64 /usr/lib/*-linux-gnu}; do
        [ -e "$_l/libEGL_nvidia.so.$_ver" ] && return 0
    done
    return 1
}
_nv_wayland_platform() { # NVIDIA's EGL reaches Wayland only through egl-wayland's external platform
    # shellcheck disable=SC2086 # the default list is split on purpose
    for _p in ${CAELESTIA4_TEST_PLATFORMD:-/etc/egl/egl_external_platform.d /usr/share/egl/egl_external_platform.d}; do
        for _j in "$_p"/*.json; do grep -qs 'libnvidia-egl-wayland' "$_j" && return 0; done
    done
    return 1
}
_nv_primary() { # the first device of AQ_DRM_DEVICES (':'-separated) is NVIDIA's
    [ -n "${AQ_DRM_DEVICES:-}" ] || return 1
    _first=$(readlink -f "${AQ_DRM_DEVICES%%:*}") || return 1
    _nv_card "${_first##*/}"
}
_nv_all() { # every DRM card (its connector entries skipped) is NVIDIA's, and there is one
    _any=
    for _c in "$_sys"/class/drm/card[0-9]*; do
        case ${_c##*/} in *-*) continue ;; esac
        [ -e "$_c/device/vendor" ] || continue
        _nv_card "${_c##*/}" || return 1
        _any=1
    done
    [ -n "$_any" ]
}
_egl_nvidia_only() {
    [ "${CAELESTIA4_EGL_VENDOR:-auto}" != off ] || return 1
    [ -z "${__EGL_VENDOR_LIBRARY_FILENAMES:-}" ] && [ -z "${__EGL_VENDOR_LIBRARY_DIRS:-}" ] || return 1
    [ -d "$_sys/module/nvidia_drm" ] && _nv_driver_matches && _nv_wayland_platform || return 1
    _nv_primary || _nv_all
}
if _egl_nvidia_only; then
    # the vendor file is found by its library (libEGL_nvidia), not by its name; none found: nothing is set
    # shellcheck disable=SC2086 # the default list is split on purpose
    for _d in ${CAELESTIA4_TEST_VENDORD:-/etc/glvnd/egl_vendor.d /usr/share/glvnd/egl_vendor.d}; do
        for _j in "$_d"/*.json; do
            if grep -qs 'libEGL_nvidia' "$_j"; then export __EGL_VENDOR_LIBRARY_FILENAMES="$_j"; break 2; fi
        done
    done
fi

# NVIDIA's OpenGL driver starts a thread in the shell (CPMMListener) that moves textures the shell still needs from
# graphics memory into its RAM, first about 10 minutes after the start: 360 MiB became 824 on a large screen, for good.
# 0 keeps the thread from starting; the textures then stay in graphics memory (about 400 MiB there; the bigger the
# screen, the more). NVIDIA doesn't document the setting (its own profiles file sets it to 3 for Firefox; seen in
# 620.85), so a driver update may drop it, and then it does nothing. Other drivers ignore it. A value the user set wins:
# __GL_CPMM=1 in ~/.config/uwsm/env-hyprland.d gives the thread back, e.g. for a card with little memory. Programs the
# shell starts itself inherit it, as above.
[ -d "$_sys/module/nvidia" ] && export __GL_CPMM="${__GL_CPMM:-0}"
unset _sys _ver _l _p _first _any _c _d _j

if [ -n "${CAELESTIA4_SHELL_START_DRYRUN:-}" ]; then
    env | grep -E '^(__EGL_VENDOR_LIBRARY_FILENAMES|__GL_CPMM|QT_FFMPEG_(DE|EN)CODING_HW_DEVICE_TYPES)=' | sort
    exit 0
fi
exec /usr/bin/qs -c ii
