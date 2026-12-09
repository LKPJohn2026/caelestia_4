.pragma library
// caelestia4: /key in the Anime tab, one command for every image source that takes an API key (it replaced
// /wallhavenkey and /gelboorukey). It sets the key of the source chosen with /mode, or of the source named first:
//   /key <api_key>                       the current source (Wallhaven)
//   /key <api_key> <user_id>             the current source (Gelbooru needs both)
//   /key gelbooru <api_key> <user_id>    a named source, whatever /mode is
//   /key  or  /key gelbooru              clears that source's key
// Pure: it only reads the words, the caller (Anime.qml) saves to the keyring and says what happened. Never puts the
// key itself in a message.

// The sources that take a key, and what each one needs
const SOURCES = {
    "wallhaven": { "name": "Wallhaven", "needsUser": false },
    "gelbooru": { "name": "Gelbooru", "needsUser": true },
};

function names() {
    return Object.keys(SOURCES).map(k => SOURCES[k].name);
}

function sourceName(provider) {
    return SOURCES[provider]?.name ?? "";
}

// args: the words after /key (already split on whitespace). current: Booru.currentProvider.
// Returns { action, provider, apiKey, userId }:
//   "set"         save apiKey (and userId) for provider
//   "clear"       remove provider's key
//   "usage"       provider needs a user ID and none was given
//   "unsupported" provider (the current one) takes no key
function parse(args, current) {
    const words = (args ?? []).map(w => String(w).trim()).filter(w => w.length > 0);
    let provider = String(current ?? "").toLowerCase();
    // a leading source name picks that source; a key never looks like one of these names
    if (words.length > 0 && Object.prototype.hasOwnProperty.call(SOURCES, words[0].toLowerCase())) {
        provider = words.shift().toLowerCase();
    }
    if (!Object.prototype.hasOwnProperty.call(SOURCES, provider))
        return { "action": "unsupported", "provider": provider, "apiKey": "", "userId": "" };
    if (words.length === 0)
        return { "action": "clear", "provider": provider, "apiKey": "", "userId": "" };
    const apiKey = words[0];
    const userId = words.length > 1 ? words[1] : "";
    if (SOURCES[provider].needsUser && userId.length === 0)
        return { "action": "usage", "provider": provider, "apiKey": "", "userId": "" };
    return { "action": "set", "provider": provider, "apiKey": apiKey, "userId": SOURCES[provider].needsUser ? userId : "" };
}
