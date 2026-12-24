//@ pragma ShellId c4-keyring-store
import QtQuick
import Quickshell
import qs.services

// Loads the keys, saves two (SAVE=1), prints what the shell holds before and after
ShellRoot {
    Timer {
        running: true
        interval: 50
        onTriggered: {
            KeyringStorage.fetchKeyringData();
            loaded.start();
        }
    }
    Timer {
        id: loaded
        interval: 50
        repeat: true
        onTriggered: {
            if (!KeyringStorage.loaded || KeyringStorage.saving)
                return;
            stop();
            console.log("LOADED " + JSON.stringify(KeyringStorage.keyringData));
            if (Quickshell.env("SAVE") !== "1")
                return Qt.quit();
            // the second while the first is being saved
            KeyringStorage.setNestedField(["apiKeys", "gemini"], "new1");
            KeyringStorage.setNestedField(["apiKeys", "mistral"], "new2");
            saved.start();
        }
    }
    Timer {
        id: saved
        interval: 50
        repeat: true
        onTriggered: {
            if (KeyringStorage.saving)
                return;
            console.log("AFTER " + JSON.stringify(KeyringStorage.keyringData));
            Qt.quit();
        }
    }
}
