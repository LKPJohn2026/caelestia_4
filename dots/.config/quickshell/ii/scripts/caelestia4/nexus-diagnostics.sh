#!/usr/bin/env bash
# caelestia4: Nexus > About > Save diagnostics. Writes a text for a bug report: versions (the commit the installer noted,
# what it is based on, Quickshell, Hyprland from `hyprctl version -j`, the Caelestia plugin build, Qt, the system), the
# changed settings (nexus-export.sh, secrets removed), what the system check finds (system-check.py --text) and the last
# 100 lines of the shell's log (qs log, else the journal of caelestia4-shell.service). Everything is read-only;
# secret-looking text in the log is replaced and $HOME reads "~".
# Usage: nexus-diagnostics.sh [FILE]   default: /tmp/caelestia4-diagnostics-<date-time>.txt. Prints the path written.
set -uo pipefail
umask 077
self=$(readlink -f "${BASH_SOURCE[0]}")
here=$(dirname "$self")
out=${1:-/tmp/caelestia4-diagnostics-$(date +%Y%m%d-%H%M%S).txt}
# The shell that started this (Quickshell's Process runs the script directly)
shell_pid=${NEXUS_SHELL_PID:-$PPID}

have() { command -v "$1" > /dev/null; }
line() { printf '%-14s %s\n' "$1:" "${2:-unknown}"; }

# The commit that runs, from the file tools/install-main.sh writes into the shell's own folder (Nexus > About reads the
# same one). Not the clone's: that can be ahead (pulled, not installed) or behind (after a return to the last good
# version). Only what the installer writes counts; anything else is no version
installed_version() {
    jq -r 'select(type == "object")
        | select((.commit | type == "string" and test("^[0-9a-f]{40}$")) and (.date | type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:+Z-]+$")))
        | "\(.commit[0:12]), \(.date[0:10])\(if .changed == true then ", with local changes" else "" end)"' \
        "$here/../../caelestia4-install.json" 2> /dev/null
}

based_on() {
    local version
    version=$(plugin_field .version)
    printf 'Caelestia %s, end-4 and end4-pC' "${version:-(version unknown)}"
}

quickshell_version() { have qs && qs --version 2> /dev/null | head -1; }

hyprland_version() {
    have hyprctl && have jq || return
    hyprctl version -j 2> /dev/null | jq -r '"\(.tag // .version // "?") (\((.commit // "")[0:9]), \(.branch // "?"))"' 2> /dev/null
}

# plugin_field FILTER: of the file the plugin's build leaves beside it
plugin_field() {
    local dir stamp
    for dir in ${QML_IMPORT_PATH:+${QML_IMPORT_PATH//:/ }} "$HOME/.local/lib/qt6/qml"; do
        stamp="$dir/Caelestia/caelestia4-build.json"
        if [[ -r $stamp ]]; then
            jq -r "$1 // empty" "$stamp" 2> /dev/null
            return
        fi
    done
}

plugin_build() {
    plugin_field '"\(.version // "?") (\(.revision // "?")), built \(.built // "?") with Qt \(.qt // "?")"'
}

qt_version() { /usr/lib/qt6/bin/qtpaths6 --qt-version 2> /dev/null || { have qtpaths6 && qtpaths6 --qt-version 2> /dev/null; }; }

system_name() { (. /etc/os-release 2> /dev/null && printf '%s' "${PRETTY_NAME:-$NAME}"); }

shell_log() {
    local text=''
    if have qs; then
        text=$(qs log --pid "$shell_pid" -t 100 2> /dev/null) || text=''
        [[ -n $text ]] || text=$(qs log -c ii -t 100 2> /dev/null) || text=''
    fi
    if [[ -z $text ]] && have journalctl; then
        text=$(journalctl --user -u caelestia4-shell.service -n 100 -o cat --no-pager 2> /dev/null) || text=''
    fi
    printf '%s\n' "${text:-(no log found)}"
}

# Secret-looking text in the log: "Authorization: Basic …" (the scheme and the value), "Bearer …", "Basic" + base64,
# a secret-named "k=v" / "k: v" (also api_key=, X_API_KEY=, x-api-key:), "password …" / "token '…'" with no colon,
# user:pass@ in URLs, and key-like words. Some plain words after "token" or "password" go too: better safe.
# redact.py is the Python port (with e-mail, MAC and monitor words on top); a change here goes there too, and both
# run the shared vectors in tools/tests/nexus-redaction/vectors.json.
redact() {
    local q="[\"']?" v="[^[:space:]\"',;}&]+"
    sed -E \
        -e "s/((proxy-)?authori[sz]ation${q}[[:space:]]*[:=][[:space:]]*$q)((basic|bearer|digest|token|negotiate)[[:space:]]+)?$v/\1<removed>/Ig" \
        -e "s/(bearer[[:space:]]+)$v/\1<removed>/Ig" \
        -e "s#\b([Bb]asic[[:space:]]+)[A-Za-z0-9+/]{8,}={0,2}#\1<removed>#g" \
        -e "s/([a-z0-9_-]*(key|token|secret|passw(or)?d|pwd|passphrase|auth|cookie|credentials?)${q}[[:space:]]*[:=][[:space:]]*$q)$v/\1<removed>/Ig" \
        -e "s/\b((passw(or)?d|passphrase|token|secret)s?[[:space:]]+(is[[:space:]]+)?$q)$v/\1<removed>/Ig" \
        -e "s#(://[^/[:space:]:@]+:)[^/[:space:]@]+@#\1<removed>@#g" \
        -e "s/\b(sk-|sk_|ghp_|gho_|ghs_|github_pat_|glpat-|xox[abprs]-|AIza)[A-Za-z0-9_-]+/<removed>/g" \
        -e "s#${HOME//#/\\#}#~#g"
}

{
    echo "caelestia_4 diagnostics, $(date -Iseconds)"
    echo "Report a problem: https://github.com/LKPJohn2026/caelestia_4/issues (read this file before you post it)"
    echo
    echo "== Versions"
    installed=$(installed_version)
    line caelestia_4 "${installed:-not recorded (installed before the installer noted it, or not by the installer)}"
    line "Based on" "$(based_on)"
    line Quickshell "$(quickshell_version)"
    line Hyprland "$(hyprland_version)"
    line Plugin "$(plugin_build)"
    line Qt "$(qt_version)"
    line System "$(system_name)"
    line Kernel "$(uname -r)"
    echo
    # (Not "secrets removed": the redaction below would read "removed" as a secret and replace it)
    echo "== Changed settings (without secrets)"
    "$here/nexus-export.sh" --stdout 2>&1 || echo "(could not export)"
    echo
    echo "== System check"
    python3 -I "$here/system-check.py" --text 2> /dev/null || echo "(could not check)"
    echo
    echo "== Shell log, last 100 lines"
    shell_log
} | redact > "$out.tmp" && mv -- "$out.tmp" "$out" || { rm -f -- "$out.tmp"; exit 1; }
printf '%s\n' "$out"
