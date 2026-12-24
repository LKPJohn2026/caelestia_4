pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.utils
import qs.services as E4 // caelestia4: uptime comes from E4.DateTime

Singleton {
    id: root

    property string osName
    property string osPrettyName
    property string osId
    property list<string> osIdLike
    property string osLogo: Qt.resolvedUrl("../assets/logo.svg") // caelestia4: path relative to modules/caelestia
    property bool isDefaultLogo: true

    // caelestia4: uptime from E4.DateTime (the one /proc/uptime reader) instead of a second FileView on a 15 s timer.
    // Bound to its whole-minute count, so the text is rebuilt once a minute.
    readonly property list<string> uptimeParts: {
        const up = E4.DateTime.uptimeTotalMinutes * 60;

        const days = Math.floor(up / 86400);
        const hours = Math.floor((up % 86400) / 3600);
        const minutes = Math.floor((up % 3600) / 60);

        const parts = [];
        if (days > 0)
            parts.push(Tr.trN("%n day", "%n days", days));
        if (hours > 0)
            parts.push(Tr.trN("%n hour", "%n hours", hours));
        if (minutes > 0 || parts.length === 0)
            parts.push(Tr.trN("%n minute", "%n minutes", minutes));
        return parts;
    }
    // TRANSLATORS: joins uptime components, e.g. "2 days, 3 hours"
    readonly property string uptimeSeparator: Tr.trCtx(", ", "uptime component separator")
    readonly property string uptime: uptimeParts.join(uptimeSeparator)
    // Uptime trimmed to its two largest components
    readonly property string uptimeShort: uptimeParts.slice(0, 2).join(uptimeSeparator)
    readonly property string user: Quickshell.env("USER")
    readonly property string wm: Quickshell.env("XDG_CURRENT_DESKTOP") || Quickshell.env("XDG_SESSION_DESKTOP")
    readonly property string shell: (Quickshell.env("SHELL") ?? "").split("/").pop() // caelestia4: unset under a bare systemd/sandbox env

    property string kernel
    property string hostname
    property string firmware

    // DMI vendor/model, combined into a single human-readable device name
    property string boardVendor
    property string boardName
    readonly property string device: {
        if (!boardName)
            return boardVendor;
        if (!boardVendor || boardName.toLowerCase().startsWith(boardVendor.toLowerCase()))
            return boardName;
        return `${boardVendor} ${boardName}`;
    }

    // Strips the placeholder strings OEMs commonly leave in DMI fields
    function sanitiseDmi(s: string): string {
        const t = s.trim();
        const junk = ["to be filled by o.e.m.", "system product name", "system manufacturer", "system version", "default string", "o.e.m.", "not specified", "not applicable", "unknown", "none", ""];
        return junk.includes(t.toLowerCase()) ? "" : t;
    }

    FileView {
        id: osRelease

        path: "/etc/os-release"
        onLoaded: {
            const lines = text().split("\n");

            const fd = key => lines.find(l => l.startsWith(`${key}=`))?.split("=")[1].replace(/"/g, "") ?? "";

            root.osName = fd("NAME");
            root.osPrettyName = fd("PRETTY_NAME");
            root.osId = fd("ID");
            root.osIdLike = fd("ID_LIKE").split(" ");

            const logo = Quickshell.iconPath(fd("LOGO"), true);
            if (GlobalConfig.general.logo === "caelestia") {
                root.osLogo = Qt.resolvedUrl("../assets/logo.svg"); // caelestia4: path relative to modules/caelestia
                root.isDefaultLogo = true;
            } else if (GlobalConfig.general.logo) {
                root.osLogo = Quickshell.iconPath(GlobalConfig.general.logo, true) || Quickshell.iconPath(Paths.absolutePath(GlobalConfig.general.logo)); // caelestia4: not file://, which Qt draws soft on a scaled screen
                root.isDefaultLogo = false;
            } else if (logo) {
                root.osLogo = logo;
                root.isDefaultLogo = false;
            }
        }
    }

    Connections {
        function onLogoChanged(): void {
            osRelease.reload();
        }

        target: GlobalConfig.general
    }

    FileView {
        path: "/proc/sys/kernel/osrelease"
        onLoaded: root.kernel = text().trim()
    }

    FileView {
        path: "/proc/sys/kernel/hostname"
        onLoaded: root.hostname = text().trim()
    }

    FileView {
        path: "/sys/class/dmi/id/sys_vendor"
        printErrors: false
        onLoaded: root.boardVendor = root.sanitiseDmi(text())
    }

    FileView {
        path: "/sys/class/dmi/id/product_name"
        printErrors: false
        onLoaded: root.boardName = root.sanitiseDmi(text())
    }

    FileView {
        path: "/sys/class/dmi/id/bios_version"
        printErrors: false
        onLoaded: root.firmware = root.sanitiseDmi(text())
    }
}
