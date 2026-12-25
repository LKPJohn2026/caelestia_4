pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components.containers
import "pins.js" as Logic

// caelestia4: the windows that pinned pictures (Pins) are drawn in: one for each screen with a pin on it, over the whole
// screen, taking clicks only where a pin is. Without pins, or with all of them hidden, there is no window at all.
Scope {
    id: root

    Variants {
        model: Screens.real

        delegate: Loader {
            id: loader

            required property ShellScreen modelData
            readonly property var area: ({
                    x: modelData.x,
                    y: modelData.y,
                    w: modelData.width,
                    h: modelData.height
                })
            readonly property var here: Pins.pins.filter(p => Logic.onScreen(p, loader.area))
            // A pin moved to another screen: the pointer belongs to the window it was pressed in until the button is up
            readonly property bool moving: Pins.dragScreen !== "" && Pins.dragScreen === modelData.name

            active: !Pins.hidden && (moving || here.length > 0)

            sourceComponent: StyledWindow {
                id: win

                property Pin over // the one whose buttons are shown: they can be outside the picture

                screen: loader.modelData
                // The region selector doesn't offer caelestia-* layers as something to capture
                name: "pins"
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: E4C.Config.options.regionSelector.pins.overFullscreen ? WlrLayer.Overlay : WlrLayer.Top
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }

                mask: Region {
                    regions: [...taken.instances, buttons]
                }

                Region {
                    id: buttons

                    readonly property rect area: win.over?.barArea ?? Qt.rect(0, 0, 0, 0)

                    x: area.x
                    y: area.y
                    width: area.width
                    height: area.height
                }

                Variants {
                    id: taken

                    model: loader.here.filter(p => !p.through)

                    Region {
                        required property var modelData

                        x: Math.floor(modelData.x - loader.area.x)
                        y: Math.floor(modelData.y - loader.area.y)
                        width: Math.ceil(modelData.w * modelData.zoom)
                        height: Math.ceil(modelData.h * modelData.zoom)
                    }
                }

                Repeater {
                    // All of them: one can be moved here from another screen. The ones that aren't here draw nothing
                    model: ScriptModel {
                        values: [...Pins.pins]
                    }

                    delegate: Pin {
                        id: one

                        required property var modelData

                        pin: modelData
                        area: loader.area
                        screenName: loader.modelData.name
                        onDrawRequested: Pins.drawRequested(pin, loader.modelData)
                        ratio: win.devicePixelRatio
                        underButtons: win.over !== one && (win.over?.onButtons ?? false)
                        onBarShownChanged: {
                            if (barShown)
                                win.over = one;
                            else if (win.over === one)
                                win.over = null;
                        }
                    }
                }
            }
        }
    }
}
