#!/usr/bin/env bash
# A stand-in for sudo in the update tests (tools/tests/update-sudo, tools/tests/system-update): runs nothing as root and
# asks for nothing; it writes what it was asked to $STUB_LOG and answers as $STUB_SUDO_MODE says:
#   split       the commands of $C4_SUDOERS_DIR/zz-caelestia4-update run with no password, anything else asks
#   wide-own    any command, no password, through that file      wide-other  the same through another sudoers file
#   password    allowed, with a password                         off         not allowed (sudo -ll says nothing)
#   unlisted    sudo wants a password to list at all             unknown     listed in a form update-sudo-state.sh can't read
#   odd         an error update-sudo-state.sh doesn't know
#   temporary   passwordless sudo is on for a while, no other rule: any command, through its own file in /run; once it
#               is over, as password
#   temporary-split  the same with the rule file too, which sudo reads later (it decides its commands); then as split
# It is over once $STUB_STATE/grant-over is there, which this makes after the command matching $STUB_GRANT_ENDS ran, or
# after the listing (sudo -ll) of one matching $STUB_GRANT_ENDS_LISTED.
# sudo -v asks for the password: logged as ASK, refused when STUB_SUDO_REFUSE=1. A command that would need a password
# before one was given is logged as IMPLICIT-ASK (sudo would prompt in the middle of the update). sudo -n CMD (the update
# before a power-off) never asks: such a command is logged as REFUSED and fails.
set -uo pipefail
log=${STUB_LOG:-/dev/null}
mode=${STUB_SUDO_MODE:-off}
rule_file="${C4_SUDOERS_DIR:-/nonexistent}/zz-caelestia4-update"
given="${STUB_STATE:-/nonexistent}/password-given"

grant_file=/run/caelestia4-sudo/rules/uid-1000
grant_over="${STUB_STATE:-/nonexistent}/grant-over"
if [[ -e $grant_over ]]; then
  case $mode in
    temporary) mode="password" ;;
    temporary-split) mode="split" ;;
  esac
fi

# The commands of the rule file, one per line (it continues lines with ", \")
rule_commands() {
  [[ -r $rule_file ]] || return 0
  grep -v '^#' "$rule_file" | sed 's/\\$//' | tr '\n' ' ' \
    | sed -E 's/^[^:]*NOPASSWD:[[:space:]]*//; s/[[:space:]]+/ /g; s/ ,/,/g; s/[[:space:]]*$//' | sed 's/, /\n/g'
}

# Whether this exact command runs with no password: yes, password (allowed with one) or no
allowed() {
  case $mode in
    split) if rule_commands | grep -Fx -- "$1" >/dev/null; then echo yes; else echo no; fi ;;
    wide-own | wide-other | unknown | temporary | temporary-split) echo yes ;;
    password) echo password ;;
    *) echo no ;;
  esac
}

entry() { # COMMAND
  case $mode in
    temporary) echo "$grant_file" ;;
    temporary-split) if rule_commands | grep -Fx -- "$1" >/dev/null; then echo "$rule_file"; else echo "$grant_file"; fi ;;
    split | wide-own) echo "$rule_file" ;;
    wide-other) echo /etc/sudoers.d/10-pacman ;;
    *) echo /etc/sudoers ;;
  esac
}

case "${1:-}" in
  -u)
    # sudo -u ACCOUNT CMD...: as that account, which is this one here
    shift 2
    exec "$@"
    ;;
  -v)
    echo "ASK" >>"$log"
    [[ ${STUB_SUDO_REFUSE:-} == 1 ]] && { echo "sudo: 1 incorrect password attempt" >&2; exit 1; }
    : >"$given"
    exit 0
    ;;
  -n)
    if [[ ${2:-} == -k && ${3:-} == -ll ]]; then
      shift 3
      [[ ${1:-} == -- ]] && shift
      cmd="$*"
      case $mode in
        unlisted) echo "sudo: a password is required" >&2; exit 1 ;;
        odd) echo "sudo: unrecognized option '-ll'" >&2; exit 1 ;;
        unknown) printf 'User may run:\n    (root) NOPASSWD: %s\n' "$cmd"; exit 0 ;;
      esac
      a=$(allowed "$cmd")
      [[ $a == no ]] && exit 1
      printf 'User %s may run the following commands on stubhost:\n\nSudoers entry: %s\n' "$(id -un)" "$(entry "$cmd")"
      printf '    RunAsUsers: root\n'
      [[ $a == yes ]] && printf '    Options: !authenticate\n'
      printf '    Commands:\n\t%s\n' "$cmd"
      [[ -z ${STUB_GRANT_ENDS_LISTED:-} || $cmd != *"$STUB_GRANT_ENDS_LISTED"* ]] || : >"$grant_over"
      exit 0
    fi
    # sudo -n true (the keepalive): no cached password here, so the loop ends at once
    [[ ${2:-} == true ]] && exit 1
    # sudo -n CMD: runs it only with no password needed
    shift
    nonint=1
    ;;
esac

# Running a command as root: logged, never run
cmd="$*"
if [[ $(allowed "$cmd") != yes && ! -e $given ]]; then
  if [[ -n ${nonint:-} ]]; then
    echo "REFUSED: $cmd" >>"$log"
    echo "sudo: a password is required" >&2
    exit 1
  fi
  echo "IMPLICIT-ASK: $cmd" >>"$log"
fi
[[ -z ${nonint:-} ]] || echo "SUDO-N: $cmd" >>"$log"
echo "ROOT: $cmd" >>"$log"
if [[ $cmd == *" -Syu --noconfirm" && -n ${STUB_QT_AFTER:-} ]]; then
  echo "$STUB_QT_AFTER" >"$STUB_STATE/qt"
fi
[[ -z ${STUB_GRANT_ENDS:-} || $cmd != *"$STUB_GRANT_ENDS"* ]] || : >"$grant_over"
if [[ -n ${STUB_ROOT_FAIL:-} && $cmd == *"$STUB_ROOT_FAIL"* ]]; then
  exit 1
fi
exit 0
