import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// caelestia4: see run.sh. SCALE is the text size in shell.json, QT_SCALE_FACTOR the screen's scale.
ShellRoot {
    id: root

    readonly property real scale: Number(Quickshell.env("SCALE"))
    readonly property real ratio: Number(Quickshell.env("QT_SCALE_FACTOR"))
    // Written out on purpose: these are the sizes at 100 %, which a text size must not move
    readonly property var base: ({
            smallest: 10,
            smaller: 12,
            smallie: 13,
            small: 15,
            normal: 16,
            large: 17,
            larger: 19,
            huge: 22,
            hugeass: 23,
            title: 22
        })
    property int fails: 0

    function same(what: string, got: var, want: var): void {
        const ok = String(got) === String(want);
        console.log(ok ? "PASS" : "FAIL", what, ok ? "" : `is ${got}, not ${want}`);
        if (!ok)
            fails++;
    }

    FloatingWindow {
        implicitWidth: 200
        implicitHeight: 200

        Item {
            id: plain
        }
        Item { // as AbstractBackgroundWidget tells its children how large it is drawn
            property real renderScale: 2
            property real widgetScale: 2

            Item {
                id: inWidget
            }
            Image {
                id: widgetPicture
                source: "file:///nowhere/a.png"
            }
        }
        Toolbar { // the lock screen's
            enableShadow: false

            ToolbarTextField {
                id: password
                placeholderText: "Incorrect password"
                text: "Mg"
            }
        }
        Image {
            id: photo
            source: "file:///nowhere/a.png"
        }
        Image {
            id: drawing
            source: "file:///nowhere/a.svg"
        }
    }

    Timer {
        running: true
        interval: 600
        onTriggered: {
            root.same("fontScale", Appearance.fontScale, root.scale);
            for (const k in root.base) {
                root.same(`pixelSize.${k}`, Appearance.font.pixelSize[k], Math.round(root.base[k] * root.scale));
                root.same(`basePixelSize.${k}`, Appearance.font.basePixelSize[k], root.base[k]);
            }
            root.same("scaled(240)", Appearance.scaled(240), Math.round(240 * root.scale));
            if (root.scale === 1)
                root.same("scaled(12.5) is untouched at 100 %", Appearance.scaled(12.5), 12.5);
            root.same("a control outside a widget", Appearance.scaledFor(plain, 40), Math.round(40 * root.scale));
            root.same("a control in a desktop widget", Appearance.scaledFor(inWidget, 40), 40);
            // a setting's default must not follow the text size: it would be saved as the owner's choice
            root.same("cheatsheet.fontSize.key", Config.options.cheatsheet.fontSize.key, 12);
            root.same("cheatsheet.fontSize.comment", Config.options.cheatsheet.fontSize.comment, 12);
            // what is typed on the lock screen has to have the height of its line, or it is cut
            const room = password.height - password.topPadding - password.bottomPadding;
            root.same("the password field has room for its line", password.height > 0 && room + 0.5 >= password.contentHeight, true);
            // pictures: device pixels for a file, logical ones where Qt multiplies itself
            root.same("a photo's sourceSize", WidgetScale.sourceSize(photo, 40, 0).width, Math.ceil(40 * root.ratio - 0.01));
            root.same("a drawing's sourceSize", WidgetScale.sourceSize(drawing, 40, 0).width, 40);
            root.same("a widget's photo", WidgetScale.sourceSize(widgetPicture, 40, 0).width, 80);
            console.log(`TEXT SIZE DONE fails=${root.fails}`);
            Qt.quit();
        }
    }
}
