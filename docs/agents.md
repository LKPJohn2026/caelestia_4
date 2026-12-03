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
printed is not sent anywhere, and a command still running when you clear the chat or load another leaves nothing in
the new one.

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

- `/backend acp` and `/backend builtin` in the chat, or a click on the backend chip under the input.
- Nexus > Panels > Assistant: **Chat with** (Built-in or Agent (ACP)) and **Agent**. Under Advanced: the list of
  **Agents** (name, command, work folder, mode to start in, whether it runs locally, how to sign in and install),
  **Let the agent read and change shell settings**, and **Longest message from the agent (KiB)**.

The agent starts when the chat opens in this mode or at your first message, and stops after 20 minutes with
nothing to do, with a line in the chat; its session is loaded again at the next message. Nothing to do means nothing
from you: the time counts from your last message, command or answer, or from the end of the agent's last turn, and
what the agent sends on its own meanwhile (its account, its command list) does not keep it running. It is never
stopped during a turn or while a question of its waits for you. The bar above the chat shows the agent, the
session's title as the agent named it (shortened when long), and how much of its context the session uses.
In this mode the chat has `/agent`, `/mode`, `/model`, `/option` (the agent's other choices, such as
`/option effort low`), `/new`, `/load`, `/stop` and `/clear`. The agent's own slash commands are offered after `//`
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
the session has read content from outside (below).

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
tool, or a session loaded again (what was said before is back in the model's context). A line in the chat says so
the first time, once for each reason (after a load or reload too), the box then says so with the reasons, and the
always buttons are off. The mark stays for the session.

### Sessions and reload

Claude stores its sessions itself, under `~/.claude/projects/`. The sidebar keeps an index of them in
`~/.local/state/quickshell/user/ai/acp/sessions.json` (private to you, the last 50): `/load` picks one, `/new` or
`/clear` starts another. After a shell reload or a restart of the agent the current session is loaded again, its
history shown again, and marked as content from outside. An agent that can only resume shows a line that earlier
messages are not shown. A Stop the agent does not answer within 10 seconds restarts it, and the session is loaded
again.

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
- A chat holds up to 5000 messages and about 10 million characters (a tool's input or output is kept up to 100,000
  characters). Past that the agent's turn is stopped and the chat takes no more messages: `/new` starts another.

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
  signing out at a prompt, and a message too long for the line cap. `tools/ci-qml.sh` and CI's QML job run it
  (`QMLRUN`).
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
