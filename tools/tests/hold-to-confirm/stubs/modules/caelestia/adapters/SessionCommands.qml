pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in, copied over the shell copy by run.sh: it writes down what would have run, and runs nothing
Singleton {
    property bool enabled: false
    property bool canRestartToFirmware: true
    property var calls: []
    property int hints: 0

    function exec(command: var, opts: var): void {
        calls = calls.concat([Array.from(command).join(" ")]);
    }
    function power(kind: string, opts: var, command: var): void {
        calls = calls.concat(["power " + kind]);
    }
    function showHoldHint(): void {
        hints += 1;
    }
}
