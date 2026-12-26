#!/usr/bin/env bash
# caelestia4 VM guest (tools/vm/smoke.sh), as root: what a person sitting at a console sees and could tell.
#   console.sh VT
# Line 1: the exit code of the command typed there (/tmp/c4vm.rc), or "running". Line 2: "waits" when a program is
# reading from that console, whatever it asks, or "works". Line 3: "hidden" when what is typed isn't shown (a password),
# or "shown". Then the console's text.
set -uo pipefail
vt=$1

cat /tmp/c4vm.rc 2>/dev/null || echo running

state=works
for pid in $(ps -t "tty$vt" -o pid=); do
  # A program blocked in read(2) (0 on x86_64), and the file it reads from. Asked of the kernel, so that it doesn't
  # depend on how a question is worded
  read -r call fd _ 2>/dev/null </proc/"$pid"/syscall || continue
  [[ $call == 0 ]] || continue
  case $(readlink "/proc/$pid/fd/$((fd))") in
    /dev/tty | "/dev/tty$vt") state=waits ;;
  esac
done
echo "$state"

if grep -qw -e -echo <<<"$(stty -F "/dev/tty$vt" -a)"; then echo hidden; else echo shown; fi
columns=$(stty -F "/dev/tty$vt" size | cut -d ' ' -f 2)
fold -b -w "$columns" "/dev/vcs$vt" | sed 's/ *$//' | grep -v '^$'
exit 0
