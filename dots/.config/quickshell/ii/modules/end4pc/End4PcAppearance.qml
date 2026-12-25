// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/Appearance.qml; caelestia4 changes: only the colours and bar sizes the fork's bar and dock need that this shell's Appearance lacks or sizes from the owner's bar block, the island's fill and the text colour that reads on it
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import Caelestia.Config as CC

// caelestia4: what the end-4-pC bar, dock and frame read from the fork's Appearance and Config that this shell does not
// have, or has with the wrong source:
// - sizes: this shell's Appearance.sizes.barHeight and verticalBarWidth follow the owner's bar.cornerStyle
//   (Config.options.bar, the Caelestia-side setting). The end-4 bar must size itself from the preset's
//   end4pc.bar.cornerStyle instead, or its height and exclusive zone come out wrong (critique A5).
// - colours: colUiBackground and its siblings (critique B4). The fork switches them on appearance.uiBackground
//   ("oled"), a key this shell does not have, so they always take the fork's default ("themed") branch.
// - constants for fork Config keys this shell lacks (critique B1). They are never taken from a preset: some are file
//   paths or icon names that would load files.
Singleton {
    id: root

    readonly property var bar: Config.options.end4pc.bar

    // ---- colours (fork Appearance.colors, "themed" branch)
    readonly property color colUiBackground: Appearance.colors.colLayer0
    readonly property color colUiPopupBackground: Appearance.colors.colLayer1Base
    readonly property color colUiSurfaceContainer: Appearance.colors.colBackgroundSurfaceContainer
    // The fork's softenForOled() is the identity outside its OLED mode
    function softenForOled(c: color): color {
        return c;
    }

    // ---- the dynamic island's one background / foreground pair, for its pill and its expanded panel
    // The fill is what the bar paints its own groups with (BarContent.frameFill): the preset's frame colour when the bar
    // follows it, else the theme's. The fork wrote colOnLayer0 on it whatever it was: dark text on a black frame in a
    // light theme.
    // "layer1" is the one name whose colour is nearly clear (an overlay meant for a layer0 background): the island takes
    // the solid colour it stands for, or its text would sit on the wallpaper.
    readonly property color islandSurface: !root.bar.followFrameColor ? root.colUiBackground
        : root.bar.frameColor === "layer1" ? Appearance.colors.colLayer1Base
        : Appearance.getColorFromName(root.bar.frameColor)
    // (Not named on...: QML would read such a binding as a signal handler, and the property would stay black.)
    readonly property color islandContent: root.readableOn(root.islandSurface, root.onColorFor(root.bar.followFrameColor ? root.bar.frameColor : "layer0"))

    // Material's own text colour for each name Appearance.getColorFromName knows
    function onColorFor(name: string): color {
        switch (name) {
        case "primary":
            return Appearance.colors.colOnPrimary;
        case "secondary":
            return Appearance.colors.colOnSecondary;
        case "tertiary":
            return Appearance.colors.colOnTertiary;
        case "secondaryContainer":
            return Appearance.colors.colOnSecondaryContainer;
        case "tertiaryContainer":
            return Appearance.colors.colOnTertiaryContainer;
        case "layer1":
            return Appearance.colors.colOnLayer1;
        case "layer0":
        case "layer0Border":
        case "black":
            return Appearance.colors.colOnLayer0;
        default: // primaryContainer, and getColorFromName's fallback
            return Appearance.colors.colOnPrimaryContainer;
        }
    }
    function luminance(c: color): real {
        const lin = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    }
    function contrast(a: color, b: color): real {
        const la = root.luminance(a);
        const lb = root.luminance(b);
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }
    // `wanted` when it reads on `fill` (4.5:1, WCAG AA), else white or black: one of the two always reads
    function readableOn(fill: color, wanted: color): color {
        if (root.contrast(fill, wanted) >= 4.5)
            return wanted;
        return root.contrast(fill, "white") >= root.contrast(fill, "black") ? "white" : "black";
    }

    // The least scrim alpha (from `least` up) under which white or black reads at `ratio` on any picture, as
    // readableOver counts it: a mid-tone scrim over a picture's darkest and lightest pixels leaves no colour that reads
    // on both, so it must cover more of the picture
    function scrimFor(scrim: color, least: real, tint: color, tintAlpha: real, ratio: real): real {
        for (let alpha = least; alpha < 1; alpha += 0.05) {
            for (const end of ["white", "black"]) {
                if (root.readableScore(end, scrim, alpha, tint, tintAlpha) >= ratio)
                    return alpha;
            }
        }
        return 1;
    }
    // The least contrast of `c` on the backgrounds readableOver counts
    function readableScore(c: color, scrim: color, alpha: real, tint: color, tintAlpha: real): real {
        let least = Infinity;
        for (const under of [Qt.rgba(0, 0, 0, 1), Qt.rgba(1, 1, 1, 1)]) {
            const back = ColorUtils.mix(ColorUtils.applyAlpha(scrim, 1), under, alpha);
            least = Math.min(least, root.contrast(c, back),
                root.contrast(c, ColorUtils.mix(ColorUtils.applyAlpha(tint, 1), back, tintAlpha)));
        }
        return least;
    }
    // `wanted`, or the smallest step from it toward white or black, that reads at `ratio` on every background a scrim
    // gives: `scrim` at `alpha` over any picture (from black to white under it), with `tint` laid over that at `tintAlpha`
    // (the player card: its blurred cover under a scrim, its visualiser wave over it). Text on a picture is only readable
    // when it reads on the picture's darkest and lightest pixels alike. Failing that, the best of the steps
    function readableOver(wanted: color, scrim: color, alpha: real, tint: color, tintAlpha: real, ratio: real): color {
        const worst = c => root.readableScore(c, scrim, alpha, tint, tintAlpha);
        const solid = ColorUtils.applyAlpha(wanted, 1);
        if (worst(solid) >= ratio)
            return solid;
        let best = solid;
        let bestScore = worst(solid);
        for (let step = 1; step <= 10; step++) {
            for (const end of ["white", "black"]) {
                const c = ColorUtils.mix(end, solid, step / 10);
                const score = worst(c);
                if (score >= ratio)
                    return c;
                if (score > bestScore) {
                    best = c;
                    bestScore = score;
                }
            }
        }
        return best;
    }

    // ---- the island's motion follows Nexus > Look & feel > Animation duration, as Caelestia's panels do: 0 is none
    readonly property real motionScale: {
        const scale = CC.GlobalConfig.appearance.anim.durations.scale;
        return scale >= 0.01 ? scale : scale >= 0 ? 0 : 1; // (missing or negative: as if never set)
    }
    function ms(duration: real): int {
        return Math.round(duration * root.motionScale);
    }

    // ---- sizes (fork Appearance.sizes, read from end4pc.bar)
    readonly property real hyprlandGapsOut: 5
    readonly property real baseBarHeight: Appearance.scaled(40) // these follow the text size (Appearance.scaled)
    // Float (1) leaves a gap all around the bar; M3 Hug, Panel and Split Hug (4, 5, 6) are 4 px taller.
    readonly property real barHeight: root.bar.cornerStyle === 1 ? root.baseBarHeight + root.hyprlandGapsOut * 2
        : (root.bar.cornerStyle === 4 || root.bar.cornerStyle === 5 || root.bar.cornerStyle === 6) ? root.baseBarHeight + 4
        : root.baseBarHeight
    readonly property real baseVerticalBarWidth: Appearance.scaled(46)
    readonly property real verticalBarWidth: root.bar.cornerStyle === 1
        ? root.baseVerticalBarWidth + root.hyprlandGapsOut * 2 : root.baseVerticalBarWidth
    readonly property real barCenterSideModuleWidth: Appearance.scaled(root.bar.verbose ? 360 : 140)
    readonly property real barCenterSideModuleWidthShortened: Appearance.scaled(280)
    readonly property real barCenterSideModuleWidthHellaShortened: Appearance.scaled(190)
    readonly property real barShortenScreenWidthThreshold: Appearance.scaled(1200) // shorten when the screen is at most this wide
    readonly property real barHellaShortenScreenWidthThreshold: Appearance.scaled(1000) // shorten even more

    // ---- constants for fork Config keys this shell does not have (critique B1)

    // hyprland.general.gapsOut: the fork's bar reads `gapsOut || 5`; this shell does not mirror Hyprland's gaps into
    // its config, so the fallback is the value
    readonly property real gapsOut: 5
    // custom.*: the fork's distro button. distroIcon "" means the caller uses SystemInfo.distroIcon (this machine's
    // distro); iconsPath "" means no custom icon folder is ever searched
    readonly property string customDistroIcon: ""
    readonly property bool customColorizeIcon: true
    readonly property string customIconColor: "onLayer0"
    readonly property string customIconsPath: ""
    // profile.descriptionText: the fork's "::distro::" default, resolved here
    readonly property string profileDescriptionText: SystemInfo.distroName
    // appearance.uiBackground: only the default mode exists here
    readonly property string uiBackground: "themed"
    // wallpaperSelector.liveWallpapersPath: no live-wallpaper folder exists here (LiveWallpaper is a stub, critique
    // B5), so the bar's liveWallpaper item opens the plain wallpaper picker
    readonly property string liveWallpapersPath: ""
}
