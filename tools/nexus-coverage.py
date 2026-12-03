#!/usr/bin/env python3
"""caelestia4: Nexus settings coverage.

Lists every end-4 option (modules/common/Config.qml, ids "e4:<path>") and every Caelestia option
(third_party/caelestia-shell/plugin/src/Caelestia/Config/*.hpp, ids "c:<path>"), and compares them with the ids the
Nexus registry has (keys in nexus/registry/Reg*.qml) plus nexus/registry/ignored.json ({id or glob: reason}).

Usage: tools/nexus-coverage.py [--strict] [--emit-defaults] [--check-defaults] [--check-mirrors]
                               [--emit-catalogue] [--check-catalogue] [--list]
  (none)            counts, then the missing ids grouped by top-level key
  --strict          exit 1 when an id is missing
  --emit-defaults   write nexus/registry/E4Defaults.js (end-4 defaults by dotted path)
  --check-defaults  exit 1 when E4Defaults.js is not what --emit-defaults would write
  --check-mirrors   exit 1 when a setting kept in both shell.json and config.json could be written to one only
                    (see check_mirrors)
  --emit-catalogue  write scripts/caelestia4/settings-catalogue.json: every registry entry as JSON (English text),
                    the end-4 keys that follow a Caelestia key, and ignored.json, for scripts/caelestia4/settings.py
  --check-catalogue exit 1 when that file is not what --emit-catalogue would write
  --list            print every option id with its default (debugging the parsers)
"""
import argparse
import fnmatch
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
II = ROOT / "dots/.config/quickshell/ii"
E4_CONFIG = II / "modules/common/Config.qml"
C_CONFIG_DIR = ROOT / "third_party/caelestia-shell/plugin/src/Caelestia/Config"
REGISTRY = II / "modules/caelestia/nexus/registry"
DEFAULTS_JS = REGISTRY / "E4Defaults.js"
IGNORED = REGISTRY / "ignored.json"
SERVICE_LOADER = II / "modules/caelestia/ServiceLoader.qml"


# ---------------------------------------------------------------------------------------------------------------------
# A small scanner for QML / C++ text: strings and comments are skipped as units, brackets are balanced

class Scanner:
    def __init__(self, text):
        self.s = text
        self.i = 0

    def eof(self):
        return self.i >= len(self.s)

    def skip_ws(self, newlines=True):
        """Skips spaces and comments. With newlines=False, stops at a newline (statement end in QML)."""
        s = self.s
        while self.i < len(s):
            c = s[self.i]
            if c == "\n" and not newlines:
                return
            if c in " \t\r\n":
                self.i += 1
            elif s.startswith("//", self.i):
                j = s.find("\n", self.i)
                self.i = len(s) if j < 0 else j
            elif s.startswith("/*", self.i):
                j = s.find("*/", self.i + 2)
                self.i = len(s) if j < 0 else j + 2
            else:
                return

    def skip_string(self):
        """At a quote: moves past the string literal (', ", ` or a C++ R"(...)" is not needed here)."""
        s = self.s
        q = s[self.i]
        self.i += 1
        while self.i < len(s):
            c = s[self.i]
            if c == "\\":
                self.i += 2
                continue
            self.i += 1
            if c == q:
                return

    def read_expr(self, stop_at_newline):
        """Reads up to the end of an expression: a newline/';' (QML) or ',' / ')' (macro argument) at depth 0."""
        s = self.s
        start = self.i
        depth = 0
        while self.i < len(s):
            c = s[self.i]
            if c in "\"'`":
                self.skip_string()
                continue
            if s.startswith("//", self.i) or s.startswith("/*", self.i):
                if depth == 0 and stop_at_newline:
                    break
                self.skip_ws()
                continue
            if c in "([{":
                depth += 1
            elif c in ")]}":
                if depth == 0:
                    break
                depth -= 1
            elif depth == 0:
                if stop_at_newline and c in "\n;":
                    # a line ending in an operator goes on (`"a" +` newline `"b"`)
                    if c == "\n" and re.search(r"[+\-*/%?:|&,]\s*$", s[start:self.i]):
                        self.i += 1
                        continue
                    break
                if not stop_at_newline and c == ",":
                    break
            self.i += 1
        return s[start:self.i].strip()

    def skip_balanced(self):
        """At an opening bracket: moves past its closing one."""
        s = self.s
        depth = 0
        while self.i < len(s):
            c = s[self.i]
            if c in "\"'`":
                self.skip_string()
                continue
            if s.startswith("//", self.i) or s.startswith("/*", self.i):
                self.skip_ws()
                continue
            if c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
                if depth == 0:
                    self.i += 1
                    return
            self.i += 1


# ---------------------------------------------------------------------------------------------------------------------
# end-4 Config.qml

def strip_js_comments(text):
    out, sc = [], Scanner(text)
    while not sc.eof():
        c = sc.s[sc.i]
        if c in "\"'`":
            j = sc.i
            sc.skip_string()
            out.append(sc.s[j:sc.i])
        elif sc.s.startswith("//", sc.i) or sc.s.startswith("/*", sc.i):
            sc.skip_ws()
            out.append(" ")
        else:
            out.append(c)
            sc.i += 1
    return "".join(out)


def js_string(lit):
    """A JS string literal (any quote) as a Python string."""
    body = lit[1:-1]
    if lit[0] == "`" and "${" in body:
        raise ValueError("template with substitutions")
    if lit[0] == "'":
        body = body.replace("\\'", "'").replace('"', '\\"')
    elif lit[0] == "`":
        body = body.replace("\\`", "`").replace('"', '\\"').replace("\n", "\\n")
    return json.loads('"' + body + '"')


def js_value(expr):
    """A JS literal (number, bool, string, list/object of those, string concatenation) as a Python value.
    Raises ValueError for anything computed."""
    expr = strip_js_comments(expr).strip()
    # strings in any quote style become JSON strings
    out, sc = [], Scanner(expr)
    while not sc.eof():
        c = sc.s[sc.i]
        if c in "\"'`":
            j = sc.i
            sc.skip_string()
            out.append(json.dumps(js_string(sc.s[j:sc.i])))
        else:
            out.append(c)
            sc.i += 1
    t = "".join(out)
    t = re.sub(r",\s*([\]}])", r"\1", t)  # trailing commas
    t = re.sub(r'"\s*\+\s*"', "", t)  # "a" + "b"
    t = re.sub(r"([{,]\s*)([A-Za-z_$][\w$]*)\s*:", r'\1"\2":', t)  # unquoted object keys
    try:
        return json.loads(t)
    except json.JSONDecodeError:
        pass
    if re.fullmatch(r"[\d\s.+\-*/()]+", t):  # plain arithmetic (1000 * 60)
        return eval(t, {"__builtins__": {}}, {})  # noqa: S307 - digits and operators only
    raise ValueError(expr)


PROP_RE = re.compile(r"(?:(?:readonly|required|default)\s+)*property\s+([\w.]+(?:<[\w.]+>)?)\s+(\w+)\s*")


def parse_e4_block(sc, prefix, out):
    """Reads QML object members up to the closing brace; fills out[path] = (type, default or Ellipsis)."""
    while True:
        sc.skip_ws()
        if sc.eof():
            return
        if sc.s[sc.i] == "}":
            sc.i += 1
            return
        m = PROP_RE.match(sc.s, sc.i)
        if m:
            ptype, name = m.group(1), m.group(2)
            sc.i = m.end()
            path = prefix + name
            if sc.s[sc.i] != ":":  # declared without a value
                out[path] = (ptype, None)
                continue
            sc.i += 1
            sc.skip_ws(newlines=False)
            obj = re.match(r"(\w+)\s*\{", sc.s[sc.i:])
            if ptype == "JsonObject" and obj:
                sc.i += obj.end()
                parse_e4_block(sc, path + ".", out)
                continue
            expr = sc.read_expr(stop_at_newline=True)
            try:
                out[path] = (ptype, js_value(expr))
            except (ValueError, SyntaxError):
                out[path] = (ptype, Ellipsis)  # computed: no static default
            continue
        # anything else (function, signal, id:, handlers, nested objects): skip the statement
        if re.match(r"function\b", sc.s[sc.i:]):
            j = sc.s.find("{", sc.i)
            sc.i = j
            sc.skip_balanced()
            continue
        sc.read_expr(stop_at_newline=True)
        if not sc.eof() and sc.s[sc.i] in "{":
            sc.skip_balanced()
        elif not sc.eof() and sc.s[sc.i] in "\n;":
            sc.i += 1
        elif not sc.eof() and sc.s[sc.i] in ")]":
            sc.i += 1


def e4_options():
    text = E4_CONFIG.read_text()
    m = re.search(r"JsonAdapter\s*\{", text)
    if not m:
        sys.exit("nexus-coverage: no JsonAdapter in " + str(E4_CONFIG))
    sc = Scanner(text)
    sc.i = m.end()
    out = {}
    parse_e4_block(sc, "", out)
    return out


# ---------------------------------------------------------------------------------------------------------------------
# Caelestia Config/*.hpp

MACRO_RE = re.compile(r"\b(CONFIG_(?:GLOBAL_)?(?:PROPERTY|ENUM_PROPERTY|SUBOBJECT|LIST))\s*\(")
CLASS_RE = re.compile(r"\bclass\s+(\w+)\s*:\s*public\s+[\w:]+\s*\{")


def macro_args(sc):
    """At '(': the macro's arguments, split at depth-0 commas."""
    sc.i += 1
    args = []
    while True:
        sc.skip_ws()
        args.append(sc.read_expr(stop_at_newline=False))
        if sc.eof():
            return args
        c = sc.s[sc.i]
        sc.i += 1
        if c == ")":
            return args


def c_classes():
    """{class name: [(kind, type, name, default text)]}"""
    classes = {}
    for hpp in sorted(C_CONFIG_DIR.glob("*.hpp")):
        text = hpp.read_text()
        for cm in CLASS_RE.finditer(text):
            sc = Scanner(text)
            sc.i = cm.end() - 1
            start = sc.i
            sc.skip_balanced()
            body = text[start:sc.i]
            members = []
            for mm in MACRO_RE.finditer(body):
                bs = Scanner(body)
                bs.i = mm.end() - 1
                args = macro_args(bs)
                if len(args) < 2:
                    continue
                members.append((mm.group(1), args[0], args[1], args[2] if len(args) > 2 else None))
            if members:
                classes[cm.group(1)] = members
        font_macro_classes(text, classes)
    return classes


def strip_defines(text):
    """The text without its preprocessor lines (and their backslash continuations)."""
    out, cont = [], False
    for line in text.splitlines():
        if cont or line.lstrip().startswith("#"):
            cont = line.rstrip().endswith("\\")
            out.append("")
        else:
            out.append(line)
    return "\n".join(out)


FONT_MACRO_RE = re.compile(r"\b(FONT_STYLE|FONT_CONFIG)\s*\(")


def font_props(arg):
    """FONT({ .size = 32, .weight = QFont::Medium }) as FontConfig member defaults (detail::FontConfig's own
    defaults for the fields it leaves out)."""
    props = {"family": '""', "size": None, "weight": "QFont::Normal", "italic": "false", "vaxes": '{ { u"ROND"_s, 25 } }'}
    for field, val in re.findall(r"\.(\w+)\s*=\s*((?:\{[^{}]*\})|[^,}]+)", arg):
        props[field] = val.strip()
    return props


def font_macro_classes(text, classes):
    """caelestia4: appearanceconfig.hpp makes its font classes with FONT_STYLE / FONT_CONFIG #defines, which
    CLASS_RE cannot see (`class FontStyle##Style`). Expands each use of them into the classes the macros declare."""
    text = strip_defines(text)
    for mm in FONT_MACRO_RE.finditer(text):
        sc = Scanner(text)
        sc.i = mm.end() - 1
        args = macro_args(sc)
        if mm.group(1) == "FONT_CONFIG":
            if len(args) != 3:
                sys.exit(f"nexus-coverage: cannot read {text[mm.start():sc.i]!r}")
            style, size, props = args
            p = font_props(props)
            classes[f"FontConfig{style}{size}"] = [("CONFIG_PROPERTY", t, n, p[n]) for t, n in (
                ("QString", "family"), ("int", "size"), ("int", "weight"), ("bool", "italic"), ("QVariantMap", "vaxes"))]
        else:
            if len(args) != 5:
                sys.exit(f"nexus-coverage: cannot read {text[mm.start():sc.i]!r}")
            style, family = args[0], args[1]
            for size, props in zip(("Large", "Medium", "Small"), args[2:]):
                p = font_props(props)
                classes[f"FontConfig{style}{size}"] = [("CONFIG_PROPERTY", t, n, p[n]) for t, n in (
                    ("QString", "family"), ("int", "size"), ("int", "weight"), ("bool", "italic"),
                    ("QVariantMap", "vaxes"))]
            classes[f"FontStyle{style}"] = [("CONFIG_PROPERTY", "QString", "family", family)] + [
                ("CONFIG_SUBOBJECT", f"FontConfig{style}{size}", size.lower(), None) for size in ("Large", "Medium", "Small")]


def c_options():
    """({path: (type, default text)}, [subobject paths whose class the parser did not find])"""
    classes = c_classes()
    out = {}
    unresolved = []

    def walk(cls, prefix, seen):
        for kind, typ, name, default in classes.get(cls, []):
            path = prefix + name
            if kind.endswith("SUBOBJECT"):
                if typ in seen:
                    continue
                if typ not in classes:
                    unresolved.append(f"{path} ({typ})")
                    continue
                walk(typ, path + ".", seen | {typ})
            else:
                out[path] = (typ, default)

    walk("ConfigRoot", "", {"ConfigRoot"})
    return out, unresolved


# ---------------------------------------------------------------------------------------------------------------------

def registry_ids():
    ids = set()
    for f in sorted(REGISTRY.glob("Reg*.qml")):
        ids.update(re.findall(r'"((?:c|e4|h|x):[^"\s]+)"\s*:', f.read_text()))
    return ids


def ignored():
    if not IGNORED.exists():
        return {}
    data = json.loads(IGNORED.read_text())
    return {k: v for k, v in data.items() if not k.startswith("_")}


# ---------------------------------------------------------------------------------------------------------------------
# Settings kept in both files: Caelestia's shell.json and end-4's config.json

def end4_wanted():
    """ServiceLoader.qml's end4Wanted: {end-4 path: the expression its value comes from}"""
    text = SERVICE_LOADER.read_text()
    m = re.search(r"\bend4Wanted\s*:\s*\(\s*\{", text)
    if not m:
        sys.exit(f"nexus-coverage: no end4Wanted in {SERVICE_LOADER.relative_to(ROOT)}")
    sc = Scanner(text)
    sc.i = m.end()
    out = {}
    while True:
        sc.skip_ws()
        if sc.eof() or sc.s[sc.i] == "}":
            return out
        if sc.s[sc.i] not in "\"'":
            sys.exit(f"nexus-coverage: cannot read end4Wanted in {SERVICE_LOADER.relative_to(ROOT)} near "
                     f"{sc.s[sc.i:sc.i + 40]!r}")
        j = sc.i
        sc.skip_string()
        key = js_string(sc.s[j:sc.i])
        sc.skip_ws()
        if sc.eof() or sc.s[sc.i] != ":":
            sys.exit(f"nexus-coverage: cannot read end4Wanted[{key!r}] in {SERVICE_LOADER.relative_to(ROOT)}")
        sc.i += 1
        sc.skip_ws()
        out[key] = strip_js_comments(sc.read_expr(stop_at_newline=False))
        if not sc.eof() and sc.s[sc.i] == ",":
            sc.i += 1


def registry_mirrors():
    """{registry id: [the ids in its `mirrors`]}, for the entries that have one"""
    out = {}
    for f in sorted(REGISTRY.glob("Reg*.qml")):
        text = f.read_text()
        for m in re.finditer(r'"((?:c|e4|h|x):[^"\s]+)"\s*:\s*\{', text):
            sc = Scanner(text)
            sc.i = m.end() - 1
            sc.skip_balanced()
            body = strip_js_comments(text[m.end():sc.i - 1])
            mm = re.search(r"\bmirrors\s*:\s*\[([^\]]*)\]", body)
            if mm:
                out[m.group(1)] = re.findall(r'"([^"]+)"', mm.group(1))
    return out


def check_mirrors(e4, reg, ign):
    """Errors for the settings kept in both files, and how many there are. ServiceLoader.end4Wanted is the one place
    an end-4 key follows its Caelestia key, whatever wrote that (a Nexus row, a reset, Undo, a profile, an edit by
    hand), so:
      1. each end4Wanted key is an end-4 option with no Nexus row of its own (a row would write config.json alone,
         and the next sync puts the old value back), and ignored.json names its Caelestia key ("Synced from c:<id>
         (ServiceLoader)"), an id with a Nexus row
      2. each e4: id in a registry entry's `mirrors` (same value, also written by the page at once) is in
         end4Wanted, taken from that entry's key (GlobalConfig.<path>), and ignored.json names that entry
      3. QML that writes such an end-4 key itself (Config.options.<path> = ... or Config.setNestedValue("<path>", ...))
         names its Caelestia key in the same file (the setting id or GlobalConfig.<path>), so it copies that value
         rather than being a second source; and no QML outside the registry uses the end-4 key as a Nexus setting id
      4. no other ignored.json reason says "Synced from c:<id> (ServiceLoader)": that key isn't in end4Wanted
    Not seen: writes with a key built at run time (services/Ai.qml's set_shell_config calls setNestedValue(key, ...)),
    a bracket path (Config.options.bar.weather["city"]) or an assignment split over lines. The next sync puts such
    a write back. Per-screen files (caelestia/monitors/*/shell.json) aren't synced: end4Wanted reads the global layer."""
    errors = []
    wanted = end4_wanted()
    source = {}
    for path, expr in sorted(wanted.items()):
        eid = "e4:" + path
        if path not in e4:
            errors.append(f"ServiceLoader.end4Wanted: {eid} is not an end-4 option (modules/common/Config.qml)")
        if eid in reg:
            errors.append(f"{eid} has a Nexus row and ServiceLoader.end4Wanted syncs it: the row's writes are undone")
        m = re.search(r"Synced from (c:[\w.]+) \(ServiceLoader\)", ign.get(eid, ""))
        if not m:
            errors.append(f'ignored.json: {eid} needs "Synced from c:<id> (ServiceLoader)" (it is in end4Wanted)')
            continue
        source[path] = m.group(1)
        if m.group(1) not in reg:
            errors.append(f"ignored.json: {eid} is synced from {m.group(1)}, which has no Nexus row")
    for eid, reason in sorted(ign.items()):
        m = re.search(r"Synced from (c:[\w.]+) \(ServiceLoader\)", reason)
        if m and (not eid.startswith("e4:") or eid[3:] not in wanted):
            errors.append(f"ignored.json: {eid} says it is synced from {m.group(1)}, but it isn't in "
                          "ServiceLoader.end4Wanted")
    for cid, targets in sorted(registry_mirrors().items()):
        for t in targets:
            if not t.startswith("e4:"):
                continue  # a key of the same file, which the page writes
            path = t[3:]
            if path not in wanted:
                errors.append(f"{cid} mirrors {t}, which isn't in ServiceLoader.end4Wanted: only the page writes it")
                continue
            if not cid.startswith("c:") or not re.search(r"\bGlobalConfig\." + re.escape(cid[2:]) + r"\b", wanted[path]):
                errors.append(f"ServiceLoader.end4Wanted[{path!r}] isn't taken from {cid} (GlobalConfig.{cid[2:]})")
            if source.get(path, cid) != cid:
                errors.append(f"ignored.json: {t} is synced from {source[path]}, but the registry mirrors it from {cid}")
    for f in sorted(II.rglob("*.qml")) + sorted(II.rglob("*.js")):
        if f == SERVICE_LOADER or f == DEFAULTS_JS:
            continue
        text = strip_js_comments(f.read_text(errors="replace"))
        rel = f.relative_to(ROOT)
        for path, cid in sorted(source.items()):
            if f.parent != REGISTRY and f'"e4:{path}"' in text:
                errors.append(f"{rel}: uses e4:{path} as a setting, which writes config.json alone; use {cid}")
            if not (re.search(r"\bConfig\.options\??\." + re.escape(path) + r"\s*=(?!=)", text)
                    or re.search(r"\bsetNestedValue\(\s*[\"']" + re.escape(path) + r"[\"']", text)):
                continue
            if f'"{cid}"' not in text and not re.search(r"\bGlobalConfig\." + re.escape(cid[2:]) + r"\b", text):
                errors.append(f"{rel}: writes e4:{path} without naming its Caelestia key {cid}: the next sync undoes it")
    return errors, len(source)


# ---------------------------------------------------------------------------------------------------------------------
# The settings catalogue: the registry as JSON, for scripts/caelestia4/settings.py (which runs without the clone and
# without a QML engine). The Reg*.qml files are QML, so their entries are read with a small evaluator for the
# JavaScript they use: literals, objects, lists, + - * /, ?:, ??, Tr.mark(), root.<property>, root.<function>(),
# list.concat(), list.map(arrow), Object.assign() and the plugin's enums. Anything else stops the generator.

class CatalogueError(Exception):
    pass


class Runtime:
    """A value only the running shell knows (GlobalConfig..., E4C.Directories..., a binding with statements).
    It spreads through whatever uses it. Allowed in a `default` (the entry then has none) and as the condition of
    an entry table's ?: (both sides are listed); anywhere else in a catalogue field it stops the generator: one
    entry or one field that depends on the machine has no single value to write down."""

    def __init__(self, what):
        self.what = what


class EnumValue:
    """<Enum>.<Key> of plugin Config/enums.hpp: shell.json stores the key as a string, QML sees the number."""

    def __init__(self, enum, key, index):
        self.enum, self.key, self.index = enum, key, index


class Closure:
    def __init__(self, params, body, env):
        self.params, self.body, self.env = params, body, env


JS_TOKEN_RE = re.compile(r"""
    (?P<ws>\s+|//[^\n]*|/\*.*?\*/)
  | (?P<num>(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)
  | (?P<str>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`)
  | (?P<id>[A-Za-z_$][\w$]*)
  | (?P<op>=>|===|!==|\?\?|\|\||&&|[-+*/(){}\[\],.:?!])
""", re.S | re.X)
SETTING_ID_RE = re.compile(r"(c|e4|h|x):\S+")
JS_STATEMENT_WORDS = {"const", "let", "var", "return", "if", "for", "while", "switch", "function"}


def js_tokens(text):
    out, i = [], 0
    while i < len(text):
        m = JS_TOKEN_RE.match(text, i)
        if not m:
            raise CatalogueError(f"cannot read {text[i:i + 40]!r}")
        i = m.end()
        if m.lastgroup != "ws":
            out.append((m.lastgroup, m.group()))
    return out


class JsParser:
    """Tokens to a tree of tuples: ("lit", v) ("id", name) ("arr", [..]) ("obj", [(key, node)]) ("member", o, name)
    ("index", o, i) ("call", f, [args]) ("un", op, a) ("bin", op, a, b) ("cond", c, a, b) ("arrow", [params], body)"""

    def __init__(self, text):
        self.t = js_tokens(text)
        self.i = 0

    def peek(self, k=0):
        return self.t[self.i + k] if self.i + k < len(self.t) else ("end", "")

    def take(self, value=None):
        tok = self.peek()
        if value is not None and tok[1] != value:
            raise CatalogueError(f"expected {value!r}, found {tok[1]!r}")
        self.i += 1
        return tok

    def parse(self):
        node = self.expr()
        if self.peek()[0] != "end":
            raise CatalogueError(f"unexpected {self.peek()[1]!r}")
        return node

    def expr(self):
        c = self.binary(0)
        if self.peek()[1] == "?":
            self.take()
            a = self.expr()
            self.take(":")
            return ("cond", c, a, self.expr())
        return c

    LEVELS = (("??", "||"), ("&&",), ("===", "!=="), ("+", "-"), ("*", "/"))

    def binary(self, level):
        if level == len(self.LEVELS):
            return self.unary()
        a = self.binary(level + 1)
        while self.peek()[0] == "op" and self.peek()[1] in self.LEVELS[level]:
            op = self.take()[1]
            a = ("bin", op, a, self.binary(level + 1))
        return a

    def unary(self):
        if self.peek()[0] == "op" and self.peek()[1] in ("-", "!", "+"):
            op = self.take()[1]
            return ("un", op, self.unary())
        return self.postfix()

    def postfix(self):
        a = self.primary()
        while True:
            v = self.peek()[1]
            if self.peek()[0] != "op":
                return a
            if v == ".":
                self.take()
                kind, name = self.take()
                if kind != "id":
                    raise CatalogueError(f"expected a name after '.', found {name!r}")
                a = ("member", a, name)
            elif v == "[":
                self.take()
                a = ("index", a, self.expr())
                self.take("]")
            elif v == "(":
                self.take()
                a = ("call", a, self.items(")"))
            else:
                return a

    def items(self, close):
        out = []
        while self.peek()[1] != close or self.peek()[0] != "op":
            out.append(self.expr())
            if self.peek()[1] == ",":
                self.take()
            elif self.peek()[1] != close:
                raise CatalogueError(f"expected ',' or {close!r}, found {self.peek()[1]!r}")
        self.take(close)
        return out

    def arrow_ahead(self):
        """At '(': whether this is the parameter list of an arrow function."""
        depth, k = 0, 0
        while True:
            kind, v = self.peek(k)
            if kind == "end":
                return False
            if kind == "op" and v in "([{":
                depth += 1
            elif kind == "op" and v in ")]}":
                depth -= 1
                if depth == 0:
                    return self.peek(k + 1)[1] == "=>"
            k += 1

    def primary(self):
        kind, v = self.take()
        if kind == "num":
            return ("lit", float(v) if re.search(r"[.eE]", v) else int(v))
        if kind == "str":
            try:
                return ("lit", js_string(v))
            except ValueError as e:
                raise CatalogueError(f"{v[:40]}: {e}") from None
        if kind == "id":
            if v in ("true", "false"):
                return ("lit", v == "true")
            if v in ("null", "undefined"):
                return ("lit", None)
            if v in JS_STATEMENT_WORDS:
                raise CatalogueError(f"a statement ({v}), not an expression")
            if self.peek()[1] == "=>":
                self.take()
                return ("arrow", [v], self.expr())
            return ("id", v)
        if v == "(":
            self.i -= 1
            if self.arrow_ahead():
                self.take("(")
                params = []
                while self.peek()[1] != ")":
                    params.append(self.take()[1])
                    if self.peek()[1] == ",":
                        self.take()
                self.take(")")
                self.take("=>")
                return ("arrow", params, self.expr())
            self.take("(")
            a = self.expr()
            self.take(")")
            return a
        if v == "[":
            return ("arr", self.items("]"))
        if v == "{":
            members = []
            while self.peek()[1] != "}" or self.peek()[0] != "op":
                kkind, key = self.take()
                if kkind == "str":
                    key = js_string(key)
                elif kkind not in ("id", "num"):
                    raise CatalogueError(f"cannot read the object key {key!r}")
                if self.peek()[1] == ":":
                    self.take()
                    members.append((key, self.expr()))
                elif kkind == "id":
                    members.append((key, ("id", key)))  # { value } is { value: value }
                else:
                    raise CatalogueError(f"expected ':' after {key!r}")
                if self.peek()[1] == ",":
                    self.take()
                elif self.peek()[1] != "}":
                    raise CatalogueError(f"expected ',' or '}}' after {key!r}, found {self.peek()[1]!r}")
            self.take("}")
            return ("obj", members)
        raise CatalogueError(f"unexpected {v!r}")


def js_truthy(v):
    """JavaScript's truth of a value read here: [] and {} are true, unlike in Python."""
    return bool(v) or isinstance(v, (list, dict))


def entry_table(v):
    """Whether v is an object of entries keyed by setting id (the only thing a run-time ?: may choose between)."""
    return isinstance(v, dict) and all(
        isinstance(k, str) and SETTING_ID_RE.fullmatch(k) and isinstance(e, dict) for k, e in v.items())


def plugin_enums():
    """{enum name: [keys in order]} from the ENUM(...) lines of plugin Config/enums.hpp"""
    text = strip_js_comments(strip_defines((C_CONFIG_DIR / "enums.hpp").read_text()))
    return {m.group(1): [k.strip() for k in m.group(2).split(",") if k.strip()]
            for m in re.finditer(r"\bENUM\(\s*(\w+)\s*,([^)]*)\)", text)}


class RegFile:
    """One Reg*.qml: its root object's properties and functions, evaluated when asked for."""

    def __init__(self, path, enums):
        self.path, self.enums = path, enums
        self.id = None
        self.props, self.funcs, self.cache = {}, {}, {}
        text = path.read_text()
        sc = Scanner(text)
        while True:  # imports and pragmas, then `Type {`
            sc.skip_ws()
            m = re.compile(r"(?:import|pragma)\b[^\n]*").match(text, sc.i)
            if not m:
                break
            sc.i = m.end()
        m = re.compile(r"[\w.]+\s*\{").match(text, sc.i)
        if not m:
            raise CatalogueError(f"{path.name}: no root object")
        sc.i = m.end()
        while True:
            sc.skip_ws()
            if sc.eof():
                raise CatalogueError(f"{path.name}: the root object does not end")
            if text[sc.i] == "}":
                return
            m = PROP_RE.match(text, sc.i)
            if m:
                sc.i = m.end()
                if text[sc.i] == ":":
                    sc.i += 1
                    self.props[m.group(2)] = sc.read_expr(stop_at_newline=True)
                continue
            m = re.compile(r"function\s+(\w+)\s*\(").match(text, sc.i)
            if m:
                sc.i = m.end() - 1
                j = sc.i
                sc.skip_balanced()
                params = [p.split(":")[0].strip() for p in text[j + 1:sc.i - 1].split(",") if p.strip()]
                j = text.index("{", sc.i)
                sc.i = j
                sc.skip_balanced()
                self.funcs[m.group(1)] = (params, text[j + 1:sc.i - 1])
                continue
            m = re.compile(r"id\s*:\s*(\w+)").match(text, sc.i)
            if m:
                self.id = m.group(1)
                sc.i = m.end()
                continue
            raise CatalogueError(f"{path.name}: cannot read {text[sc.i:sc.i + 50]!r}")

    def prop(self, name):
        if name not in self.cache:
            if name not in self.props:
                raise CatalogueError(f"{self.path.name}: no property {name}")
            text = self.props[name]
            block = re.match(r"\{\s*(\w+)\b", strip_js_comments(text))
            if re.match(r"[\w.]+\s*\{", text) or (block and block.group(1) in JS_STATEMENT_WORDS):
                self.cache[name] = Runtime(f"{name} (a QML object or a binding with statements)")
            else:
                try:
                    self.cache[name] = self.ev(JsParser(text).parse(), {})
                except CatalogueError as e:
                    raise CatalogueError(f"{self.path.name}: {name}: {e}") from None
        return self.cache[name]

    def call(self, name, args):
        if name not in self.funcs:
            raise CatalogueError(f"no function {name}")
        params, body = self.funcs[name]
        m = re.fullmatch(r"\s*return\b(.*?);?\s*", strip_js_comments(body), re.S)
        if not m:
            raise CatalogueError(f"function {name} is more than one return statement")
        return self.ev(JsParser(m.group(1)).parse(), dict(zip(params, args)))

    def ev(self, node, env):
        kind = node[0]
        if kind == "lit":
            return node[1]
        if kind == "id":
            name = node[1]
            if name in env:
                return env[name]
            if name == self.id:
                return self
            if name in ("Tr", "Object"):
                return name
            if name in self.enums:
                return ("enum", name)
            return Runtime(name)
        if kind == "arr":
            return [self.ev(n, env) for n in node[1]]
        if kind == "obj":
            return {str(k): self.ev(n, env) for k, n in node[1]}
        if kind == "arrow":
            return Closure(node[1], node[2], env)
        if kind == "un":
            a = self.ev(node[2], env)
            if isinstance(a, Runtime):
                return a
            if node[1] == "!":
                return not js_truthy(a)
            if isinstance(a, bool) or not isinstance(a, (int, float)):
                raise CatalogueError(f"unary {node[1]} on {a!r}")
            return -a if node[1] == "-" else a
        if kind == "bin":
            op = node[1]
            a = self.ev(node[2], env)
            if isinstance(a, Runtime):
                return a
            if op in ("??", "||", "&&"):
                if op == "??":
                    return a if a is not None else self.ev(node[3], env)
                return a if js_truthy(a) == (op == "||") else self.ev(node[3], env)
            b = self.ev(node[3], env)
            if isinstance(b, Runtime):
                return b
            if op in ("===", "!=="):
                return (type(a) is type(b) and a == b) == (op == "===")
            both_num = all(isinstance(x, (int, float)) and not isinstance(x, bool) for x in (a, b))
            if op == "+" and isinstance(a, str) and isinstance(b, str):
                return a + b
            if not both_num:
                raise CatalogueError(f"{op} on {a!r} and {b!r}")
            if op == "/" and b == 0:
                raise CatalogueError(f"{a!r} / 0 is not a number JSON can hold")
            r = {"+": lambda: a + b, "-": lambda: a - b, "*": lambda: a * b, "/": lambda: a / b}[op]()
            return int(r) if isinstance(r, float) and r.is_integer() and op == "/" else r
        if kind == "cond":
            c = self.ev(node[1], env)
            if not isinstance(c, Runtime):
                return self.ev(node[2] if js_truthy(c) else node[3], env)
            a, b = self.ev(node[2], env), self.ev(node[3], env)
            if entry_table(a) and entry_table(b):
                return {**a, **b}  # an entry table that depends on the machine: list both sides
            return c
        if kind == "member":
            o = self.ev(node[1], env)
            return self.member(o, node[2])
        if kind == "index":
            o, i = self.ev(node[1], env), self.ev(node[2], env)
            if isinstance(o, Runtime) or isinstance(i, Runtime):
                return o if isinstance(o, Runtime) else i
            if isinstance(o, dict) and isinstance(i, str):
                if i not in o:
                    raise CatalogueError(f"no key {i!r} in the object indexed")
                return o[i]
            if isinstance(o, list) and isinstance(i, int) and 0 <= i < len(o):
                return o[i]
            raise CatalogueError(f"cannot index {o!r} with {i!r}")
        if kind == "call":
            f = node[1]
            args = [self.ev(n, env) for n in node[2]]
            if f[0] != "member":
                fv = self.ev(f, env)
                if isinstance(fv, Runtime):
                    return fv
                raise CatalogueError("a call of something that is not a method")
            o, name = self.ev(f[1], env), f[2]
            if isinstance(o, Runtime):
                return o
            if o == "Tr" and name in ("mark", "markCtx", "tr"):
                # the English string is the catalogue's text (a context only tells translators apart)
                if not args or not isinstance(args[0], str):
                    raise CatalogueError(f"Tr.{name}() needs a string literal")
                return args[0]
            if o is self:
                return self.call(name, args)
            for a in args:
                if isinstance(a, Runtime):
                    return a
            if o == "Object" and name == "assign" and args and all(isinstance(a, dict) for a in args):
                out = {}
                for a in args:
                    out.update(a)
                return out
            if isinstance(o, list) and name == "concat":
                out = list(o)
                for a in args:
                    out.extend(a if isinstance(a, list) else [a])
                return out
            if isinstance(o, list) and name == "map" and len(args) == 1 and isinstance(args[0], Closure):
                c = args[0]
                return [self.ev(c.body, {**c.env, **dict(zip(c.params, (x, i)))}) for i, x in enumerate(o)]
            raise CatalogueError(f"cannot call .{name}() here")
        raise CatalogueError(f"cannot evaluate {kind}")

    def member(self, o, name):
        if isinstance(o, Runtime):
            return o
        if o is self:
            return self.prop(name)
        if isinstance(o, tuple) and o[0] == "enum":
            keys = self.enums[o[1]]
            if name not in keys:
                raise CatalogueError(f"{o[1]}.{name} is not in plugin Config/enums.hpp")
            return EnumValue(o[1], name, keys.index(name))
        if isinstance(o, dict):
            return o.get(name)
        if isinstance(o, list) and name == "length":
            return len(o)
        raise CatalogueError(f"cannot read .{name} of {o!r}")


CATALOGUE = II / "scripts/caelestia4/settings-catalogue.json"
# Reg tables Registry.qml does not merge (no row, no page reset) but that are options all the same (RegNetwork.qml)
CATALOGUE_TABLES = ("entries", "editedElsewhere")
CATALOGUE_TYPES = {"bool", "int", "real", "string", "enum", "duration", "list", "map", "path", "font", "colour", "icon"}
CATALOGUE_APPLIES = {"now", "nextLock", "appRestart", "relogin", "rebuild"}


# QFont::Weight (qfont.h), for the font weights the plugin's defaults name
QFONT_WEIGHTS = {"Thin": 100, "ExtraLight": 200, "Light": 300, "Normal": 400, "Medium": 500, "DemiBold": 600,
                 "Bold": 700, "ExtraBold": 800, "Black": 900}


def enum_key(keys, value, where):
    """A Caelestia enum value as shell.json holds it: the key. A Reg file may give the number QML sees."""
    if isinstance(value, bool) or not isinstance(value, int):
        return value
    if not 0 <= value < len(keys):
        raise CatalogueError(f"{where}: {value} is not a value of the enum ({', '.join(keys)})")
    return keys[value]


def cpp_default(typ, text, enums):
    """A Caelestia default written as a plain C++ literal, as its JSON value; Ellipsis for anything else."""
    text = (text or "").strip()
    if typ == "bool" and text in ("true", "false"):
        return text == "true"
    if typ == "int" and re.fullmatch(r"-?\d+", text):
        return int(text)
    if typ == "int" and text.startswith("QFont::") and text[7:] in QFONT_WEIGHTS:
        return QFONT_WEIGHTS[text[7:]]
    m = re.fullmatch(r"static_cast<int>\(\s*(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)\s*\)", text)
    if typ == "int" and m and float(m.group(2)):
        return int(float(m.group(1)) / float(m.group(2)))  # the cast drops the fraction
    if typ == "qreal" and re.fullmatch(r"-?\d+(\.\d+)?", text):
        return float(text) if "." in text else int(text)
    if typ == "QString":
        if text in ('""', "{}"):
            return ""
        m = re.fullmatch(r'u"((?:[^"\\]|\\.)*)"_s', text)
        if m:
            return json.loads('"' + m.group(1) + '"')
    if typ in enums:
        m = re.fullmatch(re.escape(typ) + r"::(\w+)", text)
        if m and m.group(1) in enums[typ]:
            return m.group(1)
    return Ellipsis


def plain(value, store, where):
    """A registry value as JSON data: an enum value as the store keeps it; a run-time value stops the generator."""
    if isinstance(value, Runtime):
        raise CatalogueError(f"{where}: {value.what} is only known to the running shell")
    if isinstance(value, EnumValue):
        return value.key if store == "c" else value.index
    if isinstance(value, list):
        return [plain(v, store, where) for v in value]
    if isinstance(value, dict):
        return {k: plain(v, store, where) for k, v in value.items()}
    if value is None or isinstance(value, (bool, int, float, str)):
        return value
    raise CatalogueError(f"{where}: {value!r} is not data")


def catalogue_entry(sid, raw, e4, c, enums):
    store, key = sid.split(":", 1)
    if isinstance(raw, Runtime):
        raise CatalogueError(f"{sid}: the entry depends on {raw.what}, which is only known to the running shell")
    if not isinstance(raw, dict):
        raise CatalogueError(f"{sid}: not an object")

    def field(name, check, what):
        if raw.get(name) is None:
            return None
        v = raw[name]
        # `requires` holds a value of another setting: an enum value is written the way that one's store keeps it
        other = v.get("id") if name == "requires" and isinstance(v, dict) else None
        v = plain(v, other.split(":")[0] if isinstance(other, str) else store, f"{sid}.{name}")
        if not check(v):
            raise CatalogueError(f"{sid}.{name}: expected {what}, found {json.dumps(v)[:60]}")
        return v

    def is_num(v):
        return isinstance(v, (int, float)) and not isinstance(v, bool)

    def is_str(v):
        return isinstance(v, str)

    def is_options(v):
        return isinstance(v, list) and all(isinstance(o, dict) and "value" in o and is_str(o.get("label")) for o in v)

    out = {"id": sid, "store": store, "key": key}
    for name, check, what in (
            ("route", lambda v: is_str(v) and v, "a route"),
            ("section", is_str, "a string"),
            ("title", lambda v: is_str(v) and v, "a title"),
            ("desc", is_str, "a string"),
            ("keywords", lambda v: isinstance(v, list) and all(is_str(k) for k in v), "a list of strings"),
            ("type", lambda v: v in CATALOGUE_TYPES, "one of " + ", ".join(sorted(CATALOGUE_TYPES))),
            ("unit", is_str, "a string"),
            ("scale", is_num, "a number"),
            ("min", is_num, "a number"),
            ("max", is_num, "a number"),
            ("step", is_num, "a number"),
            ("options", is_options, "[{value, label}]"),
            ("applies", lambda v: v in CATALOGUE_APPLIES, "one of " + ", ".join(sorted(CATALOGUE_APPLIES))),
            ("advanced", lambda v: isinstance(v, bool), "true or false"),
            ("validate", is_str, "a regexp string"),
            ("requires", lambda v: isinstance(v, dict) and is_str(v.get("id")) and "value" in v, "{id, value}"),
            ("mirrors", lambda v: isinstance(v, list) and all(is_str(k) for k in v), "a list of ids"),
            ("shownBy", is_str, "an id")):
        v = field(name, check, what)
        if v is not None:
            out[name] = [{"value": o["value"], "label": o["label"]} for o in v] if name == "options" else v
    for name in ("route", "title"):
        if name not in out:
            raise CatalogueError(f"{sid}: needs a {name}")
    if "validate" in out:
        try:  # settings.py checks values with Python's re: the pattern must mean the same there
            re.compile(out["validate"])
        except re.error as e:
            raise CatalogueError(f"{sid}.validate: Python cannot read this regexp ({e})") from None
    ctype = c[key][0] if store == "c" and key in c else None
    if ctype in enums:
        for o in out.get("options", []):
            o["value"] = enum_key(enums[ctype], o["value"], f"{sid}.options")
    if out.get("type") == "enum" and "options" not in out and ctype in enums:
        out["options"] = [{"value": k, "label": k} for k in enums[ctype]]  # the page lists the enum itself
    # the default: the registry's own, else end-4's (Config.qml), else a Caelestia default that is a plain literal
    default = Ellipsis
    if raw.get("default") is not None:
        if not isinstance(raw["default"], Runtime):
            default = plain(raw["default"], store, f"{sid}.default")
    elif store == "e4" and key in e4 and e4[key][1] is not Ellipsis and e4[key][1] is not None:
        default = e4[key][1]
    elif ctype is not None:
        default = cpp_default(ctype, c[key][1], enums)
    if default is not Ellipsis:
        out["default"] = default
    return out


def catalogue_text(e4, c):
    """The catalogue file's text. Raises CatalogueError for anything the Reg files hold that cannot be read here."""
    enums = plugin_enums()
    entries = {}
    # `shownBy`: the option's row in Nexus is another (x:) entry, whose limits are in the page, not in this entry.
    # settings.py refuses to write such an option. Some are named in the Reg files, the rest in Registry.qml's rowInfo
    row_info = RegFile(REGISTRY / "Registry.qml", enums).prop("rowInfo") if (REGISTRY / "Registry.qml").exists() else {}
    if not isinstance(row_info, dict):
        raise CatalogueError("Registry.qml: rowInfo is not an object that can be read here")
    for f in sorted(REGISTRY.glob("Reg*.qml")):
        if f.name == "Registry.qml":  # it merges the others; its rowInfo is read below
            continue
        reg = RegFile(f, enums)
        if "entries" not in reg.props:
            raise CatalogueError(f"{f.name}: no entries property")
        for table in CATALOGUE_TABLES:
            if table not in reg.props:
                continue
            rows = reg.prop(table)
            if not isinstance(rows, dict):
                raise CatalogueError(f"{f.name}: {table} is not an object of entries that can be read here")
            for sid, raw in rows.items():
                if not SETTING_ID_RE.fullmatch(sid):
                    raise CatalogueError(f"{f.name}: {sid!r} is not a setting id")
                if sid in entries:
                    raise CatalogueError(f"{f.name}: {sid} is declared twice")
                if isinstance(raw, dict) and isinstance(row_info.get(sid), dict) and "shownBy" in row_info[sid]:
                    raw = {"shownBy": row_info[sid]["shownBy"], **raw}  # as Registry.qml: the entry's own field wins
                entries[sid] = catalogue_entry(sid, raw, e4, c, enums)
    seen = registry_ids()
    if set(entries) != seen:  # the evaluator and the coverage check must see the same ids, or one of them is wrong
        diff = sorted(set(entries) ^ seen)
        raise CatalogueError(f"{len(diff)} id(s) read by only one of the two parsers: {', '.join(diff[:8])}")
    for sid, e in sorted(entries.items()):
        if "shownBy" in e and e["shownBy"] not in entries:
            raise CatalogueError(f"{sid}.shownBy: {e['shownBy']} is not a registry id")
        if "requires" not in e:
            continue
        other = e["requires"]["id"]
        if other not in entries:
            raise CatalogueError(f"{sid}.requires: {other} is not a registry id")
        otype = c[other[2:]][0] if other.startswith("c:") and other[2:] in c else None
        if otype in enums:
            e["requires"]["value"] = enum_key(enums[otype], e["requires"]["value"], f"{sid}.requires")
    # end-4 keys that follow a Caelestia key (ServiceLoader.end4Wanted; --check-mirrors keeps ignored.json in step)
    ign = ignored()
    mirrored = {}
    for path in sorted(end4_wanted()):
        m = re.search(r"Synced from (c:[\w.]+) \(ServiceLoader\)", ign.get("e4:" + path, ""))
        if not m:
            raise CatalogueError(f"e4:{path} is in ServiceLoader.end4Wanted, but ignored.json does not name its "
                                 "Caelestia key (run --check-mirrors)")
        mirrored["e4:" + path] = m.group(1)

    def line(v):
        return json.dumps(v, ensure_ascii=False, sort_keys=False)

    out = ["{",
           '"_comment": "caelestia4: GENERATED by tools/nexus-coverage.py --emit-catalogue from the Nexus registry '
           '(modules/caelestia/nexus/registry). Do not edit: run the script again (CI checks it with '
           '--check-catalogue). Read by scripts/caelestia4/settings.py.",',
           '"version": 1,',
           '"entries": [']
    out.append(",\n".join(line(entries[sid]) for sid in sorted(entries)))
    out.append("],")
    out.append('"mirrored": ' + json.dumps(mirrored, ensure_ascii=False, indent=1, sort_keys=True) + ",")
    out.append('"ignored": ' + json.dumps(dict(sorted(ign.items())), ensure_ascii=False, indent=1) + "")
    out.append("}")
    return "\n".join(out) + "\n"


def defaults_js(e4):
    defaults = {k: v for k, (_, v) in sorted(e4.items()) if v is not Ellipsis and v is not None}
    body = json.dumps(defaults, indent=4, ensure_ascii=False)
    return ("// caelestia4: GENERATED by tools/nexus-coverage.py --emit-defaults from modules/common/Config.qml.\n"
            "// Do not edit: run the script again after changing Config.qml (CI checks it with --check-defaults).\n"
            ".pragma library\n\n"
            f"var defaults = {body};\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--strict", action="store_true")
    ap.add_argument("--emit-defaults", action="store_true")
    ap.add_argument("--check-defaults", action="store_true")
    ap.add_argument("--check-mirrors", action="store_true")
    ap.add_argument("--emit-catalogue", action="store_true")
    ap.add_argument("--check-catalogue", action="store_true")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()

    e4 = e4_options()
    c, unresolved = c_options()
    rc = 0
    if unresolved:
        # the options under these are left out of every count below: fix the parser
        print(f"nexus-coverage: ERROR: {len(unresolved)} Caelestia subobject(s) of an unknown class:", file=sys.stderr)
        for u in unresolved:
            print("  c:" + u, file=sys.stderr)
        if a.strict:
            rc = 1

    if a.emit_defaults:
        DEFAULTS_JS.write_text(defaults_js(e4))
        print(f"nexus-coverage: wrote {DEFAULTS_JS.relative_to(ROOT)} ({len(e4)} options)")
    if a.check_defaults:
        if not DEFAULTS_JS.exists() or DEFAULTS_JS.read_text() != defaults_js(e4):
            print(f"nexus-coverage: {DEFAULTS_JS.relative_to(ROOT)} is stale: run tools/nexus-coverage.py --emit-defaults")
            rc = 1
        else:
            print("nexus-coverage: E4Defaults.js is up to date")
    if a.check_mirrors:
        errors, n = check_mirrors(e4, registry_ids(), ignored())
        for e in errors:
            print("nexus-coverage: " + e)
        if errors:
            rc = 1
        else:
            print(f"nexus-coverage: the {n} settings kept in shell.json and config.json follow their Caelestia key")
    if a.emit_catalogue or a.check_catalogue:
        rel = CATALOGUE.relative_to(ROOT)
        try:
            text = catalogue_text(e4, c)
        except CatalogueError as e:
            # nothing is left out quietly: an entry this cannot read is fixed here or in the Reg file
            print(f"nexus-coverage: ERROR: the settings catalogue cannot be made: {e}", file=sys.stderr)
            return 1
        if a.emit_catalogue:
            CATALOGUE.write_text(text)
            print(f"nexus-coverage: wrote {rel} ({text.count(chr(10) + '{\"id\"')} entries)")
        elif not CATALOGUE.exists() or CATALOGUE.read_text() != text:
            print(f"nexus-coverage: {rel} is stale: run tools/nexus-coverage.py --emit-catalogue")
            rc = 1
        else:
            print("nexus-coverage: settings-catalogue.json is up to date")
    if (a.emit_defaults or a.check_defaults or a.check_mirrors or a.emit_catalogue or a.check_catalogue) and not a.strict:
        return rc
    if a.list:
        for k, (t, v) in sorted(e4.items()):
            print(f"e4:{k}\t{t}\t{'<computed>' if v is Ellipsis else json.dumps(v, ensure_ascii=False)[:80]}")
        for k, (t, v) in sorted(c.items()):
            print(f"c:{k}\t{t}\t{v}")
        return rc

    all_ids = {"e4:" + k for k in e4} | {"c:" + k for k in c}
    reg = registry_ids()
    ign = ignored()
    covered = all_ids & reg
    ignored_ids = {i for i in all_ids - covered if any(fnmatch.fnmatchcase(i, p) for p in ign)}
    missing = sorted(all_ids - covered - ignored_ids)
    unknown = sorted(i for i in reg if i.split(":", 1)[0] in ("c", "e4") and i not in all_ids)

    for store, n in (("e4", len(e4)), ("c", len(c))):
        cov = sum(1 for i in covered if i.startswith(store + ":"))
        ig = sum(1 for i in ignored_ids if i.startswith(store + ":"))
        print(f"{store}: {n} options, {cov} in the registry, {ig} ignored, {n - cov - ig} missing")
    print(f"h: {sum(1 for i in reg if i.startswith('h:'))} in the registry, x: {sum(1 for i in reg if i.startswith('x:'))}")

    if unknown:
        print(f"\nRegistry ids that are not options ({len(unknown)}):")
        for i in unknown:
            print("  " + i)
    if missing:
        print(f"\nMissing ({len(missing)}):")
        groups = {}
        for i in missing:
            store, path = i.split(":", 1)
            groups.setdefault(f"{store}:{path.split('.')[0]}", []).append(i)
        for g, ids in sorted(groups.items()):
            print(f"  {g} ({len(ids)})")
            for i in ids:
                print("    " + i)
    if a.strict and (missing or unknown):
        rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main())
