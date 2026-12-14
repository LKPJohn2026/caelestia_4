.pragma library
// caelestia4: these are the Nexus settings that affect the two local simulations.
// Count changes even when a setting is switched back before the next click.
function update(previous, ai, review) {
    if (previous && previous.ai === ai && previous.review === review) return previous;
    return { ai: ai, review: review, revision: previous ? previous.revision + 1 : 1 };
}

function refusal(current, revision) {
    if (!current || (current.ai !== 1 && current.ai !== 2)) return "ai-off";
    if (current.review !== true) return "review-off";
    if (revision !== current.revision) return "policy-changed";
    return "";
}
