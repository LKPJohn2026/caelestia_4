pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import Quickshell;
import Quickshell.Io;
import QtQuick;

/**
 * For storing sensitive data in the keyring.
 * Use this for small data only, since it stores a JSON of the contents directly and doesn't use a database.
 */
Singleton {
    id: root

    signal dataChanged()

    property bool loaded: false
    property var keyringData: ({})
    
    // caelestia4: these say which entry is ours, so they are never translated: with another text the keyring would
    // make a second entry instead of replacing the first
    readonly property var properties: ({
        "application": "illogical-impulse",
        "explanation": "For storing API keys and other sensitive information",
    })
    property string keyringLabel: Translation.tr("%1 Safe Storage").arg("illogical-impulse")

    function setNestedField(path, value) {
        if (!root.keyringData) root.keyringData = {};
        let keys = path;
        let obj = root.keyringData;
        let parents = [obj];

        // Traverse and collect parent objects
        for (let i = 0; i < keys.length - 1; ++i) {
            if (!obj[keys[i]] || typeof obj[keys[i]] !== "object") {
                obj[keys[i]] = {};
            }
            obj = obj[keys[i]];
            parents.push(obj);
        }

        // Set the value at the innermost key
        obj[keys[keys.length - 1]] = value;

        // Reassign each parent object from the bottom up to trigger change notifications
        for (let i = keys.length - 2; i >= 0; --i) {
            let parent = parents[i];
            let key = keys[i];
            // Shallow clone to change object identity (spread replaced with Object.assign)
            parent[key] = Object.assign({}, parent[key]);
        }

        // Finally, reassign root.keyringData to trigger top-level change
        root.keyringData = Object.assign({}, root.keyringData);

        saveKeyringData();
    }

    function fetchKeyringData() {
        // console.log("[KeyringStorage] Fetching keyring data...");
        // console.log("[KeyringStorage] getData command:'" + getData.command.join("' '") + "'");
        getData.running = true;
    }

    // caelestia4: a save asked for while one runs is done after it, with the data of then
    property bool saving: false
    property bool saveAgain: false

    function saveKeyringData() {
        if (root.saving) {
            root.saveAgain = true;
            return;
        }
        root.saving = true;
        saveData.exited = false;
        saveData.streamDone = false;
        saveData.stdinEnabled = true;
        saveData.running = true;
    }

    // caelestia4: keys of source that target does not have, at every level; a value target has always stays
    function addMissing(target, source) {
        for (const key of Object.keys(source)) {
            if (target[key] === undefined) target[key] = source[key];
            else if (target[key] !== null && typeof target[key] === "object" && source[key] !== null && typeof source[key] === "object")
                root.addMissing(target[key], source[key]);
        }
        return target;
    }

    // caelestia4: a save ended. store.sh prints the data when it found keys in an entry of an earlier version: they are
    // taken over here too, or the next save would drop them
    function saveEnded() {
        if (!saveData.exited || !saveData.streamDone) return;
        root.saving = false;
        const found = savedOutput.text.trim();
        if (found.startsWith("{")) {
            try {
                root.keyringData = root.addMissing(JSON.parse(JSON.stringify(root.keyringData ?? {})), JSON.parse(found));
            } catch (e) {
                console.error("[KeyringStorage] Could not read the keys of an earlier entry");
            }
        }
        if (!root.saveAgain) return;
        root.saveAgain = false;
        root.saveKeyringData();
    }

    Process {
        id: saveData
        property bool exited: false
        property bool streamDone: false
        // caelestia4: through a script, which also clears away an entry an earlier version saved under a translated
        // text, once its keys are in the new one
        command: ["bash", Quickshell.shellPath("services/keyring/store.sh"), root.keyringLabel,
            root.properties.application, root.properties.explanation]
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) console.error("[KeyringStorage] The keyring did not take the data, exit code " + exitCode);
            saveData.exited = true;
            root.saveEnded();
        }
        stdout: StdioCollector {
            id: savedOutput
            onStreamFinished: {
                saveData.streamDone = true;
                root.saveEnded();
            }
        }
        onRunningChanged: {
            if (saveData.running) {
                // console.log("[KeyringStorage] Saving with command: '" + saveData.command.join("' '") + "'");
                saveData.write(JSON.stringify(root.keyringData));
                root.dataChanged()
                stdinEnabled = false // End input stream
            }
        }
    }

    Process {
        id: getData
        command: [ // We need to use echo for a newline so splitparser does parse
            "bash", "-c", `${Directories.scriptPath}/keyring/try_lookup.sh 2> /dev/null`,
        ]
        stdout: StdioCollector {
            id: keyringDataOutputCollector
            onStreamFinished: {
                const data = keyringDataOutputCollector.text;
                if (data.length === 0 || !data.startsWith("{")) return;
                try {
                    root.keyringData = JSON.parse(data);
                    // console.log("[KeyringStorage] Keyring data fetched:", JSON.stringify(root.keyringData));
                } catch (e) {
                    console.error("[KeyringStorage] Failed to get keyring data, reinitializing.");
                    root.keyringData = {};
                    saveKeyringData()
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            // console.log("[KeyringStorage] Keyring data fetch process exited with code:", exitCode);
            if (exitCode === 1) {
                console.error("[KeyringStorage] Entry not found, initializing.");
                root.keyringData = {};
                saveKeyringData()
            }
            if (exitCode !== 2) {
                root.loaded = true;
            }
        }
    }
    
}
