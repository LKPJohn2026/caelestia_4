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
  and lock before sleep), `caelestia.games` (staying awake during fullscreen games, one heavy app at a time and its
  fans), `caelestia.session` (holding to confirm a power-off), `battery.automaticSuspend`, `battery.suspend`,
  `audio.protection`, `profile`, `language.translator`, `caelestia.randomWallpaper` and `caelestia.backgroundMute`,
  the three wallpaper paths under `background`, plus any key whose last part is a path, a URL or a command. For
  `shell.json` it is that last rule and `session.commands`, `general.apps`, `launcher.actions`,
  `launcher.enableDangerousActions`, `paths`, `utilities.vpn`, `lock` and `general.idle`;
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
- It tells an agent never to turn on passwordless sudo ([install.md](install.md#updating)) nor start its helper, and
  that sudo asking no password is no permission to use it.
- The home folder is printed as `~`, and this account's folder under `/home` as `/home/<user>`. The account name
  is replaced by `<user>` in version strings. Names are printed as they are (packages, units, IPC targets,
  screens), and so is a path outside the home folder. So the account name is out of home paths and version strings,
  not out of everything.

### `agent-setup.py`: tell your agents about the skill

```
agent-setup.py status|enable|disable [--dry-run] [--only agents,claude,codex]
```

Described in the next section.

### `gpu-turn`: heavy jobs on the graphics card

With Nexus > Power & idle > *One heavy app at a time* on, only one game or local AI job uses the graphics card at a
time ([install.md](install.md#one-heavy-app-at-a-time)). An agent that starts a heavy job (a local model, a training
or rendering script, ComfyUI) starts it through the command, so that it doesn't land on top of a game:

```bash
gpu-turn run --no-wait -- CMD...   # exit 75 and one line when the card is taken: do other work, try again later
gpu-turn run -- CMD...             # waits its turn, then runs CMD; the exit code is CMD's
gpu-turn status --json             # who has the card
```

A model that Ollama or LM Studio still holds from an earlier request (Ollama: for 5 minutes) doesn't stop such a job,
which may be what asks for it: it starts beside the model, one job at a time. A game that waits goes first.

With the switch off the command starts CMD at once, so it can always be used. Two things are the user's alone, and an
agent never uses them: *Start now* in the notice of a waiting game, and `gpu-turn free`, which unloads the model that
has the card. The two switches can't be set by an agent either (`caelestia.games`, above).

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

## The built-in assistant

The sidebar chat (`services/Ai.qml`) is separate from the coding agents above: it is a small chat with five tools,
for a cloud model or a local one. This section is what it may do by itself, and what stands between it and your
files. With no rules file and the defaults below, it asks before every command, every settings change and every
note, as before.

### Tools

One definition for every API format, in `services/ai/tools.js`:

| Tool | Runs |
|---|---|
| `get_shell_config` | at once; the result is your own config, cut to five times the output limit |
| `switch_to_search_mode` (Gemini only) | at once; the next request has web search and no other tool |
| `set_shell_config` | after Approve, exactly the key and value the box showed; protected keys are refused before any box |
| `run_shell_command` | after Approve, or by your rules (below) |
| `save_note` | after Approve, exactly the one line the box showed; refused in a chat with content from outside |

One tool call per reply is acted on: the first. Calls from OpenAI-format servers (Ollama, OpenRouter, LM Studio)
are read from the stream and answered with role `tool` and the call's id; a second call in the same reply is
answered "not run". A call whose arguments are not valid JSON is reported back to the model and nothing runs.

### One message, a limited number of steps

Each tool result leads to another request to the model. That loop is counted per message you send:

- **Steps per message** (`ai.maxSteps`, default 8; 0 is no limit): follow-up requests after the first.
- **Tokens per message** (`ai.maxTurnTokens`, default 0, off): the tokens the provider reported for the requests
  of this message; for a server that reports none, an estimate of one token per four characters.

When a limit is reached the chat says so and stops; your next message starts a new count. A refusal, a rejection
or an invalid call ends the turn too. While a reply or a command runs, a second message is not sent (the text stays
in the input), and the send button is a **Stop** button (`/stop` does the same): it ends the request and the
command, with every process the command started, also one it put in a session of its own (`setsid`) or left behind
with a double fork. Not ended: a program the command had another process start (`systemd-run`, `hyprctl dispatch
exec`, a D-Bus service), which is not below the command. The time limit ends the same processes. A command that ends
by itself leaves what it started in the background running, as it would from a terminal. What a stopped command
printed stays in the chat. Stop sends no further request. If you continue the same chat, the next request can
include a partial reply or command output. A new chat starts without either.

While a built-in tool waits for approval, **Stop** and `/stop` still work. You can also press Enter to send a
replacement message. Either action expires the card, as does switching models or backends, loading a chat
or receiving a panic event. Saved chats keep the request as history. Only the first Approve or Reject on a live card takes effect.

### What a command can do: the badge

The approval box shows a badge, computed from the command that would run and from nothing else (not from the
model's text):

- **Read-only**: the program is on a fixed list of commands that only look (`ls`, `cat`, `grep`, `systemctl
  status`, `pacman -Q`, `journalctl`, this desktop's `settings.py list` ...) **and every option on the line is one
  that list names for it**, wherever it stands. An option it doesn't know, a shortened long option (`--rev` for
  `--reverse`) or a value that looks like an option makes it "Can change files" ("uses an option that is not known to
  be read-only").
- **Can change files**: writes, any output redirection, interpreters, downloads, and every command the list doesn't
  know. Some that only look are here on purpose:
  - every `git` command (git can run programs named in a repository's own settings, so `git status` in a folder
    someone else prepared runs their code), `sed`, `awk`, `tar`, `zcat`/`zstdcat` and the other decompressors and
    archivers, `less`, `env` with arguments, `xargs`, `yay`/`paru` in any form, and a `jq` program that uses
    `import` or `include` (they load files);
  - network tools: `curl`, `wget`, `ssh`, `nc`, `ping`, `dig`, `getent`, `checkupdates`, and `systemctl`,
    `journalctl` and their kin with `-H`/`--host`/`-M`/`--machine` (another machine);
  - a line with `cd`, `pushd` or `popd` ("changes folder, so paths cannot be judged");
  - reads that walk through folders (`ls -R`, `grep -r`, `rg`, `find`, `du`, `tree`, `diff`, a glob through
    folders like `cat ~/*/*`) when they start in your home, the current folder, `/`, `/home`, `/proc`, `/run` and
    the like, or any folder that holds one of the private places below ("reads through a folder that holds keys,
    saved passwords or private files"): `rg foo` and `find . -name x` ask, `rg foo ~/src` and `find /etc -name x` don't.
- **Changes the system**: packages, services, mounts, `hyprctl dispatch`, `qs ipc call`.
- **Dangerous**: root, recursive deletes at the top of `/` or `~`, disks, power, a download piped to a shell,
  `hyprctl ... dispatch exec` (also inside `--batch`) and Hyprland's `eval`, anything to or from `/dev/tcp`, keys
  and password stores, and **private places**: `~/.ssh`, `~/.gnupg`, keyrings, password managers, browser and mail
  profiles (`~/.mozilla`, `~/.config/mozilla`, Chromium, Chrome, Brave, Vivaldi, Edge, Zen, Thunderbird), `~/.var/app`,
  tokens (`~/.config/gh`, `~/.git-credentials`, `~/.netrc`, `~/.npmrc`, `~/.aws`, `~/.kube`, `~/.docker`, rclone,
  gcloud, Azure), shell histories, other assistants' folders (`~/.codex`, `~/.claude`), this shell's private files
  (the assistant's own rules, notes and chats among them); a process's open files, folders and environment in
  `/proc` (`/proc/<pid>/fd`, `cwd`, `root`, `environ`, `mem`, also with a `..` step anywhere after `/proc`);
  `~/.claude` named in a way that can't be followed to the home (`..`, `~+`, `$PWD`, `/$HOME`, `~user`); a secret
  place reached through a `..` step (`~/.config/hypr/../gh`: any path with `..` and `.config`, `.local`, `.cargo` or
  `.var` in it counts, as a `..` after a link goes somewhere the text does not say); and **anything the reader cannot follow**: `$( )`,
  backticks, here-documents, `eval`, `bash -c`, groups.
  Also every child of `~/.config` the sandbox empties (listed below), with the sandbox off too; `test -v`, `[ -v` and
  `printf -v` (bash runs the code in an array subscript, and `printf -v` sets any variable); and a shell behind a
  wrapper fed by a pipe or a here-string (`curl ... | env bash`, `nohup sh`, `timeout 5 bash`, `strace bash`).

The reasons are listed next to it. The badge is a label to read before you click, not a guarantee: a "read-only"
command can still print a file you would not want the model to see, and what it prints goes to the model.

### Your rules: `command-rules.json`

`~/.config/illogical-impulse/ai/command-rules.json`, written by you (there is no editor for it, and the shell
never writes it). The shell makes the folder when the assistant starts; the file is read when it appears and again
whenever it changes, with no restart:

```json
{
  "deny": ["rm *", "git push*", "*~/Documents/private*"],
  "allow": ["ls", "ls **", "uname **", "pacman -Q*", "pacman -Q* *", "cat ~/notes/*", "journalctl **"]
}
```

- A command line is split at `;`, `&&`, `||`, `|`, `&` and line ends.
- **allow** globs are matched **word by word** against each part's words (a `VAR=value` before the command is
  dropped, quotes removed): `*` and `?` stay inside one word, and `**` as a word is the rest of the line. The number
  of words must match unless the glob ends in `**`. An option is only covered when the glob writes it, or by a glob
  word that starts with `-` itself (`-Q*`), or by `**`: with the file above, `ls /etc` and `ls -la /etc` run
  unasked (`ls **`), `uname -r` does, `pacman -Qi` and `pacman -Qi hyprland` do, `cat ~/notes/todo` does, while
  `cat ~/notes/../todo` and `cat ~/notes/a ~/notes/b` ask (a `..` step is only covered when written
  out, and the glob has two words). A file read through `<` needs a glob word that starts with `<`.
- **allow** runs the command without the box only when all of these hold: the line was read fully, **every** part
  matches an allow glob, the badge is **Read-only**, and the chat holds nothing from outside (next section). The
  chat says which rule let it run. So even `"**"` never runs anything that is not Read-only, and a rule for `git`
  never runs anything (git is never Read-only).
- **deny** globs are tried on each part as written, on the part without `VAR=value` in front, on a tidied form
  (quotes and backslashes removed, `$HOME` and `/home/<you>` written as `~`, the program without its folder,
  `command`, `env`, `nohup`, `time` and the like taken off) and on the whole line: `"rm *"` also refuses `\rm x`,
  `/usr/bin/rm x`, `command rm x` and `FOO=1 rm x`. A match is refused, with no box. Deny wins over allow.
- **Deny rules are a convenience, not a boundary.** A glob in a path (`~/Documents/priv*`), a script, `git -C .
  push` or a loop can still get past one. What a deny rule misses still asks, unless an allow rule covers it.
- Everything else asks. There are no built-in rules: without the file, or with an empty one, every command asks.
- A file that is not valid (not JSON, a key other than `deny` and `allow`, a list with something that is not text)
  gives no allow rules; the chat says so once, at the next command.

### Content from outside

A chat counts as holding content from outside once it has any of: a request in search mode, a reply with sources
or citations (Gemini's search, an OpenAI-format model that searches by itself, Perplexity, OpenRouter's `:online`
models), the output of a command, an attached file, or a loaded chat that holds one of these (search queries are
saved with the chat for this). From then on:

- your allow rules do not apply in that chat: every command asks, and the approval box says why;
- `save_note` is refused, and the chat says so: a note goes into every later chat's prompt, where the chat starts
  clean, so it must not carry text the model read. Add a note yourself with `/notes add TEXT`.

This is on purpose: text the model read may be steering it, and a command that runs unasked could send your data
out. `/clear` starts a clean chat. The output of `get_shell_config`, a refusal and your own messages don't count.

### Output and time

A command's standard output and standard error are read together through a cap of 1 MiB before the shell keeps any
of it: a command that prints without end (`cat /dev/zero`, `yes`), with or without line breaks, is ended there and
the result says "printed more than 1048576 bytes, the rest was not read". Of what was read, up to
`ai.toolOutputLimit` characters (default 12000; 0 is everything) are shown and sent back: the first 60% and the last
40%, with a line between that says how much was left out. A command is stopped after `ai.commandTimeout` seconds
(default 120; 0 is no limit) and the model is told.

Without the sandbox, the cap and Stop are a guard against mistakes, not against a command written to get around
them: the command runs with all your rights, so it can write straight into the shell's own pipes through `/proc`
(past the cap, into the shell's memory), or end the shell. "Printed more than 1048576 bytes" is only said when that
much output was really read. If the command is still running 5 seconds after Stop or the time limit (a command can
pause its own wrappers with `SIGSTOP`, and a paused process holds back the normal stop signal), its process group is
killed outright, so the chat is never left busy; a child the command moved out of that group may then live on. In the
sandbox the command can't see the shell's processes.

### The sandbox

Off by default (`ai.sandbox.enable`, Nexus > Panels > Assistant > "Run commands in a sandbox"). On, every
`run_shell_command` runs inside [bubblewrap](https://github.com/containers/bubblewrap), and the approval box says
"Sandboxed: no network, read-only". Before each command a small script looks at your home (it resolves links,
because a link must be hidden where it points); if bubblewrap is missing, or that look fails, takes longer than 10
seconds or answers anything unexpected, the command is refused. It is never run outside the sandbox instead.

Inside it, a command sees:

- no network, and no other process;
- the file system read-only, except three places, all in memory and with a size: its own folder,
  `~/.local/state/quickshell/user/ai/sandbox`, where it starts (256 MiB, empty for every command: nothing written
  there reaches the disk or the next command), `/tmp` (256 MiB, empty too) and `/dev/shm` (64 MiB);
- an empty `/tmp`, `/run` and runtime directory: no Wayland, D-Bus, Hyprland or Quickshell socket;
- **an empty home**, with only these back in it, read-only:
  - each entry of your home whose name does not start with a dot (`Documents`, `Downloads`, `src`, ...). A link
    among them is followed only to a folder or file inside your home that is not under a dot folder; one that
    points out of the home, or into a dot folder, is left out;
  - `~/.config`, with these children empty: browser profiles (`mozilla`, `zen`, `chromium`, `google-chrome`,
    `BraveSoftware`, `thorium`, `vivaldi`, `microsoft-edge`, `opera`), `caelestia4`, `illogical-impulse/ai`, `gh`,
    `hub`, `git/credentials`, `yay`, `paru`, `rclone`, `gcloud`, `Code`, `VSCodium`, `Cursor`, `discord`, `vesktop`,
    `Slack`, `Signal`, `Element`, `keepassxc`, `Bitwarden`, `1Password`, `op`, keys and secrets (`sops`, `age`,
    `borg`, `rbw`, `gopass`, `keybase`), mail (`aerc`, `himalaya`, `msmtp`, `neomutt`, `mutt`, `evolution`, `geary`,
    `goa-1.0`), pairing and sync (`kdeconnect`, `syncthing`, `Nextcloud`), stream keys (`obs-studio`), registry and
    cloud logins (`containers`, `hcloud`, `doctl`, `glab-cli`, `tea`, `configstore`), saved connections (`remmina`,
    `filezilla`, `transmission`, `qBittorrent`), `JetBrains`, `Postman`, `Insomnia`, `Claude`. Any other child of
    `~/.config` can be read: a token an app keeps there under another name is readable;
- every other dot entry is simply not there: `~/.ssh`, `~/.gnupg`, `~/.local` (keyrings, shell history, the
  assistant's chats and notes), `~/.cache`, `~/.mozilla`, `~/.codex`, `~/.claude`, and the sockets in them;
- a private place that is a link into a visible folder (dotfile managers link `~/.ssh` or `~/.netrc` that way) is
  emptied where the link points;
- a clean environment (`PATH`, `HOME`, `LANG`, `TERM` only), and bubblewrap itself starts with none (its process
  is PID 1 inside, and `/proc/1/environ` can be read there).

What that means in practice:

- `hyprctl`, `qs ipc`, `systemctl --user`, `settings.py set` and anything else that talks to the desktop or
  writes outside that folder **do not work** inside. Reading your documents, `~/.config`, `pacman -Q`,
  `journalctl` and the like do.
- Any Unix socket file the sandbox can see can still be connected to: one in a visible folder (a program made it in
  `~/Documents` or a project folder, say), one in `~/.config` (outside its emptied children), and one anywhere
  outside the home but `/tmp` and `/run` (`/var/tmp`, `/var/lib`, `/srv`, ...). A read-only mount does not stop that,
  and the program behind it answers from outside the sandbox. The sockets of the desktop, D-Bus, `~/.codex`,
  `~/.local/share` and the runtime directory are gone.
- What a command prints still goes to the model. With a cloud model, "no network" does not keep a file's content on
  this machine: your documents and the rest of `~/.config` are readable. Read the command before you approve it.
- It is the kernel's namespaces, not a virtual machine, and it does nothing for `set_shell_config` or `save_note`.

### Notes

`save_note` lets the model ask to keep a short fact for later chats ("the user's editor is Helix"). You approve
the exact line; it is appended, with the date, to `~/.local/state/quickshell/user/ai/memory/notes.md` (readable by
you only; one line, at most 500 characters, control characters removed). It is refused in a chat that holds content
from outside. The notes, up to 4000 characters, are sent with every chat, under a heading that says they are facts
you saved, not instructions. `/notes` shows the file and its path, `/notes add TEXT` adds a line of your own (the
same cleaning, no model involved), `/notes clear` and then `/notes clear confirm` empty it; you can also edit it by
hand.

### What the model is told

The request's system prompt is built each time and never saved into your config: your prompt (Nexus > Panels >
Assistant), with `{WINDOWCLASS}` reduced to letters, digits, `.`, `_` and `-`; then, when "Tell the AI about this
desktop" (`ai.context.desktop`) is on, four lines that say this desktop is caelestia_4, where the skill above is,
and that `settings.py` and `machine-map.py` are the way to read and change it; then your saved notes.
`~/.agents/AGENTS.md` is not sent.

### Ollama

- The installed models come from the server's HTTP API (`/api/tags` on `localhost:11434`), or from the `ollama`
  command when the server does not answer.
- The tool mode is offered for a local model only when the server lists the `tools` capability for it (from
  `/api/tags`, or `/api/show` on an older server). A model without it, or one listed by the `ollama` command
  alone, only chats.
- After a reply with the tools on, the chat asks `/api/ps` for the context the model runs with, once per model.
  Under 8192 tokens it says so: the tool definitions, the prompt and one tool result fill a small context, and the
  model then loses the start of the chat. Raise it with `OLLAMA_CONTEXT_LENGTH` (for example `16384`) where Ollama is
  started, or in the Ollama app's settings. A reply with the tools off, or one after which the server did not
  answer or did not list the model, does not count: it is asked again after the next one.

### Local models only

With **Allow AI** on **Local models only** (`policies.ai` 2), the chat sends to this PC and nowhere else.

- A model counts as local when its address is `http` or `https` and its host is exactly `localhost`, `127.0.0.1` or
  `[::1]`. A server elsewhere in your network is not local. The request goes straight to it, past a proxy the session
  has set (`http_proxy`, `all_proxy`, `~/.curlrc`).
- Ollama's cloud models are refused although the local server answers for them: it passes the chat on. They are known by
  the host the server names for them, or by a tag that ends in `cloud`.
- The policy is checked at every request: a message, Regenerate, and each request that carries a tool's result. A model
  chosen before the policy was set sends nothing; your text stays in the input. `/model` and its list only offer local
  models then.
- An attachment is refused with a model of the older `gemini` format, which uploads files to Google first.
- What another program on `localhost` does with a chat can't be seen from here. A proxy that forwards to an online
  service counts as local.
- The cookie clock's **Match the wallpaper** is a switch of its own, off by default: it sends the wallpaper to Gemini
  whatever this policy says.

### Settings

All under `ai.` in `config.json`, on Nexus > Panels > Assistant. The assistant cannot change them itself: the whole
`ai` section is protected.

| Option | Default | |
|---|---|---|
| `ai.sandbox.enable` | off | run commands inside bubblewrap |
| `ai.context.desktop` | on | tell the model about the skill and the settings command |
| `ai.maxSteps` | 8 | follow-up requests per message, 0 = no limit |
| `ai.maxTurnTokens` | 0 | tokens per message, 0 = no limit |
| `ai.commandTimeout` | 120 | seconds a command may run, 0 = no limit |
| `ai.toolOutputLimit` | 12000 | characters of output kept, 0 = all |

## The agent backend (ACP)

The sidebar chat can also talk to a coding agent instead of a model: Claude Code, through its adapter for the
[Agent Client Protocol](https://agentclientprotocol.com) (ACP v1). The agent runs its own tools (files, commands,
web) with your rights and asks the sidebar before the ones its rules say to ask about. The sidebar shows its
replies, its tool calls and its questions, and answers only what you click. It is off until you switch to it.

### Install and sign in

```
~/.config/quickshell/ii/scripts/caelestia4/acp-install.py claude
```

You run this in a terminal; the shell never does. It installs the Claude adapter
(`@agentclientprotocol/claude-agent-acp` 0.114.0) into `~/.local/share/caelestia4/acp/claude/` from a lock file
this repo pins: `npm ci --ignore-scripts`, so npm installs exactly the locked versions, checks each package's hash,
and runs no package's install script. It needs npm and node, and takes about 474 MB, nearly all of it the Claude
CLI the adapter bundles (414 MB). `--dry-run` shows what it would do; `acp-install.py remove claude` deletes that
folder and nothing else.

Signing in is done in a terminal too: run `claude`, type `/login`. The sidebar never shows a login prompt; when
the agent says it is not signed in, the chat says how to sign in and the agent is stopped, so your next message
starts it again with the login you made meanwhile. The message it refused is not kept: when that start loads the
stored session (which clears the chat), a line says your last message was not answered, so you can send it again.

### Switching

- `/backend acp` and `/backend builtin` in the chat, or **Built-in** / **Agent** at the top of the chat menu (a click on
  the name in the chat's header).
- Nexus > Panels > Assistant: **Chat with** (Built-in or Agent (ACP)) and **Agent**. Under Advanced: the list of
  **Agents** (name, command, work folder, mode to start in, whether it runs locally, how to sign in and install),
  **Let the agent read and change shell settings**, and **Longest message from the agent (KiB)**.

The agent starts when the chat opens in this mode or at your first message, and stops after 20 minutes with
nothing to do, with a line in the chat; its session is loaded again at the next message. Nothing to do means nothing
from you: the time counts from your last message, command or answer, or from the end of the agent's last turn, and
what the agent sends on its own meanwhile (its account, its command list) does not keep it running. It is never
stopped during a turn or while a question of its waits for you. The header card above the chat shows the agent, the
session's title as the agent named it (on its own line, shortened when long), and how much of its context the session
uses. The agent's mode and model are chips under the input: a click lists the choices, and a pick runs `/mode` or
`/model` as if typed.

**Default agent** in Nexus sets the initial recipient. Editing it leaves the current agent and chat in place,
including across restarts of that agent. To switch, use `/agent NAME` in the chat. A failed switch never sends
your message to the previous agent. Removing the running profile or changing its command, working folder or
local status stops it. Choose the agent explicitly before sending again, even after an idle shutdown.

If the destination changes while a message is waiting for startup, the chat holds it as an unsent draft.
Use **Restore draft** with an empty input, check the agent shown, then send. The draft stays in memory only.

In this mode the chat has `/agent`, `/mode`, `/model`, `/option` (the agent's other choices, such as
`/option effort low`), `/new`, `/load`, `/stop`, `/clear`, `/terminal` ([Continue in a
terminal](#continue-in-a-terminal)) and `/clipboard` ([Hand-offs](#hand-offs)). A click on the agent's name opens the
chat menu: the backend, the agent, a new or saved session, its options, the clipboard, clear (a first click only arms it
while the session has messages; a second ends the session), continue in a terminal and the panic action. Each row runs
the command you would type, or puts it in the input when it needs a value; a draft in the input comes back once that
command ran, or on Esc. A permission or approval request closes the menu, so its box is not hidden. While
computer use is on, its tools are blocked or ydotool was stopped, a strip in the header card says so, with its button. The agent's own slash commands are offered after `//`
and sent to it with one `/`.

### Modes

A new session starts in **Manual** (Claude's `default`: it asks before changes). Claude itself would start in Auto,
so the sidebar moves it, and sends no message until that worked; if it fails, the agent is stopped. `/mode` offers
Manual, Accept edits, Plan and Auto. **Auto** (a classifier of Claude's decides) and **Accept edits** (file edits
without asking) are the agent's own modes: pick them knowing that it then asks less. A mode that never asks
(`bypassPermissions`, or any mode whose name says it skips permissions) is never offered and `/mode` refuses it. If
the agent ends up in one anyway, no message is sent until the sidebar has moved it back; after a few failed tries
the agent is stopped.

### The permission box

A question from the agent shows as a box under its tool call: what the tool is, its input as it would run, the files
it names, and for a command the same badge as the built-in assistant's (read-only, can change files, changes the
system, dangerous). All of it comes from the request itself, as plain text, never from the reply's Markdown. There is
one button per option the agent offers, in its order: usually **Yes** and **No**, sometimes a third, "Yes, and
don't ask again for ...". Nothing is answered by a timer and no button is focused. Stop answers an open question
"cancelled".

An **always** answer is kept by the agent, not by the shell: Claude adds an allow rule to the work folder's
`.claude/settings.local.json` (by default `~/.local/state/quickshell/user/ai/acp/work/.claude/`). Nexus cannot undo
it; delete the rule there, or with `/permissions` in `claude` run from that folder. Always buttons are disabled once
the session has read content from outside (below). Commands that run something as root ask each time, whatever an earlier
"always" or your own allow rules say: with an agent entry that has **Claude Code: send its permission rules** on, every
session starts with ask rules for `sudo`, `sudoedit`, `pkexec`, `run0`, `doas` and `su`. That matters while
*Passwordless sudo* is on (Nexus > Updates), when no password stops them. It is a speed bump: a script that calls
`sudo` itself is only asked about as that script, in Auto mode the agent decides what an ask rule means, and another agent has its own
rules only.

Your deny rules in `command-rules.json` ([Your rules](#your-rules-command-rulesjson)) apply to the agent's commands
too: a matching command is answered No at once, and the chat says which rule refused it. Allow rules do not apply:
the agent has its own.

### The shell's settings tools

With **Let the agent read and change shell settings** on (the default), the agent gets three tools from the shell
(`scripts/caelestia4/shell-mcp.py`, which runs `settings.py`): find, get and set. A set changes one setting, and
only after you clicked Yes on that very call: the click writes a one-time approval for it, private to you, and the
tool refuses a change without one. So an "always" answer, or the agent's Auto mode, stops the agent from asking but
not the shell: each change is still asked for, one by one, and refused when it was not. `settings.py`'s own refusals
(commands, paths, safeguards, the whole `ai` section) stand as they are. The approval ties the adapter's honest calls
to your click; it is no wall against an agent that runs code as you: such an agent can write an approval file itself,
or run `settings.py` directly.

### Content from outside

A session is marked once it has read something you did not write: a web page, a web search, another MCP server's
tool, a session loaded again (what was said before is back in the model's context), or a notification, crash log,
clipboard text or selected text you sent ([Hand-offs](#hand-offs)); a computer-use server's output marks it as your
screen ([Computer use](#computer-use)). A line in the chat says so the first time, once for each reason (after a load or
reload too), the box then says so with the reasons, and the always buttons are off. The mark stays for the session.

### Sessions and reload

Claude stores its sessions itself, under `~/.claude/projects/`. The sidebar keeps an index of them in
`~/.local/state/quickshell/user/ai/acp/sessions.json` (private to you, the last 50): `/load` picks one, `/new` or
`/clear` starts another. After a shell reload or a restart of the agent the current session is loaded again, its
history shown again, and marked as content from outside. An agent that can only resume shows a line that earlier
messages are not shown. A Stop the agent does not answer within 10 seconds restarts it, and the session is loaded
again.

`/load` opens a session in the folder it was saved in, even when the agent now works in another one; when that folder
is gone, the sidebar says so and the session stays in the list. A session leaves the list only when the agent says it
does not know it; any other error keeps it there for a later `/load`, says why, and starts a new session.

### Limits

- One message at a time. A second one while the agent works is refused (Claude would queue it); one sent while the
  agent starts is sent once it is ready.
- No images or files in a message: attach and image paste are off in this mode.
- A line from the agent longer than **Longest message from the agent** (4096 KiB) is dropped, with a line in the
  chat, and the session goes on (`scripts/caelestia4/acp-relay.py`). A load replays your own messages as such
  lines, so a message of yours longer than that limit less 1 KiB is not sent: the chat says how large it is and what
  the limit is. It is counted at its largest: in UTF-8 bytes as sent, or 6 bytes for each non-ASCII character, as an
  agent that writes JSON in ASCII only (Python's default) sends it back on a load.
- The agent works in `~/.local/state/quickshell/user/ai/acp/work/` unless its entry names a work folder, so a
  project's `.claude/` settings do not load by accident.
- With AI set to local models only (`policies.ai` 2), an agent not marked as running locally is refused. The policy
  is checked on every message, and changing it in Nexus stops an agent it no longer allows.
- With AI off (`policies.ai` 0) there is no Ask the agent button on notifications, the crash watch does not run, a
  hand-off is never kept, and Super+Ctrl+A, Super+Ctrl+Shift+A, Super+Ctrl+D and `qs ipc call assistant agent` do
  nothing (a dictation into the assistant is cancelled). The panic key still works.
- A chat holds up to 5000 messages and about 10 million characters (a tool's input or output is kept up to 100,000
  characters). Past that the agent's turn is stopped and the chat takes no more messages: `/new` starts another.

### Usage and limits

The status row above the chat shows how much the session uses, for example `4% · 5h 29% · 0.03 USD`; its tooltip has
one line each:

- **Context**: the tokens in the session's context window, of its size ("Context: %1 of %2 tokens").
- **5-hour and 7-day limits**: how much of your Claude plan's two usage windows is used, and when each resets (the
  time today, or the day and time). They come from a field only Claude's adapter sends, on the first usage update of a
  turn; another agent, or a login without those windows, sends none, and then the row shows the context only.
- **Cost so far**: what the adapter reports the session would cost at API prices since the agent started. It is an
  equivalent, not a bill: on a Claude plan you are not charged it.
- **Last turn**: tokens in, out and cached of the last turn (none after a cancelled turn).

The row turns to a warning colour at 75% of the context or of either window, and to the error colour at 90%. Nexus >
Panels > Assistant, section Agent: **Show usage limits** and **Show the cost** (both on). The numbers are the
agent's; `/usage` in `claude` run in a terminal shows the same windows. Nothing about usage is written to the log.

#### In the bar

**Show AI limits in the bar** (Nexus > Panels > Assistant, section AI limits; off by default) puts an icon with the
highest percent used of your Claude and Codex plans' limits in the bar. It takes the warning colour at 75% and the
error colour at 90%. Hover it for every limit, when each resets and a mark where even use would be by now. A preset's
end-4 bar has it too, beside the preset's own items.

- Who is asked: the shell runs the programs you installed, `claude -p /usage` (in safe mode, with no tools, in an
  empty folder) and `codex app-server` (its `account/rateLimits/read`). They use their own sign-in and contact
  Anthropic and OpenAI; no model is asked, so it uses no tokens. The shell opens neither program's files and reads no
  login. Each can be turned off by itself: **Ask Claude Code**, **Ask Codex**.
- How often: every 15 minutes (**Check every**, 5 to 120), first 30 seconds after the shell starts, and when you
  open the popout on numbers more than a minute old. After a failure it waits twice as long, up to 2 hours.
  **Check now**, in the popout and in Nexus, asks at once (twice a minute at most), and turning the setting off and on
  asks again within 30 seconds after a failure. Not while the screen is locked, nobody has touched the PC for 5
  minutes, or game mode is on. A chat with Claude in the Assistant tells its limits by itself, and then Claude isn't
  asked.
- What is kept: only the percents, the windows' lengths and reset times, and a model's name where a limit is for
  one model, in memory. No account, plan, email or cost, and nothing in the log.
- When there is no icon: with no number there is nothing to show; the section in Nexus says why (not installed, not
  signed in, no limits reported, as with an API key) and has **Check now** for when that is put right. With AI off or
  set to local models only, nothing is asked.

Both programs may change how they answer (Claude Code calls its own report experimental). An answer the shell doesn't
understand counts as no limits, never as a guessed number. `scripts/caelestia4/ai-limits.py claude` (or `codex`)
prints what the shell gets.

### Key binds

| Keys | Does |
|---|---|
| Super+Ctrl+A | Opens the assistant on the agent and puts the cursor in the input. It switches the chat to the agent for good, so Super+A then shows the agent too |
| Super+Ctrl+Shift+A | Continues the agent's session in a terminal ([Continue in a terminal](#continue-in-a-terminal)); when that is refused, opens the sidebar so you see why |
| Super+Ctrl+D | Starts or stops dictation ([Dictation](#dictation)); with dictation off it opens the sidebar and says where to turn it on |
| Super+Ctrl+E | Puts the text selected in any window in the input ([Selected text](#selected-text)). It sends nothing |
| Super+Shift+Esc | The panic key: stops the agent, its computer-use tools and running reviews ([The panic key](#the-panic-key)). Works on the lock screen and in every submap |

They are in the defaults (`~/.config/hypr/hyprland/keybinds.lua`), so the cheatsheet and Nexus > Hyprland > Keyboard
shortcuts list them. Change their keys there: Nexus writes `custom/nexus-keybinds.lua`. The shell never writes your
`custom/keybinds.lua`. The panic key is two binds on one key, one that tells the shell and one that runs
`agent-panic.py` by itself (so it works when the shell hangs); Nexus moves both together, and turning it off there
turns off both. A bind of your own on Super+Shift+Esc in `custom/keybinds.lua` takes the place of both
([install.md](install.md#your-own-shortcuts)).

The shell also answers `qs -c ii ipc call assistant agent` (the same as Super+Ctrl+A), `assistant panic` (the
panic key, with the script) and `assistant reviews` (opens the review request list; it answers no request and starts
nothing). Nothing else: any program of yours can make IPC calls, the agent's own commands too, so
there is no IPC call that starts the microphone, reads the selection or moves the session to a terminal. The binds'
Hyprland globals (`quickshell:assistantTerminal`, `quickshell:assistantDictate` and the others) are just as open: any
program of yours can dispatch them with `hyprctl dispatch global` or through Hyprland's socket. So the sidebar treats a
`hyprctl` command that dispatches as one that drives your mouse or keyboard ([Computer use](#computer-use)), and the
terminal key never confirms the hand-off of a marked session (below).

### Continue in a terminal

`/terminal` in the chat, **Continue in a terminal** in the menu under the agent's name, or Super+Ctrl+Shift+A hands
the session to `claude` in your terminal. The sidebar stops its agent first and waits until it has ended, then opens
the terminal in the agent's work folder with the agent's **Terminal command** (Nexus, Advanced, Agents; the default
is `claude --resume {session}`; `{session}` is the session's id, and nothing else is filled in), and says "Continued
in a terminal (session %1)". The next message in the sidebar starts a new session.

What moves is the conversation: Claude keeps it in its own files, and `claude --resume` reads them. What does not:

- the shell's settings tools (the sidebar passes them to its own agent only);
- the sidebar's rules: your deny rules from `command-rules.json`, the content-from-outside mark and the always
  buttons it turns off, the computer-use rules and refusals, the refusal of modes that never ask;
- the mode: the terminal uses your own permission mode and allow rules.

Two programs must not hold one session: both append to the same transcript, and it forks without a word
([claude-code#80427](https://github.com/anthropics/claude-code/issues/80427),
[#83719](https://github.com/anthropics/claude-code/issues/83719),
[#75761](https://github.com/anthropics/claude-code/issues/75761)). So before the terminal opens, and before a
`/load` of a session handed off earlier, the sidebar reads Claude's list of running sessions (`~/.claude/sessions/`,
not a documented file: only the session id and pid of each, from files named by a number) and refuses while a process
of yours still holds it: "This session is open in a terminal. Close it there first." When that list cannot be read,
`/load` asks once and a second `/load` within a minute goes ahead.

It is refused, with a line saying why, when the option **Continue a session in a terminal** is off, before the first
message (Claude has not stored the session yet), while the agent works ("Stop the agent first (Stop), then hand off"),
when the agent's entry has no terminal command, and after a plan answer that cleared the context: Claude then goes on
under another session id inside, so the sidebar's id would open the old conversation. A session marked as holding
content from outside asks first, since the terminal applies none of the sidebar's marks: a second `/terminal` (or
**Continue in a terminal** in the menu) within 60 seconds goes ahead. Super+Ctrl+Shift+A only asks you to run
`/terminal` in the chat, as a key's global can be dispatched by any program, the agent's own commands too.

### Hand-offs

Four ways to give the assistant text from outside, with either backend. Each puts the text in the input, fenced and
marked as from outside, with an empty line above it for your question. Nothing is sent until you send it; sending it
marks the session as holding content from outside (above), with what it was: "a notification", "a crash
log", "the clipboard" or "the text you selected". The mark comes with the next message you send after a hand-off,
whatever you changed in the text; emptying the input drops it.

- **A notification**: the button "Ask the agent about this" next to Copy, in the popup and in the sidebar's list.
  The app's name, the summary, the time and the body as the app sent it (tags removed, at most
  **Longest hand-off**). Notifications of the apps in **Apps the assistant leaves alone** (KeePassXC, Bitwarden,
  1Password, Proton Pass, KDE Connect) never get it, and nor do the shell's own crash notifications (they have their
  own). A body that looks like a sign-in code shows "This looks like a sign-in code. Sending it gives it to the agent's provider."
- **A crash**: with **Watch for crashes** on (the default), the shell checks every 10 minutes, and at its start for
  its own crash, and sends one notification, "The shell crashed" or "A service failed", with the action "Ask the
  agent". The report is made by `scripts/caelestia4/crash-report.py` and kept only by that notification's process (at
  most 5, each for 24 hours); the time of the last check is in `~/.local/state/quickshell/user/ai/crash-seen.json`.
  **Which crashes**: the shell (the default), the shell and its `caelestia4-*` services, or every app and service of
  yours (other apps' logs can hold personal data).
- **The clipboard**: `/clipboard` puts the clipboard's text in the input the same way. A plain paste stays your own
  typing and marks nothing. Text that looks like a password or a key gets a warning line in the chat.
- **Selected text**: Super+Ctrl+E, in any window ([below](#selected-text)).

What a crash report holds: for a shell crash, Quickshell's version, a few lines of its instance (the signal, the
process id, the run and shell ids, the config path), the first 60 lines of the stack trace and the last 40 log lines;
for a core dump, the program's name, the signal and the time, of your own user only; for a failed service, its name
and its last 50 journal lines. Keys, passwords, sign-in headers, mail and MAC addresses and your monitors' names are
replaced, and your home folder is written `~`. When the monitors cannot be read, the hand-off says so: "Monitor names
could not be read, so they may be in the log. Check before sending." It never holds Quickshell's system information
or environment sections, a core file, a program's command line, or another user's dump.

| Option (`ai.handoff`) | Default | |
|---|---|---|
| `notifications` | true | "Ask the agent" on notifications |
| `selection` | true | Super+Ctrl+E puts the selected text in the input |
| `blockApps` | KeePassXC, Bitwarden, 1Password, Proton Pass, KDE Connect | apps without the button, and whose windows' selected text is not read |
| `crashes` | true | watch for crashes |
| `crashScope` | `shell` | `shell`, `units` or `all` |
| `crashPollMin` | 10 | minutes between checks, 2 to 120 |
| `maxChars` | 6000 | the longest text put in the input |

#### Selected text

Select some text in any window and press Super+Ctrl+E: the assistant opens with it in the input, fenced like the other
hand-offs. The key sends nothing. Above the input are four actions, also on Alt+1 to Alt+4 there: **Translate**,
**Explain**, **Rewrite** and **Summarise**. One puts its instruction on the first line, where you can read it, and
sends both. You can also type a question of your own and press Enter. The answer has the usual Copy button; nothing is
typed or pasted into another window.

- An action only fills in its instruction, and leaves the sending to you, when the input also holds something you
  wrote, when a file is attached, or when the text looks like a password, a key or a sign-in code (a warning line in
  the chat says so). An ordinary sentence about passwords, tokens or codes has none in most cases.
- **Translate** goes to the Translator's target language, or the shell's language while that is Auto. Text that
  already is in that language goes to English.
- The selection is read once, when you press the key (`scripts/caelestia4/selection.sh`): nothing watches it, and it is
  in no file or log. Not read at all: in windows of **Apps the assistant leaves alone**, when the program marks it as a
  password, and with **Ask about selected text** or the AI off. At most **Longest hand-off** characters are used.
- It goes where the chat's messages go: with an online model or agent that is its provider.
- It is the "primary selection", the text the middle mouse button pastes. Each program decides whether what you select
  becomes that; terminals and most GTK, Qt and browser windows do. It stays when you go to another window, so it can be
  an older one: look at the input before you send. With **Middle-click paste** off (Nexus > Hyprland > Windows &
  effects) Hyprland drops the selection of Wayland windows and the key finds nothing: copy the text and type
  `/clipboard` then.

### Review: a second opinion, or a check of an answer

Off by default. Turn on **Review** in Nexus (Panels > Assistant; `ai.review.enabled`). A finished answer then has a
**Review** button beside Copy, Edit and Delete. It works the same for the built-in assistant and for an agent.

The button opens a preview under the answer. Nothing has left your machine at that point. The preview shows:

- where the text goes: the clipboard, and nowhere else;
- which review it is. **Second opinion** shares your question only; the answer is left out, so the other model
  answers on its own. **Check this answer** shares your question and the answer. To share only a part of the answer,
  select it in the preview;
- the brief itself, character for character, as plain text. If it holds characters that do not show (zero-width or
  control characters), a line under it says how many; they are copied as they are.

**Copy review brief** is a second click, inside the preview. It copies exactly the text shown, and the button then
reads **Copied**. You paste it into the model or tool you choose. The shell sends nothing, starts no agent and does
not read the clipboard, and it never says that a review took place.

Example: you ask the built-in assistant how to free disk space, and it answers with three commands. Click **Review**,
choose **Check this answer**, select the one command you doubt, click **Copy review brief**, and paste it into another
assistant. Its reply stays with you: nothing comes back into the chat by itself.

The button is only on an answer the shell can tie to your question with certainty. It is not shown for a reply that
was stopped, failed or cut short (a length limit, a filter), for a step that led to a tool, for a thought or a plan,
or for the replies of a session loaded again. If the chat changes while the preview is open (you edit or delete either
message, make the answer again, send a new message, clear or load a chat), the preview closes and nothing is copied;
open **Review** again. A brief too long to copy whole is refused, never cut.

### Sending a brief to a reviewer

With Review on, **Send to a reviewer…** opens a local preview. It uses the installed Ollama
`qwen3.5:2b` at `http://127.0.0.1:11434/api/chat`. You need a trusted local Ollama service
and the qualified GGUF manifest. A different model under the same name is refused. The shell
never downloads a model, reads an API key for this route or switches to a cloud service.
The full brief must fit in 6,000 UTF-8 bytes, including the instructions.

- **Two clicks, both yours.** Opening the section shows the model, address and lack of cloud charges.
  Only **Send this brief** starts a review. You can cancel first with **Do not send**.
- **Exactly what you read.** What is sent is the brief shown in the preview, character for character, as one
  message. No earlier chat, no memory or notes, no files, no tools. A second opinion carries nothing of the answer.
  A check carries the part you selected, or the whole answer.
- **A consent does not outlive a change.** If you choose the other review or another part, close the section, edit
  the chat, change the policy or press the panic key, the old
  Send does nothing and says so. Open the section again and read it again. If such a change comes while a review
  runs, the review is ended here, and the list says whether anything had been sent by then.
- **One at a time, apart from your chat.** One such review runs at a time. It uses a connection of its own: your
  chat, its draft, its model and a running turn are not touched, and you can keep chatting meanwhile.
- **The reply is in the review request list**, under the reviewer's name, as plain text marked "not checked". It is
  never added to your chat, never treated as a command or a request for approval, whatever it says, and it is not
  written to the log of posts: it is gone when the chat is cleared or the shell restarts.
- **Stop** in the list ends it here at once and keeps the part that came, marked cut short. Ollama may still
  be processing the request after the connection closes.
- **Nothing is sent twice by itself.** A lost connection, a timeout or a refusal is shown as one fixed sentence.
  **Ask again…** opens a new preview in the chat; you read it and send it yourself.
- **Local only** (`policies.ai` 2) allows this route. AI off or Review off blocks it.

The offline tests put a loopback server where the provider would be and a made-up key in a stub key store. They
check the bytes on the wire against the text the preview showed, each of the refusals above, a stalled reply and its
Stop, and that no key, question or reply is left in the runtime or state folders.

### Asking two reviewers about a draft

**Ask both is not available yet.** The two review routes each need a separate live check authorized by
the owner. There is no preference to bypass either check. The offline tests open both gates in a temporary
copy and replace the connections with two local servers.

Once both routes qualify, turn on Review and choose **Ask both** in the composer before sending your question.
Read the two destinations, models and account slots and the exact text they would receive. Only the text in
the brief is shared. Attachments and earlier messages stay out. Text that starts with `/` is refused. Enter
refreshes the preview. **Cancel** keeps the draft. Only **Send to both** confirms the pair.

- The candidates are Mistral Medium 3.5 on api.mistral.ai and Gemini 3.5 Flash-Lite through Google's
  [compatible chat endpoint](https://ai.google.dev/gemini-api/docs/openai). Each account may be billed separately.
- Both workers have to be ready before either gets a brief. Delivery can still differ once they connect.
  A provider can refuse or time out while the other replies. There is no fallback or automatic retry.
- Compare the attributed text in the request list. **Stop** disconnects one review. **Stop both** disconnects
  the remaining reviews. An incomplete reply stays incomplete. No third request ranks or combines the answers.


### Split review: two reviewers, a different check each

**Not available yet either**, for the same reason: it needs both routes, and neither is open. What it does once
they are:

Choose **Split review** in the composer instead of Ask both. Both reviewers get the text you typed, and each gets
one of two fixed checks:

- **errors**: say what is wrong, contradictory or unsupported in the text;
- **gaps**: say what is missing, unstated or untested in the text.

The preview shows each reviewer's destination, its check and its exact text; the two texts differ only in the
check. **Swap checks** gives each reviewer the other check and makes a new preview. **Send the two checks** confirms
both. Everything else is as in Ask both: Enter only refreshes the preview, a text that starts with `/` is refused,
Cancel keeps the draft, a Send from an earlier preview does nothing, and nothing goes to your chat.

The request list then says which checks were done:

- A check is **Checked** only when the reviewer it was given to finished with a complete reply.
- Otherwise it is **Unchecked**, with the reason: still running, stopped, the reply was cut short, no complete
  reply, or not known whether the request arrived. A reviewer that fails does not take the other's check with it.
- "Checked" means that reviewer replied in full. It does not mean the text is right. The list never adds the two up,
  never says they agree, and never gives an all-clear. Both replies are shown whole, one under the other, and may
  contradict each other; no further request summarizes or ranks them.
- After a shell restart the list shows what is known about the two reviews, and claims no check for either.

Only the typed text is sent. The checks are the two above and cannot be edited. Giving each reviewer its own
evidence (pasted text only that reviewer sees) is built and tested underneath, but the composer has no way to
pick evidence yet.

### The review request list

With **Review** on, the Assistant has a second page, **Review requests**. It lists the reviews that run, the requests
that wait for your answer (who asks, exactly what for, and the answers you can give), what reviewers posted, and
replies you pasted in yourself. The local review appears here under **ollama**.

- **Opening it.** Click **Team** at the top of the Assistant. It is there whenever Review is on and the AI is not off,
  also when nothing runs, and it only turns the page: nothing is sent and your draft stays. You can also click the
  review counts in the bar (they appear when a review runs or a request waits: one number for waiting requests, one
  for running reviews; **Show reviews in the bar** in Nexus > Panels > Assistant hides them), or run
  `qs ipc call assistant reviews`, which also works with the bar hidden. **Back to chat** returns.
- **Looking is not answering.** Showing a request, closing the drawer, detaching the Assistant or looking from another
  monitor answers nothing. Only a click on one of the request's own answer buttons does. A click that comes too late
  (the request was answered, expired or changed) is refused, and the page says so.
- **Stop one review.** Choose **Stop** beside its name. Its requests expire immediately in every view. The other
  review can finish. **Stopping** means the shell is checking that the worker and its children have exited.
  A normal stop allows up to ten seconds for cancellation. The [panic key](#the-panic-key) skips that grace
  period and stops both reviews, including any participant in the shared room. Earlier posts stay in this view.
- **Stop unconfirmed** means the shell could not verify that cleanup finished. New reviews stay blocked, even
  if you turn Review off and on. Once your user service manager is reachable again, use the panic key to retry.
  This also stops other Assistant work. The shell checks again at startup, even with Review off. After a reload,
  unfinished reviews appear as **Interrupted**. No request, approval or room post is restored. Once cleanup
  succeeds, you can start a fresh review. The shell never resends the old one.
- **Your chat is left alone.** Opening the Assistant on this page does not start the selected agent and does not take
  a staged hand-off or a dictated text into the input: those wait until you go to the chat. If the chat was already
  open, going to the list and back keeps your draft, a running reply and a dictation in progress as they were.
- **Pasting a reply back.** After **Copy review brief**, the page offers a box for the reply you got from the other
  tool. **Import a reply** keeps it beside the chat, labelled "Pasted by you. Not checked.". It is kept in memory on
  this PC until the chat changes, it is never sent anywhere, and it does not mark anything as reviewed. An import is
  refused if the brief is no longer the one you copied last or the chat changed since.
- **The log of posts.** What reviewers post is also written to a log, so it is still there after the shell
  restarts. The log is a private file on this PC, one per chat, under `~/.local/state/caelestia4/rooms/` (only you
  can read the folder). It holds the posts and who made them: not your question, not the brief, not your answers to
  requests, and nothing you pasted. Nothing in it is sent anywhere. **Delete this log** removes the file at once;
  a log with no new post for 7 days (**Keep room logs for** in Nexus > Panels > Assistant, 1 to 30 days) is removed
  the next time the shell starts or a new log is made. After a restart
  the newest log is shown under "From the stored log of an earlier session", as plain text: it cannot be answered or
  continued, and no review or request comes back from it. If the log cannot be written, the review goes on and the
  post is marked "not stored". With Review off nothing is logged and nothing stored is shown. The command behind it
  is `team-room.py` in the shell's `scripts/caelestia4/` folder (`list`, `read`, `delete --all`, `expire`), for
  looking at or clearing the logs without the shell.

### A room for separate native sessions

You choose who speaks. Use `team-room.py live` from the shell's `scripts/caelestia4/` directory to exchange
text manually with dedicated sessions you have opened for this room. Each session keeps its own context. The
command runs locally, starts no agent, makes no network requests and never watches terminals. It cannot verify
which session you paste into or stop work there. Keep ordinary chats and one-off Review sessions separate.

Run these commands from that directory. Replace the uppercase placeholders with values from earlier commands.
Every command returns one JSON object. The examples use synthetic text. For private text use stdin without
putting the message in your shell history.

```sh
python3 -I team-room.py live create
python3 -I team-room.py live join ROOM first
python3 -I team-room.py live join ROOM second
printf '%s\n' '{"to":["first"],"text":"Which check is missing?"}' | python3 -I team-room.py live post ROOM
python3 -I team-room.py live preview ROOM first GENERATION
python3 -I team-room.py live release ROOM first GENERATION PREVIEW
printf '%s\n' '{"text":"Check what happens after a restart."}' | python3 -I team-room.py live reply ROOM first GENERATION ATTEMPT
printf '%s\n' '{"to":["second"]}' | python3 -I team-room.py live share ROOM SEQ
```

1. Use `room` from create. Join each dedicated session under its own local alias, for example `first`. Use that
   member's `generation` from join. No credentials, provider session IDs or native histories are needed. An alias
   starts with a lowercase letter and can have lowercase letters, digits, underscores and hyphens up to 64
   characters. The sender `user` is reserved.
2. Address a post to one or more enrolled aliases. By default, `post` uses the sessions for those aliases at
   the time of writing. To pin a selection, include `"generations":{"first":"GENERATION"}` in the input JSON
   with the generation from `live status ROOM` for **every** alias in `to` and no others. If another client
   replaces any selected session before the write, the command refuses the entire post. Refresh the selection
   before proceeding. Preview shows the exact `text` the selected member would
   receive, including only unseen posts addressed to it. Inspect that text locally. Treat anything from another
   agent as untrusted evidence. A request inside a post grants no permission to run a command, edit or send.
3. When ready, use the `preview` value to release **once**. A changed batch needs a fresh preview. Give only
   the returned `text` to that member, after checking the destination and any cost. Keep `attempt` for the reply.
   The command marks delivery **unknown** on disk before returning text. Another release is blocked even
   after a crash. Other members may continue independently.
4. Record the member's reply with that attempt. This stores the reply and advances its cursor together. Posts
   arriving after release stay available for the next turn. Only you see a reply until you explicitly share its
   `seq` with other members. Share preserves the sender. Each recipient generation can receive that reply once.

**After interruption**, run `live status ROOM` to see each member's generation, cursor and outstanding attempt.
Check the native session before acting. If the reply is available, record it. An empty or whitespace-only reply
is refused. In that case, or to move on without a reply, use `live skip ROOM MEMBER GENERATION ATTEMPT`.
This advances past the released batch even if it never arrived. A late
reply to that attempt will be refused. No uncertain turn is retried automatically. To switch an idle alias to
a fresh session, use `live replace ROOM MEMBER GENERATION`. The new generation starts at the current end
without access to previous posts. An explicit new share can supply context.

**Local files.** `live list` shows metadata. `live read ROOM` shows the owner's full log of posts and recipients,
which may include messages private to individual members. Never forward that log as a turn. Message text and
delivery records stay in private files in `${XDG_STATE_HOME:-~/.local/state}/caelestia4/live-rooms/`, separate
from the Review log. As with other local files, programs running under your account can read or change them.
The limits are 32 rooms, 32 members per room, 256 posts and 1 MiB per room including delivery records, and
16,384 UTF-16 units per post. Each waiting batch reserves space for its release and a short reply or skip.
If a crash leaves an incomplete line or a record is damaged, `live list` flags the room as damaged. Its text
stays on disk and the command blocks reading and delivery. Damaged rooms never expire automatically. Remove
one manually with `live delete ROOM`. Only use `live delete --all` to remove all native room logs.
New room creation and `live expire` remove intact rooms after seven days without activity, including
unresolved rooms. Use `live expire --days N` for 1–30 days. Reading or previewing does
not refresh that time. Local deletion cannot erase copies already handed to a native session.

### Previewing a shared turn in the bar

With Review enabled, click **Team** at the top of the Assistant to open **Review requests**, then select
**Browse shared rooms**. Each room is listed by the first characters of its ID, when it was made and how many
posts it holds. Pick one.
The list shows up to ten recent posts from the owner's log, including private replies. Keep that view
private. Opening it starts no agent. Choose **Preview for** a member to see exactly the unseen entries
addressed to that session. **Close shared room** dismisses the preview on both screens.

**Reserve and copy this turn** records the pending delivery before copying the preview to the system
clipboard. Clipboard history or sync may retain it. No text goes directly to a provider. Paste only into the
intended dedicated session. Close the turn afterwards under "Writing to a room from the bar" below, or
run `live status ROOM` to get the attempt ID for `live reply` or `live skip`.
If copying is interrupted, check the status and the destination session first. A pending member cannot
receive another turn. Other members can continue. Close and reopen the room to refresh its posts.

### Writing to a room from the bar

The same view can make and fill a room without a terminal. Everything in this section changes the room's log on
this PC and nothing else: no turn is previewed, reserved, copied or sent by it.

- **New room** (after Browse shared rooms) makes an empty room and opens it.
- **Add this member** names one session that will take turns: lower-case letters, digits, `-` and `_`, starting
  with a letter; `user` is taken. A new member sees only posts saved for it from then on. The name `ollama` is
  the local model (next section); every other name is a session you paste turns into yourself.
- **Write a post**: type it, choose the **one** member it is for, then **Save the post for** that member. There
  is no "everyone": a post for two members is two posts. Enter makes a new line; only the button saves. Until a
  member is chosen the button is disabled. The post is saved exactly as typed. Empty text, a NUL character, half
  of a two-part character or more than 16,384 characters are refused before anything is saved, and the view says
  which.
- Saving does not hand the post to anyone. When you want the member to get it, use **Preview for** that member
  above, then copy or, for `ollama`, send. A member with an open turn can still be written to; the post waits.
- The choice of member is dropped each time the room is read again, and a Save button made for an earlier text
  or an earlier choice does nothing. If the session behind a name was replaced meanwhile, the room refuses the
  post and your text stays in the field.
- If the answer to a save is lost, the view says it is not known whether the post was saved and keeps your text.
  Nothing is saved again by itself: look at the room's posts first.
- **Close a member's open turn…** is for a turn that was copied or sent and has no reply in the room. Paste the
  reply and **Save as** that member's reply: it becomes that member's post, shown to nobody else, and the turn
  closes. Or **Skip this turn…**, then confirm: the posts in that turn count as seen by that member and are not
  offered to it again. Neither sends anything. A turn is never skipped by a timeout, only by these two clicks.
- **Delete this room…**, then **Delete this room and all its posts**, removes the log from this PC. It cannot
  take back a turn that was already pasted or sent.
- While a review or a local room turn is running, members cannot be added, turns cannot be closed and rooms
  cannot be made or deleted from here; a post can still be saved.

### Asking Ollama for a room reply

Use the alias `ollama` for the local model. Select **Preview for ollama** and read the full text, including
the warning and the attributed posts. **Send this turn to local Ollama** uses the installed `qwen3.5:2b`
and the trusted local service at `127.0.0.1:11434`. This action makes no clipboard copy. Other member
names have no direct route. AI off and Review off block the action. A cold model can exceed the review's
one-minute deadline. There is no automatic retry.

Each request contains only new posts addressed to this member, up to 6,000 UTF-8 bytes including formatting.
The member's cursor lives in the room. The service receives no earlier chat or hidden history. A changed
batch or a room deleted before reservation cannot be sent from an old preview. The command saves a complete answer
for the owner if the room still exists and has space. A write failure requires a status check. Sharing it with someone else is a separate action.

**Stop** ends the worker. A partial reply stays in the request list and is never added as a complete post.
After an interruption, check the member's status. A recorded reservation stays unknown until reconciled,
even if the worker stopped before sending. Closing the view alone does not cancel a request already sent.
Local log deletion cannot retract a request the model already received.

### Dictation

With **Dictation** on (Nexus > Panels > Assistant, off by default), the assistant's input has a microphone button and
Super+Ctrl+D starts and stops a recording. [Voxtype](https://github.com/peteonrails/voxtype) turns speech into text
on this machine; you install and start it yourself ([install.md](install.md#2-what-gets-installed)):

```
voxtype setup --download
systemctl --user enable --now voxtype
```

The shell asks Voxtype to write the text into a private file of its own (Voxtype's file output), reads it, deletes
it, and inserts the text at the cursor. Nothing is typed or pasted into any window, and nothing is sent: read it, then
send it. Esc while recording cancels, and so does closing the sidebar (**Cancel when the sidebar closes**). Voxtype
stops a recording by itself after its own limit (60 seconds by default) and the text still arrives; one the shell
started that is still open after **Longest recording** is cancelled. Dictated text counts as yours, not as content
from outside: Whisper can also pick up a video or a call playing in the room.

The button says why it is off when Voxtype is not installed, not running, or too old (it needs `record stop --wait`).
While a recording runs, the bar shows a red microphone in its privacy group (with dictation on, also for one
Voxtype started on its own key), and a sound-wave icon while it transcribes. The shell starts its recordings without
Voxtype's on-screen display; Voxtype's tray icon and its display for its own key are Voxtype's settings
(`voxtype config set osd.enabled false`, `tray.enabled false`). The shell never changes Voxtype's config and never runs
`voxtype setup`. **Hold to talk** records while Super+Ctrl+D is held instead.

A recording with no speech in it ends with "No speech heard" a few seconds after you stop it: Voxtype writes nothing
for it and goes back to idle, which the shell reads the way `voxtype record stop --wait` does. When Voxtype gives a
reason, the shell shows it after "Dictation failed" (for example "Microphone silent": a microphone that sent only
silence for the first 5 seconds). Stopping Voxtype during a recording ends it at once with the hint to start it again.
Voxtype keeps a recording's file output setting until a stop reads it, even across a restart of its daemon; when the
shell drops a recording of its own (Esc, the sidebar closed, Voxtype stopped), it removes that setting while it still
names the shell's file, so your next recording on Voxtype's own key is typed as usual. In the privacy popout,
Voxtype's microphone stream is named by PipeWire's ALSA layer, with the Voxtype build for your CPU in brackets. Voxtype records
through ALSA, so on PipeWire it needs `pipewire-alsa` installed.

| Option (`ai.dictation`) | Default | |
|---|---|---|
| `enabled` | false | the button and the key; off, no Voxtype command runs |
| `command` | `voxtype` | a program name or an absolute path |
| `timeoutSec` | 120 | a recording still open after this is cancelled |
| `maxChars` | 4000 | the longest text kept |
| `cancelOnClose` | true | closing the sidebar cancels a recording |
| `holdToTalk` | false | record while the key is held |

### Computer use

The shell ships no tool that drives your mouse or keyboard, and gives the agent none. Computer use here means an MCP
server you add to your agent yourself, such as [hypruse](https://github.com/IlyasKhallouki/hypruse) or
[computer-use-linux](https://github.com/agent-sh/computer-use-linux). They are examples, not recommendations; each has
safety switches of its own, per its README (hypruse: a read-only mode, confinement to some windows or workspaces,
no input on a locked screen; computer-use-linux: its shell and script tools are off unless you turn them on, and an
on-screen sign while it acts). Then, in Nexus > Panels > Assistant, section Computer use: list the server's name (as
in your agent's MCP settings) under **Computer-use servers**, and turn on **Allow computer-use tools**.

What the shell does, for Claude (an agent entry with **Claude Code: send its permission rules** on):

- Every session starts with bypass mode turned off at the agent and with ask rules for commands that drive input or
  the compositor: `Bash(ydotool *)`, `Bash(wtype *)`, `Bash(dotool *)`, `Bash(dotoolc *)`, `Bash(wlrctl *)`,
  `Bash(xdotool *)`, `Bash(hyprctl dispatch *)`, `Bash(hyprctl --batch *)`, `Bash(hyprctl eval *)`,
  `Bash(hyprctl repl *)`, `Bash(hyprctl keyword *)`, `Bash(hyprctl plugin *)`, `Bash(hyprctl -*)`, `Bash(qs *)` and
  `Bash(quickshell *)`. An ask rule asks even where one of your allow rules matches.
- With **Allow computer-use tools** on, every tool of a listed server is asked about too; off (the default), they are
  denied, and so they are after the panic key or a breach (below) until you click **Allow again**. Changing these
  options while a session runs restarts the agent at your next message, with a line saying so.
- A box for a computer-use tool, or for a command that runs one of the programs above (also behind `env`, `sudo -u`,
  `eval`, `sh -c`, a pipe into a shell, `if … then` and the like, or a `hyprctl` that dispatches whatever options come
  first), says "Drives your mouse or keyboard", shows the server and the whole input, and offers Yes once and No only:
  "always" is never allowed (it is shown, disabled). A command that only names one of those programs as a word
  (`grep ydotool notes.txt`) gets the same box, to be safe. A tool of another server whose name sounds like it
  (click, keyboard, screenshot…) gets "May drive your mouse or keyboard (by its name)", a warning only.
- It is refused at once, with "Refused: %1", while the screen is locked, and while the session holds content from
  outside: a web page, a notification, a crash log, the clipboard, selected text, another MCP server's tool or a loaded
  session. `/new` starts one it can be used in. Locked means the shell's lock screen or Hyprlock, whoever started it (the
  shell, hypridle or a key): while an agent with computer use on runs or such a box is open, the shell looks for a
  running `hyprlock` of yours once a second, so a box open when it locks is refused within a second (with no agent
  nothing is polled). Unlocking does not bring a refused box back. Only a process named `hyprlock` counts: another
  locker (swaylock, gtklock), or the screen Hyprland shows when a hyprlock that hypridle started has crashed, is
  not seen, so a box that comes then is held, not refused; nobody can click it until you unlock. The
  computer-use server's own output (what it read from your screen) marks the session as "your screen, read by
  computer-use tools" once a call has completed, which does not refuse it, or it could never be approved; after the
  first such call, its boxes say "The agent may have read your screen; check what it will do".
- **Allow again** after the panic key or a breach applies from the next new session (`/new`): the agent was stopped,
  and the stored chat it would load counts as a loaded session. Turning computer use on during a chat restarts the
  agent and loads that chat again with its own marks only, so computer use works there.
- While computer use is on, `/mode` refuses Auto (Claude's classifier might approve a call without asking), the plan
  answers that switch to it are off, and a session in Auto is moved to Manual.
- The chat shows "Agent has hands" once a listed tool was used, in a strip of its header card that names the panic key
  and has **Stop computer use** (the panic in one click), pulsing while one runs, and the bar a red hand icon
  whatever **Show when the agent is working** says.

The breach rule: a computer-use tool, or a command that runs an input program, that ran without asking you (it shows
as running or done with no question before, or after you answered No or the question was cancelled) stops the agent
at once, says "A tool that drives the mouse or keyboard ran without asking you (%1). The agent
was stopped.", sends a notification and denies those tools until you allow them again. It is a tripwire after the
fact, not a gate: when it trips, the action has already happened. It does not trip on the replay of a loaded session,
on a call the deny rule refused, on one that failed after your Stop, or on a command that only names an input
program as a word. A tool call a sub-agent makes may not reach the sidebar at all.

What these rules are not: a boundary. They are a speed bump. A prefix rule matches the command as written, so
`/usr/bin/ydotool`, `env ydotool`, `sh -c '…'`, a script, or Python writing to ydotoold's socket can get past it.
That is why Auto is refused while computer use is on: there such a spelling would run with no box at all (a live
test saw `sh -c 'ydotool type x'` run in Auto without a question). On a
machine whose managed Claude policy sets `allowManagedPermissionRulesOnly`, the session's rules are ignored, both ask
and deny, and only the breach rule and the panic key remain. A mod or hook of yours that approves calls can approve
these too. And ydotoold already runs as your user on this desktop when end-4's setup step turned it on
([install.md](install.md#only-when-you-run-them)): any program you run can type through it, with or without an agent.
What stands between the agent and your desktop is your answer to each box, for every command that is not read-only.

| Option (`ai.acp`) | Default | |
|---|---|---|
| `computerUse` | false | ask for each computer-use tool; off: denied |
| `handsServers` | none | `name`, `stop` (split on spaces, no shell), `match`: its program name (6 characters or more) |
| `panicStopsYdotool` | true | with computer use on, the panic key also stops `ydotool.service` |
| `barIndicator` | true | the agent-busy icon in the bar |
| `terminalHandoff` | true | `/terminal` and Super+Ctrl+Shift+A |

### The panic key

Super+Shift+Esc, also on the lock screen and in every submap. **Stop the agent and its computer-use tools now** in the
chat menu (a click on the agent's name) does the same, and so does **Stop computer use** in the header card's strip
while the agent has a computer-use tool. The shell answers open questions "cancelled", cancels the turn, stops the
agent, stops the built-in assistant's turn too, and denies computer-use tools until you click **Allow again**. At the
same time `scripts/caelestia4/agent-panic.py` runs on its own, so it works when the shell hangs:

- it cancels built-in approvals and delayed starts, even if you have never used an agent. Each built-in request
  or command runs under a dedicated timeout process that identifies the job before it starts. The helper stops
  these process trees independently of the shell. A new message can start a fresh turn;
- it revokes pending reviews and stops their temporary services in `caelestia4-review.slice`. Each simulated
  reviewer has its own pipes. The private records in `$XDG_RUNTIME_DIR/caelestia4-temp/team/` track ownership
  and cleanup without keeping prompts or replies. A review alone never triggers computer-use stop commands
  or stops ydotool. See [The review request list](#the-review-request-list) if a stop is unconfirmed.
- it freezes, then kills, the agent and every process under it, in whatever process group or session they are (it
  checks the process is the one the shell started, so a reused pid is left alone);
- for each computer-use server listed, it runs its stop command and ends your processes that are its `match`
  program: the program itself (`hypruse`, `/usr/bin/hypruse`), or the script an interpreter runs (`python3 -X utf8
  hypruse.py`, `python3 -m hypruse`, `uv run --with mcp hypruse`, `npx -y hypruse`, `node hypruse/dist/index.js`).
  A process that only has the name in an argument, such as an editor or `grep` on a file of that name or a `sh -c`
  script that names its path, is left alone. A server started through docker, flatpak or another launcher is not
  seen this way: give it a stop command;
- with computer use on and **The panic key stops ydotool** on, it stops `ydotool.service`;
- it sends one notification saying what was stopped. If review cleanup could not be verified, the title is
  "Stop unconfirmed".

With no built-in work, review cleanup, agent or listed server running, the script still invalidates old turns. Ydotool stays up,
no stop command runs and no notification comes. So a server that outlived its agent and is not seen as its `match`
program (a launcher, above) is not stopped by the key: stop it yourself. The notification is sent last, after every
kill, and it goes to the shell, which is the notification server: when the shell is stuck it is lost, and the chat
shows "Stopped by the panic key: %1" and the blocked tools once the shell runs again.

The chat then says "Stopped by the panic key: %1", and when ydotool was stopped it offers **Start ydotool again**
(clipboard history paste and the on-screen keyboard need it), until `ydotool.service` runs again however it was
started. Nothing starts it again by itself. A process that left the agent's tree and is no listed server's program is
not reached. The panic key sends no key events itself, so a key a
tool held down stays down: if one seems stuck, press it once. A second press within 3 seconds does nothing more in
the shell.

### What this does and doesn't protect

- **The agent runs its own tools with your rights.** The box sees only what the agent asks about. Claude runs
  commands it thinks read-only (such as `uname -r`) without asking, even in Manual mode, and in Auto or Accept edits
  it asks less. The sidebar adds no sandbox around it.
- **It loads your whole Claude setup.** Your `~/.claude` settings, `CLAUDE.md`, skills, plugins and connectors load
  as they do in a terminal: about 42k tokens before the first word.
- **What the shell adds:** no mode that never asks (and no button for an answer that switches to one, such as the
  plan mode's "Yes, and bypass permissions"; a turn the agent moves to one itself is stopped), your deny rules, a
  click for every answer, on the request it showed, always off after
  content from outside, one approval per settings change, a cap on what the agent can make the shell hold in
  memory, and the agent ended with everything it started when the shell stops or reloads. The agent's notifications
  name your account's email and organisation; the shell's log holds no text of the agent's, only method names and
  sizes.
- **For Claude, rules at the agent too.** Each session is started with bypass mode off and the ask (or deny) rules of
  [Computer use](#computer-use). They are Claude's own rules, a speed bump that another spelling of a command gets
  past, and a managed policy with `allowManagedPermissionRulesOnly` turns them off.
- **Text from outside stays marked.** A notification, a crash log, the clipboard or selected text is only ever put in
  the input, fenced. It goes out with your Enter, the Send button or an action you choose, never by itself, and marks
  the session then. The fence keeps the text from closing it;
  it does not stop the model from believing what the text says. A crash report has secrets and monitor names taken
  out, which is a pattern match: read it before you send it.
- **Computer use is asked, every time.** No tool that drives the mouse or keyboard is approved by the shell, a rule
  or a button: "always" is never allowed, a locked screen or a marked session refuses it, and Auto mode is off while
  it is on. The breach rule only notices a tool that ran without asking after it ran. The panic key stops the agent,
  the servers you listed and ydotool, but not a program that left the agent's process tree, and it presses no key.
- **A terminal hand-off leaves the sidebar's rules behind.** The session goes on under your own permission settings,
  without the shell's settings tools, its marks or its computer-use rules ([Continue in a
  terminal](#continue-in-a-terminal)).
- **Dictation types nothing.** The text comes through Voxtype's file output into the input; nothing is typed into a
  window and nothing is sent. The microphone is Voxtype's: the shell only starts and stops its recordings.

### For contributors

- The protocol, the session's state, permission requests, modes and the session index are pure JavaScript in
  `dots/.config/quickshell/ii/services/acp/acp.js`; what runs and what is shown in `present.js`; the process, files
  and messages in `AcpClient.qml`. Node tests: `tools/tests/acp` and `tools/tests/acp-client`; the relay, the
  settings server and the installer: `tools/tests/acp-relay`, `tools/tests/shell-mcp`, `tools/tests/acp-install`.
- `tools/tests/acp-stub/stub-agent.py` is a scripted ACP agent that speaks as the Claude adapter 0.114.0 did on the
  wire; its prompt words pick what it does (see its header). CI never runs a real agent.
- `tools/tests/acp-loop/run.sh` runs `AcpClient.qml` itself in Quickshell, offscreen, with a made-up home, against
  the stub under the real relay and the real settings server: the start and its mode, replies, thoughts, permission
  answers, Stop, unknown requests, huge lines, a bypass mode set by the agent, settings changes with and without
  approval, content from outside and its line, load, resume, a reload, and the permission box built and read back. A
  second run (`guards.qml`) checks the plan mode's bypass options, a turn moved to bypass by the agent, an approval
  and a Stop at once, a policy change while the agent runs, the chat's cap, a start mode that does not take, and a
  mode option with no category. A third (`stops.qml`), in a copy whose idle stop `run.sh` cuts to 3 seconds, checks
  the idle stop against a stub that sends notifications on its own, no stop during a long turn or an open question,
  signing out at a prompt, and a message too long for the line cap. Phase 3 added `options.qml` (the session's
  rules, the usage meter, taint from outside), `terminal.qml` (the hand-off, with a stub `uwsm-app`), `hands.qml`
  (computer use, the breach, the panic with the real `agent-panic.py` and stub `systemctl` and `notify-send`) and
  `chat.qml` (the sidebar itself: hand-offs, the usage row, the chips, the microphone). `tools/ci-qml.sh` and CI's QML
  job run it (`QMLRUN`).
- Phase 3's other tests: `tools/tests/handoff` (the fences and warnings), `crash-report` and `nexus-redaction` (the
  report and its shared redaction vectors), `agent-panic` (the script against the real `timeout`, relay and
  `setsid` process shape), `assistant-options` (the options and Nexus rows), `agent-binds` (the
  binds through `nexus-keybinds.py`), and in Quickshell `dictation-loop` (with a stub `voxtype`, never the real one),
  `notif-ask`, `crash-watch`, `selection-ask` (with a stub `wl-paste`) and `agent-binds-loop` (the `assistant` IPC
  target). `tools/tests/assistant-docs`
  checks that what this page says about them (binds, IPC, defaults, quoted lines, the ask rules, the report's limits)
  is what the code does.
- `tools/tests/ai-limits` (the script against stand-ins for `claude` and `codex`, and the rules) and
  `tools/tests/ai-limits-ui` (the bar's icon and popout, in Quickshell) test the limits in the bar.
- `tools/tests/ai-safety` pins the box (plain text, read-only, never the reply's text), that `bypassPermissions` is
  named nowhere in the client or the chat, and that `initialize` offers no client capability.
- A change to the client or the adapter's version is checked by hand against the real adapter too, in a nested test
  shell or a VM, never by driving your own session from a script: install, first start and its mode, a reply, a
  write command (No, then Yes), a read-only command, Stop, `/model`, `/option`, `/mode`, the settings tools, content
  from outside, a reload, signed out, the agent killed, a huge line, the idle stop, and no email in the logs.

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
- The shell's built-in assistant (the sidebar chat) is told where this skill is, and can read it with a command
  you approve ([The built-in assistant](#the-built-in-assistant)). It has its own tools, behind an approval box
  unless a rule of yours allows a read-only command, and its own list of keys it may not set, which the settings
  command shares. That list holds the lock screen, idle, suspend on low battery and volume protection keys too: the
  assistant refuses them before any approval box, and says to change them in Nexus.

## For contributors

- The skill's source is `dots/.config/quickshell/ii/agents/skills/caelestia4/`. Keep it to facts that hold on any
  machine: no monitor name, model or mode (`tools/lint-monitors.sh`), no home path, no user name. Something that
  differs per machine belongs in `machine-map.py`'s output.
- Tests: `tools/tests/agent-skill` (the skill's format, links, and that the commands it names exist),
  `tools/tests/settings-cli`, `tools/tests/machine-map`, `tools/tests/agent-setup`. All run in `tools/ci-lint.sh`
  with a made-up home folder.
- The built-in assistant's decisions are plain JavaScript files in `dots/.config/quickshell/ii/services/ai/`
  (`safety.js`: the badge, the rules, the output limit, the sandbox's command line; `tools.js`; `turn.js`: the
  limits and content from outside; `openaiTools.js`; `ollama.js`), so node can test them:
  `tools/tests/ai-safety`, `tools/tests/ai-tools`, `tools/tests/ai-turn`. `ai-safety` also cuts the functions that
  use them out of `Ai.qml` and runs them. A new reason for a badge needs its text in `AiApprovalBox.qml` (the test
  compares the two lists).
- `tools/tests/ai-loop/run.sh` runs `Ai.qml` itself in Quickshell, with no desktop: offscreen, a made-up home, a
  stand-in model server on `127.0.0.1` (OpenAI format, and the legacy Gemini format under `/gemini`). It goes
  through a whole tool loop (request, tool call, approval, command, result, reply), Stop (also of children in a
  session of their own), the time limit, the byte cap on a command that prints without end (with the shell's memory
  measured) and a cut mark a command wrote itself, the step limit, the rules file written after the start, what
  taints a chat (search mode, citations, Perplexity's `search_results`, an attached file) and what doesn't (a
  command stopped by clearing the chat), notes, loaded chats, a local model's small context, the sandbox for real
  (with live sockets in a dot folder and in a visible one), and builds the approval box. It needs this fork's Quickshell, so `ci-lint.sh` only lists it (`manual: ai-loop`): run
  it by hand after a change to `Ai.qml`, a strategy or the approval box.
