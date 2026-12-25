#!/usr/bin/env bash
# The checks run on every push and pull request (.github/workflows/lint.yml), and the same ones to run before you open a
# pull request. Only files git tracks are checked, and nothing here runs the shell or touches the desktop.
# tools/ci/local.sh lint runs it in the container CI uses, with CI's versions of the tools, new files included.
#   1. tools/lint-caelestia.sh: the Caelestia family's own checks (singletons, unported imports, hyprlock variables)
#   2. Lua syntax of the Hyprland config (luac -p; in CI Arch's lua, the version its Hyprland is linked with)
#   3. JSON files parse (translations, presets, settings)
#   4. Python files parse
#   5. shellcheck (warnings and errors) on this fork's own shell scripts; the ones from end-4 aren't checked
#   6. Nexus coverage: every end-4 and Caelestia option has a Nexus row or an ignored.json reason, and
#      registry/E4Defaults.js matches modules/common/Config.qml, and every setting kept in both shell.json and
#      config.json is synced from its Caelestia key, and scripts/caelestia4/settings-catalogue.json (what
#      settings.py reads) matches the registry (tools/nexus-coverage.py; reads files only)
#   7. translations: every text of the shell in every complete language (COMPLETE in tools/i18n-missing.py), and none
#      that lost a placeholder, a tag or a line break or holds another language's script (msgfmt -c included)
#   8. no monitor data: connector names, monitor descriptions, modes and scales are read at run time, never written
#      in (tools/lint-monitors.sh; generic patterns, Caelestia's vendored shell included, see that file)
#   9. a warning (not a failure) when core.hooksPath points into a working tree (tools/git-hooks/install.sh fixes it)
#  10. every offline test in tools/tests/<name>/ (run.sh or run.py; throwaway repos, fake HOMEs and stub commands,
#      never the real system). Only listed: a folder with a QML or QMLRUN file, which needs this fork's Quickshell and
#      is run by tools/ci-qml.sh (.github/workflows/qml.yml), one with a MANUAL file, which needs a desktop, and one
#      with a HELPER file, which other tests use (voxtype-stub, acp-stub); each such file gives the reason. A new
#      folder is picked up by its run file alone; one with neither a run file nor a reason fails.
#      Phase 3's: acp, handoff, crash-report, agent-panic, nexus-redaction (with the shared vectors), settings-cli,
#      assistant-options, agent-binds here; dictation-loop, notif-ask, crash-watch, agent-binds-loop and acp-loop in
#      ci-qml.sh (tools/tests/ai-safety/checks.js pins that each stays wired)
# All of them run side by side, since the tests mostly wait (tools/ci/run-tests.py: how many at once, the order, the
# time limits), and what they say is shown in the order above. C4_TEST_JOBS=1 runs them one after another.
# Needs: bash, git, luac5.4 (or luac), jq, python3, shellcheck, msgfmt (gettext); the tests also node, lua, visudo (sudo), PyGObject and Pillow.
# Locally a missing tool is skipped with a note; in CI (CI=true) it fails. Only python3 has to be there: it starts the
# tests, and many of them need it.
# Usage: tools/ci-lint.sh            everything
#        tools/ci-lint.sh --check X  only the check X: caelestia, lua, json, python, shellcheck, nexus, i18n, monitors, hooks,
#                                    sandbox
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
# Nothing below may reach this computer, whatever a test does and however this ends: from here on in a sandbox
[[ -n ${C4_SANDBOX:-} ]] || exec tools/ci/sandbox.sh tools/ci-lint.sh "$@"

fail=0
missing() {
  if [[ "${CI:-}" == true ]]; then echo "FAIL: $1 is not installed"; fail=1
  else echo "skip: $1 is not installed"; fi
}
tracked() { git ls-files -z -- "$@"; }

check_caelestia() {
  tools/lint-caelestia.sh || fail=1
}

check_lua() {
  luac=$(command -v luac5.4 || command -v luac || true)
  if [[ -z "$luac" ]]; then missing luac
  else
    n=0
    while IFS= read -r -d '' f; do
      "$luac" -p -- "$f" || fail=1; n=$((n + 1))
    done < <(tracked 'dots/**/*.lua')
    echo "$n files"
  fi
}

check_json() {
  if ! command -v jq >/dev/null; then missing jq
  else
    n=0
    while IFS= read -r -d '' f; do
      jq empty -- "$f" >/dev/null 2>&1 || { echo "FAIL: $f is not valid JSON"; fail=1; }; n=$((n + 1))
    done < <(tracked '*.json' ':!:third_party/**')
    echo "$n files"
  fi
}

check_python() {
  if ! command -v python3 >/dev/null; then missing python3
  else
    tracked '*.py' ':!:third_party/**' | python3 -I -c '
import ast, sys
files = [f for f in sys.stdin.buffer.read().decode().split("\0") if f]
bad = 0
for f in files:
    try:
        ast.parse(open(f, "rb").read(), f)
    except SyntaxError as e:
        print(f"FAIL: {f}:{e.lineno}: {e.msg}"); bad = 1
print(f"{len(files)} files")
sys.exit(bad)' || fail=1
  fi
}

check_shellcheck() {
  if ! command -v shellcheck >/dev/null; then missing shellcheck
  else
    mapfile -d '' scripts < <(tracked install.sh 'tools/*.sh' 'tools/tests/**/*.sh' 'dots/.config/quickshell/ii/scripts/caelestia4/*.sh' 'dots-extra/**/*.sh')
    # One shellcheck uses one core, so the files are shared out over half of the cores (the rest is for the tests beside
    # it). -x makes it follow a file another one sources, as it did when all of them were given at once; without it the
    # share would decide what it sees. Each share writes to a pipe of its own, read in turn, so their lines don't mix
    shares=$(( ($(nproc) + 1) / 2 )) fds=()
    size=$(( (${#scripts[@]} + shares - 1) / shares ))
    for ((i = 0; i < ${#scripts[@]}; i += size)); do
      exec {fd}< <(shellcheck -x --severity=warning -- "${scripts[@]:i:size}" 2>&1; echo "exit $?")
      fds+=("$fd")
    done
    [[ ${#fds[@]} -gt 0 ]] || { echo "FAIL: no scripts found"; fail=1; }
    for fd in "${fds[@]}"; do
      mapfile -t lines <&"$fd"; exec {fd}<&-
      [[ ${lines[-1]:-} == "exit 0" ]] || fail=1
      [[ ${#lines[@]} -le 1 ]] || printf '%s\n' "${lines[@]:0:${#lines[@]}-1}"
    done
    echo "${#scripts[@]} files"
  fi
}

check_nexus() {
  if ! command -v python3 >/dev/null; then missing python3
  else
    python3 -I tools/nexus-coverage.py --strict --check-defaults --check-mirrors --check-catalogue || fail=1
  fi
}

check_i18n() {
  if ! command -v python3 >/dev/null; then missing python3
  else
    python3 -I tools/i18n-missing.py --all --strict || fail=1
  fi
}

check_monitors() {
  tools/lint-monitors.sh || fail=1
}

# caelestia4: a clone set up under the old docs (core.hooksPath=tools/git-hooks) runs whatever hooks the checked-out
# commit holds, in every worktree of the clone. Only a warning (it's this clone's setting, not the change under test):
# tools/git-hooks/install.sh unsets it and installs a copy in .git/hooks
check_hooks() {
  if hp=$(git config --type=path --get core.hooksPath 2>/dev/null); then
    [[ $hp == /* ]] || hp="$(git rev-parse --show-toplevel)/$hp"
    hp=$(realpath -m -- "$hp")
    intree=
    while IFS= read -r w; do
      w=$(realpath -m -- "${w#worktree }")
      [[ $hp == "$w" || $hp == "$w/"* ]] && intree=$w
    done < <(git worktree list --porcelain | grep '^worktree ')
    if [[ -n $intree ]]; then
      echo "WARN: core.hooksPath ($(git config --show-origin --get core.hooksPath | cut -f1)) is in a working tree, so"
      echo "      git runs the hooks the checked-out commit holds: run tools/git-hooks/install.sh"
    else echo "core.hooksPath is outside the working trees"; fi
  else echo "core.hooksPath unset (.git/hooks)"; fi
}

# A test that names a tool that acts on the system enters the sandbox by itself, for when it is started by hand
check_sandbox() {
  while IFS= read -r f; do
    grep -q 'ci/sandbox\.sh\|"sandbox\.sh"' -- "$f" || { echo "FAIL: $f names a tool that acts on the system, but has no sandbox line (tools/ci/sandbox.sh)"; fail=1; }
  done < <(git grep -lwE 'systemctl|loginctl|shutdown|poweroff|reboot|pacman|pkexec|sudo|hyprlock|hyprctl|pkill|killall|systemd-run|runuser|userdel|busctl|qs ipc|ydotool|wtype|notify-send|gdbus' -- 'tools/tests/*/run.sh' 'tools/tests/*/run.py')
}

if [[ "${1:-}" == --check ]]; then
  case "${2:-}" in
    caelestia | lua | json | python | shellcheck | nexus | i18n | monitors | hooks | sandbox) "check_$2"; exit $fail ;;
    *) echo "ci-lint: no check named '${2:-}'"; exit 2 ;;
  esac
elif [[ $# -gt 0 ]]; then echo "ci-lint: unknown argument '$1' (see the top of this file)"; exit 2
fi

command -v python3 >/dev/null || { echo "FAIL: python3 is not installed (it starts the tests)"; exit 1; }
# exec: Ctrl+C then reaches the runner itself, which ends every test and removes its folders. (A cancelled CI job doesn't
# reach into its container, which is removed with all that runs in it)
exec python3 -I tools/ci/run-tests.py lint \
  --check "lint-caelestia" "tools/ci-lint.sh --check caelestia" \
  --check "Lua syntax" "tools/ci-lint.sh --check lua" \
  --check "JSON" "tools/ci-lint.sh --check json" \
  --check "Python syntax" "tools/ci-lint.sh --check python" \
  --check "shellcheck (this fork's scripts)" "tools/ci-lint.sh --check shellcheck" \
  --check "Nexus coverage" "tools/ci-lint.sh --check nexus" \
  --check "Translations" "tools/ci-lint.sh --check i18n" \
  --check "Monitor data" "tools/ci-lint.sh --check monitors" \
  --check "git hooks" "tools/ci-lint.sh --check hooks" \
  --check "tests stay in the sandbox" "tools/ci-lint.sh --check sandbox"
