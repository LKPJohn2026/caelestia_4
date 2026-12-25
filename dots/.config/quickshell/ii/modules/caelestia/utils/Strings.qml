pragma Singleton

import Quickshell
import Caelestia.I18n

Singleton {
    property var _regexCache: ({})

    function percent(value: int): string {
        // TRANSLATORS: %1 = a number
        return Tr.tr("%1%").arg(value);
    }

    function percentOne(value: real): string {
        return percent(Math.round(value * 100));
    }

    // caelestia4: the shown name of a notification's sender. The shell's own scripts send English words with
    // notify-send -a, which stay the key everywhere else (grouping, askAgent.js); an app's own name is left alone.
    function notifApp(name: string): string {
        switch (name) {
        case "Wallpaper switcher":
            return Tr.trCtx("Wallpaper switcher", "notification sender");
        case "Recorder":
            return Tr.trCtx("Recorder", "notification sender");
        case "Presets":
            return Tr.trCtx("Presets", "notification sender");
        case "Shell":
            return Tr.trCtx("Shell", "notification sender");
        case "QR code":
            return Tr.trCtx("QR code", "notification sender");
        }
        return name;
    }

    function testRegexList(filterList: list<string>, target: string): bool {
        const regexChecker = /^\^.*\$$/;
        for (const filter of filterList) {
            if (regexChecker.test(filter)) {
                let re = _regexCache[filter];
                if (!re) {
                    re = new RegExp(filter);
                    _regexCache[filter] = re;
                }
                if (re.test(target))
                    return true;
            } else {
                if (filter === target)
                    return true;
            }
        }
        return false;
    }
}
