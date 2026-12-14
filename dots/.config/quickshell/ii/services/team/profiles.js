.pragma library
// caelestia4: discovery is just data. Give each caller its own copies, including
// the permission list. Neither simulation can read a file or run a command.
function list() {
    return ["fake-a", "fake-b"].map(id => ({
        providerId: id, revision: 1, transport: "fake", locality: "local",
        permissions: ["read-brief"]
    }));
}

// This route is separate from Single's selected model. The caller supplies a
// keyring revision that also changes on account replacement or removal.
function managed() {
    return { providerId: "mistral", model: "mistral-medium-3-5", locality: "remote",
        endpoint: "https://api.mistral.ai/v1/chat/completions", account: "mistral" };
}

function usable(route, current) {
    return current && current.model === route.model && current.endpoint === route.endpoint
        && current.account === route.account && Number.isSafeInteger(current.revision)
        && typeof current.key === "string" && /^[!-~]{1,4096}$/.test(current.key);
}
