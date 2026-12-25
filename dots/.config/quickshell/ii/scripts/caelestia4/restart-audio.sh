#!/usr/bin/env bash
# caelestia4: restarts the sound system, for when there is no sound or a device is stuck: Ctrl+Super+Shift+R, Nexus >
# Audio, the audio popout and the launcher (modules/caelestia/adapters/SoundRestart.qml; the key runs this by itself
# when the shell is down). PipeWire, its PulseAudio part and WirePlumber, which closes the sound devices and opens them
# again. The sockets stay, so programs that ask meanwhile wait instead of failing. No root: a USB device that hangs in
# the kernel isn't freed by this.
# Usage: restart-audio.sh     Exit: 0 restarted, 1 it didn't start again, 2 this computer doesn't use PipeWire
set -uo pipefail

[[ $(systemctl --user show -p LoadState --value pipewire.service 2>/dev/null) == loaded ]] || exit 2

units=(pipewire.service pipewire-pulse.service wireplumber.service)
# One that crashed too often isn't started again before this
systemctl --user reset-failed "${units[@]}" 2>/dev/null
timeout 20 systemctl --user restart "${units[@]}" || exit 1
# EasyEffects doesn't always find the new PipeWire; only when it was running. Not waited for: the sound is back already,
# and one that hangs can take systemd over a minute to end
systemctl --user --no-block try-restart caelestia4-easyeffects.service 2>/dev/null
exit 0
