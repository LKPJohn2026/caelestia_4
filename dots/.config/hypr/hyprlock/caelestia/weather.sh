#!/usr/bin/env bash
source "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/ii/scripts/caelestia4/tr.sh" 2>/dev/null || { tr_() { printf '%s' "$1"; }; tr_pad() { printf '%s  ' "$1"; }; }
# caelestia4 hyprlock: weather line, cached 30 min so the lock never waits on the network. In the shell's language, and
# from its city (when it doesn't use GPS) and units (Bar > Weather); with no city wttr.in goes by the IP address
_tr_catalogue 2>/dev/null
lang=$(basename "${_tr_file:-en}" .json)
case $lang in # wttr.in answers "zh" in English
  zh_CN) lang=zh-cn ;;
  zh_TW) lang=zh-tw ;;
  *) lang=${lang%%_*} ;;
esac
config="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
city=$(jq -r 'if .bar.weather.enableGPS == false then .bar.weather.city // "" else "" end' "$config" 2>/dev/null)
units=$([[ $(jq -r '.bar.weather.useUSCS // false' "$config" 2>/dev/null) == true ]] && echo u || echo m)
cache="${XDG_RUNTIME_DIR:-/tmp}/caelestia4-lock-weather-$lang-$units-${city//[^[:alnum:]]/_}"
if [[ ! -s "$cache" || $(( $(date +%s) - $(stat -c %Y "$cache") )) -gt 1800 ]]; then
  w=$(curl -sfG --max-time 4 --data-urlencode "lang=$lang" --data "$units" --data-urlencode 'format=%c%t|%C|%l' \
      "https://wttr.in/$(jq -rn --arg c "$city" '$c | @uri')" 2>/dev/null) && [[ "$w" != *Unknown* ]] && echo "$w" > "$cache"
fi
[[ -s "$cache" ]] || { tr_ "No weather data"; echo; exit 0; }
IFS='|' read -r temp cond loc < "$cache"
# Trims and squeezes spaces like xargs did, which failed on a quote (a condition or place with an apostrophe), and
# escapes what Pango would read as markup, like media.sh
squeeze() { local -a w; read -ra w <<< "$1"; local IFS=' '; printf '%s' "${w[*]}"; }
esc() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
cond=$(squeeze "$cond")
# wttr.in leaves some conditions in English (all of them in Korean): the shell's words for those, grouped as they are on
# its own weather pages
if [[ $lang != en ]]; then
  case ${cond,,} in
    clear) cond=$(tr_ "Clear sky") ;;
    sunny) cond=$(tr_ "Sunny") ;;
    "partly cloudy") cond=$(tr_ "Partly cloudy") ;;
    cloudy) cond=$(tr_ "Cloudy") ;;
    overcast) cond=$(tr_ "Overcast") ;;
    mist | haze | smoke) cond=$(tr_ "Mist") ;;
    fog | "shallow fog" | "freezing fog") cond=$(tr_ "Fog") ;;
    *thunder*) cond=$(tr_ "Thunderstorm") ;;
    *"ice pellets"*) cond=$(tr_ "Ice pellets") ;;
    *sleet*) cond=$(tr_ "Sleet") ;;
    *"freezing drizzle"*) cond=$(tr_ "Freezing drizzle") ;;
    *"freezing rain"*) cond=$(tr_ "Freezing rain") ;;
    *drizzle*) cond=$(tr_ "Drizzle") ;;
    blizzard | *blowing*snow*) cond=$(tr_ "Blizzard") ;;
    *heavy*snow*) cond=$(tr_ "Heavy snow") ;;
    *light*snow*) cond=$(tr_ "Light snow") ;;
    *snow*) cond=$(tr_ "Snow") ;;
    *heavy*rain* | *torrential*rain*) cond=$(tr_ "Heavy rain") ;;
    *light*rain*) cond=$(tr_ "Light rain") ;;
    *rain*) cond=$(tr_ "Rain") ;;
  esac
fi
printf '<span font_size="xx-large">%s</span>\n<span alpha="70%%">%s · %s</span>\n' "$(squeeze "$temp" | esc)" "$(printf '%s' "$cond" | esc)" "$(printf '%s' "${loc%%,*}" | esc)"
