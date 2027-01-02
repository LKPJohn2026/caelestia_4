#!/usr/bin/env python3
"""caelestia4: checks that tools/greetd-gen.py (the files tools/greetd-setup.sh installs as root) escapes what it
puts in regreet.toml, so nothing from a wallpaper's name, the locale or a translation becomes TOML of its own (an
[env] table: ReGreet hands it to every session it logs in).

It also runs tools/greetd-setup.sh whole, on a made-up /etc: what it replaces there (the greeter's Hyprland config,
ReGreet's settings and style, the background, and our own config.toml and PAM file when they were edited) is kept in a copy
beside it, one for each change, and when a copy can't be made nothing is replaced.

  python3 -I tools/tests/greetd-gen/run.py

A copy of dots-extra/greetd and a translations folder in a temporary directory, a fake HOME, stub hyprctl and
localectl, and for greetd-setup.sh a stub sudo that only reaches the made-up /etc. Never runs the real sudo, installs nothing, touches nothing outside that directory.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

REPO = Path(__file__).resolve().parents[3]
GEN = REPO / "tools/greetd-gen.py"
failures = []


def check(ok, what):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what)


def run(root, wall, env_extra, ui="xx_XX", catalogue=None, aq="", hyprctl='{"str": "us"}', localectl="", scheme=None,
        monitors=None):
    """greetd-gen.py on a fresh fake HOME; returns (exit code, output, regreet.toml parsed or None, OUT)"""
    case = Path(tempfile.mkdtemp(dir=root))
    home, out, stubs = case / "home", case / "out", case / "stubs"
    for d in (home / ".config/illogical-impulse", out, stubs):
        d.mkdir(parents=True)
    (stubs / "hyprctl.out").write_text(hyprctl + "\n")
    (stubs / "localectl.out").write_text(localectl + "\n")
    (stubs / "hyprctl").write_text(f"#!/bin/sh\ncat '{stubs}/hyprctl.out'\n")
    (stubs / "localectl").write_text(f"#!/bin/sh\ncat '{stubs}/localectl.out'\n")
    if scheme is not None:
        (home / ".local/state/caelestia").mkdir(parents=True)
        (home / ".local/state/caelestia/scheme.json").write_text(json.dumps(scheme))
    if monitors is not None:
        (home / ".config/hypr").mkdir(parents=True)
        (home / ".config/hypr/monitors.lua").write_text(monitors)
    for s in ("hyprctl", "localectl"):
        (stubs / s).chmod(0o755)
    (home / ".config/illogical-impulse/config.json").write_text(
        json.dumps({"background": {"wallpaperPath": wall}, "language": {"ui": ui}}))
    src = root / "tree/dots-extra/greetd"
    if catalogue is not None:
        (root / "tree/dots/.config/quickshell/ii/translations/xx_XX.json").write_text(json.dumps(catalogue))
    env = {"PATH": f"{stubs}:/usr/bin:/bin", "HOME": str(home), "LANG": "en_US.UTF-8", **env_extra}
    p = subprocess.run([sys.executable, "-I", str(GEN), str(src), str(out), str(home / ".config"),
                        str(home / ".local/state"), aq], env=env, capture_output=True, text=True)
    toml = out / "regreet.toml"
    try:
        parsed = tomllib.loads(toml.read_text()) if toml.exists() else None
    except tomllib.TOMLDecodeError:
        parsed = None
    return p.returncode, p.stdout + p.stderr, parsed, out


def test_setup(root):
    """tools/greetd-setup.sh on a made-up /etc, which only the stub sudo can write in"""
    case = root / "setup"
    etc, clone, home, stubs = case / "etc", case / "clone", case / "home", case / "stubs"
    for d in (etc / "greetd", etc / "pam.d", case / "security", home / ".config/illogical-impulse", stubs,
              clone / "tools", clone / "dots/.config/quickshell/ii/scripts/caelestia4", case / "run"):
        d.mkdir(parents=True)
    shutil.copytree(REPO / "dots-extra/greetd", clone / "dots-extra/greetd")
    for f in ("greetd-gen.py", "lib-require-dot-config.sh"):
        shutil.copy(REPO / "tools" / f, clone / "tools" / f)
    shutil.copy(REPO / "dots/.config/quickshell/ii/scripts/caelestia4/monitors-save.py",
                clone / "dots/.config/quickshell/ii/scripts/caelestia4/")
    # Its own places become the made-up ones. The path it looks for inside config.toml (in single quotes) stays: the
    # files it makes name the real place
    script = (REPO / "tools/greetd-setup.sh").read_text()
    script = re.sub(r"(?<!')/etc/(?=greetd|pam\.d)", f"{etc}/", script).replace("/usr/lib/security", f"{case}/security")
    (clone / "tools/greetd-setup.sh").write_text(script)
    stub = {
        # Opens the made-up /etc for one command, and refuses a path of the real system
        "sudo": f"""#!/bin/bash
echo "$*" >>'{case}/sudo.log'
for a in "$@"; do case $a in /etc/* | /usr/* | /var/lib/* | /root/*) echo "stub sudo: $a is not the made-up place" >&2; exit 97 ;; esac; done
[[ -z ${{STUB_NO_COPY:-}} || $1 != cp ]] || {{ echo "cp: no space left on device" >&2; exit 1; }}
# "closed": /etc/greetd is one that root alone can look into
[[ ! -e '{case}/closed' ]] || chmod 755 '{etc}/greetd'
find '{etc}' -type d -exec chmod u+w {{}} +
"$@"; rc=$?
find '{etc}' -type d -exec chmod a-w {{}} +
[[ ! -e '{case}/closed' ]] || chmod 000 '{etc}/greetd'
exit $rc
""",
        "hyprctl": "#!/bin/sh\necho '{\"str\": \"us\"}'\n",
        # A later time at each call, so two runs in one second can't be taken for one
        "date": f"""#!/bin/bash
echo >>'{case}/dates'
[[ $* == *%H%M%S* ]] || exec /usr/bin/date "$@"
printf '20270101-%06d\n' "$(wc -l <'{case}/dates')"
""",
    }
    for name in ("greetd", "regreet", "Hyprland", "localectl"):
        stub[name] = "#!/bin/sh\nexit 0\n"
    for name, text in stub.items():
        (stubs / name).write_text(text)
    (clone / "tools/fonts-install.sh").write_text("#!/bin/sh\nexit 0\n")
    for f in (*stubs.iterdir(), *(clone / "tools").glob("*.sh")):
        f.chmod(0o755)
    (case / "security/pam_securetty.so").write_text("")
    (etc / "pam.d/system-local-login").write_text("")
    (etc / "pam.d/greetd").write_text("# greetd's own\n")
    wall = case / "wall.png"
    wall.write_bytes(b"\x89PNG\r\n\x1a\nfirst")
    (home / ".config/illogical-impulse/config.json").write_text(json.dumps({"background": {"wallpaperPath": str(wall)}}))
    live = [etc / "greetd" / n for n in ("hyprland.lua", "regreet.toml", "regreet.css", "background.png", "config.toml")]
    live.append(etc / "pam.d/greetd")

    def setup(**extra):
        env = {"PATH": f"{stubs}:/usr/bin:/bin", "HOME": str(home), "LANG": "en_US.UTF-8", "TMPDIR": str(case / "run"),
               "XDG_RUNTIME_DIR": str(case / "run"), **extra}
        return subprocess.run(["bash", str(clone / "tools/greetd-setup.sh")], env=env, capture_output=True, text=True,
                              stdin=subprocess.DEVNULL)

    def write(path, data):
        """As root with an editor"""
        for d in (etc / "greetd", etc / "pam.d"):
            d.chmod(0o755)
        path.unlink(missing_ok=True)
        path.write_bytes(data)
        for d in (etc / "greetd", etc / "pam.d"):
            d.chmod(0o555)

    def kept(data):
        """The files in the made-up /etc, other than the live ones, that hold this"""
        return [f for f in etc.rglob("*") if f.is_file() and f not in live and f.read_bytes() == data]

    def files():
        return sorted(str(f) for f in etc.rglob("*") if f.is_file())

    # A greeter set up by something else, with files of these names
    theirs = {f: f"# someone's own {f.name}\n".encode() for f in live[:5]}
    for f, data in theirs.items():
        write(f, data)
    r = setup()
    check(r.returncode == 0 and "/etc/greetd/hyprland.lua" in live[4].read_text() and live[3].read_bytes() == wall.read_bytes(),
          f"it runs and installs its files ({(r.stdout + r.stderr).strip()[-300:] if r.returncode else 'exit 0'})")
    for f, data in theirs.items():
        check(kept(data), f"{f.name} of another setup is kept")
    check(kept(b"# greetd's own\n"), "greetd's own PAM file is kept")

    # Our own files edited by hand afterwards
    edited = {f: f.read_bytes() + b"# a line added by hand\n" for f in live}
    for f, data in edited.items():
        write(f, data)
    r = setup(STUB_NO_COPY="1")
    check(r.returncode != 0 and all(f.read_bytes() == data for f, data in edited.items()),
          f"no copy can be made: it stops (exit {r.returncode}) and every file is as it was")
    for f, data in edited.items():
        write(f, data)
    r = setup()
    check(r.returncode == 0 and all(b"by hand" not in f.read_bytes() for f in live), "a second run puts ours in place again")
    for f, data in edited.items():
        check(kept(data), f"{f.parent.name}/{f.name} edited by hand is kept")
    check(all(kept(data) for data in theirs.values()), "and the copies of the first run are still there")

    before = files()
    r = setup()
    check(r.returncode == 0 and files() == before, "a run that changes nothing makes no further copy")

    write(live[0], b"-- edited once more\n")
    r = setup()
    check(r.returncode == 0 and kept(b"-- edited once more\n") and kept(edited[live[0]]),
          "a later edit has a copy of its own, beside the earlier one")

    # /etc/greetd that only root can look into (mode 700 or 750): what is in it is kept all the same
    for d in (etc, etc / "greetd", *(p for p in (etc / "greetd").rglob("*") if p.is_dir())):
        d.chmod(0o755)
    shutil.rmtree(etc / "greetd")
    (etc / "greetd").mkdir()
    etc.chmod(0o555)
    for f, data in theirs.items():
        write(f, data)
    (case / "closed").write_text("")
    (etc / "greetd").chmod(0o000)
    r = setup()
    (case / "closed").unlink()
    (etc / "greetd").chmod(0o555)
    check(r.returncode == 0 and "/etc/greetd/hyprland.lua" in live[4].read_text(),
          f"a closed /etc/greetd: it runs and installs its files ({(r.stdout + r.stderr).strip()[-300:] if r.returncode else 'exit 0'})")
    for f, data in theirs.items():
        check(kept(data), f"a closed /etc/greetd: {f.name} of another setup is kept")
    for d in (etc, *(p for p in etc.rglob("*") if p.is_dir())):
        d.chmod(0o755)


root = Path(tempfile.mkdtemp(prefix="c4greetdtest."))
try:
    shutil.copytree(REPO / "dots-extra/greetd", root / "tree/dots-extra/greetd")
    (root / "tree/dots/.config/quickshell/ii/translations").mkdir(parents=True)
    shutil.copy(REPO / "dots/.config/quickshell/ii/translations/vi_VN.json",
                root / "tree/dots/.config/quickshell/ii/translations/vi_VN.json")
    template = set(tomllib.loads((REPO / "dots-extra/greetd/regreet.toml.in").read_text()
                                 .replace("= @DARK@", "= true")))
    walls = root / "walls"
    walls.mkdir()

    print("== a normal run")
    good = walls / "nice.JPG"
    good.write_bytes(b"\xff\xd8\xff")
    code, log, t, out = run(root, str(good), {"LC_TIME": "vi_VN.UTF-8"}, ui="vi_VN")
    check(code == 0 and t is not None, f"it runs and writes regreet.toml ({log.strip()[-200:]})")
    if t:
        check(set(t) == template, "the template's tables, no others")
        check(t["background"]["path"] == "/etc/greetd/background.jpg", "the background is the wallpaper's copy")
        check((out / "background.jpg").exists(), "the wallpaper is copied")
        check(t["appearance"]["greeting_msg"] == "Chào mừng trở lại!", "the greeting is the Vietnamese one")
        check(t["widget"]["clock"]["locale"] == "vi_VN", "the clock's locale is vi_VN")
        check("%A, %d tháng %m" in t["widget"]["clock"]["format"], "the date format is the Vietnamese one")

    print("== a wallpaper whose name breaks out of the string")
    bad = walls / 'nice.x"\n[env]\n"\\u004c\\u0044_PRELOAD" = "\\u002ftmp\\u002fevil"\nz = "'
    bad.write_bytes(b"\x89PNG\r\n\x1a\n")
    code, log, t, out = run(root, str(bad), {})
    check(code == 0 and t is not None and "env" not in t and set(t) == template, "no [env], the template's tables")
    check(t is not None and t["background"]["path"] == "", "no background (not a picture's extension)")
    check(not any(out.glob("background*")), "nothing copied")
    bad2 = walls / 'a"\n[env]\nX = "1\n#.png'
    bad2.write_bytes(b"\x89PNG\r\n\x1a\n")
    code, log, t, out = run(root, str(bad2), {})
    check(t is not None and "env" not in t and t["background"]["path"] == "/etc/greetd/background.png",
          "a quote and line breaks before .png: the copy's own name only")

    print("== the locale and the language")
    code, log, t, _ = run(root, "", {"LANG": 'en_US"\n[env]\nX = "1\n#', "LC_TIME": ""}, ui="auto")
    check(code == 0 and t is not None and "env" not in t and t["widget"]["clock"]["locale"] == "en_US",
          "a LANG with a quote and line breaks: en_US")
    code, log, t, _ = run(root, "", {}, ui="../../../../../etc/x")
    check(code == 0 and t is not None and t["appearance"]["greeting_msg"] == "Welcome back!",
          "a language name with ../ isn't a path: English")

    # Other languages' catalogues, as short ones made here: only which file is read and which locale is written matter
    folder = root / "tree/dots/.config/quickshell/ii/translations"
    for name in ("ja_JP", "zh_CN", "zh_TW"):
        (folder / f"{name}.json").write_text(json.dumps({"Welcome back!": name, "%A, %d %B": "%m/%d %A /*keep*/"}))

    def greeting(env_extra, ui):
        code, log, t, _ = run(root, "", env_extra, ui=ui)
        if code or t is None:
            return log.strip()[-200:]
        clock = t["widget"]["clock"]
        return t["appearance"]["greeting_msg"], clock["locale"], "%m/%d %A" in clock["format"]

    for env_extra, ui, want, what in (
            ({"LC_TIME": "vi_VN.UTF-8"}, "ja_JP", ("ja_JP", "ja_JP", True),
             "a language chosen in the shell: the clock's too, whatever the system's dates are in"),
            ({"LC_TIME": "vi_VN.UTF-8"}, "en_US", ("Welcome back!", "vi_VN", False),
             "a chosen language with no catalogue: the system's clock"),
            ({"LANG": "ja_JP.UTF-8", "LC_TIME": "vi_VN.UTF-8"}, "auto", ("ja_JP", "vi_VN", False),
             "Automatic: the greeting in LANG's language, the clock in LC_TIME's with the plain order"),
            ({"LANG": "ja"}, "auto", ("ja_JP", "ja", True), "Automatic, LANG=ja: Japanese"),
            ({"LANG": "zh_HK.UTF-8"}, "auto", ("zh_TW", "zh_HK", True), "Automatic, zh_HK: Traditional Chinese"),
            ({"LANG": "zh_SG.UTF-8"}, "", ("zh_CN", "zh_SG", True), "Automatic (empty), zh_SG: Simplified Chinese"),
            ({"LANG": "en_US.UTF-8", "LC_ALL": "zh_TW.UTF-8"}, "auto", ("zh_TW", "zh_TW", True), "LC_ALL wins over LANG"),
            ({"LANG": "en_US.UTF-8", "LANGUAGE": "ja:en"}, "auto", ("ja_JP", "en_US", False), "LANGUAGE wins over LANG"),
            ({"LANG": "C.UTF-8", "LANGUAGE": "ja"}, "auto", ("Welcome back!", "en_US", False), "but not over the C locale")):
        got = greeting(env_extra, ui)
        check(got == want, f"{what} ({got})")

    print("== a translation that breaks out of the string")
    payload = 'Hi"\n[env]\nLD_PRELOAD = "/tmp/e"\nz = "\\'
    code, log, t, _ = run(root, "", {"LC_TIME": "xx_XX.UTF-8"}, catalogue={
        "Welcome back!": payload, "%A, %d %B": '%A"\n[env]\nY = "2'})
    check(code == 0 and t is not None and "env" not in t and set(t) == template, "no [env], the template's tables")
    check(t is not None and t["appearance"]["greeting_msg"] == payload.strip(), "the greeting is the text as it is")

    print("== the GPU in config.toml (root's greetd runs its command)")
    code, log, t, out = run(root, "", {}, aq="/dev/dri/nvidia-dgpu")
    cfg = tomllib.loads((out / "config.toml").read_text()) if (out / "config.toml").exists() else {}
    check(code == 0 and cfg.get("default_session", {}).get("command", "").startswith(
        "env AQ_DRM_DEVICES=/dev/dri/nvidia-dgpu Hyprland "), "a /dev/dri path is set in the command")
    hostile = 'x Hyprland -c /etc/greetd/hyprland.lua"\n[initial_session]\ncommand = "/bin/sh -c id #'
    for aq in (hostile, "/dev/dri/card1; id", '/dev/dri/x"\n[initial_session]\nuser = "root'):
        code, log, t, out = run(root, "", {}, aq=aq)
        text = (out / "config.toml").read_text() if (out / "config.toml").exists() else ""
        cfg = tomllib.loads(text) if text else {}
        check(code == 0 and set(cfg) == {"terminal", "default_session"} and "initial_session" not in text
              and cfg["default_session"]["command"].startswith("Hyprland -c ")
              and cfg["default_session"]["user"] == "greeter",
              f"AQ_DRM_DEVICES {aq[:24]!r}...: dropped, the template's tables only")

    print("== the keyboard layout and the colours in hyprland.lua and regreet.css")
    code, log, t, out = run(root, "", {}, hyprctl='{"str": ""}', localectl='   X11 Layout: us"},os.execute("id"),{x="')
    lua = (out / "hyprland.lua").read_text() if (out / "hyprland.lua").exists() else ""
    check(code == 0 and 'kb_layout = "us",' in lua and "os.execute" not in lua, "a layout with Lua in it: us")
    code, log, t, out = run(root, "", {}, hyprctl='{"str": "de,fr"}')
    check('kb_layout = "de,fr",' in ((out / "hyprland.lua").read_text() if (out / "hyprland.lua").exists() else ""),
          "a real layout list is kept")
    good_scheme = json.loads((REPO / "dots-extra/greetd/default-scheme.json").read_text())
    evil = json.loads(json.dumps(good_scheme))
    evil["colours"]["background"] = '000000",os.execute("id"),x="'
    evil["colours"]["primary"] = "fff; } * { background: url(http://e/) } x {"
    code, log, t, out = run(root, "", {}, scheme=evil)
    lua = (out / "hyprland.lua").read_text() if (out / "hyprland.lua").exists() else ""
    css = (out / "regreet.css").read_text() if (out / "regreet.css").exists() else ""
    check(code == 0 and "os.execute" not in lua and "url(" not in css
          and f'0xff{good_scheme["colours"]["background"]}' in lua, "colours that aren't hex: the neutral scheme")
    mine = json.loads(json.dumps(good_scheme))
    mine["colours"]["background"] = "0A0B0C"
    code, log, t, out = run(root, "", {}, scheme=mine)
    check("0xff0A0B0C" in ((out / "hyprland.lua").read_text() if (out / "hyprland.lua").exists() else ""),
          "a hex scheme is used")

    print("== the monitors in hyprland.lua (the greeter runs it at every boot)")
    # built here, so no mode or connector name is written in the repo (tools/lint-monitors.sh)
    w, h, r = 2000, 1000, 75
    mode = f"{w}x{h}@{r}"
    desc = "desc" + ':Maker \\"Q\\" X'  # a description with escaped quotes, as Lua source
    hostile_mon = "\n".join([
        "-- a comment",
        'hl.monitor({ output = os.execute("touch /tmp/greeter-pwned") and "" or "", mode = "preferred", '
        'position = "auto", scale = 1 })',
        f'hl.monitor({{ output = "screen-a", mode = "{mode}", position = "0x0", scale = 1.5, transform = 0, '
        'vrr = (function() os.execute("id") return 1 end)(), bitdepth = 10 })',
        f'hl.monitor({{ output = "screen-b", mode = "{mode}" .. io.popen("id"):read("a"), position = "auto" }})',
        f'hl.monitor({{ output = "{desc}", mode = "preferred", position = "-100x0", scale = 1, '
        'cm = "hdr", load = dofile("/tmp/x") })',
        'hl.monitor({ output = [[screen-c]], mode = "preferred" })',
        'os.execute("id")',
    ])
    code, log, t, out = run(root, "", {}, monitors=hostile_mon)
    lua = (out / "hyprland.lua").read_text() if (out / "hyprland.lua").exists() else ""
    check(code == 0 and lua, f"it runs with Lua in monitors.lua ({log.strip()[-200:]})")
    for bad_text in ("os.execute", "io.popen", "dofile", "return 1 end", "greeter-pwned", "[[", "a comment"):
        check(bad_text not in lua, f"{bad_text!r} isn't in hyprland.lua")
    check(f'output = "screen-a",\n    mode = "{mode}",\n    position = "0x0",\n    scale = 1.5,\n    transform = 0,'
          '\n    bitdepth = 10,' in lua, "a plain rule is written again field by field, a Lua vrr left out")
    check('"screen-b"' not in lua, "a rule whose mode is an expression is left out")
    check(f'output = "{desc}",' in lua and 'position = "-100x0",' in lua and 'cm = "hdr",' in lua,
          "a desc: output keeps its escaped quotes, an unknown field is left out")
    check(lua.count("hl.monitor(") == 2, "only the two plain rules")
    if shutil.which("luac") or shutil.which("luac5.4"):
        luac = shutil.which("luac5.4") or shutil.which("luac")
        check(subprocess.run([luac, "-p", str(out / "hyprland.lua")], capture_output=True).returncode == 0,
              "hyprland.lua parses")
    code, log, t, out = run(root, "", {}, monitors='hl.monitor({ output = os.execute("id") })')
    lua = (out / "hyprland.lua").read_text() if (out / "hyprland.lua").exists() else ""
    check(code == 0 and "os.execute" not in lua and 'output = "", mode = "preferred"' in lua,
          "no plain rule at all: Hyprland's defaults")
    check('scale = "auto"' in lua and '"Virtual-" .. n' in lua,
          "the scale that suits the screen then, with a virtual machine's screens apart")
    check('hl.on("monitor.added"' in lua and "physical_width <= 0" in lua, "and a screen without a size at scale 1")
    if luac := shutil.which("luac5.4") or shutil.which("luac"):
        check(subprocess.run([luac, "-p", str(out / "hyprland.lua")], capture_output=True).returncode == 0,
              "hyprland.lua parses with the defaults too")

    print("== greetd-setup.sh: what it replaces in /etc is kept")
    test_setup(root)

    print("== other picture formats")
    jxl = walls / "x.jxl"
    jxl.write_bytes(b"\xff\x0a")
    code, log, t, out = run(root, str(jxl), {})
    check(t is not None and t["background"]["path"] == "/etc/greetd/background.jxl"
          and (out / "background.jxl").exists(), "a .jxl wallpaper is the background")
finally:
    shutil.rmtree(root, ignore_errors=True)

if failures:
    print(f"greetd-gen tests: {len(failures)} FAILED")
    sys.exit(1)
print("greetd-gen tests: OK")
