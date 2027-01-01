#!/usr/bin/env python3
"""caelestia4: what a refused power action can say, for the phase "toasts" of run.sh: every title of
SessionCommands.refused() with every reason, in English and each language of tools/i18n, as JSON:
[{"lang", "title", "message"}, ...]"""
import glob, itertools, json, os, re, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../.."))


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


src = read(os.path.join(ROOT, "dots/.config/quickshell/ii/modules/caelestia/adapters/SessionCommands.qml"))
src = src[src.index("function refused("):]
titles, reasons = ([json.loads(text) for text in re.findall(r'\bTr\.tr\(("[^"]*")\)', line)]
                   for line in (re.search(rf"const {name} = .*", src).group() for name in ("title", "reason")))
if len(titles) != 3 or len(reasons) != 4:
    sys.exit(f"texts.py: refused() has {len(titles)} titles and {len(reasons)} reasons, not 3 and 4")

catalogues = {"en_US": {text: text for text in titles + reasons}}
for po in sorted(glob.glob(os.path.join(ROOT, "tools/i18n/caelestia-*.po"))):
    found = re.findall(r'^msgid (".*")\nmsgstr (".*")$', read(po), re.M)
    catalogues[os.path.basename(po)[len("caelestia-"):-len(".po")]] = {json.loads(a): json.loads(b) for a, b in found}
# A text without a translation stops here
print(json.dumps([{"lang": lang, "title": own[title], "message": own[reason]}
                  for lang, own in catalogues.items() for title, reason in itertools.product(titles, reasons)],
                 ensure_ascii=False))
