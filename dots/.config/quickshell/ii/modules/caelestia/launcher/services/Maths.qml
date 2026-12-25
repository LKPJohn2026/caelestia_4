pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import Caelestia.I18n
import qs.modules.common.models as E4M // caelestia4: keep
import "unified.js" as Unified

// caelestia4: the sum in the launcher's mixed list (AppList.qml), worked out by the plugin's Qalculator, on a thread and
// without a process. Whether a row is there depends on the text alone, so its answer moves nothing in the list
Singleton {
    id: root

    // The typed text, set by AppList; "" while the list isn't the mixed one
    property string text
    readonly property string expression: Unified.maths(text)
    readonly property var row: expression === "" ? null : _row
    // For a text that may be a sum, when nothing else matches it (AppList's fallbackRows)
    readonly property var maybeRow: expression === "" && asked !== "" ? _row : null
    readonly property var _row: ({
            key: "calc",
            result: result
        })

    readonly property string asked: expression !== "" ? expression : Unified.maybeMaths(text)
    property bool again: false // this one was asked a second time

    onAskedChanged: {
        again = false;
        Qalculator.evalAsync(asked); // also with "": the next sum doesn't begin with this one's answer
        if (asked !== "")
            result.shown = asked;
    }

    // The marked text of a message still holds the English one (as in items/CalcItem.qml)
    function warned(answer: string): bool {
        return /warning: %1/.test(answer);
    }
    function failed(answer: string): bool {
        return answer === "" || warned(answer) || /error: %1/.test(answer);
    }

    // The first conversion of a currency gives only a warning when the exchange rates on this computer are old, and
    // Qalculate gives that warning once: the second time there is an answer
    function evaluate(sum: string): string {
        const answer = Qalculator.eval(sum);
        return warned(answer) ? Qalculator.eval(sum) : answer;
    }

    Connections {
        function onBusyChanged(): void {
            if (Qalculator.busy || root.asked === "" || root.again || !root.warned(Qalculator.result))
                return;
            root.again = true;
            Qalculator.evalAsync(root.asked);
        }

        target: Qalculator
    }

    E4M.LauncherSearchResult {
        id: result

        property string shown // the last sum: closing the launcher can clear the text before execute() runs

        name: Qalculator.result === "" || (Qalculator.busy && root.warned(Qalculator.result)) ? Tr.tr("Calculating...") : Tr.trMarked(Qalculator.result)
        type: Tr.trCtx("Maths", "launcher result")
        iconName: "calculate"
        iconType: E4M.LauncherSearchResult.IconType.Material
        verb: Tr.trCtx("Copy", "launcher result")
        // Worked out again, not taken from Qalculator.rawResult: right after the last key that is still the answer
        // of the text before it
        execute: () => {
            if (!root.failed(root.evaluate(shown)))
                Quickshell.clipboardText = Qalculator.eval(shown, false);
        }
    }
}
