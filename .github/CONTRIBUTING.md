# Contributing

Thanks for helping. This is a one-person fork, so small, tested changes get merged fastest. Read [SCOPE.md](../SCOPE.md)
first: it says what the fork covers and when to ask before writing code.

## Questions, bugs and ideas

- **Questions and help**: [Discussions](https://github.com/LKPJohn2026/caelestia_4/discussions).
- **Bugs**: an issue with the bug form, including the output of `./diagnose`. Reports without it usually can't be
  looked at.
- **Ideas**: the feature form. For anything big, wait for an answer before you start (see SCOPE.md).
- **Security problems**: privately, see [SECURITY.md](SECURITY.md).
- **Upstream bugs**: if it also happens on end-4's dots or in Caelestia, report it there.

## Pull requests

- **One change per pull request.** A fix and an unrelated clean-up are two pull requests.
- **Target `main`.**
- **Don't change defaults to your taste.** Keybinds, looks and behaviour you prefer go in your own overrides
  (`~/.config/hypr/custom/`, the shell's settings). A new feature that changes how things look or behave is off by
  default.
- **Anything outside `$HOME`** (sudo, `/etc`, PAM, system services) must be opt-in, print what it will do before
  doing it, and have a way back.
- **Test it on your machine**, and say in the pull request what you tested and what you couldn't. For shell changes:
  - `tools/ci/local.sh`: both of CI's jobs, side by side, in the same Arch container and set up by the same scripts, so
    it doesn't depend on what your computer has. It checks the files as they are, uncommitted ones too, and needs
    `podman`, without root. The first run (and one a week) downloads and builds for about 5 minutes, later ones take
    about one. `tools/ci/local.sh lint` or `qml` runs one of them, `--clean` removes what it keeps; the top of the
    script says the rest. It runs the two scripts below, which you can also start by themselves:
  - Both scripts below run in a sandbox (`tools/ci/sandbox.sh`): no test can reach your session, your files or the
    network, or power the computer off. A new test that names a tool that could needs the sandbox's line too:
    `ci-lint.sh` says so.
  - `tools/ci-lint.sh`: what CI's Lint job runs (Lua, JSON and Python syntax, shellcheck, `tools/lint-caelestia.sh`,
    Nexus coverage, translations, no monitor data, and the offline tests in `tools/tests/`)
  - `tools/ci-qml.sh`: what CI's QML job runs. It loads the Caelestia plugin offscreen (`tools/tests/plugin-smoke`),
    runs the agent backend against a stub agent offscreen (`tools/tests/acp-loop`), and compiles the shell's QML in a
    sandbox with a private headless `sway`, without running it (`tools/compile-check.sh`). It needs this fork's
    Quickshell, the plugin (`tools/build-caelestia-plugin.sh`), `sway`, `dbus-run-session`, `rsync` and `python3`. Without `sway` it skips the compile step and exits 2, so it never uses
    your running session.
  - Both run their tests side by side (`tools/ci/run-tests.py`), each in full, every time, and end with the number run
    and the slowest ones. `C4_TEST_JOBS=1` runs them one after another, for a failure that is hard to read. A new
    folder in `tools/tests/` needs a run file, or a `MANUAL` or `HELPER` file saying why it has none; without either
    `tools/ci-lint.sh` fails.
  - restart the shell and check its log:
    `systemctl --user restart caelestia4-shell.service`, then
    `journalctl --user -u caelestia4-shell.service -b`. No new warnings.
- **CI** runs both on every pull request, forks included, with read-only access and no secrets:
  - `.github/workflows/lint.yml` runs `tools/ci-lint.sh` in an Arch container, in about a minute.
  - `.github/workflows/qml.yml` runs `tools/ci-qml.sh` in the same one. It first builds this fork's Quickshell
    from `packaging/caelestia4-quickshell`, the Caelestia plugin, and libcava and M3Shapes from pinned upstream
    sources (`tools/ci/`). These builds are cached, but pull requests only read the cache, so a pull request that
    changes the Quickshell package, the plugin or a `.po` file builds them again. That takes a few minutes, for the
    plugin less when `ccache` still has the objects the change leaves alone.
  - A red run means the change isn't ready. If you think a failure isn't caused by your change, say so in the pull
    request.
- **Visible changes need a screenshot or a short recording.**
- **Translations**: every new text a user sees goes through the existing translation functions, whole and in double
  quotes (`%1` for what changes), and needs its Vietnamese, Japanese, Korean, Simplified Chinese and Traditional
  Chinese: `dots/.config/quickshell/ii/translations/<lang>.json` for `Translation.tr` and the scripts,
  `tools/i18n/caelestia-<lang>.po` for `Tr.tr`. `tools/i18n-missing.py --all --strict` lists what is missing or broken,
  and CI's Lint job runs it. If you can't write a language, say so in the pull request: the maintainer adds it before
  merging.
- **Texts say what a thing is**, not which project it came from: "the standard bar", "the preset's bar", "the classic
  clock". The credits are in the README and on Nexus > About. `tools/tests/one-voice` checks it.
- **Titles and commit messages** are whole sentences that say what is different now, as in the history, e.g.
  `The launcher finds files and folders in your own folders by their names`.
- Pull requests are **squash-merged** by the maintainer into one signed commit, so you don't need to sign or tidy your
  commits. The pull request title becomes that commit's message.

## AI-assisted contributions

They are welcome when you have read, run and understood the change, and you can answer questions about it. Say so in
the pull request. Pull requests or reports that are clearly generated and not checked (invented APIs, untested code,
long generic text) will be closed.

## Licence

By contributing you agree that your work is published under the repository's licence, GPL-3.0.
