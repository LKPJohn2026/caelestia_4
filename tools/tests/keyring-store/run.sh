#!/usr/bin/env bash
# caelestia4: the API keys survive a change of language. The keyring entry used to be saved under a translated text; now
# always under the English one. KeyringStorage.qml and services/keyring/store.sh, as they are, against a stub secret-tool:
# an entry under an old text is read, its keys go into the new entry, and it is cleared only once that is saved whole.
# Isolation: a small shell of its own, env -i, a made-up HOME, the offscreen platform, stub secret-tool and busctl on
# PATH. The real keyring is never asked.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job. Prints "SMOKE OK" when all passed.
# Usage: tools/tests/keyring-store/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
II=$(cd "$here/../../../dots/.config/quickshell/ii" && pwd) || exit 2
for tool in qs jq python3 timeout; do
  command -v "$tool" >/dev/null || { echo "keyring-store: $tool is not installed"; exit 2; }
done
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-keyring-store.XXXXXX") || exit 2
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T"/{bin,home,run,db} "$T"/shell/{services/keyring,scripts/keyring,modules/common/functions}
chmod 700 "$T/run"
cp "$here/shell.qml" "$T/shell/"
cp "$II/services/KeyringStorage.qml" "$T/shell/services/"
cp "$II/services/keyring/store.sh" "$T/shell/services/keyring/"
cp "$II"/scripts/keyring/*.sh "$T/shell/scripts/keyring/"
cat >"$T/shell/services/Translation.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { function tr(t) { return "VI " + t; } }
QML
cat >"$T/shell/modules/common/Directories.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { property string scriptPath: Quickshell.shellPath("scripts") }
QML
# (a folder that is imported needs a type)
printf 'import QtQuick\nQtObject {}\n' | tee "$T/shell/modules/common/functions/Dummy.qml" >"$T/shell/Dummy.qml"
cat >"$T/bin/secret-tool" <<'PY'
#!/usr/bin/env python3
import json, os, sys
path = os.environ["DB"]
db = json.load(open(path)) if os.path.exists(path) else []
op, args = sys.argv[1], sys.argv[2:]
label = args.pop(0)[len("--label="):] if args[0].startswith("--label=") else ""
attributes = dict(zip(args[::2], args[1::2]))
match = [i for i in db if all(i["attributes"].get(k) == v for k, v in attributes.items())]
if op == "lookup":
    if not match: sys.exit(1)
    sys.stdout.write(match[0]["secret"])
elif op == "store":
    secret = sys.stdin.read()
    if os.environ.get("FAILSTORE"): sys.exit(1)
    if match: match[0].update(secret=secret, label=label, attributes=attributes)
    else: db.append({"attributes": attributes, "label": label, "secret": secret})
elif op == "clear":
    db = [i for i in db if i not in match]
json.dump(db, open(path, "w"), ensure_ascii=False)
PY
printf '#!/bin/sh\necho "b false"\n' >"$T/bin/busctl" # the keyring isn't locked
chmod +x "$T"/bin/*

VI='Để lưu trữ API key và các thông tin nhạy cảm khác' EN='For storing API keys and other sensitive information'
fail=0
db() { # db NAME [TEXT JSON...]: the keyring's entries before the run
  local name=$1 out='[]'
  shift
  while (($#)); do
    out=$(jq -c --arg t "$1" --arg s "$2" '. + [{attributes: {application: "illogical-impulse", explanation: $t}, label: "x", secret: $s}]' <<<"$out")
    shift 2
  done
  echo "$out" >"$T/db/$name"
}
run() { # run NAME SAVE [FAILSTORE]
  out=$(env -i PATH="$T/bin:$PATH" HOME="$T/home" XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen LANG=C.UTF-8 \
    QS_DISABLE_CRASH_HANDLER=1 DB="$T/db/$1" SAVE="$2" FAILSTORE="${3:-}" timeout 25 qs -p "$T/shell" --no-color 2>&1)
}
same() { # same WHAT GOT WANT: two JSON values
  if [[ -n $2 && $(jq -cS . <<<"$2" 2>/dev/null) == "$(jq -cS . <<<"$3")" ]]; then echo "ok: $1"
  else echo "FAIL: $1: got $2, wanted $3"; grep -E 'ERROR|WARN' <<<"$out" | head -5; fail=1; fi
}
said() { sed -n "s/^.*$1 //p" <<<"$out"; }
entries() { jq -c '[.[] | [.attributes.explanation, (.secret | fromjson)]]' "$T/db/$1"; }

db old "$VI" '{"apiKeys":{"gemini":"old","wallhaven":"w"}}'
run old 0
same "an entry under a translated text is read" "$(said LOADED)" '{"apiKeys":{"gemini":"old","wallhaven":"w"}}'
run old 1
want='{"apiKeys":{"gemini":"new1","mistral":"new2","wallhaven":"w"}}'
same "two saves in a row are both kept" "$(said AFTER)" "$want"
same "one entry is left, under the English text" "$(entries old)" "[[\"$EN\",$want]]"
run old 0
same "and is read again" "$(said LOADED)" "$want"

db both "$EN" '{"apiKeys":{"gemini":"e"}}' "$VI" '{"apiKeys":{"gemini":"v","gelbooru":{"apiKey":"g"}}}'
run both 1
want='{"apiKeys":{"gemini":"new1","mistral":"new2","gelbooru":{"apiKey":"g"}}}'
same "a key only the old entry had is taken over, in the shell" "$(said AFTER)" "$want"
same "and in the keyring" "$(entries both)" "[[\"$EN\",$want]]"

# the lookup by application alone gives the old entry, so the shell never saw the keys of the English one
db oldfirst "$VI" '{"apiKeys":{"gemini":"v"}}' "$EN" '{"apiKeys":{"gemini":"e","wallhaven":"w"}}'
run oldfirst 1
want='{"apiKeys":{"gemini":"new1","mistral":"new2","wallhaven":"w"}}'
same "a key only the English entry had is kept, in the shell" "$(said AFTER)" "$want"
same "and in the keyring" "$(entries oldfirst)" "[[\"$EN\",$want]]"

db refused "$VI" '{"apiKeys":{"gemini":"old"}}'
run refused 1 1
same "a refused save clears nothing" "$(entries refused)" "[[\"$VI\",{\"apiKeys\":{\"gemini\":\"old\"}}]]"

run none 1
same "with no entry yet, one is made" "$(entries none)" "[[\"$EN\",{\"apiKeys\":{\"gemini\":\"new1\",\"mistral\":\"new2\"}}]]"

((fail == 0)) && { echo "keyring-store tests: OK"; echo "SMOKE OK"; }
exit "$fail"
