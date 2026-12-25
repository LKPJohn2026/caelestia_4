#!/usr/bin/env bash
# The QML checks: the same run locally and in CI (.github/workflows/qml.yml builds what they need, then runs this as a
# normal user). Run it before a pull request that changes the shell, after tools/ci-lint.sh. tools/ci/local.sh qml builds
# what it needs from this clone and runs it in the container CI uses; run by itself it takes what is installed here.
#   1. every tools/tests/<name>/ with a file named QML: its shell.qml under this fork's Quickshell, offscreen (no
#      compositor at all), with an empty environment, a fake HOME and XDG dirs and a private D-Bus; it passes when
#      the output has a "SMOKE OK" line (plugin-smoke: the Caelestia plugin's modules load)
#   2. every tools/tests/<name>/ with a file named QMLRUN: its run.sh, under the same empty environment, fake HOME and
#      offscreen platform (it makes its own shell root and private D-Bus); it passes when its output has a "SMOKE OK"
#      line (acp-loop: the agent backend against the stub agent; it needs python3 too)
#   3. tools/tests/native-hypr/run.sh and tools/tests/native-colour/run.sh, each when it is there and has no QML or
#      QMLRUN file (those run in 1 or 2): our native module (Caelestia4.Native) against the module installed in
#      ~/.local (NATIVE_PREFIX, no second build), under the same empty environment; native-hypr talks to its stub
#      Hyprland socket, native-colour samples synthetic fixtures against expected.json; each passes on exit 0
#   4. tools/compile-check.sh [Family ...] (default CaelestiaFamily): the families compiled, never instantiated, in a
#      private headless sway
# All of them run side by side, since they mostly wait (tools/ci/run-tests.py: how each is started, how many at once,
# the time limits), and what they say is shown in the order above. C4_TEST_JOBS=1 runs them one after another.
# Never touches the running desktop: without sway, compile-check would connect to $WAYLAND_DISPLAY, so this refuses to
# run it (exit 2), and it gets no WAYLAND_DISPLAY, DISPLAY or HYPRLAND_INSTANCE_SIGNATURE either way.
# Needs: this fork's Quickshell (qs; packaging/caelestia4-quickshell), the Caelestia plugin in ~/.local/lib/qt6/qml
# (tools/build-caelestia-plugin.sh), our native module beside it (tools/build-caelestia4-native.sh), M3Shapes, sway, dbus-run-session, rsync, python3 (the QMLRUN tests). A missing one
# is a failure, locally too.
# Exit: 0 passed, 1 a check failed, 2 a check couldn't run.
# Usage: tools/ci-qml.sh [Family ...]
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
# Nothing below may reach this computer, whatever a test does and however this ends: from here on in a sandbox
[[ -n ${C4_SANDBOX:-} ]] || exec tools/ci/sandbox.sh tools/ci-qml.sh "$@"

[[ $(id -u) -ne 0 ]] || { echo "ci-qml: run it as a normal user, not root (sway and the shell refuse or misbehave)"; exit 2; }
need=0
for t in qs dbus-run-session rsync timeout python3; do
  command -v "$t" >/dev/null || { echo "FAIL: $t is not installed"; need=1; }
done
[[ $need -eq 0 ]] || exit 2
if ! qs --version 2>/dev/null | grep 'caelestia4-quickshell' >/dev/null; then
  echo "FAIL: qs is not this fork's Quickshell (packaging/caelestia4-quickshell): $(qs --version 2>&1 | head -1)"; exit 2
fi
qml_dir="$HOME/.local/lib/qt6/qml"
[[ -e $qml_dir/Caelestia/qmldir ]] ||
  { echo "FAIL: no Caelestia plugin in $qml_dir (build it: tools/build-caelestia-plugin.sh)"; exit 2; }
[[ -e $qml_dir/Caelestia4/Native/qmldir ]] ||
  { echo "FAIL: no Caelestia4 native module in $qml_dir (build it: tools/build-caelestia4-native.sh)"; exit 2; }

# Without sway the check is still listed, as one that couldn't run
if command -v sway >/dev/null; then
  compile=(env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u SWAYSOCK tools/compile-check.sh "$@")
else
  compile=(sh -c 'echo "FAIL: sway is not installed; compile-check would connect to the running session instead, so it isn'"'"'t run"; exit 2')
fi
# exec: Ctrl+C then reaches the runner itself, which ends every test and removes its folders. (A cancelled CI job doesn't
# reach into its container, which is removed with all that runs in it)
exec python3 -I tools/ci/run-tests.py qml --qml-dir "$qml_dir" --check compile-check "${compile[*]@Q}"
