"""caelestia4: translations for Python scripts, from the shell's own catalogue (translations/<lang>.json, English keys):
tr.sh's lookup, and the same rules. Not run on its own. Scripts run as python3 -I don't have their folder on the import
path, so they load this file by its path:

    spec = importlib.util.spec_from_file_location("c4_tr", Path(__file__).resolve().parent / "tr.py")
    sys.dont_write_bytecode = True  # no __pycache__ among the shell's files
    module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
    module.tr("Saved to %1", path)

The language is the shell's (language.ui), else the locale's. The catalogue is read at the first text. Whatever goes
wrong (no settings, no such language, a damaged file), the text stays English: a missing translation never stops a
script. Name the function tr in the script too: tools/i18n-missing.py finds the texts by tr("...").
"""
import json
import os
import re

TRANSLATIONS = os.path.join(os.path.dirname(os.path.realpath(__file__)), "../../translations")
_catalogue = None


def match(name, folder=TRANSLATIONS):
    """The catalogue for a locale's name (ja, zh_HK.UTF-8, vi_VN), as in tr.sh: "" when there is none"""
    name = re.split(r"[.@]", name or "", maxsplit=1)[0].replace("-", "_")
    if not re.fullmatch(r"[A-Za-z]+(_[A-Za-z0-9]+)*", name):
        return ""  # it becomes part of a path
    if os.path.isfile(os.path.join(folder, name + ".json")):
        return name
    language = name.split("_")[0]
    if language == "zh":  # Hong Kong and Macao read Traditional Chinese, everyone else Simplified
        found = "zh_TW" if re.match(r"zh_(TW|HK|MO|Hant)", name) else "zh_CN"
        return found if os.path.isfile(os.path.join(folder, found + ".json")) else ""
    try:
        return next((f[:-5] for f in sorted(os.listdir(folder)) if f.startswith(language + "_") and f.endswith(".json")), "")
    except OSError:
        return ""


def from_locale(env=os.environ):
    """The locales messages are in, most wanted first, in the order Qt and gettext use: LANGUAGE, a list, counts only
    when the locale isn't C"""
    locale = env.get("LC_ALL") or env.get("LC_MESSAGES") or env.get("LANG") or ""
    if env.get("LANGUAGE") and locale and locale.split(".")[0] not in ("C", "POSIX"):
        return [name for name in env["LANGUAGE"].split(":") if name] or [locale]
    return [locale]


def _read():
    config = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "illogical-impulse/config.json")
    try:
        with open(config, encoding="utf-8") as f:
            chosen = json.load(f)["language"]["ui"]
    except (OSError, ValueError, KeyError, TypeError, RecursionError):
        chosen = "auto"
    wanted = from_locale() if not isinstance(chosen, str) or chosen in ("", "auto") else [chosen]
    name = next(filter(None, map(match, wanted)), "")
    if not name:
        return {}
    try:
        with open(os.path.join(TRANSLATIONS, name + ".json"), encoding="utf-8") as f:
            catalogue = json.load(f)
    except (OSError, ValueError, RecursionError):
        return {}
    return catalogue if isinstance(catalogue, dict) else {}


def tr(text, *args):
    global _catalogue
    if _catalogue is None:
        _catalogue = _read()
    value = _catalogue.get(text)
    if isinstance(value, str) and value:
        text = re.sub(r" */\*keep\*/$", "", value)
    # All at once, so a %2 inside the first argument stays what it is
    return re.sub(r"%([1-9])", lambda m: str(args[int(m[1]) - 1]) if int(m[1]) <= len(args) else m[0], text)
