#!/usr/bin/env bash
# caelestia4: the process ids of what this shell started, one per line; exit status 0 when there is one, 1 when there is
# none (as pgrep). So that stopping, pausing and counting never reach a video player or a recorder that the user runs
# beside the shell, or another program that only has one of these words among its arguments.
#   own-pids.sh players            the video wallpaper's players (scripts/colors/switchwall.sh and the restore script
#                                  it writes for the login)
#   own-pids.sh starting-players   also one that is still being started (uwsm-app, systemd-run): it is that process
#                                  which becomes the player
#   own-pids.sh recorder           the screen recording of scripts/videos/record.sh
# Told by the command line, which every version so far has used, so what ran before an update or a restart of the shell
# is still found, and nothing is kept that could go stale:
#   - a player has this shell's mpv socket ($XDG_RUNTIME_DIR/caelestia4-mpvpaper-<monitor>.sock) in its options, or
#     exactly end-4's options and no socket (end-4's own script and this shell's first versions: coming from those,
#     a second player would stay under the new one);
#   - a recording ends in -o <folder>/recording_<date>_<time>.mp4. An instant replay's -o is a folder.
# This user's only: another session's isn't this one's to stop.

end4_opts='no-audio loop hwdec=auto scale=bilinear interpolation=no video-sync=display-resample panscan=1\.0 video-scale-x=1\.0 video-scale-y=1\.0 video-align-x=0\.5 video-align-y=0\.5 load-scripts=no'
case "${1:-}" in
    players | starting-players)
        mark="(\S*/)?mpvpaper -o (.* input-ipc-server=\S*/caelestia4-mpvpaper-\S+\.sock( |$)|$end4_opts [^ =]+ /)"
        # uwsm-app is a script, so its command line starts with its interpreter
        [[ $1 == players ]] || mark="(((\S*/)?(ba|da)?sh )?(\S*/)?(uwsm-app|systemd-run) (.* )?-- )?$mark"
        ;;
    # Not pgrep -x: process names are cut to 15 characters ("gpu-screen-reco")
    recorder) mark='(\S*/)?gpu-screen-recorder (.* )?-o (.*/)?recording_[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}\.[0-9]{2}\.[0-9]{2}\.mp4$' ;;
    *)
        echo "usage: own-pids.sh players|starting-players|recorder" >&2
        exit 2
        ;;
esac
exec pgrep -u "$(id -u)" -f -- "^$mark"
