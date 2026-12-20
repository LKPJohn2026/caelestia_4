// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/SystemAppearance.qml (iconPath only); caelestia4 changes: a stand-in on Quickshell.iconPath and AppSearch.guessIcon, without the fork's icon-theme switcher and resolver script
pragma Singleton

import Quickshell
import qs.services
import qs.modules.common.functions

// caelestia4: what the fork's bar and dock call as SystemAppearance.iconPath(name, fallback). The fork resolves icons
// from a theme picked at run time with its own script; this shell uses the system icon theme, so the plain Quickshell
// lookup is the whole job. Nothing here runs a process.
Singleton {
    id: root

    // An icon name, or an absolute path or file URL (notifications may send either), to an image source.
    // fallback: an icon name used when `name` is not in the theme, or true for "" in that case (Quickshell's meaning).
    function iconPath(name: var, fallback: var): string {
        if (!name)
            return fallback === undefined || fallback === true ? "" : Quickshell.iconPath(fallback);
        const n = String(name); // callers may hand over a url or other non-string value; startsWith needs a string
        if (n.startsWith("file:"))
            return n;
        if (n.startsWith("/"))
            return FileUtils.fileUrl(n); // encoded: a '#' in a file name would cut a plain file:// path
        return fallback === undefined ? Quickshell.iconPath(n) : Quickshell.iconPath(n, fallback);
    }

    // The icon for a window class or app id, as the fork's dock and workspaces ask for it
    function appIconPath(appId: string): string {
        return root.iconPath(AppSearch.guessIcon(appId), "image-missing");
    }
}
