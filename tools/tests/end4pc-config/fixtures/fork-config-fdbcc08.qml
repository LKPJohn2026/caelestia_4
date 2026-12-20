// The bar and dock blocks of pctrade/end4-pC fdbcc08, modules/common/Config.qml (GPL-3.0-or-later as upstream),
// copied as they are for tools/tests/end4pc-config/run.py, which checks Config.qml's end4pc block against them offline.
// caelestia4 changes: re-indented, wrapped in a JsonAdapter, and the screenList comment (it named a connector) replaced.
// Refresh: tools/tests/end4pc-config/run.py --fork <end4-pC>/modules/common/Config.qml fails when this copy is stale.
JsonAdapter {
    property JsonObject bar: JsonObject {
        property JsonObject autoHide: JsonObject {
            property bool enable: false
            property int hoverRegionWidth: 2
            property bool pushWindows: false
            property JsonObject showWhenPressingSuper: JsonObject {
                property bool enable: true
                property int delay: 140
            }
        }
        property bool showFrame: false
        property real frameThickness: 4
        property string frameColor: "black"
        property bool followFrameColor: false
        property bool centerOnlyReserveFrame: false
        property bool bottom: false // Instead of top
        property int cornerStyle: 0 // 0: Hug | 1: Float | 2: Plain rectangle | 3: M3 | 4: M3 Hug | 5: Panel | 6: Split Hug
        property string groupColor: "layer1"
        property bool floatStyleShadow: true // Show shadow behind bar when cornerStyle == 1 (Float)
        property string borderless: "pills"
        property list<var> widgetStyles: []
        property string topLeftIcon: "spark" // Options: "distro" or any icon name in ~/.config/quickshell/ii/assets/icons
        property bool showBackground: true
        property bool verbose: true
        property bool vertical: false
        property JsonObject resources: JsonObject {
            property string style: "filled"
            property bool showValue: false
            property bool alwaysShowSwap: false
            property bool alwaysShowCpu: true
            property bool alwaysShowCpuTemp: false
            property bool alwaysShowDisk: false
            property bool alwaysShowRam: true
            property int memoryWarningThreshold: 95
            property int swapWarningThreshold: 85
            property int cpuWarningThreshold: 90
        }

        property JsonObject aiUsage: JsonObject {
            property bool claudeEnabled: true
            property bool codexEnabled: true
            property int tokenLimit: 1000000
            property int updateInterval: 60
        }

        property JsonObject dynamicIsland: JsonObject {
            property string visualizerStyle: "dots" // "dots", "wave", "none"
            property bool showMediaControls: false
            property string leftWidget: "none"
            property string rightWidget: "none"
        }
        property JsonObject divider: JsonObject {
            property string style: "rect" // rect - dot - space
            property int spacing: 20
        }

        property JsonObject layouts: JsonObject {
            property list<string> leftLayout: ["launcherButton", "workspaces", "activeWindow"]
            property list<string> middleLayout: ["clockWidget"]
            property list<string> rightLayout: ["sysTray", "utilButtons", "systemIcons", "powerButton"]
        }

        property list<string> screenList: [] // [comment naming a connector removed: tools/lint-monitors.sh]
        property JsonObject battery: JsonObject {
            property string style: "bar"
            property bool showPercentage: true
            property bool showCharging: true
        }
        property JsonObject utilButtons: JsonObject {
            property bool showScreenSnip: true
            property bool showColorPicker: true
            property bool showMicToggle: false
            property bool showKeyboardToggle: false
            property bool showWallpaperToggle: true
            property bool showDarkModeToggle: false
            property bool showPerformanceProfileToggle: false
            property bool showScreenRecord: false
            property bool isRecording: false
        }

        property JsonObject workspaces: JsonObject {
            property bool monochromeIcons: true
            property int shown: 10
            property bool showAppIcons: false
            property string indicatorStyle: "dot" // "dot" or "icon"
            property string style: "default" // "default", "gnome", "dots", "ticks"
            property bool alwaysShowNumbers: true
            property int showNumberDelay: 300 // milliseconds
            property list<string> numberMap: ["1", "2"] // Characters to show instead of numbers on workspace indicator
            property bool useNerdFont: false
        }
        property JsonObject weather: JsonObject {
            property bool enable: false
            property bool enableGPS: true // gps based location
            property string city: "" // When 'enableGPS' is false
            property bool useUSCS: false // Instead of metric (SI) units
            property int fetchInterval: 10 // minutes
        }
        property JsonObject indicators: JsonObject {
            property JsonObject notifications: JsonObject {
                property bool showUnreadCount: false
            }
        }
        property JsonObject tooltips: JsonObject {
            property bool enable: true
            property bool clickToShow: false
            property string style: "default"
        }
        property JsonObject media: JsonObject {
            property string preferredPlayer: ""
            property bool alwaysVisible: false
            property bool onlyTitle: false
            property int maxWidth: 280
            property int minWidth: 100
            property bool showLyrics: false
        }
    }
    property JsonObject dock: JsonObject {
        property bool enable: false
        property bool showBackground: true
        property string style: "float" // float | hug
        property string position: "bottom" // bottom | left | right
        property bool showBorder: true
        property real borderWidth: 1
        property string borderColor: "layer0Border"
        property string backgroundColor: "layer0"
        property real radius: 23
        property bool followFrameColor: false
        property bool showPreviews: true
        property bool showTooltips: true // App name on hover; shown in the preview header when previews open
        property bool scrollToCycleWindows: false // Scroll on an app icon to focus its next/previous window
        property real iconSize: 33
        property real iconSpacing: 0
        property bool showPinButton: true
        property bool showAppsButton: true
        property bool showMedia: true
        property bool monochromeIcons: true
        property real height: 60
        property real magnification: 1.2
        property bool magnify: false
        property real hoverRegionHeight: 2
        property bool pinnedOnStartup: false
        property bool hoverToReveal: true // When false, only reveals on empty workspace
        property list<string> pinnedApps: [ // IDs of pinned entries
            "org.kde.dolphin", "kitty",]
        property list<string> ignoredAppRegexes: []
    }
}
