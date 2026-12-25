#!/usr/bin/env bash
# caelestia4: the text selected in any window (Wayland's primary selection), once, on stdout (services/SelectionAsk.qml,
# Super+Ctrl+E). What is on offer is asked first: a selection that its program marks as a password is never read.
# Nothing is kept, and neither the text nor what wl-paste says about it goes to stderr or a log.
# Usage: selection.sh BYTES      at most that many bytes are read, so a whole log file that is selected isn't
# Exit: 0 the text is on stdout, 1 it could not be read, 2 wrong arguments, 3 no text is selected, 4 a password
set -uo pipefail
export LC_ALL=C # bytes: the limit may cut a character in two
limit=${1:-}
[[ $# -eq 1 && $limit =~ ^[1-9][0-9]{0,8}$ ]] || exit 2

# The program that owns the selection hands it over itself, and one that hangs never does: hence timeout
types=$(timeout 2 wl-paste --primary --list-types 2>/dev/null)
status=$?
(( status < 124 )) || exit 1 # it took too long, or there is no wl-paste
text=
while IFS= read -r type; do
    case $type in
        x-kde-passwordManagerHint) exit 4 ;;
        text/* | UTF8_STRING | STRING | TEXT) text=yes ;;
    esac
done <<<"$types"
[[ -n $text ]] || exit 3

{ text=$(timeout 2 wl-paste --primary --no-newline --type text | head -c "$limit"; exit "${PIPESTATUS[0]}"); } 2>/dev/null
status=$?
# 141 (SIGPIPE), or any other failure once the limit is reached: head had enough and closed the pipe
(( status == 0 || status == 141 || ${#text} >= limit )) || exit 1
printf '%s' "$text"
