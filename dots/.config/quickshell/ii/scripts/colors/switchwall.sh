#!/usr/bin/env bash

QUICKSHELL_CONFIG_NAME="ii"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
CONFIG_DIR="$XDG_CONFIG_HOME/quickshell/$QUICKSHELL_CONFIG_NAME"
CACHE_DIR="$XDG_CACHE_HOME/quickshell"
STATE_DIR="$XDG_STATE_HOME/quickshell"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../caelestia4/tr.sh"
SHELL_CONFIG_FILE="$XDG_CONFIG_HOME/illogical-impulse/config.json"
MATUGEN_DIR="$XDG_CONFIG_HOME/matugen"
terminalscheme="$SCRIPT_DIR/terminal/scheme-base.json"
# caelestia4: preset colour schemes (Nexus > Wallpaper & style > Colours)
SCHEME_SCRIPT="$CONFIG_DIR/modules/caelestia/utils/scripts/scheme.py"

# caelestia4: GTK and Qt are themed by caelestia-cli (cli.json enableGtk / enableQt: gtk.css + dconf, qtengine), so
# end-4's GTK settings stay out of its way. Qt no longer goes through Plasma (kde-material-you-colors, removed).
caelestia4_cli_gtk() {
    command -v caelestia >/dev/null &&
        jq -e '.theme.enableGtk == true' "${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/cli.json" >/dev/null 2>&1
}

pre_process() {
    local mode_flag="$1"
    # Set GNOME color-scheme if mode_flag is dark or light
    if caelestia4_cli_gtk; then
        : # caelestia4: caelestia-cli sets the GTK theme and colour scheme
    elif [[ "$mode_flag" == "dark" ]]; then
        gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
        gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark'
    elif [[ "$mode_flag" == "light" ]]; then
        gsettings set org.gnome.desktop.interface color-scheme 'prefer-light'
        gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3'
    fi

    if [ ! -d "$CACHE_DIR"/user/generated ]; then
        mkdir -p "$CACHE_DIR"/user/generated
    fi
}

post_process() {
    local screen_width="$1"
    local screen_height="$2"
    local wallpaper_path="$3"

    # caelestia4: VS Code / Cursor follow Caelestia's extension (apptheme.py) when caelestia-cli is installed
    if ! command -v caelestia >/dev/null; then
        "$SCRIPT_DIR/code/material-code-set-color.sh" &
    fi
}

check_and_prompt_upscale() {
    local img="$1"
    min_width_desired="$(hyprctl monitors -j | jq '([.[].width] | max)' | xargs)" # max monitor width
    min_height_desired="$(hyprctl monitors -j | jq '([.[].height] | max)' | xargs)" # max monitor height

    if command -v identify &>/dev/null && [ -f "$img" ]; then
        local img_width img_height
        if is_video "$img"; then # Not check resolution for videos, just let em pass
            img_width=$min_width_desired
            img_height=$min_height_desired
        else
            img_width=$(identify -format "%w" "$img" 2>/dev/null)
            img_height=$(identify -format "%h" "$img" 2>/dev/null)
        fi
        if [[ "$img_width" -lt "$min_width_desired" || "$img_height" -lt "$min_height_desired" ]]; then
            action=$(notify-send "$(tr_ "Upscale the image?")" \
                "$(tr_ "The image (%1) is smaller than the screen (%2)" "${img_width}x${img_height}" "${min_width_desired}x${min_height_desired}")" \
                -A "open_upscayl=$(tr_ "Open Upscayl")"\
                -a "Wallpaper switcher")
            if [[ "$action" == "open_upscayl" ]]; then
                if command -v upscayl &>/dev/null; then
                    nohup upscayl > /dev/null 2>&1 &
                else
                    action2=$(notify-send \
                        -a "Wallpaper switcher" \
                        -c "im.error" \
                        -A "install_upscayl=$(tr_ "Install Upscayl (Arch)")" \
                        "$(tr_ "Install Upscayl?")" \
                        "yay -S upscayl-bin")
                    if [[ "$action2" == "install_upscayl" ]]; then
                        kitty -1 yay -S upscayl-bin
                        if command -v upscayl &>/dev/null; then
                            nohup upscayl > /dev/null 2>&1 &
                        fi
                    fi
                fi
            fi
        fi
    fi
}

CUSTOM_DIR="$XDG_CONFIG_HOME/hypr/custom"
RESTORE_SCRIPT_DIR="$CUSTOM_DIR/scripts"
RESTORE_SCRIPT="$RESTORE_SCRIPT_DIR/__restore_video_wallpaper.sh"
THUMBNAIL_DIR="$RESTORE_SCRIPT_DIR/mpvpaper_thumbnails"
VIDEO_OPTS="no-audio loop hwdec=auto scale=bilinear interpolation=no video-sync=display-resample panscan=1.0 video-scale-x=1.0 video-scale-y=1.0 video-align-x=0.5 video-align-y=0.5 load-scripts=no"
# caelestia4: an mpv IPC socket per monitor (pause / play: scripts/caelestia4/wallpaper-pause.sh, the utilities' "wallpaper
# playing" toggle and the shell's auto-pause) and start paused when that toggle is off or that monitor is auto-paused
video_opts_for() { # video_opts_for <monitor>
    local o="$VIDEO_OPTS input-ipc-server=${XDG_RUNTIME_DIR:-/run/user/$UID}/caelestia4-mpvpaper-$1.sock"
    [[ -e "${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4/wallpaper-paused" ]] && o+=" pause=yes"
    # and paused on a monitor the shell auto-paused (a fullscreen window over it, or the session locked)
    [[ -e "${XDG_RUNTIME_DIR:-/run/user/$UID}/caelestia4-mpvpaper-$1.autopaused" ]] && o+=" pause=yes"
    printf '%s' "$o"
}

is_video() {
    local extension="${1##*.}"
    extension="${extension,,}" # caelestia4: a camera's CLIP.MP4 is a video too, as everywhere else in the shell
    [[ "$extension" == "mp4" || "$extension" == "webm" || "$extension" == "mkv" || "$extension" == "avi" || "$extension" == "mov" ]] && return 0 || return 1
}

# caelestia4: this shell's players only, also one that is still starting (scripts/caelestia4/own-pids.sh). By the word
# alone (pkill -f mpvpaper) it was the user's own player too, an editor with such a file, and this script itself for a
# picture of that name
kill_existing_mpvpaper() {
    local pids
    pids=$(bash "$SCRIPT_DIR/../caelestia4/own-pids.sh" starting-players) && kill -9 $pids 2>/dev/null
    return 0
}

create_restore_script() {
    local video_path=$1
    cat > "$RESTORE_SCRIPT.tmp" << EOF
#!/bin/bash
# Generated by switchwall.sh - Don't modify it by yourself.
# Time: $(date)

pids=\$(bash "\${XDG_CONFIG_HOME:-\$HOME/.config}/quickshell/$QUICKSHELL_CONFIG_NAME/scripts/caelestia4/own-pids.sh" starting-players) && kill -9 \$pids

for monitor in \$(hyprctl monitors -j | jq -r '.[] | .name'); do
    opts="$VIDEO_OPTS input-ipc-server=\${XDG_RUNTIME_DIR:-/run/user/\$UID}/caelestia4-mpvpaper-\$monitor.sock"
    [[ -e "\${XDG_STATE_HOME:-\$HOME/.local/state}/caelestia4/wallpaper-paused" ]] && opts+=" pause=yes"
    [[ -e "\${XDG_RUNTIME_DIR:-/run/user/\$UID}/caelestia4-mpvpaper-\$monitor.autopaused" ]] && opts+=" pause=yes"
    uwsm-app -s b -- mpvpaper -o "\$opts" "\$monitor" $(printf %q "$video_path") & # caelestia4: own unit, IPC socket, remembered pause; the path quoted for this script (a preset names the file)
    sleep 0.1
done
EOF
    mv "$RESTORE_SCRIPT.tmp" "$RESTORE_SCRIPT"
    chmod +x "$RESTORE_SCRIPT"
}

remove_restore() {
    cat > "$RESTORE_SCRIPT.tmp" << EOF
#!/bin/bash
# The content of this script will be generated by switchwall.sh - Don't modify it by yourself.
EOF
    mv "$RESTORE_SCRIPT.tmp" "$RESTORE_SCRIPT"
    chmod +x "$RESTORE_SCRIPT" # caelestia4: the autostart runs it, so a first image wallpaper must leave it runnable too
}

set_wallpaper_path() {
    local path="$1"
    if [ -f "$SHELL_CONFIG_FILE" ]; then
        jq --arg path "$path" '.background.wallpaperPath = $path' "$SHELL_CONFIG_FILE" > "$SHELL_CONFIG_FILE.tmp" && mv "$SHELL_CONFIG_FILE.tmp" "$SHELL_CONFIG_FILE"
    fi
}

set_thumbnail_path() {
    local path="$1"
    if [ -f "$SHELL_CONFIG_FILE" ]; then
        jq --arg path "$path" '.background.thumbnailPath = $path' "$SHELL_CONFIG_FILE" > "$SHELL_CONFIG_FILE.tmp" && mv "$SHELL_CONFIG_FILE.tmp" "$SHELL_CONFIG_FILE"
    fi
}

categorize_wallpaper() {
    # caelestia4: only a category replaces the old one (the script prints nothing and fails without a key or answer)
    img_cat=$("$SCRIPT_DIR/../ai/gemini-categorize-wallpaper.sh" "$1") && [[ -n "$img_cat" ]] || return
    # notify-send "Wallpaper category" "$img_cat"
    echo "$img_cat" > "$STATE_DIR/user/generated/wallpaper/category.txt"
}

switch() {
    imgpath="$1"
    mode_flag="$2"
    type_flag="$3"
    color_flag="$4"
    color="$5"
    local explicit_mode="$mode_flag" colour_img="" # caelestia4: for caelestia-cli (below)

    # caelestia4: a path that isn't a file (a typo, a moved wallpaper, a failed download) would otherwise stop the
    # video wallpaper and be saved as the wallpaper before anything notices, leaving a blank desktop
    # --noswitch only re-colours from the saved wallpaper (dark mode toggle, scheme pickers): leave those runs as they were
    if [[ "$color_flag" != "1" && -z "$noswitch_flag" && -n "$imgpath" && ! -f "$imgpath" ]]; then
        echo "[switchwall.sh] No such file: $imgpath" >&2
        notify-send -a "Wallpaper switcher" "$(tr_ "Couldn't switch wallpaper")" "$(tr_ "No such file: %1" "$imgpath")"
        exit 1
    fi
    # caelestia4: the path goes into generated configs (hyprlock's colors.conf: $background_image = {{image}}), where a
    # line break would start a new statement, e.g. a label that runs a command at every lock. --noswitch too (the saved one)
    if [[ "$color_flag" != "1" && "$imgpath" == *[[:cntrl:]]* ]]; then
        echo "[switchwall.sh] Refused a wallpaper path with a control character in it" >&2
        notify-send -a "Wallpaper switcher" "$(tr_ "Couldn't switch wallpaper")" "$(tr_ "Its name has a line break or another control character: rename the file")"
        exit 1
    fi

    # Start Gemini auto-categorization if enabled
    aiStylingEnabled=$(jq -r '.background.widgets.clock.cookie.aiStyling' "$SHELL_CONFIG_FILE")
    if [[ "$aiStylingEnabled" == "true" ]]; then
        categorize_wallpaper "$imgpath" &
    fi

    read scale screenx screeny screensizey < <(hyprctl monitors -j | jq '.[] | select(.focused) | .scale, .x, .y, .height' | xargs)
    cursorposx=$(hyprctl cursorpos -j | jq '.x' 2>/dev/null) || cursorposx=960
    cursorposx=$(bc <<< "scale=0; ($cursorposx - $screenx) * $scale / 1")
    cursorposy=$(hyprctl cursorpos -j | jq '.y' 2>/dev/null) || cursorposy=540
    cursorposy=$(bc <<< "scale=0; ($cursorposy - $screeny) * $scale / 1")
    cursorposy_inverted=$((screensizey - cursorposy))

    matugen_args=(--source-color-index 0)

    if [[ "$color_flag" == "1" ]]; then
        matugen_args+=(color hex "$color")
        generate_colors_material_args=(--color "$color")
    else
        if [[ -z "$imgpath" ]]; then
            echo 'Aborted'
            exit 0
        fi

        # caelestia4: unless the shell fits wallpapers to the screen itself (scripts/caelestia4/wallpaper-fit.py), and not
        # about one nobody picked
        [[ -z "$unasked_flag" && $(jq -r '.background.wallpaperFit.enable' "$SHELL_CONFIG_FILE" 2>/dev/null) == "false" ]] && check_and_prompt_upscale "$imgpath" &
        kill_existing_mpvpaper

        if is_video "$imgpath"; then
            mkdir -p "$THUMBNAIL_DIR"

            missing_deps=()
            if ! command -v mpvpaper &> /dev/null; then
                missing_deps+=("mpvpaper")
            fi
            if ! command -v ffmpeg &> /dev/null; then
                missing_deps+=("ffmpeg")
            fi
            if [ ${#missing_deps[@]} -gt 0 ]; then
                echo "Missing deps: ${missing_deps[*]}"
                echo "Arch: sudo pacman -S ${missing_deps[*]}"
                action=$(notify-send \
                    -a "Wallpaper switcher" \
                    -c "im.error" \
                    -A "install_arch=$(tr_ "Install (Arch)")" \
                    "$(tr_ "Couldn't switch to a video wallpaper")" \
                    "$(tr_ "Missing packages: %1" "${missing_deps[*]}")")
                if [[ "$action" == "install_arch" ]]; then
                    kitty -1 sudo pacman -S "${missing_deps[@]}"
                    if command -v mpvpaper &>/dev/null && command -v ffmpeg &>/dev/null; then
                        notify-send "$(tr_ "Switch wallpaper")" "$(tr_ "Done: try again")" -a "Wallpaper switcher"
                    fi
                fi
                exit 0
            fi

            # Set wallpaper path
            set_wallpaper_path "$imgpath"

            # Set video wallpaper
            local video_path="$imgpath"
            monitors=$(hyprctl monitors -j | jq -r '.[] | .name')
            for monitor in $monitors; do
                uwsm-app -s b -- mpvpaper -o "$(video_opts_for "$monitor")" "$monitor" "$video_path" & # caelestia4: own unit (survives a shell restart), IPC socket
                sleep 0.1
            done

            # Extract first frame for color generation
            thumbnail="$THUMBNAIL_DIR/$(basename "$imgpath").jpg"
            ffmpeg -y -i "$imgpath" -vframes 1 "$thumbnail" 2>/dev/null
            # caelestia4: another wallpaper was picked meanwhile. That run stopped this one's players and has the restore
            # script and the colours now: written from here, each login would start this video under its picture. (The
            # kill by the word used to end this run here: it reached ffmpeg through the thumbnail's folder.)
            [[ -f "$SHELL_CONFIG_FILE" && "$(jq -r '.background.wallpaperPath' "$SHELL_CONFIG_FILE" 2>/dev/null)" != "$imgpath" ]] && exit 0

            # Set thumbnail path
            set_thumbnail_path "$thumbnail"

            if [ -f "$thumbnail" ]; then
                matugen_args+=(image "$thumbnail")
                generate_colors_material_args=(--path "$thumbnail")
                colour_img="$thumbnail"
                create_restore_script "$video_path"
            else
                echo "Cannot create image to colorgen"
                remove_restore
                exit 1
            fi
        else
            matugen_args+=(image "$imgpath")
            generate_colors_material_args=(--path "$imgpath")
            colour_img="$imgpath"
            # Update wallpaper path in config
            set_wallpaper_path "$imgpath"
            remove_restore
        fi
    fi

    # caelestia4: the wallpaper is new, the accent colour stays (--unasked): the colours are made from that as before
    if [[ -n "$kept_accent" ]]; then
        color_flag="1"
        color="$kept_accent"
        matugen_args=(--source-color-index 0 color hex "$color")
        generate_colors_material_args=(--color "$color")
    fi

    # Determine mode if not set
    if [[ -z "$mode_flag" ]]; then
        current_mode=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")
        if [[ "$current_mode" == "prefer-dark" ]]; then
            mode_flag="dark"
        else
            mode_flag="light"
        fi
    fi

    # enforce dark mode for terminal
    if [[ -n "$mode_flag" ]]; then
        matugen_args+=(--mode "$mode_flag")
        if [[ $(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.forceDarkMode' "$SHELL_CONFIG_FILE") == "true" ]]; then
            generate_colors_material_args+=(--mode "dark")
        else
            generate_colors_material_args+=(--mode "$mode_flag")
        fi
    fi
    [[ -n "$type_flag" ]] && matugen_args+=(--type "$type_flag") && generate_colors_material_args+=(--scheme "$type_flag")
    generate_colors_material_args+=(--termscheme "$terminalscheme" --blend_bg_fg)
    generate_colors_material_args+=(--cache "$STATE_DIR/user/generated/color.txt")

    pre_process "$mode_flag"

    # Check if app and shell theming is enabled in config
    if [ -f "$SHELL_CONFIG_FILE" ]; then
        enable_apps_shell=$(jq -r '.appearance.wallpaperTheming.enableAppsAndShell' "$SHELL_CONFIG_FILE")
        if [ "$enable_apps_shell" == "false" ]; then
            echo "App and shell theming disabled, skipping matugen and color generation"
            return
        fi
    fi

    # caelestia4 (backend step 3): caelestia-cli makes the colours, from the wallpaper (with the colour style as its
    # variant) or a preset scheme it keeps across wallpaper changes; its postHook (scheme.py bridge) writes end-4's
    # outputs (colours.json, Hyprland, hyprlock, terminals). An accent colour (--color, accentColor) too: scheme.py makes
    # the scheme from it with caelestia-cli's generator. matugen below only runs without caelestia-cli.
    # Without --mode the scheme keeps its mode (gsettings may hold another desktop's preference).
    if command -v caelestia &>/dev/null && [[ -x "$SCHEME_SCRIPT" ]]; then
        if [[ "$color_flag" == "1" ]]; then
            "$SCHEME_SCRIPT" accent "$color" ${explicit_mode:+--mode "$explicit_mode"} --variant "$type_flag"
            post_process "" "" "$imgpath"
            return
        fi
        [[ -n "$colour_img" ]] && "$SCHEME_SCRIPT" wall "$colour_img"
        # A new wallpaper with Caelestia's smart scheme on: caelestia-cli just picked light/dark and the variant from it
        # (end-4 passes the current --mode with every wallpaper, so that would undo it). The light/dark switch
        # (--noswitch) and picking a colour style (--type) still decide.
        if [[ -n "$noswitch_flag" || -n "$caelestia4_dynamic" ]] || ! "$SCHEME_SCRIPT" smart; then
            "$SCHEME_SCRIPT" mode $explicit_mode --variant "$type_flag" ${caelestia4_dynamic:+--dynamic}
        fi
        post_process "" "" "$imgpath"
        return
    fi

    # Set harmony and related properties
    if [ -f "$SHELL_CONFIG_FILE" ]; then
        harmony=$(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.harmony' "$SHELL_CONFIG_FILE")
        harmonize_threshold=$(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.harmonizeThreshold' "$SHELL_CONFIG_FILE")
        term_fg_boost=$(jq -r '.appearance.wallpaperTheming.terminalGenerationProps.termFgBoost' "$SHELL_CONFIG_FILE")
        [[ "$harmony" != "null" && -n "$harmony" ]] && generate_colors_material_args+=(--harmony "$harmony")
        [[ "$harmonize_threshold" != "null" && -n "$harmonize_threshold" ]] && generate_colors_material_args+=(--harmonize_threshold "$harmonize_threshold")
        [[ "$term_fg_boost" != "null" && -n "$term_fg_boost" ]] && generate_colors_material_args+=(--term_fg_boost "$term_fg_boost")
    fi

    matugen "${matugen_args[@]}"
    source "$(eval echo $ILLOGICAL_IMPULSE_VIRTUAL_ENV)/bin/activate"
    python3 "$SCRIPT_DIR/generate_colors_material.py" "${generate_colors_material_args[@]}" \
        > "$STATE_DIR"/user/generated/material_colors.scss
    deactivate
    "$SCRIPT_DIR"/applycolor.sh

    # Pass screen width, height, and wallpaper path to post_process
    max_width_desired="$(hyprctl monitors -j | jq '([.[].width] | min)' | xargs)"
    max_height_desired="$(hyprctl monitors -j | jq '([.[].height] | min)' | xargs)"
    post_process "$max_width_desired" "$max_height_desired" "$imgpath"
}

main() {
    imgpath=""
    mode_flag=""
    type_flag=""
    color_flag=""
    color=""
    noswitch_flag=""
    unasked_flag=""
    kept_accent=""

    get_type_from_config() {
        jq -r '.appearance.palette.type' "$SHELL_CONFIG_FILE" 2>/dev/null || echo "auto"
    }
    get_accent_color_from_config() {
        jq -r '.appearance.palette.accentColor' "$SHELL_CONFIG_FILE" 2>/dev/null || echo ""
    }
    set_accent_color() {
        local color="$1"
        jq --arg color "$color" '.appearance.palette.accentColor = $color' "$SHELL_CONFIG_FILE" > "$SHELL_CONFIG_FILE.tmp" && mv "$SHELL_CONFIG_FILE.tmp" "$SHELL_CONFIG_FILE"
    }

    detect_scheme_type_from_image() {
        local img="$1"
        source "$(eval echo $ILLOGICAL_IMPULSE_VIRTUAL_ENV)/bin/activate"
        "$SCRIPT_DIR"/scheme_for_image.py "$img" 2>/dev/null | tr -d '\n'
        deactivate
    }

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --mode)
                mode_flag="$2"
                shift 2
                ;;
            --type)
                type_flag="$2"
                caelestia4_dynamic=1 # caelestia4: choosing a variant means wallpaper colours
                shift 2
                ;;
            --color)
                caelestia4_dynamic=1 # caelestia4: an accent colour means generated colours, not a preset
                if [[ "$2" =~ ^#?[A-Fa-f0-9]{6}$ ]]; then
                    set_accent_color "$2"
                    shift 2
                elif [[ "$2" == "clear" ]]; then
                    set_accent_color ""
                    shift 2
                else
                    set_accent_color $(hyprpicker --no-fancy)
                    shift
                fi
                ;;
            --image)
                imgpath="$2"
                shift 2
                ;;
            --unasked) # caelestia4: with --image, for one that comes by itself: the accent colour stays, no question
                unasked_flag="1"
                shift
                ;;
            --noswitch)
                noswitch_flag="1"
                imgpath=$(jq -r '.background.wallpaperPath' "$SHELL_CONFIG_FILE" 2>/dev/null || echo "")
                shift
                ;;
            *)
                if [[ -z "$imgpath" ]]; then
                    imgpath="$1"
                fi
                shift
                ;;
        esac
    done

    # caelestia4: --type / --color leave a preset scheme for generated colours (scheme.py mode --dynamic, in switch())

    # If accentColor is set in config, use it
    config_color="$(get_accent_color_from_config)"
    if [[ "$config_color" =~ ^#?[A-Fa-f0-9]{6}$ ]]; then
        color_flag="1"
        color="$config_color"
    fi

    # If type_flag is not set, get it from config
    if [[ -z "$type_flag" ]]; then
        type_flag="$(get_type_from_config)"
    fi

    # Validate type_flag (allow 'auto' as well)
    allowed_types=(scheme-content scheme-expressive scheme-fidelity scheme-fruit-salad scheme-monochrome scheme-neutral scheme-rainbow scheme-tonal-spot auto)
    valid_type=0
    for t in "${allowed_types[@]}"; do
        if [[ "$type_flag" == "$t" ]]; then
            valid_type=1
            break
        fi
    done
    if [[ $valid_type -eq 0 ]]; then
        echo "[switchwall.sh] Warning: Invalid type '$type_flag', defaulting to 'auto'" >&2
        type_flag="auto"
    fi

    # Only prompt for wallpaper if not using --color and not using --noswitch and no imgpath set
    if [[ -z "$imgpath" && -z "$color_flag" && -z "$noswitch_flag" ]]; then
        cd "$(xdg-user-dir PICTURES)/Wallpapers/showcase" 2>/dev/null || cd "$(xdg-user-dir PICTURES)/Wallpapers" 2>/dev/null || cd "$(xdg-user-dir PICTURES)" || return 1
        # caelestia4: the desktop's Open dialog (Wormhole through the portal) instead of kdialog, gone with Plasma.
        # hypr/hyprland/rules.lua sizes it by its title, in any language
        imgpath="$("$CONFIG_DIR/scripts/caelestia4/pick-file.py" . "$(tr_ "Choose wallpaper")" \
            "$(tr_ "Images and videos")" "$(tr_ "All files")")" || imgpath=""
    fi

    if [[ -n "$imgpath" && -z "$noswitch_flag" ]]; then
        if [[ -n "$unasked_flag" ]]; then
            kept_accent="$color" # caelestia4: only a wallpaper the user picks clears it
        else
            set_accent_color ""
        fi
        color_flag=""
        color=""
    fi

    # If type_flag is 'auto', detect scheme type from image (after imgpath is set)
    if [[ "$type_flag" == "auto" ]]; then
        if [[ -n "$imgpath" && -f "$imgpath" ]]; then
            detected_type="$(detect_scheme_type_from_image "$imgpath")"
            # Only use detected_type if it's valid
            valid_detected=0
            for t in "${allowed_types[@]}"; do
                if [[ "$detected_type" == "$t" && "$detected_type" != "auto" ]]; then
                    valid_detected=1
                    break
                fi
            done
            if [[ $valid_detected -eq 1 ]]; then
                type_flag="$detected_type"
            else
                echo "[switchwall] Warning: Could not auto-detect a valid scheme, defaulting to 'scheme-tonal-spot'" >&2
                type_flag="scheme-tonal-spot"
            fi
        else
            echo "[switchwall] Warning: No image to auto-detect scheme from, defaulting to 'scheme-tonal-spot'" >&2
            type_flag="scheme-tonal-spot"
        fi
    fi

    # If mode_flag is dark or light, try to find a variant with that mode suffix
    if [[ "$mode_flag" == "dark" || "$mode_flag" == "light" ]]; then
        # Get directory, filename without extension, and extension
        local imgdir="$(dirname "$imgpath")"
        local imgbase="$(basename "$imgpath")"
        local imgname="${imgbase%.*}"
        local imgext="${imgbase##*.}"

        # Strip existing -dark or -light suffix
        local stripped_name="${imgname%-dark}"
        stripped_name="${stripped_name%-light}"

        # Construct the new path with the requested mode suffix
        local new_imgpath="${imgdir}/${stripped_name}-${mode_flag}.${imgext}"
        local new_stripped_imgpath="${imgdir}/${stripped_name}.${imgext}"

        # If the variant exists, use it
        if [[ -f "$new_imgpath" ]]; then
            imgpath="$new_imgpath"
        elif [[ -f "$new_stripped_imgpath" ]]; then
            imgpath="$new_stripped_imgpath"
        fi
    fi

    switch "$imgpath" "$mode_flag" "$type_flag" "$color_flag" "$color"
}

main "$@"
