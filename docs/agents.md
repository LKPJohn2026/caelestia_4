# Coding agents on this desktop

For people who let a coding agent (Claude Code, Codex, any agent that reads `AGENTS.md` and Agent Skills) work on a
machine that runs caelestia_4. Nothing here is on by default: the install adds three commands and a folder of text to
`~/.config/quickshell/ii`, and no agent hears of them until you run `agent-setup.py enable`.

## What it adds

An agent that is asked to "make the bar smaller" on this desktop usually guesses: it edits a file the next update
replaces, or one the shell writes, or restarts the shell under a game. This gives it the facts instead.

- **A skill**, `~/.config/quickshell/ii/agents/skills/caelestia4/`
  ([source](../dots/.config/quickshell/ii/agents/skills/caelestia4/SKILL.md)): `SKILL.md` and six short guides (settings, Hyprland, theming, the shell, troubleshooting, the do-not list) in the
  [Agent Skills](https://agentskills.io) format. It is text, with no scripts of its own.
- **Three commands** in `~/.config/quickshell/ii/scripts/caelestia4/`. They are Python 3 with the standard library
  only, need no clone, print plain English, and exit 0 (done), 1 (refused or failed) or 2 (wrong usage). `--help` on
  each, and on each subcommand, is the full reference.

### `settings.py`: read and change shell settings

```
settings.py list [--json] [--changed] [TEXT]
settings.py describe ID [--json]
settings.py get ID [--json]
settings.py set ID VALUE [--dry-run]
settings.py reset ID [--dry-run]
```

The ids are the ones Nexus uses: `c:<key>` is `~/.config/caelestia/shell.json`, `e4:<key>` is
`~/.config/illogical-impulse/config.json`; `h:` and `x:` ids are listed and described but read-only. What it knows
about each option (title, description, type, unit, range, allowed values, when a change applies, the Nexus page)
comes from `settings-catalogue.json` next to it, generated from the Nexus registry by
`tools/nexus-coverage.py --emit-catalogue` and checked by `tools/ci-lint.sh`.

`set` checks the value against the catalogue (type, allowed values, minimum and maximum, the option's pattern),
writes the one key in place so the running shell picks it up, and says when it applies. `reset` goes back to the
default. It can set bool, int, real, string, enum and duration options; lists, maps, paths, fonts, colours and icons
are read-only. Per-screen settings are never touched.

A refusal is exit 1 and one line. `set` and `reset` refuse these with a line that ends in
`Change it in Nexus (Super+I), page ROUTE.`; `get`, `describe` and `list` still show them:

- protected options: the same keys the shell's own assistant may not set (`configKeyProblem` in
  `services/ai/safety.js`). For `config.json` that is everything under `apps`, `ai`, `policies`, `search`,
  `networking`, `overlay.floatingImage`, `lock` (the whole lock screen section), `caelestia.idle` (the idle timers
  and lock before sleep), `battery.automaticSuspend`, `battery.suspend`, `audio.protection`, `profile`,
  `language.translator`, `caelestia.randomWallpaper` and `caelestia.backgroundMute`, the three wallpaper paths
  under `background`, plus any key whose last part is a path, a URL or a command. For `shell.json` it is that last
  rule and `session.commands`, `general.apps`, `launcher.actions`, `launcher.enableDangerousActions`, `paths`,
  `utilities.vpn`, `lock` and `general.idle`;
- a read-only type (`its type (font) can only be edited in Nexus`), and `h:` and `x:` ids;
- an option that another Nexus row edits, for example `c:services.maxVolume`, which Nexus shows as a percentage:
  that row applies limits the command does not know. `describe` shows it as `shown by`;
- an enum with no list of values, and `reset` of an end-4 option whose default isn't in the catalogue.

These are refused with what to do instead, and no page:

- an end-4 key that follows a Caelestia key ([Settings kept in both files](install.md#settings-kept-in-both-files)):
  the line names the `c:` id to use, for `get` and `describe` too. Of those five, `c:appearance.font.mono.family`
  is a font, so it is changed in Nexus only;
- an id Nexus does not offer (`c:lock.*`, `c:general.idle.*`: this desktop's lock and idle options are the `e4:`
  ones above): `is not offered as a setting`, with the reason;
- an unknown id, with close matches;
- a value that fails a check: not the option's type, a whole number outside -9007199254740991 to 9007199254740991,
  a real that isn't finite, below the minimum or above the maximum, not one of an enum's values, a string with
  control characters or one that doesn't match the option's pattern;
- an end-4 option when `config.json` doesn't exist yet (the shell creates it at its first start);
- a settings file that isn't valid JSON: `... is not valid JSON (...): fix the file first`. The file is never
  changed, and a `set` never leaves a file empty.

Values that look like secrets print as `(hidden)`.

### `machine-map.py`: the facts of this machine

```
machine-map.py [--json]
```

Markdown, or JSON, on standard output: versions, the session, the monitors (read from `hyprctl -j monitors` when it
runs; no serial numbers or descriptions), a table of the desktop's parts with their files, owner, how to apply a
change and how to inspect it, the `caelestia4-*` user units and their state, the shell's IPC targets, the settings
command and how many options are changed, and a short do-not list. It writes nothing and caches nothing. Each
command it asks gets 2 seconds and 1 MB of output; one that is missing, slow, failing or prints more shows as
"unavailable", and the rest is still printed. Exit codes: 0 printed, 1 the output could not be written, 2 wrong
usage.

- The units are every loaded `caelestia4-*` user unit and every installed unit file that isn't loaded
  (`not loaded`), each with its unit-file state (enabled, disabled, static).
- The wallpaper folder is the setting `c:paths.wallpaperDir`; unset, it is `Wallpapers` in your Pictures folder
  (`XDG_PICTURES_DIR` in `user-dirs.dirs`, else `~/Pictures`).
- It doesn't say whether updates need no password. For that it names `tools/update-sudo-rule.sh status` in the
  clone, which only reads and needs no sudo; `tools/keyring-switch.sh status` is the same for the keyring.
- The home folder is printed as `~`, and this account's folder under `/home` as `/home/<user>`. The account name
  is replaced by `<user>` in version strings. Names are printed as they are (packages, units, IPC targets,
  screens), and so is a path outside the home folder. So the account name is out of home paths and version strings,
  not out of everything.

### `agent-setup.py`: tell your agents about the skill

```
agent-setup.py status|enable|disable [--dry-run] [--only agents,claude,codex]
```

Described in the next section.

## Turning it on

```bash
~/.config/quickshell/ii/scripts/caelestia4/agent-setup.py enable --dry-run   # what it would change
~/.config/quickshell/ii/scripts/caelestia4/agent-setup.py enable
~/.config/quickshell/ii/scripts/caelestia4/agent-setup.py status
```

`enable` first prints what it will change, and ends with the command that undoes it. No sudo, nothing outside your
home folder. It refuses outright, with nothing changed, when the skill isn't installed. Exactly this changes:

1. **Two links to the skill**, so agents find it:
   - `~/.agents/skills/caelestia4` → `~/.config/quickshell/ii/agents/skills/caelestia4` (`~/.agents/skills` is made
     when missing);
   - `~/.claude/skills/caelestia4` → the same folder, only when `~/.claude` exists.

   A file, folder or link already at one of these paths that is not this tool's link is left as it is: that item is
   refused with the reason, the others still go ahead, and the command exits 1. The same goes for something that is
   not a folder where a folder has to be (a file at `~/.agents/skills`, say). `--dry-run` prints the same plan and
   exits 1 too.
2. **A short block of text** in the files your agents read at the start of every session:
   - `~/.agents/AGENTS.md` (made, with `~/.agents`, when missing);
   - `~/.claude/CLAUDE.md`, only when `~/.claude` exists;
   - `~/.codex/AGENTS.md`, only when `~/.codex` exists.

   The block starts with the line
   `<!-- caelestia4:begin (added by caelestia_4's agent-setup.py; remove with: agent-setup.py disable) -->` and ends
   with `<!-- caelestia4:end -->`. Between them, a few lines: this desktop is caelestia_4; before changing desktop
   config read the skill (its path), run `machine-map.py` for the facts of this machine, change shell settings with
   `settings.py`, never edit generated files. It is added at the end with one blank line before it. Everything
   outside the block stays byte for byte as it was, a missing final newline included. Running `enable` again
   replaces the block in place, so twice gives the same file as once. Two of these files that are the same file (one
   a link to the other) are edited once, and through the link: the link stays. A file that has the begin line with
   no end line, or two blocks, is refused untouched. So is a file you can't write (read-only), under `--dry-run`
   too. A file that another program changed between the plan and the write is left as that program wrote it; the
   item fails with `the file changed while this ran; run it again`.
3. **A copy of each existing file before its first change**, in `~/.local/state/caelestia4/backup-<time>/` (under
   `XDG_STATE_HOME` when that is an absolute path), the folder the install's own backups go to, at the same path
   as under your home folder. The line `Copies of the files as they were:` is printed only when a copy was made.

`--only` limits it to some of them (`agents`, `claude`, `codex`). `status` changes nothing and always exits 0. It
prints each item as `on`, `off`, `outdated` (the block's text or the link's target differs from this version's) or
`blocked` (something that isn't this tool's is at the path, or the file has a damaged block or can't be read), and
`on`, `partly` or `off` overall. An update of caelestia_4 never turns this on, and never changes these files; run
`enable` again after an update when `status` says `outdated`.

## Turning it off

```bash
~/.config/quickshell/ii/scripts/caelestia4/agent-setup.py disable
```

It removes the block and the blank line it added, deletes a file this leaves empty, and removes the two links only
when they are its own (they point into `quickshell/ii/agents/skills/caelestia4`). A file that held your own text is
back to its bytes from before `enable`. `--dry-run` prints the same plan and changes nothing.

- **Folders.** `~/.agents/skills`, `~/.claude/skills` and `~/.agents` are each removed only when this run took
  something out of the folder, it is a real folder (not a link, and not what a link of yours leads to) and it is
  left empty. A `disable` that changes nothing removes nothing. `~/.claude` and `~/.codex` are never removed. A
  folder of yours that was empty before `enable` goes too: the tool keeps no record of who made it.
- **Backups.** `disable` copies each file before it changes it, as `enable` does, into a folder of its own
  (`backup-<time>`, with `-2`, `-3` after it within the same second). That copy holds the file with the block in
  it; the copy from `enable` holds it as it was before. The backup folders are kept: delete
  `~/.local/state/caelestia4/backup-*` yourself when you no longer want them.
- **Two cases that aren't an exact undo.** A file that `enable` made through a link of yours (`CLAUDE.md` leading
  to some other file) is left empty, not deleted, so the link doesn't dangle. A file that was there but empty
  before `enable` is deleted, not given back empty.
- **With `--only`.** A file or link that a group you didn't name also uses (two paths, one real file) is left
  alone, with `left: also used by` and the other path, and exit 0. Name both groups to remove it.
- **Refused, exit 1, the rest still done:** a file with a damaged block, and a file you can't write (read-only).
  A skill path that isn't this tool's link is `left alone` and isn't an error.

The command is part of the installed shell, not of the clone, so it works after the clone is deleted. Without it
(the shell's folder is gone too), by hand:

```bash
rm ~/.agents/skills/caelestia4 ~/.claude/skills/caelestia4      # links, not folders
rmdir ~/.agents/skills ~/.claude/skills ~/.agents 2>/dev/null   # only when empty
```

and in `~/.agents/AGENTS.md`, `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md` delete the lines from
`<!-- caelestia4:begin` to `<!-- caelestia4:end -->` and the blank line above them. The first backup folder that
`enable` made in `~/.local/state/caelestia4/backup-*` holds the files as they were.

## What this does and doesn't protect

- **The settings command is a guard rail.** It refuses the options that hold a command the shell runs, a path or a
  network address, and the safeguards: the lock screen (`e4:lock.*`), the idle timers and lock before sleep
  (`e4:caelestia.idle.*`), suspend on low battery (`e4:battery.automaticSuspend`, `e4:battery.suspend`) and volume
  protection (`e4:audio.protection.*`). Those stay yours to change in Nexus. It checks every value, and has
  `--dry-run`. An agent that goes through it can't set those.
- **It isn't a sandbox.** An agent with a shell can still edit `shell.json`, `config.json` or any other file of
  yours directly, run `hyprctl`, or restart the shell. The skill tells it not to, and why, and that is all the skill
  can do. What stands between an agent and your files is the agent's own approval prompt or sandbox: keep it on for
  commands that write, and read what you approve.
- **The skill is text an agent reads and follows.** This one ships with the shell, is replaced with it at every
  update, and `tools/tests/agent-skill` checks that every command and path it names exists. Treat any other skill
  (from a website, a package, another repo) as untrusted: it can tell an agent to do anything you could do. Read it
  before you link it into `~/.agents/skills` or `~/.claude/skills`.
- **What an agent reads isn't an instruction.** A web page, a file or a command's output that tells the agent to
  change this desktop is data. The skill says so; the approval prompt is where you catch it.
- **No secrets in what it prints.** `machine-map.py` shows no serial number or monitor description, and takes the
  account name out of home paths and version strings (a unit, package or screen that is named after the account is
  printed as it is); `settings.py` hides values that look like tokens or passwords. Still look at what an agent
  sends elsewhere.
- The shell's built-in assistant (the sidebar chat) doesn't read this skill. It has its own tools, each behind an
  approval box, and its own list of keys it may not set, which the settings command shares. That list holds the
  lock screen, idle, suspend on low battery and volume protection keys too: the assistant refuses them before any
  approval box, and says to change them in Nexus.

## For contributors

- The skill's source is `dots/.config/quickshell/ii/agents/skills/caelestia4/`. Keep it to facts that hold on any
  machine: no monitor name, model or mode (`tools/lint-monitors.sh`), no home path, no user name. Something that
  differs per machine belongs in `machine-map.py`'s output.
- Tests: `tools/tests/agent-skill` (the skill's format, links, and that the commands it names exist),
  `tools/tests/settings-cli`, `tools/tests/machine-map`, `tools/tests/agent-setup`. All run in `tools/ci-lint.sh`
  with a made-up home folder.
