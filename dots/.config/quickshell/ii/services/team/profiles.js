.pragma library
// caelestia4: discovery is just data. Give each caller its own copies, including
// the permission list. Neither simulation can read a file or run a command.
function list() {
    return ["fake-a", "fake-b"].map(id => ({
        providerId: id, revision: 1, transport: "fake", locality: "local",
        permissions: ["read-brief"]
    }));
}
