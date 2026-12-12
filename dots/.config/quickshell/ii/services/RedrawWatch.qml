pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland

/**
 * caelestia4: a warning in the shell's journal when one of its windows keeps redrawing while the session is idle.
 * A running animation keeps its window drawing every frame, even when nothing on screen changes (a loading indicator
 * left spinning cost a fifth of a core and a quarter of the GPU, unseen). Each StyledWindow reports its frames here
 * (QQuickWindow.afterAnimating); every 10 s the counts are read and reset. A window name drawing more than 15 frames a
 * second for 30 s while there's been no input for 30 s is logged once, then again only after it has calmed down:
 *   journalctl --user -u caelestia4-shell -g RedrawWatch
 * Costs one call per frame drawn anyway. Logs window names and screen numbers only (a window per screen is counted
 * per screen). Animations can't be listed from here, so the long-running ones (loading indicators, CappedPulse) report
 * themselves through animating(); the warning names those running at the time, the likely culprits.
 */
Singleton {
    id: root

    readonly property int periodMs: 10000
    readonly property real maxFps: 15
    readonly property int periodsToWarn: 3

    property var frames: ({})
    property var busyPeriods: ({})
    property var warned: ({})
    property var animations: ({})

    function frame(name: string): void {
        root.frames[name] = (root.frames[name] ?? 0) + 1;
    }

    // a looping animation started (on) or stopped; counted per name, as several can share one
    function animating(name: string, on: bool): void {
        const count = (root.animations[name] ?? 0) + (on ? 1 : -1);
        if (count > 0)
            root.animations[name] = count;
        else
            delete root.animations[name];
    }

    function runningNow(): string {
        const names = Object.keys(root.animations).map(n => root.animations[n] > 1 ? `${n} (x${root.animations[n]})` : n);
        return names.length > 0 ? `; running now: ${names.join(", ")}` : "";
    }

    IdleMonitor {
        id: idle

        timeout: 30
        respectInhibitors: false
    }

    Timer {
        interval: root.periodMs
        running: true
        repeat: true
        onTriggered: {
            const counts = root.frames;
            root.frames = {};
            const names = new Set([...Object.keys(counts), ...Object.keys(root.busyPeriods),
                ...Object.keys(root.warned)]);
            for (const name of names) {
                const fps = (counts[name] ?? 0) * 1000 / root.periodMs;
                if (idle.isIdle && fps > root.maxFps) {
                    const periods = (root.busyPeriods[name] ?? 0) + 1;
                    root.busyPeriods[name] = periods;
                    if (periods >= root.periodsToWarn && !root.warned[name]) {
                        root.warned[name] = true;
                        const seconds = periods * root.periodMs / 1000;
                        console.warn(`[RedrawWatch] the ${name} window is redrawing ${Math.round(fps)} times a second`
                            + ` while idle, for ${seconds} s${root.runningNow()}`);
                    }
                } else {
                    if (root.warned[name] && fps <= root.maxFps)
                        console.info(`[RedrawWatch] the ${name} window has calmed down`);
                    if (fps <= root.maxFps)
                        delete root.warned[name];
                    delete root.busyPeriods[name];
                }
            }
        }
    }
}
