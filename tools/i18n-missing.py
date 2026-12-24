#!/usr/bin/env python3
"""caelestia4: every text the user sees, and whether each language has it.

Two catalogues per language, both keyed by the English text:
  end4       Translation.tr("...") in QML, tr_ "..." in shell scripts, tr("...") in Python scripts
             -> dots/.config/quickshell/ii/translations/<lang>.json
  caelestia  Tr.tr / Tr.trCtx / Tr.trN / Tr.trCtxN, and Tr.mark* or C++ mark* (tagged now, translated when shown)
             -> tools/i18n/caelestia-<lang>.po (built into the Caelestia plugin)
Texts that reach those functions through a variable are read where they are written: the key binds' descriptions
(Hyprland's Lua files), the periodic table, the approval box's reasons (safety.js), hyprlock's strings, a list of
literals used as a model. A text that can't be found this way fails --strict, so none is left out silently.

Usage: tools/i18n-missing.py [LANG ...=vi_VN | --all] [--strict] [--json OUT] [--under DIR] [--stale]
  (prints counts for each language)
  --all     the languages that must be complete (COMPLETE below)
  --strict  also lists what is missing and what is wrong with the translations there are (placeholders, tags, line
            breaks, outer spaces, /*keep*/, keys written twice, another language's script, the .po header, msgfmt -c),
            and exits 1 when there is anything
  --json    writes {LANG: [{"category", "text", "context", "plural", "places": ["file:line", ...]}, ...]} to OUT: every
            text that is missing. category is the catalogue it belongs in, end4 or caelestia
  --under   only the texts written in files under DIR (e.g. the Nexus folder)
  --stale   lists the entries whose text isn't used any more (they do no harm, so they never fail)
"""
import argparse, ast, bisect, collections, glob, json, os, re, shutil, subprocess, sys

# The languages every text must have. A new one: its .json, its .po, its name here, and its scripts in SCRIPTS below
COMPLETE = ["vi_VN", "ja_JP", "ko_KR", "zh_CN", "zh_TW"]

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QML = os.path.join(ROOT, "dots/.config/quickshell/ii")
HYPR = os.path.join(ROOT, "dots/.config/hypr")
PLUGIN = os.path.join(ROOT, "third_party/caelestia-shell/plugin")

# argparse, so the --json value (out.json, no slash) is never taken for the language
ap = argparse.ArgumentParser(description="List the texts a language has no translation of, and check the ones it has.")
ap.add_argument("lang", nargs="*", help="default: vi_VN")
ap.add_argument("--all", action="store_true", help="the languages that must be complete: " + " ".join(COMPLETE))
ap.add_argument("--strict", action="store_true", help="list what is missing or wrong, exit 1 when there is anything")
ap.add_argument("--json", metavar="OUT", help="write every missing text, with where it is used, to OUT")
ap.add_argument("--under", metavar="DIR", help="only texts written in files under DIR (e.g. the Nexus folder)")
ap.add_argument("--stale", action="store_true", help="list the entries no text uses any more")
args = ap.parse_args()
if args.all and args.lang:
    ap.error("--all or languages, not both")
langs = COMPLETE if args.all else args.lang or ["vi_VN"]


def read(path):
    try:
        with open(path, encoding="utf-8", errors="ignore") as f:
            return f.read()
    except OSError:
        return ""


def rel(path):
    return os.path.relpath(path, ROOT)


# ---- What the code says

# (category, context, text) -> {"plural": text or "", "places": ["file:line", ...]}
wanted = {}
# Calls whose text couldn't be read: "file:line: why"
unread = []


def want(category, text, place, context="", plural=""):
    if not text:
        return
    entry = wanted.setdefault((category, context, text), {"plural": "", "places": []})
    entry["plural"] = entry["plural"] or plural
    if place not in entry["places"]:
        entry["places"].append(place)


class Source:
    """A file's text with its comment lines blanked (a text only a comment names isn't shown), and its line numbers"""

    def __init__(self, path, comment):
        self.path = path
        self.text = re.sub(comment, lambda m: "\n" * m[0].count("\n"), read(path), flags=re.M | re.S)
        self.newlines = None

    def place(self, pos):
        if self.newlines is None:
            self.newlines = [m.start() for m in re.finditer("\n", self.text)]
        return f"{rel(self.path)}:{bisect.bisect_left(self.newlines, pos) + 1}"


# Only comments that start a line: finding the others needs a real parser ("https://..." is no comment)
C_COMMENT = r"^[ \t]*//[^\n]*|^[ \t]*/\*.*?\*/"
SH_COMMENT = r"^[ \t]*#[^\n]*"
LUA_COMMENT = r"^[ \t]*--[^\n]*"

STRING = r'''"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|`(?:[^`\\]|\\.)*`'''
# One text: a literal, or several in a row ("a" "b" in C++, "a" + "b" in JS); C++ writes them u"..."_s
LITERAL = rf"(?:u8?|L)?(?:{STRING})(?:_s)?"
TEXT = re.compile(rf"\s*{LITERAL}(?:\s*\+?\s*{LITERAL})*\s*", re.S)
TOKEN = re.compile(rf"{STRING}|//[^\n]*|/\*.*?\*/|[()\[\]{{}},]", re.S)
ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "b": "\b", "f": "\f", "v": "\v", "0": "\0", "\n": ""}


def call_args(s, pos):
    """The arguments of the call whose "(" is just before pos, as written, without comments"""
    out, start, depth, part = [], pos, 0, ""
    for m in TOKEN.finditer(s, pos):
        t = m[0]
        if t[0] == "/":
            part, start = part + s[start:m.start()], m.end()
        elif t in "([{":
            depth += 1
        elif t in ")]}" and depth:
            depth -= 1
        elif t in ")]}" or t == "," and not depth:
            out.append(part + s[start:m.start()])
            part, start = "", m.end()
            if t != ",":
                return out if out[-1].strip() else out[:-1]
    return out


def literal(expr):
    """The text a literal stands for; None when expr is anything else"""
    if not TEXT.fullmatch(expr):
        return None
    out = ""
    for lit in re.findall(STRING, expr, re.S):
        if lit[0] == "`" and re.search(r"(?<!\\)\$\{", lit):
            return None
        out += re.sub(r"\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|(.))",
                      lambda m: ESCAPES.get(m[4], m[4]) if m[4] else chr(int(m[1] or m[2] or m[3], 16)),
                      lit[1:-1], flags=re.S)
    # "\ud83c\udf3f" is one character
    return out.encode("utf-16", "surrogatepass").decode("utf-16", "replace")


# Where the arguments are: (plural, context)
SHAPE = {"": (None, None), "Ctx": (None, 1), "N": (1, None), "CtxN": (1, 3)}
QML_CALL = re.compile(r"\b(?:(Translation)\.tr|Tr\.(?:tr|mark)(CtxN|Ctx|N|))\(")
# services/Translation.qml itself calls its own function (the units of its lengths of time)
OWN_CALL = re.compile(r"\b(root)\.tr()\(")
CPP_CALL = re.compile(r"(?<![\w.>])()mark(CtxN|Ctx|N|)\(")


def add_call(src, m):
    """One call of a translation function. False when its text isn't a literal"""
    a = call_args(src.text, m.end())
    texts = [literal(x) for x in a]
    plural, context = SHAPE[m[2] or ""]
    need = [i for i in (0, plural, context) if i is not None]
    if any(i >= len(a) or texts[i] is None for i in need):
        return False
    want("end4" if m[1] else "caelestia", texts[0], src.place(m.start()),
         texts[context] if context else "", texts[plural] if plural else "")
    return True


# The calls whose text is a variable, and that are read below: file name -> their first argument
VARIABLE = {"AcpPermissionBox.qml": {"reason"}, "ElementTile.qml": {"root.modelData.name"},
            "AcpClient.qml": {"root.agent.login"}, "AiChat.qml": {"Ai.models[model.target].description"},
            "KeybindCategory.qml": {"text", "root.categoryName"}, "KeyNames.qml": {"title", "line"}}


def read_qml(path):
    src = Source(path, C_COMMENT)
    own = path.endswith("/services/Translation.qml")
    for m in (OWN_CALL if own else QML_CALL).finditer(src.text):
        before = src.text[src.text.rfind("\n", 0, m.start()) + 1:m.start()]
        if re.search(r"\s//", re.sub(STRING, "", before)) or add_call(src, m): # a comment at the line's end
            continue
        first = (call_args(src.text, m.end()) or [""])[0].strip()
        name = os.path.basename(path)
        if first in VARIABLE.get(name, ()):
            continue
        # A list of literals shown by a delegate
        models = [x for x in re.finditer(r"\bmodel: *\[([^\[\]]*)\]", src.text) if literal(x[1].split(",")[0]) is not None]
        if m[1] and first == "modelData" and models:
            for x in models:
                for item in call_args(x[1] + ")", 0):
                    want("end4", literal(item), src.place(x.start()))
            continue
        # Tr.tr(entry.title): a marked text, found at its mark. Not so when the call itself holds a text
        if not m[1] and not m[2] and not re.search(rf"(?:[?:+]\s*(?:{STRING})|(?:{STRING})\s*\+)", re.sub(r"\"\"|''|``", "", first)):
            continue
        unread.append(f"{src.place(m.start())}: {m[0]}{first}...) isn't one text in quotes")


def read_cpp(path):
    src = Source(path, C_COMMENT)
    for m in CPP_CALL.finditer(src.text):
        if not add_call(src, m) and not re.match(r"\s*const ", src.text[m.end():]):
            unread.append(f"{src.place(m.start())}: {m[0]}...) isn't one text in quotes")


def read_shell(path):
    src = Source(path, SH_COMMENT)
    # hyprlock-strings.sh: line NAME "text" calls tr_ "$2"
    lines = path.endswith("/hyprlock-strings.sh")
    for m in re.finditer(r'''\btr_\s+("(?:[^"\\]|\\.)*"|'[^']*'|\S+)''' + (r'''|^\s*line \w+ ("(?:[^"\\]|\\.)*")''' if lines else ""),
                         src.text, re.M):
        text = m[1] or m[2]
        if text[0] == '"' and not re.search(r"(?<!\\)[$`]", text):
            # In bash's double quotes a backslash only escapes these: \n stays two characters
            want("end4", re.sub(r'\\(["$`\\])', r"\1", text[1:-1]), src.place(m.start()))
        elif text[0] == "'":
            want("end4", text[1:-1], src.place(m.start()))
        elif not (lines and text == '"$2"'):
            unread.append(f"{src.place(m.start())}: tr_ {text} isn't one text in quotes")
    # Python inside a here-document
    for m in re.finditer(rf"\btr\(\s*({STRING})", src.text):
        want("end4", literal(m[1]), src.place(m.start()))


def read_python(path):
    s = read(path)
    if not re.search(r"\btr\(", s):
        return
    try:
        tree = ast.parse(s)
    except SyntaxError as e:
        return unread.append(f"{rel(path)}:{e.lineno}: {e.msg}")
    # A script's own tr() hands its argument on to tr.py's: the texts are at its callers
    inside = {id(n) for f in ast.walk(tree) if isinstance(f, ast.FunctionDef) and f.name == "tr" for n in ast.walk(f)}
    for node in ast.walk(tree):
        if isinstance(node, ast.Call) and node.args and id(node) not in inside \
                and getattr(node.func, "id", getattr(node.func, "attr", "")) == "tr":
            place, text = f"{rel(path)}:{node.lineno}", node.args[0]
            if isinstance(text, ast.Constant) and isinstance(text.value, str):
                want("end4", text.value, place)
            else:
                unread.append(f"{place}: tr(...) isn't one text in quotes")


def read_table(path, block, item, category, context=""):
    """The strings a data file holds: item's group 1 (a literal) inside block's group 1"""
    src = Source(path, C_COMMENT)
    b = re.search(block, src.text, re.M | re.S)
    found = [m for m in re.finditer(item, src.text[b.start(1):b.end(1)], re.M)] if b else []
    if not found:
        unread.append(f"{rel(path)}: its texts weren't found (moved or renamed?)")
    for m in found:
        want(category, literal(m[1]), src.place(b.start(1) + m.start()), context)


def lua_values(expr, src, pos):
    """The values of a Lua string expression at pos (literals, i, (i % 10) and name[i], joined with ..), one for each
    round of the loop it is in. None when it has anything else"""
    before = src.text[:pos]
    rounds = [0]
    loop = list(re.finditer(r"^for i = (\d+), (\d+) do\b", before, re.M))
    if loop and not re.search(r"^end\b", before[loop[-1].end():], re.M):
        rounds = range(int(loop[-1][1]), int(loop[-1][2]) + 1)
    out = []
    for i in rounds:
        value = ""
        for part in (p.strip() for p in re.split(r"\.\.(?=(?:[^\"]*\"[^\"]*\")*[^\"]*$)", expr)):
            table = re.fullmatch(r"(\w+)\[i\]", part)
            if literal(part) is not None:
                value += literal(part)
            elif part == "i":
                value += str(i)
            elif part == "(i % 10)":
                value += str(i % 10)
            elif table and (found := re.findall(rf"\blocal {table[1]} = \{{([^{{}}]*)\}}", before)):
                items = [literal(x) for x in call_args(found[-1] + ")", 0)]
                if i > len(items) or items[i - 1] is None:
                    return None
                value += items[i - 1]
            else:
                return None
        out.append(value)
    return out


def read_binds(path):
    """The cheatsheet's texts, made from the binds as KeybindCategory.qml makes them (change both together)"""
    src = Source(path, LUA_COMMENT)
    for m in re.finditer(r"\bdescription\s*=\s*", src.text):
        start = src.text.rfind("hl.bind(", 0, m.start())
        place = src.place(m.start())
        expr = call_args(src.text, m.end())
        keys = call_args(src.text, start + len("hl.bind(")) if start >= 0 else []
        texts = lua_values(expr[0], src, m.start()) if expr else None
        keys = lua_values(keys[0], src, m.start()) if keys else None
        if texts is None:
            unread.append(f"{place}: this bind's description can't be read")
            continue
        for n, text in enumerate(texts):
            key = re.split(r"\s*\+\s*", keys[n])[-1] if keys else ""
            category, colon, line = text.partition(":")
            category, line = (category, line.strip()) if colon else ("", text)
            # A loop's binds are one row: the sheet shows the first (1, Left) and leaves out the others
            if len(texts) > 1 and "mouse" not in key and "page" not in key:
                if re.search(r"\d", key) and "1" not in key:
                    continue
                if re.match(r"(right|up|down)\b", key, re.I) and re.search(r" \b(left|right|up|down)\b", text, re.I):
                    continue
            if "1" in key or re.search("left", key, re.I):
                line = re.sub(r" \b(left|right|up|down)\b", " <Direction>", line.replace("1", "<Number>", 1), count=1, flags=re.I)
            if category:
                want("caelestia", category, place, "keybind category")
            want("caelestia", line, place, f"keybind: {category}" if category else "keybind")


def files(folder, *patterns):
    return sorted(f for p in patterns for f in glob.glob(os.path.join(folder, "**", p), recursive=True))


for f in [*files(QML, "*.qml", "*.js", "*.mjs"), *files(os.path.join(PLUGIN, "src"), "*.qml")]:
    read_qml(f)
for f in files(os.path.join(PLUGIN, "src"), "*.cpp", "*.hpp"):
    read_cpp(f)
for f in [*files(os.path.join(QML, "scripts"), "*.sh"), *files(HYPR, "*.sh")]:
    if not f.endswith("/caelestia4/tr.sh"):
        read_shell(f)
for f in [*files(os.path.join(QML, "scripts"), "*.py"), *files(HYPR, "*.py"), os.path.join(ROOT, "tools/greetd-gen.py")]:
    read_python(f)
for f in files(HYPR, "*.lua"):
    read_binds(f)
# config.json's shipped texts, which these two files translate where they show them (a user's own stays as it is)
read_table(os.path.join(QML, "modules/common/Config.qml"), r"(.*)", rf'^\s*"(?:description|login)": *({STRING})', "end4")
read_table(os.path.join(QML, "services/ai/safety.js"), r"^const WHY = \{(.*?)^\};", rf"^\s*\w+: *({STRING})", "end4")
read_table(os.path.join(QML, "modules/ii/cheatsheet/periodic_table.js"), r"(.*)", rf"\bname: ({STRING})", "caelestia",
           "chemical element")

# rules.lua matches our windows by their titles in translations/*.json (title_patterns): a title that isn't an end-4
# text (Tr.tr puts it in the .po, which isn't installed) would match in English only
rules = Source(os.path.join(HYPR, "hyprland/rules.lua"), LUA_COMMENT)
for m in re.finditer(r"\btitle_patterns\(\s*\{", rules.text):
    for title in call_args(rules.text[:rules.text.find("}", m.end())] + ")", m.end()):
        if ("end4", "", literal(title)) not in wanted:
            unread.append(f"{rules.place(m.start())}: the window title {title.strip()} isn't a Translation.tr or tr_ text")

if args.under:
    under = os.path.abspath(args.under) + os.sep
    wanted = {k: v for k, v in wanted.items()
              if any(os.path.join(ROOT, p).startswith(under) for p in v["places"])}
    unread = [x for x in unread if os.path.join(ROOT, x).startswith(under)]


# ---- What a language has

def read_json(path):
    """(key, value) of a flat JSON file in order, a key written twice kept twice; and what is wrong with it"""
    out = []
    try:
        json.loads(read(path) or "{}", object_pairs_hook=out.extend)
    except ValueError as e:
        return [], [f"{rel(path)}: {e}"]
    return out, []


def read_po(path):
    """The entries of a .po: {"msgctxt", "msgid", "msgid_plural", "msgstr" or "msgstr[0]", "fuzzy", "line"}; and what is
    wrong with it. The #~ ones (kept by gettext's tools, never used) are left out"""
    out, bad, e, key, fuzzy = [], [], {}, None, False
    for n, line in enumerate(read(path).split("\n"), 1):
        if m := re.fullmatch(r'(?:(msgctxt|msgid_plural|msgid|msgstr(?:\[\d+\])?)\s+)?(".*")\s*', line):
            try:
                text = json.loads(m[2])
            except ValueError:
                bad.append(f"{rel(path)}:{n}: broken quotes or escape")
                continue
            if m[1] == "msgctxt" or m[1] == "msgid" and (not e or "msgid" in e):
                e = {"fuzzy": fuzzy, "line": n}
                out.append(e)
                fuzzy = False
            if m[1]:
                key = m[1]
                e[key] = text
            elif key in e:
                e[key] += text
        elif line.startswith("#,") and "fuzzy" in line:
            fuzzy = True
    return [x for x in out if "msgid" in x], bad


def po_texts(entry):
    return [v for k, v in entry.items() if k.startswith("msgstr")]


# ---- What a translation must keep

# end-4's mark at the end of a value: translations/tools must not touch it. Translation.qml, tr.sh and greetd-gen.py
# take it off; anything else that looks like it would be shown
KEEP = re.compile(r"\s*/\*keep\*/$")
TAG = re.compile(r"</?(?:a|b|big|br|code|em|font|h[1-6]|i|img|li|ol|p|pre|s|small|span|strong|sub|sup|tt|u|ul)\b[^>]*>")


def parts(text, context):
    return {
        # Each one is replaced wherever it stands, so once or twice is the same
        "placeholders": set(re.findall(r"%L?(?:[1-9]\d?|n)", text)),
        "tags": collections.Counter(TAG.findall(text)),
        "line breaks": text.count("\n"),
        "spaces around it": (text[:len(text) - len(text.lstrip())], text[len(text.rstrip()):]),
        "code or links": collections.Counter(re.findall(r"`[^`\n]+`|https?://[^\s)<>]+", text)),
        # KeybindCategory.qml puts the words in after the line is translated
        "tokens": collections.Counter(re.findall(r"<(?:Number|Direction)>", text)) if context.startswith("keybind") else None,
    }


# Text a language is never written with. Other scripts first; then Han characters its own old charset doesn't have:
# GB 2312 has no traditional forms, Big5 (cp950) next to no simplified ones, cp932 none that only Chinese uses.
# Vietnamese and Korean use no Han characters here at all
VIET = "[àáâãèéêìíòóôõùúýăđĩũơưÀÁÂÃÈÉÊÌÍÒÓÔÕÙÚÝĂĐĨŨƠƯ\u1ea0-\u1ef9]"
KANA = "[\u3041-\u3096\u30a1-\u30fa]"
HANGUL = "[\u1100-\u11ff\u3131-\u318e\uac00-\ud7a3]"
SCRIPTS = {"vi_VN": (f"{KANA}|{HANGUL}", "ascii"), "ja_JP": (f"{VIET}|{HANGUL}", "cp932"),
           "ko_KR": (f"{VIET}|{KANA}", "ascii"), "zh_CN": (f"{VIET}|{KANA}|{HANGUL}", "gb2312"),
           "zh_TW": (f"{VIET}|{KANA}|{HANGUL}", "cp950")}
HAN = re.compile("[\u3400-\u4dbf\u4e00-\u9fff]")
# Element names newer than those charsets
ELEMENTS = {"zh_CN": "鿏鿔鿭鿬鿫", "zh_TW": "鉕砈鍅鉳鍩䥑鎶鉨鉝鿬鿫"}
# Simplified forms Big5 does hold, as rare characters of their own. Not here: 后 台 里 向 云 and others that are
# right in some Traditional words
SIMPLIFIED = "儿听坏扑与价优体党厂复宁异怀惊扰据机极构柜洁气确离种网胜触赶适圣"


def foreign(lang, text, context):
    if lang not in SCRIPTS:
        return set()
    others, charset = SCRIPTS[lang]
    bad = set(re.findall(others, text)) | {c for c in HAN.findall(text) if not c.encode(charset, "ignore")}
    if lang == "zh_TW":
        bad |= set(text) & set(SIMPLIFIED)
    return bad - set(ELEMENTS.get(lang, "") if context == "chemical element" else "")


def differences(lang, text, translation, context="", plural=""):
    """What is wrong with one translation"""
    english = [parts(x, context) for x in (text, plural) if x]
    for what, value in parts(translation, context).items():
        if all(e[what] != value for e in english):
            yield f"{what} differ"
    if left := foreign(lang, translation, context) - set(text + plural):
        yield f"not {lang} text ({' '.join(sorted(left))})"


def check(lang, items, entries, po):
    """What is wrong in lang's two catalogues"""
    bad = []

    def one(where, text, translation, context="", plural=""):
        for what in differences(lang, text, translation, context, plural):
            bad.append(f"{where}: {what}: {text!r} -> {translation!r}")

    for key, n in collections.Counter(k for k, _ in items).items():
        if n > 1:
            bad.append(f"end4: written {n} times, only the last one counts: {key!r}")
    for key, value in items:
        if not isinstance(value, str):
            bad.append(f"end4: not a text: {key!r}")
        elif value.strip():
            body = KEEP.sub("", value)
            if "/*" in body or "*/" in body:
                bad.append(f"end4: /*keep*/ goes at the very end, once: {key!r} -> {value!r}")
            elif ("end4", "", key) in wanted: # an entry no text uses any more can't be shown wrong
                one("end4", key, body)

    head = next((po_texts(e)[0] for e in entries if not e["msgid"] and po_texts(e)), "")
    if lang in COMPLETE and entries:
        for line in (f"Language: {lang}\n", "charset=UTF-8\n", "Plural-Forms: nplurals=1; plural=0;\n"):
            if line not in head:
                bad.append(f"caelestia: the .po header has no {line.strip()!r}")
    seen = set()
    for e in entries:
        context, text = e.get("msgctxt", ""), e["msgid"]
        where = f"caelestia (line {e['line']})"
        if (context, text) in seen:
            bad.append(f"{where}: written twice: {text!r}")
        seen.add((context, text))
        if not text or ("caelestia", context, text) not in wanted:
            continue
        for t in filter(str.strip, po_texts(e)):
            if "keep*/" in t:
                bad.append(f"{where}: /*keep*/ is end-4's: here it would be shown: {t!r}")
            one(where, text, t, context, e.get("msgid_plural", "") or wanted["caelestia", context, text]["plural"])
    # The plugin's build stops on what msgfmt refuses, so it's caught here first
    if not entries:
        pass
    elif shutil.which("msgfmt"):
        r = subprocess.run(["msgfmt", "-c", "-o", os.devnull, po], capture_output=True, text=True,
                           env={**os.environ, "LC_ALL": "C"})
        if r.returncode:
            bad.append("msgfmt -c: " + r.stderr.strip().replace(ROOT + os.sep, ""))
    elif os.environ.get("CI") == "true":
        bad.append("msgfmt (gettext) is not installed")
    else:
        print("skip: msgfmt (gettext) is not installed")
    return bad


# ---- The report

def show(what, lines, most=100):
    for x in lines[:most]:
        print(f"  {what}: {x}")
    if len(lines) > most:
        print(f"  {what}: and {len(lines) - most} more")


total = collections.Counter(k[0] for k in wanted)
failed, missing_json = False, {}
if args.strict and unread:
    failed = True
    print(f"{len(unread)} texts can't be read. Write each one whole, in double quotes, inside the call; one that must go")
    print("through a variable is marked where it's written (Tr.mark), or read in tools/i18n-missing.py")
    show("not read", unread)
for lang in langs:
    tfile = os.path.join(QML, "translations", f"{lang}.json")
    po = os.path.join(ROOT, "tools/i18n", f"caelestia-{lang}.po")
    items, bad = read_json(tfile)
    entries, bad_po = read_po(po)
    # Empty and fuzzy ones count as missing: the user would see English
    have = {("end4", "", k) for k, v in dict(items).items() if isinstance(v, str) and KEEP.sub("", v).strip()}
    have |= {("caelestia", e.get("msgctxt", ""), e["msgid"]) for e in entries
             if not e["fuzzy"] and po_texts(e) and all(t.strip() for t in po_texts(e))}
    missing = sorted(k for k in wanted if k not in have)
    count = collections.Counter(k[0] for k in missing)
    print(f"end-4: {total['end4']} strings, {count['end4']} missing in {rel(tfile)}")
    print(f"Caelestia: {total['caelestia']} strings, {count['caelestia']} missing in {rel(po)}")
    missing_json[lang] = [{"category": c, "text": text, "context": context, **wanted[c, context, text]}
                          for c, context, text in missing]
    if args.strict:
        bad += bad_po + check(lang, items, entries, po)
        show(f"{lang} missing", [f"{c}: {text!r}" + (f" (context {context!r})" if context else "") for c, context, text in missing])
        show(f"{lang} wrong", bad)
        failed = failed or bool(missing or bad)
    if args.stale and not args.under:
        show(f"{lang} stale", [f"end4: {k!r}" for k in dict(items) if ("end4", "", k) not in wanted]
             + [f"caelestia (line {e['line']}): {e['msgid']!r}" + (f" (context {e['msgctxt']!r})" if e.get("msgctxt") else "")
                for e in entries if e["msgid"] and ("caelestia", e.get("msgctxt", ""), e["msgid"]) not in wanted], sys.maxsize)
if args.json:
    with open(args.json, "w", encoding="utf-8") as f:
        json.dump(missing_json, f, ensure_ascii=False, indent=1)
        f.write("\n")
sys.exit(1 if failed else 0)
