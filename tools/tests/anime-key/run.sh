#!/usr/bin/env bash
# caelestia4: /key in the Anime tab (modules/caelestia/assistant/animeKey.js): one command for every image source with
# an API key, replacing /wallhavenkey and /gelboorukey. Offline, node only (CI=true: missing node is a failure).
# Usage: tools/tests/anime-key/run.sh (from the repo root)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "anime-key tests: OK"; exit 0
fi
node - <<'JS'
const fs = require("fs"), assert = require("assert");
const II = "dots/.config/quickshell/ii/";
const src = fs.readFileSync(II + "modules/caelestia/assistant/animeKey.js", "utf8");
assert.ok(src.startsWith(".pragma library\n"), "a .pragma library");
assert.ok(!/^\s*\.import\b|\brequire\(/m.test(src), "imports nothing");
const K = new Function(src.replace(/^\.pragma library\s*/, "") + "\nreturn { parse, names, sourceName };")();
const eq = (args, cur, want) => assert.deepStrictEqual(K.parse(args, cur), want, JSON.stringify([args, cur]));
const r = (action, provider, apiKey = "", userId = "") => ({ action, provider, apiKey, userId });
// the current source
eq(["abc123"], "wallhaven", r("set", "wallhaven", "abc123"));
eq(["abc123", "extra"], "wallhaven", r("set", "wallhaven", "abc123"));       // Wallhaven takes no user ID
eq(["k", "42"], "gelbooru", r("set", "gelbooru", "k", "42"));
eq(["k"], "gelbooru", r("usage", "gelbooru"));                              // Gelbooru needs both
eq([], "wallhaven", r("clear", "wallhaven"));
eq([], "gelbooru", r("clear", "gelbooru"));
eq(["  ", ""], "gelbooru", r("clear", "gelbooru"));                         // blank words are no words
// a named source wins over /mode, any case
eq(["gelbooru", "k", "42"], "wallhaven", r("set", "gelbooru", "k", "42"));
eq(["Wallhaven", "abc"], "danbooru", r("set", "wallhaven", "abc"));
eq(["GELBOORU"], "yandere", r("clear", "gelbooru"));
eq(["gelbooru", "k"], "wallhaven", r("usage", "gelbooru"));
// a source without keys
eq(["abc"], "danbooru", r("unsupported", "danbooru"));
eq([], "yandere", r("unsupported", "yandere"));
eq(["abc"], undefined, r("unsupported", ""));
eq(["__proto__", "x"], "danbooru", r("unsupported", "danbooru"));           // no prototype names
eq(["abc"], "constructor", r("unsupported", "constructor"));
assert.deepStrictEqual(K.names(), ["Wallhaven", "Gelbooru"]);
assert.strictEqual(K.sourceName("gelbooru"), "Gelbooru");
assert.strictEqual(K.sourceName("danbooru"), "");
// the wiring: /key is the only key command, the old ones are gone everywhere (code and translations)
const anime = fs.readFileSync(II + "modules/caelestia/assistant/Anime.qml", "utf8");
assert.ok(/import "animeKey\.js" as AnimeKey/.test(anime));
assert.ok(/name: "key",/.test(anime));
for (const f of ["modules/caelestia/assistant/Anime.qml", "services/Booru.qml", "translations/vi_VN.json"]) {
    const t = fs.readFileSync(II + f, "utf8");
    assert.ok(!/\/(wallhavenkey|gelboorukey)\b/.test(t), f + " still names an old command");
}
// the key is never put in a message: every addSystemMessage in /key's handler uses fixed text and the source name
const handler = anime.slice(anime.indexOf('name: "key"'), anime.indexOf('name: "safe"'));
assert.ok(!/addSystemMessage\([^;]*r\.(apiKey|userId)/.test(handler), "the key is never echoed");
console.log("anime-key tests: OK");
JS
