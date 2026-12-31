# Shell settings

Use this for every option of the shell. One command reads and writes them. It works without the clone.

```bash
S=~/.config/quickshell/ii/scripts/caelestia4/settings.py
```

`$S --help` and `$S SUBCOMMAND --help` say everything below in full.

## The stores

Each option has an id. The part before the colon is the store.

| Prefix | File | Notes |
|---|---|---|
| `c:` | `~/.config/caelestia/shell.json` | Sparse: only changed options are in the file. A missing key means the default |
| `e4:` | `~/.config/illogical-impulse/config.json` | A full dump. The shell rewrites the whole file after its own changes |
| `h:` | Hyprland options Nexus manages | Listed and described, read-only here |
| `x:` | Values a Nexus page computes | Listed and described, read-only here |

`h:` and `x:` options are changed in Nexus. Per-screen files (`~/.config/caelestia/monitors/`) are never touched by
the command.

Both files are watched by the running shell. A change applies without a restart unless `set` says otherwise.

## Commands

```bash
$S list [--json] [--changed] [TEXT]
$S describe ID [--json]
$S get ID [--json]
$S set ID VALUE [--dry-run]
$S reset ID [--dry-run]
```

- `list` prints every option: id, type, current value, title and the Nexus page route. `TEXT` filters on the id,
  title, description and keywords, ignoring case. `--changed` keeps only values that differ from the default.
- `describe` prints everything known about one option: title, description, type, unit, min, max, step, the allowed
  values of an enum, when a change applies, what it requires, the default when known, the page route, the current
  value, and a "can set" line: yes, or no and why. A "shown by" line names the Nexus row that edits the option.
- `get` prints the current value in JSON form. `h:` and `x:` ids are refused: they are not read here.
- `set` checks the value (type, allowed values, range, pattern), then writes it. It prints old -> new and when the
  change applies: "applies now", "applies at the next lock", "applies after app restart", "applies after logging in
  again" or "applies after a rebuild". Nothing is written when the value is already there.
- `reset` goes back to the default. For `c:` it removes the key from the file. For `e4:` it writes the default.
- `--dry-run` checks and prints, and writes nothing.

Exit codes: 0 done, 1 refused or failed, 2 wrong usage. A refusal is one line on standard error that says why.

Types that can be set: bool, int, real, string, enum, duration. Lists, maps, paths, fonts, colours and icons are
read-only here.

Values: a bool is `true` or `false` (`on`/`off`, `yes`/`no`, `1`/`0` also work). An int is a whole number. A real
is a finite number. A duration is a number in the option's unit. A string is the text as it is, with no control
characters. An enum is one of the values `describe` lists. `min` and `max` are checked; `step` is not. A value that
starts with a dash goes after `--`, and `--dry-run` before it: `$S set ID --dry-run -- -5`.

## How to change an option

1. Find it.

   ```bash
   $S list clock
   ```

2. Read it. Check the type, the range and when it applies.

   ```bash
   $S describe c:bar.persistent
   ```

3. Try it, then do it.

   ```bash
   $S set c:bar.persistent false --dry-run
   $S set c:bar.persistent false
   ```

4. Undo it when asked.

   ```bash
   $S reset c:bar.persistent
   ```

The ids above are examples. Use the ids `list` prints on this machine.

To show the user where an option is in Nexus, open the page route that `list` and `describe` print:

```bash
qs -c ii ipc call nexus openAt ROUTE
```

## Settings kept in both files

Five options exist in both stores. The shell copies the Caelestia one into the end-4 one, one way. Setting the end-4
key alone is put back, so the command refuses it and names the `c:` id to use. It refuses `get` and `describe` on
the end-4 key in the same way.

| The option (`c:`) | Not this (`e4:`) |
|---|---|
| `c:appearance.transparency.enabled` | `e4:appearance.transparency.enable` |
| `c:appearance.font.mono.family` (a font: in Nexus only) | `e4:appearance.fonts.monospace` |
| `c:services.weatherLocation` | `e4:bar.weather.city` |
| `c:services.weatherUnits` | `e4:bar.weather.useUSCS` |
| `c:services.clockFormat` | `e4:time.format` |

Use `describe` on the `c:` id before `set`: it says whether this command can set it.

## What is refused, and why

Every refusal is exit 1 and one line. `get`, `describe` and `list` still show an option that `set` refuses.

`set` and `reset` refuse these, and the line ends with "Change it in Nexus (Super+I), page ROUTE.":

- Protected options. These hold a value the shell runs, sends to the network, reads or writes as a file, or that
  is a safeguard. A wrong value there can run a command, leak data or leave the machine unlocked, so the user sets
  them in Nexus. The line says "it is protected (it holds a command, a path, an address or a security setting)".
  - `e4:` keys at or under: `apps`, `ai`, `policies`, `search`, `networking`, `overlay.floatingImage`, `lock`,
    `caelestia.idle`, `caelestia.games`, `caelestia.session`, `battery.automaticSuspend`, `battery.suspend`,
    `audio.protection`, `profile`, `language.translator`, `caelestia.randomWallpaper`, `caelestia.backgroundMute`,
    `background.wallpaperPath`, `background.thumbnailPath`, `background.lockWall`.
  - So the lock screen (`e4:lock.*`), the idle timers and lock before sleep (`e4:caelestia.idle.*`), staying awake
    during fullscreen games, one heavy app at a time on the graphics card and its fans (`e4:caelestia.games.*`),
    holding to confirm a power-off (`e4:caelestia.session.*`),
    suspend on low battery (`e4:battery.automaticSuspend`, `e4:battery.suspend`) and volume protection
    (`e4:audio.protection.*`) are refused. They are the user's to change in Nexus. Do not offer to change them
    another way.
  - `c:` keys at or under: `session.commands`, `general.apps`, `launcher.actions`,
    `launcher.enableDangerousActions`, `paths`, `utilities.vpn`, `lock`, `general.idle`.
  - In both stores, any key whose last part ends in path, dir, folder, url, uri, imageSource, command, cmd, exec,
    script, program, endpoint or userAgent.
- A read-only type: a list, map, path, font, colour or icon. The line says "its type (font) can only be edited in
  Nexus".
- An option that another Nexus row edits (`describe` has a "shown by" line), for example `c:services.maxVolume`.
  That row applies limits this command does not know.
- An `h:` or `x:` id.
- An enum with no list of values, and `reset` of an `e4:` option whose default is not known.

These are refused with what to do instead, and no page:

- A mirrored `e4:` key (table above): "is not a setting of its own: the shell copies it from c:..., so use that id".
- An id Nexus does not offer, such as `c:lock.*` and `c:general.idle.*` (this desktop does not use them): "is not
  offered as a setting", with the reason.
- An unknown id: "unknown id", with close matches or "Search with: settings.py list TEXT".
- A value that fails a check: the wrong type, a whole number too large to be stored exactly, a real that is not
  finite, below the minimum or above the maximum, not one of the allowed values, a string with control characters
  or one that does not match the option's pattern. The line says what is allowed.
- `set` on an `e4:` option when `config.json` does not exist yet. The shell creates it at its first start.
- A settings file that is not valid JSON: "is not valid JSON (...): fix the file first". The file is left as it is.
  Show the user the line. Do not repair the file yourself.

A refusal is final for you. Do not edit the JSON file to get around it. Tell the user what the line says, and which
page to open when it names one.

Values that look like secrets (a key ending in token, secret, password or apikey) print as "(hidden)".

## What not to do

- Do not edit `shell.json` or `config.json` with an editor, `jq` or `sed`. The shell rewrites `config.json` from
  memory and a hand edit can be lost; a wrong key in `shell.json` is set aside and reported as a config problem.
- Do not replace either file (write to a temporary file and rename). The command writes in place on purpose.
- Do not touch `~/.config/caelestia/shell-tokens.json`, `~/.config/caelestia/cli.json` or the per-screen files.
