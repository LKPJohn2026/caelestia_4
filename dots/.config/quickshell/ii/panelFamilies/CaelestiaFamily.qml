// caelestia4: the Caelestia-design panel family.
//  - Caelestia design: frame + bar + all drawers (dashboard, launcher, notifications, OSD, session,
//    sidebar, utilities, popouts, toasts) and the background, running on end-4 services via adapters.
//  - Launcher = Caelestia launcher + end-4 LauncherSearch (Phase 5 merge); Overview (modules/caelestia/overview) = end-4's
//    workspace grid in Caelestia style on Windows-style Alt+Tab; Super+Tab is the window switcher (windowSwitcher).
//  - Assistant drawer (assistant/Wrapper.qml) hosts end-4's left-sidebar content (AI, translator) in the frame.
//  - end-4 modules reused as-is (re-skinned in Phase 7): overlay, wallpaper selector, lock.
//  - KeybindBridge routes end-4's session / right-sidebar / media keys to the Caelestia drawers.
import QtQuick
import Quickshell

import qs.modules.common
import qs.modules.caelestia
import qs.modules.caelestia.background as CBackground
import qs.modules.caelestia.drawers as CDrawers
import qs.modules.caelestia.osk as COsk
import qs.modules.caelestia.cheatsheet as CCheatsheet
import qs.modules.caelestia.overview as COverview
import qs.modules.caelestia.windowSwitcher as CWindowSwitcher
import qs.modules.caelestia.polkit as CPolkit
import qs.modules.caelestia.bluetooth as CBluetooth
import qs.modules.caelestia.sharePicker as CSharePicker
import qs.modules.caelestia.regionSelector as CRegion
import qs.modules.caelestia.shot as CShot
import qs.modules.caelestia.screenTranslator as CTranslator
import qs.modules.caelestia.assistant as CAssistant
import qs.modules.ii.lock
import qs.modules.caelestia.overlay
import qs.modules.caelestia.wallpaperSelector as CWallpaper
import qs.modules.end4pc as E4PC
import qs.modules.end4pc.bar as E4PCBar
import qs.modules.end4pc.verticalBar as E4PCVerticalBar
import qs.modules.end4pc.dock as E4PCDock

Scope {
    // Caelestia core
    PanelLoader { component: GSFLoader {} }
    PanelLoader { component: ServiceLoader {} }
    PanelLoader { component: CBackground.Background {} }
    PanelLoader { component: CDrawers.Drawers {} }
    PanelLoader { component: Shortcuts {} }
    PanelLoader { component: BatteryMonitor {} }
    PanelLoader { component: KeybindBridge {} }
    PanelLoader { component: BackgroundMute {} } // mute games while unfocused (caelestia.backgroundMute)
    PanelLoader { component: GamesAwake {} } // no lock or sleep during fullscreen games (caelestia.games.keepAwake)
    PanelLoader { component: OneHeavyApp {} } // starts and stops the graphics card's watcher (caelestia.games.oneHeavyApp)
    PanelLoader { component: COverview.Overview {} } // workspaces grid on Alt+Tab (end-4 data, Caelestia style)
    PanelLoader { component: CWindowSwitcher.WindowSwitcher {} } // Super+Tab window switcher (end-4 PR #3693, Caelestia style)
    PanelLoader { component: COsk.Osk {} } // on-screen keyboard (end-4 logic, Caelestia style)
    PanelLoader { component: CRegion.RegionSelector {} } // screenshot / Lens / OCR / record (end-4 logic, Caelestia style)
    PanelLoader { component: CShot.PinLayer {} } // pictures pinned on the screen (region selector, Super+Alt+P)
    PanelLoader { component: CTranslator.ScreenTranslator {} } // screen translator (end-4 Google Cloud logic, Caelestia style)
    PanelLoader { component: CPolkit.Polkit {} } // polkit auth dialog (end-4 PolkitService, Caelestia style)
    PanelLoader { component: CBluetooth.PairingPrompt {} }
    PanelLoader { component: CBluetooth.SendPrompt {} }
    PanelLoader { component: CBluetooth.ReceivePrompt {} }
    PanelLoader { component: CSharePicker.SharePicker {} } // screen-share picker for XDPH (scripts/caelestia4/share-picker.py)
    PanelLoader { component: CCheatsheet.Cheatsheet {} } // keybinds + periodic table (end-4 data, Caelestia style)
    PanelLoader { component: CAssistant.DetachedWindow {} } // Assistant popped out into a window (Super+Alt+A / Ctrl+D)

    // end-4 modules, as-is
    PanelLoader { component: Lock {} }
    PanelLoader { component: Overlay {} }
    PanelLoader { component: CWallpaper.WallpaperSelector {} } // Ctrl+Super+T (end-4 Wallpapers service, Caelestia style)

    // A preset's end-4-pC bar (modules/end4pc, plan D1): loaded only while End4PcState.barActive, the one switch the
    // Caelestia bar also follows (it hides on End4PcState.caelestiaHidden). The horizontal bar (end4pc/bar) or, for a
    // vertical preset, the vertical one (end4pc/verticalBar): End4PcState.horizontalBarActive / verticalBarActive, both
    // barActive plus the orientation, never both at once (a gap between them when a preset turns the bar on its side).
    // The preset's own screen frame (end4pc.bar.showFrame) has no loader here: it is drawn in Caelestia's per-edge
    // exclusion windows (caelestia/drawers/Exclusions.qml, modules/end4pc/frame/FrameEdge.qml), mapped at start, so its
    // exclusive zones always stack outside the bar's (Hyprland stacks them in mapping order) and the bar never waits for
    // it. Both bars read only barActive, so neither can ever bring the Caelestia bar back.
    PanelLoader {
        extraCondition: E4PC.End4PcState.horizontalBarActive
        component: E4PCBar.Bar {}
    }
    PanelLoader {
        extraCondition: E4PC.End4PcState.verticalBarActive
        component: E4PCVerticalBar.VerticalBar {}
    }
    // The preset's dock: only with the end-4 bar (dockActive needs barActive, so never beside the Caelestia bar, plan
    // D1) and only when the preset turns it on. Dock.qml makes its windows a moment after the bar's (the frame's are
    // older still), so its exclusive zone stacks outside the bar's.
    PanelLoader {
        extraCondition: E4PC.End4PcState.dockActive
        component: E4PCDock.Dock {}
    }
}
