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

// Both profiles use the same one-message, tool-free chat completion contract.
// Provider names, endpoints and models never come from the draft or a reply.
function paired() {
    return [managed(), { providerId: "gemini", model: "gemini-3.5-flash-lite", locality: "remote",
        endpoint: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", account: "gemini" }];
}

function local() {
    return { providerId: "ollama", model: "qwen3.5:2b", locality: "local",
        endpoint: "http://127.0.0.1:11434/api/chat" };
}
