#!/bin/env bash
# The line under the password field. $1 is hyprlock's $PAMFAIL: PAM's last message, always English; $2 its $ATTEMPTS. The
# field itself says "Wrong password" in the shell's language (strings.conf), so only what that doesn't say is shown here
translate() { source "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/ii/scripts/caelestia4/tr.sh" 2>/dev/null || tr_() { printf '%s' "$1"; }; }
fail="${1:-}"
since="${XDG_RUNTIME_DIR:-/nonexistent}/caelestia4-lock-pamfail"
if [[ "$fail" =~ ([0-9]+)\ minutes?\ left\ to\ unlock ]]; then
    # hyprlock keeps the message until the next try, so the minutes are counted down here, from when this one came
    left=${BASH_REMATCH[1]} key="${2:-} $left" start="" seen=""
    { read -r start seen < "$since"; } 2>/dev/null
    if [[ "$seen" == "$key" && "$start" =~ ^[0-9]+$ ]]; then left=$((left - (EPOCHSECONDS - start) / 60))
    else { printf '%s %s\n' "$EPOCHSECONDS" "$key" > "$since"; } 2>/dev/null; fi
    if ((left > 0)); then
        translate
        tr_ "Too many wrong passwords. Try again in %1 min." "$left"; echo
        exit
    fi
else
    [[ -e "$since" ]] && rm -f -- "$since"
    if [[ -n "$fail" && ! "${fail,,}" =~ authentication\ fail|pam_authenticate\ failed|successfully\ authenticated ]]; then
        # Something else PAM said (an expired account...): better in its own words than not at all
        printf '%s\n' "$fail" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'
        exit
    fi
fi

MAIN_KB_CAPS=$(hyprctl devices | grep -B 6 "main: yes" | grep "capsLock" | head -1 | awk '{print $2}')

if [ "$MAIN_KB_CAPS" = "yes" ]; then
    translate
    tr_ "Caps Lock is on"; echo
else
    echo ""
fi
