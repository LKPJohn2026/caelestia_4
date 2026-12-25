pragma Singleton

import QtQuick
import Quickshell
import "wallpaperTone.js" as Tone

/**
 * caelestia4: how bright the wallpaper is, place by place, so that text drawn on it can take a colour that reads there
 * (the maths is in wallpaperTone.js). Our native module reads each picture once, small and off the GUI thread
 * (ColourSampler.toneGrid); after that a widget looks up the part under itself here, and nothing runs while idle.
 */
Singleton {
    id: root

    // The installed native module can make the maps: one built before toneGrid can't until the installer builds it again
    readonly property bool available: typeof root.sampler?.toneGrid === "function"
    // goes up with each answer: read it in a binding, or call patch() again when it changes
    property int revision: 0

    readonly property int limit: 8
    readonly property real target: Tone.TARGET
    property QtObject sampler: null
    property var grids: ({}) // path -> its map, or null for a picture that can't be read
    property var order: [] // the paths, the one asked for longest ago first
    property var pending: ({})

    Component.onCompleted: {
        // Not a plain import: without the native module (or with one that doesn't load) this file wouldn't load either
        try {
            root.sampler = Qt.createQmlObject("import QtQml\nimport Caelestia4.Native\nQtObject { readonly property QtObject sampler: ColourSampler }", root, "ColourSamplerGuard").sampler;
        } catch (e) {
            root.sampler = null;
        }
    }

    // Ask for a picture's map: when it comes on, or when patch() has none. Asking again is cheap (the native side only
    // looks at the file) and is how one rewritten in place gets a new map; until then the old one stays
    function ask(path: string): void {
        if (!root.available || !path || root.pending[path])
            return;
        root.pending[path] = true;
        root.sampler.toneGrid(path, (ok, grid) => {
            delete root.pending[path];
            root.order = root.order.filter(p => p !== path).concat(path);
            while (root.order.length > root.limit)
                delete root.grids[root.order.shift()];
            root.grids[path] = ok ? grid : null;
            root.revision++;
        });
    }

    function known(path: string): bool {
        return root.grids[path] !== undefined;
    }

    // Asked for, and the picture can't be read
    function unreadable(path: string): bool {
        return root.grids[path] === null;
    }

    // The part of the picture under a rectangle of the box it fills: {mean, low, high, typical}, or null while it isn't known.
    // cover: what stands in front of the text there (ClockBehindSubject.qml's), or null
    function patch(path: string, boxWidth: real, boxHeight: real, x: real, y: real, width: real, height: real, cover: var): var {
        return Tone.patch(root.grids[path], boxWidth, boxHeight, x, y, width, height, cover ?? null);
    }

    // That part seen through a card
    function over(patch: var, plate: color, opacity: real): var {
        return Tone.over(patch, Tone.luminance(plate.r, plate.g, plate.b), opacity);
    }

    // The lightness for text of that hue there: {side, lightness, halo} (wallpaperTone.js, ink)
    function ink(hue: color, start: var, patch: var, prevSide: string): var {
        return Tone.ink(hue.hslHue, hue.hslSaturation, start, patch, root.target, prevSide);
    }

    // The same for a colour that stays as it is when it reads there (keep)
    function keepOrInk(colour: color, patch: var): var {
        return Tone.keepOrInk(colour.hslHue, colour.hslSaturation, colour.hslLightness, patch, root.target);
    }
}
