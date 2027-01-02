# Where the code comes from

caelestia_4 is built from the projects below and has changed their files since it took them, from October 2026 on. The
table gives for each the revision the files come from, that revision's date, the licence as the project's own LICENSE
file states it, and where the files are here. Later changes of a project were sometimes taken one by one; the comments
in the files and the commit messages name those. This repository's own licence is GPL-3.0 ([LICENSE](LICENSE)).

| Origin | Revision | Date | Licence | Here | Changed |
|---|---|---|---|---|---|
| [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) | [`2f2a376`](https://github.com/end-4/dots-hyprland/commit/2f2a376fdb2ad738bf55f693dd0b474b64bb0ab8) | 2026-10-11 | GPL-3.0 | `dots/` (the shell's services, common modules and scripts, the Hyprland config, matugen and app configs), `dots-extra/`, `sdata/`, `setup`, `diagnose` | modified |
| [caelestia-dots/shell](https://github.com/caelestia-dots/shell), the plugin | [`acd4024b`](https://github.com/caelestia-dots/shell/commit/acd4024b294ddf32e7c9d9dfc965180ca50a3d7a) | 2026-12-12 | GPL-3.0 | `third_party/caelestia-shell/plugin` | modified |
| [caelestia-dots/shell](https://github.com/caelestia-dots/shell), the shell's QML | [`acd4024b`](https://github.com/caelestia-dots/shell/commit/acd4024b294ddf32e7c9d9dfc965180ca50a3d7a) | 2026-12-12 | GPL-3.0 | `dots/.config/quickshell/ii/modules/caelestia` | modified |
| [caelestia-dots/shell](https://github.com/caelestia-dots/shell), a copy to compare with | [`4b1dae84`](https://github.com/caelestia-dots/shell/commit/4b1dae84b1b3b28bf486776ba30c1c1ec74fb64d) | 2026-10-25 | GPL-3.0 | the rest of `third_party/caelestia-shell` | as it was |
| [caelestia-dots/caelestia](https://github.com/caelestia-dots/caelestia) | [`f4bb062`](https://github.com/caelestia-dots/caelestia/commit/f4bb062cc3c617f0fa16525a365097c9e4684d83) | 2026-10-12 | GPL-3.0 | the special workspaces and the window resizer in `dots/.config/hypr/hyprland`, app theme templates in `modules/caelestia/assets/apps` | modified |
| [caelestia-dots/cli](https://github.com/caelestia-dots/cli), the command | [`5e804b1`](https://github.com/caelestia-dots/cli/commit/5e804b10c146c9f3278b2da37c8e4b5d8e9708d9) | 2026-10-26 | GPL-3.0 | not copied: `packaging/caelestia4-cli` builds it from that revision, with a patch | modified by the patch |
| [caelestia-dots/cli](https://github.com/caelestia-dots/cli), the preset colour schemes and app themes | [`289e208`](https://github.com/caelestia-dots/cli/commit/289e208), [`ff8cae3`](https://github.com/caelestia-dots/cli/commit/ff8cae3) | 2026-10-12, 2026-10-13 | GPL-3.0 | `modules/caelestia/assets/schemes`, `modules/caelestia/utils/scripts/apptheme.py` | modified |
| [pctrade/end4-pC](https://github.com/pctrade/end4-pC), the desktop widgets and presets | [`8840bd0`](https://github.com/pctrade/end4-pC/commit/8840bd0be8b433af5cdab26944415a09d4858252) | 2026-10-31 | GPL-3.0 | `modules/caelestia/background/pcwidgets` | modified |
| [pctrade/end4-pC](https://github.com/pctrade/end4-pC), a preset's bar, dock and island | [`fdbcc08`](https://github.com/pctrade/end4-pC/commit/fdbcc083bc524ee8ec14251916740892ec7676c5) | 2026-11-26 | GPL-3.0 | `modules/end4pc`; line 1 of each file names its original and what was changed | modified |
| [end-4/rounded-polygon-qmljs](https://github.com/end-4/rounded-polygon-qmljs) | [`e31ec4c`](https://github.com/end-4/rounded-polygon-qmljs/commit/e31ec4cb4ebf6a46b267f5c42eabf6874916fa16) | 2026-02-15 | Apache-2.0 | `modules/common/widgets/shapes`, a git submodule | as it was |
| [rxi/json.lua](https://github.com/rxi/json.lua) | version 0.1.2 | | MIT | `dots/.config/hypr/hyprland/lib/json.lua`, with its licence text | |

`modules/` stands for `dots/.config/quickshell/ii/modules/`.

Smaller pieces name their source and licence in the file itself or in a file beside it (the fonts in `system/fonts` with
their OFL.txt, for example); texts of further licences are in [licenses/](licenses/). Quickshell, qtengine, Atlas and
Wormhole are not copied: the PKGBUILDs in `packaging/` build them from their own sources and name their licences. Who
made all of this, and how to support them: the [README's credits](README.md#credits).
