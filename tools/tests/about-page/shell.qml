// caelestia4: the real About page of Nexus, alone in a window (see run.sh). Waits until the page is there and has read
// its files, then prints every text it shows, one "ABOUT text=..." line each (labels, values and subtexts of its rows
// too), each row that has a label and a value once more as "ABOUT row=LABEL=VALUE", the Caelestia plugin's own version
// ("ABOUT plugin=..."), and "ABOUT DONE"
import QtQuick
import Quickshell
import Caelestia
import qs.modules.caelestia.nexus
import qs.modules.caelestia.nexus.pages

ShellRoot {
    id: root

    property int ticks: 0

    function say(seen, value) {
        if (typeof value !== "string" || value === "" || seen[value])
            return;
        seen[value] = true;
        console.log("ABOUT text=" + value.replace(/\n/g, " "));
    }
    // Every text an item or one below it shows. A row keeps its words in text, label, value and subtext
    function texts(item, seen) {
        const names = ["text", "label", "value", "subtext"];
        for (let i = 0; i < names.length; i++)
            say(seen, item[names[i]]);
        if (typeof item.label === "string" && typeof item.value === "string" && item.label !== "")
            console.log("ABOUT row=" + item.label + "=" + item.value);
        const children = item.children;
        for (let i = 0; i < children.length; i++)
            texts(children[i], seen);
    }

    NexusState {
        id: nexusState
    }

    FloatingWindow {
        implicitWidth: 900
        implicitHeight: 1600
        visible: true

        Loader {
            id: page
            anchors.fill: parent
            sourceComponent: AboutPage {
                nState: nexusState
            }
        }
    }

    // Time for the page to read its files: a made-up home, a second is plenty
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            root.ticks += 1;
            if (!page.item && root.ticks > 300) {
                console.log("ABOUT FAIL the page did not load");
                Qt.quit();
            } else if (page.item && root.ticks >= 20) {
                root.texts(page.item, {});
                console.log("ABOUT plugin=" + CUtils.version);
                console.log("ABOUT DONE");
                Qt.quit();
            }
        }
    }
}
