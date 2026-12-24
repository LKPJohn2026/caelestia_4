# shellcheck shell=bash
# caelestia4: translations for shell scripts, from the shell's own catalogue (translations/<lang>.json, English keys).
# Source it, then: tr_ "Saved to %1" "$path". The language is the shell's (language.ui, the shell's copy of
# general.language), else the locale's, read at the first string, so a script that prints nothing costs nothing. tr.py is
# the same for Python scripts. tools/i18n-missing.py checks the strings.
_tr_dir="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../../translations"

_tr_catalogue() {
    [[ -n "${_tr_file+x}" ]] && return
    local lang wanted=()
    lang=$(jq -r '.language.ui // "auto"' "${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json" 2>/dev/null) || lang="" # (set -e)
    if [[ -z "$lang" || "$lang" == auto ]]; then
        # The order Qt and gettext use: LANGUAGE counts only when the locale isn't C
        lang=${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}
        if [[ -n "${LANGUAGE:-}" && -n "$lang" && "${lang%%.*}" != C && "${lang%%.*}" != POSIX ]]; then
            IFS=: read -ra wanted <<<"$LANGUAGE" # a list: the first one there is a catalogue for
        fi
    fi
    for lang in "${wanted[@]:-$lang}"; do
        _tr_match "$lang"
        if [[ -n "$_tr_file" ]]; then break; fi
    done
}

# The catalogue for a locale's name (ja, zh_HK.UTF-8, vi_VN) into _tr_file, empty when there is none. The same rules as
# services/Translation.qml: another region of the language will do, but never the other Chinese script
_tr_match() {
    local lang=${1%%[.@]*} f
    _tr_file=""
    [[ "$lang" =~ ^[A-Za-z]+([_-][A-Za-z0-9]+)*$ ]] || return 0 # it becomes part of a path
    lang=${lang//-/_}
    if [[ ! -f "$_tr_dir/$lang.json" ]]; then
        case "$lang" in
            zh_TW | zh_HK | zh_MO | zh_Hant*) lang=zh_TW ;; # Hong Kong and Macau read Traditional Chinese
            zh | zh_*) lang=zh_CN ;;
            *)
                for f in "$_tr_dir/${lang%%_*}"_*.json; do
                    f=${f##*/}
                    lang=${f%.json}
                    break
                done
                ;;
        esac
    fi
    [[ -f "$_tr_dir/$lang.json" ]] && _tr_file="$_tr_dir/$lang.json"
    return 0
}

tr_() {
    _tr_catalogue
    local text=$1 out="" head n
    if [[ -n "$_tr_file" ]]; then
        text=$(jq -r --arg k "$1" '(.[$k] // $k) | sub(" */\\*keep\\*/$"; "")' "$_tr_file" 2>/dev/null) || text=$1
    fi
    shift
    # From left to right, once: a %2 inside the first argument stays what it is
    while [[ "$text" == *%[1-9]* ]]; do
        head=${text%%%[1-9]*}
        n=${text:${#head}+1:1}
        text=${text:${#head}+2}
        if ((n <= $#)); then out+=$head${!n}; else out+=$head%$n; fi
    done
    printf '%s' "$out$text"
}

# A label and the spaces up to a column (columns as a terminal counts them, whatever the locale's charset: a Japanese,
# Korean or Chinese character takes two)
tr_pad() {
    local width pad
    width=$(printf '%s' "$1" | LC_ALL=C.UTF-8 wc -L)
    pad=$(($2 - width))
    ((pad < 1)) && pad=1
    printf '%s%*s' "$1" "$pad" ''
}
