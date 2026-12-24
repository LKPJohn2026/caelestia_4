#!/usr/bin/env bash
# caelestia4 hyprlock: the date under the clock, "THURSDAY • 24 DEC", in the shell's language and its order. Its words
# come from the catalogue, not from date(1), which prints English for every system locale that isn't generated.
source "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/ii/scripts/caelestia4/tr.sh" 2>/dev/null || { tr_() { printf '%s' "$1"; }; _tr_catalogue() { _tr_file=""; }; }
_tr_catalogue
lang=$(basename "${_tr_file:-en_US}" .json)
read -r weekday day month < <(date '+%u %-d %-m')
case $weekday in
  1) weekday=$(tr_ "Monday") ;;
  2) weekday=$(tr_ "Tuesday") ;;
  3) weekday=$(tr_ "Wednesday") ;;
  4) weekday=$(tr_ "Thursday") ;;
  5) weekday=$(tr_ "Friday") ;;
  6) weekday=$(tr_ "Saturday") ;;
  *) weekday=$(tr_ "Sunday") ;;
esac
# The order of the language, as services/Translation.qml has it: Japanese, Korean and Chinese put the month first, as a
# number. No other language needs a pattern of its own (Vietnamese: the short month is "Thg 12")
case $lang in
  ja_* | zh_*) text="${month}月${day}日 • $weekday" ;;
  ko_*) text="${month}월 ${day}일 • $weekday" ;;
  *)
    case $month in
      1) month=$(tr_ "Jan") ;;
      2) month=$(tr_ "Feb") ;;
      3) month=$(tr_ "Mar") ;;
      4) month=$(tr_ "Apr") ;;
      5) month=$(tr_ "May") ;;
      6) month=$(tr_ "Jun") ;;
      7) month=$(tr_ "Jul") ;;
      8) month=$(tr_ "Aug") ;;
      9) month=$(tr_ "Sep") ;;
      10) month=$(tr_ "Oct") ;;
      11) month=$(tr_ "Nov") ;;
      *) month=$(tr_ "Dec") ;;
    esac
    text="$weekday • $day $month"
    ;;
esac
# Upper case like Caelestia's: letters with accents too (tr and a C locale only know a-z)
LC_ALL=C.UTF-8
printf '%s\n' "${text^^}" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'
