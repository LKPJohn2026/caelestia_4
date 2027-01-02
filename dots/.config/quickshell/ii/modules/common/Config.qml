pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions
import qs.services // caelestia4: Translation

Singleton {
    id: root
    property string filePath: Directories.shellConfigPath
    property alias options: configOptionsJsonAdapter
    property alias ready: configFileView.ready
    property int readWriteDelay: 50 // milliseconds
    property bool blockWrites: false

    function setNestedValue(nestedKey, value) {
        let keys = nestedKey.split(".");
        let obj = root.options;
        let parents = [obj];

        // Traverse and collect parent objects
        for (let i = 0; i < keys.length - 1; ++i) {
            if (!obj[keys[i]] || typeof obj[keys[i]] !== "object") {
                obj[keys[i]] = {};
            }
            obj = obj[keys[i]];
            parents.push(obj);
        }

        // Convert value to correct type using JSON.parse when safe
        let convertedValue = value;
        if (typeof value === "string") {
            let trimmed = value.trim();
            if (trimmed === "true" || trimmed === "false" || !isNaN(Number(trimmed))) {
                try {
                    convertedValue = JSON.parse(trimmed);
                } catch (e) {
                    convertedValue = value;
                }
            }
        }

        obj[keys[keys.length - 1]] = convertedValue;
    }

    // caelestia4: SettingsFile.qml never lets the defaults replace a file it couldn't read, and says so here. Told a few
    // seconds later: at login the shell's own notification server and the translations come up after this file
    property var damageReport: null

    Timer {
        id: damageReportTimer
        interval: 3000
        onTriggered: {
            const r = root.damageReport;
            const kept = r.keptAs ? "\n" + Translation.tr("The damaged file is kept as %1").arg(r.keptAs) : "";
            const title = r.start ? Translation.tr("Settings file was damaged") : Translation.tr("Settings file can't be read");
            const body = !r.start ? Translation.tr("There is a mistake in it, so the settings in use stay. Correct it in %1, or change any setting: that writes the file again and keeps yours beside it.").arg(root.filePath)
                : r.restored ? Translation.tr("The last good settings are back.") + kept
                : Translation.tr("There was no good copy to go back to, so the settings start from the defaults.") + kept;
            // Tried for a while: nothing takes notifications until the shell's own server is up
            Quickshell.execDetached(["bash", "-c", 'for _ in {1..10}; do notify-send -a Shell -u critical "$1" "$2" && exit; sleep 2; done', "sh", title, body]);
        }
    }

    SettingsFile {
        id: configFileView
        path: root.filePath
        delay: root.readWriteDelay
        blockWrites: root.blockWrites
        onFoundDamaged: (start, restored, keptAs) => {
            console.warn(`[Config] ${root.filePath} could not be read${restored ? ", the last good copy is back" : ""}${keptAs ? `; kept as ${keptAs}` : ""}`);
            root.damageReport = { start, restored, keptAs };
            damageReportTimer.restart();
        }

        JsonAdapter {
            id: configOptionsJsonAdapter

            // caelestia4: "caelestia" or "ii". Written only by preset-import (scripts/presets/preset-import.py), on every
            // apply, --disable and --undo. "ii" means the applied preset carries an end-4 bar the shell can draw. It is
            // shown instead of Caelestia's only with background.usePresetLayout on ("Use its layout too", the person's
            // setting); one bar, never both. End4PcState.qml reads the two (with background.presetsEnabled) to pick
            // that one bar. Profiles and Export leave it out (nexus-export.sh: presets write it).
            property string panelFamily: "caelestia"

            // caelestia4: the applied preset's end-4 bar and dock (pctrade/end4-pC fdbcc08, its bar and dock blocks).
            // preset-import writes the whole block on every apply (defaults filled in, so nothing of one preset stays for
            // the next); modules/end4pc reads it, and Nexus shows it read-only (Panels > Preset bar, through
            // End4PcState.nexusSummary). The owner's own `bar` block below is never touched by presets (there is no
            // owner dock). floatStyleShadow, media.alwaysVisible, media.showLyrics and workspaces.showNumberDelay are
            // kept for fork parity and have no reader. Same keys, types and defaults as the fork, except keys the shell
            // keeps as the owner's or as constants, which are left out on purpose: bar.screenList, bar.weather,
            // bar.media.preferredPlayer, bar.utilButtons.isRecording, bar.topLeftIcon, bar.aiUsage and
            // dock.ignoredAppRegexes (tools/tests/end4pc-config pins this list against the fork's Config.qml). Never add
            // the preset-only lists bar.dynamicIsland.leftWidgets/rightWidgets either: they are not fork Config.qml keys,
            // only some presets carry them.
            // Kept as one contiguous block so it rebases cleanly onto branches that also edit this file.
            property JsonObject end4pc: JsonObject {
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
                    property bool showFrame: false // draw the fork's screen frame around the bar
                    property real frameThickness: 4
                    property string frameColor: "black" // a colour name (Appearance.getColorFromName)
                    property bool followFrameColor: false
                    property bool centerOnlyReserveFrame: false
                    property bool bottom: false // bar on the bottom edge instead of the top; a vertical bar on the right edge instead of the left
                    property int cornerStyle: 0 // 0 Hug, 1 Float, 2 Plain rectangle, 3 M3, 4 M3 Hug, 5 Panel, 6 Split Hug
                    property string groupColor: "layer1" // a colour name (Appearance.getColorFromName)
                    property bool floatStyleShadow: true // shadow behind the bar when cornerStyle is 1 (Float)
                    property string borderless: "pills" // segmented | transparent | pills | separated (a string, unlike bar.borderless)
                    property list<var> widgetStyles: []
                    property bool showBackground: true
                    property bool verbose: true
                    property bool vertical: false // end-4's vertical bar (modules/end4pc/verticalBar) on the left or right edge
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
                    property JsonObject dynamicIsland: JsonObject {
                        property string visualizerStyle: "dots" // dots | wave | none
                        property bool showMediaControls: false
                        property string leftWidget: "none"
                        property string rightWidget: "none"
                    }
                    property JsonObject divider: JsonObject {
                        property string style: "rect" // rect | dot | space
                        property int spacing: 20
                    }
                    property JsonObject layouts: JsonObject { // bar item ids per section, filtered by preset-import
                        property list<string> leftLayout: ["launcherButton", "workspaces", "activeWindow"]
                        property list<string> middleLayout: ["clockWidget"]
                        property list<string> rightLayout: ["sysTray", "utilButtons", "systemIcons", "powerButton"]
                    }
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
                    }
                    property JsonObject workspaces: JsonObject {
                        property bool monochromeIcons: true
                        property int shown: 10
                        property bool showAppIcons: false
                        property string indicatorStyle: "dot" // dot | icon
                        property string style: "default" // default | gnome | dots | ticks
                        property bool alwaysShowNumbers: true
                        property int showNumberDelay: 300 // milliseconds
                        property list<string> numberMap: ["1", "2"] // shown instead of the workspace numbers
                        property bool useNerdFont: false
                    }
                    property JsonObject indicators: JsonObject {
                        property JsonObject notifications: JsonObject {
                            property bool showUnreadCount: false
                        }
                    }
                    property JsonObject tooltips: JsonObject {
                        property bool enable: true
                        property bool clickToShow: false
                        property string style: "default" // default | morph
                    }
                    property JsonObject media: JsonObject {
                        property bool alwaysVisible: false
                        property bool onlyTitle: false
                        property int maxWidth: 280
                        property int minWidth: 100
                        property bool showLyrics: false
                    }
                }
                property JsonObject dock: JsonObject {
                    property bool enable: false // shown only together with the end-4 bar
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
                    property bool showTooltips: true // app name on hover; shown in the preview header when previews open
                    property bool scrollToCycleWindows: false // scroll on an app icon to focus its next or previous window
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
                    property bool hoverToReveal: true // when false, reveals only on an empty workspace
                    // Desktop entry ids of the pinned apps. Pins are kept per preset, not reset on apply: this key
                    // holds the list of the preset in use (preset-import keeps each preset's own list).
                    property list<string> pinnedApps: ["org.kde.dolphin", "kitty"]
                }
            }

            // caelestia4: behaviour settings for the Caelestia-design panel family.
            // Visual tokens (rounding, spacing, animation) live in Caelestia's ~/.config/caelestia/shell.json.
            property JsonObject caelestia: JsonObject {
                property bool dashboardTodo: true // end-4 Todo as a dashboard tab
                property bool dashboardTimer: true // end-4 Pomodoro/Stopwatch as a dashboard tab
                // Utilities drawer: quick toggle order + enabled state, as [{ "id": "wifi", "enabled": true }, ...].
                // Empty = default order (Caelestia's toggles, then the end-4 extras). Written by the toggles' edit mode.
                property list<var> quickToggles: []
                property bool utilitiesSystem: true // uptime + reload / end-4 settings / session buttons
                property bool utilitiesSliders: true // brightness / volume / mic sliders
                property bool desktopWeather: true // weather beside Caelestia's desktop clock (modules/caelestia/background/DesktopClock.qml)
                // caelestia4: hovering a button of a preset's end-4 bar opens Caelestia's popout for it (volume, network,
                // bluetooth, battery, keyboard layout, updates, the window title) in place of the end-4 tooltip; off:
                // the end-4 bar as it was (modules/end4pc/bar/PopoutControl.qml). Never a tray icon's menu: that is
                // end-4's, on a right click, whatever this says. The owner's, not a preset's: no preset writes it
                property bool presetBarPopouts: true
                property JsonObject randomWallpaper: JsonObject { // settings > Appearance > Wallpaper (scripts/caelestia4/random-wallpaper.sh)
                    property string source: "wallhaven" // wallhaven | konachan | yandere
                    property bool matchScreen: true // only images at least as large as the biggest monitor
                    property bool preferScreenRatio: true // same shape (aspect ratio) as the biggest monitor first, then the closest
                }
                property JsonObject idle: JsonObject { // hypridle timers, written by scripts/caelestia4/hypridle-timeouts.sh (0 = never)
                    property int lockMinutes: 5
                    property int screenOffMinutes: 10
                    property int suspendMinutes: 15 // 0 = never: for a machine where waking kills hyprlock or Xwayland (docs/install.md, Lock screen)
                    property bool lockBeforeSleep: true
                }
                property JsonObject overview: JsonObject { // Caelestia-style overview (modules/caelestia/overview)
                    property bool altTabSkipEmpty: true // Alt+Tab cycles only through workspaces with windows (+ the current one)
                }
                property JsonObject windowAnimations: JsonObject { // read by Hyprland too (hypr/hyprland/animations.lua)
                    property string style: "default" // one of the styles there; adapters/WindowAnimations.qml sends a change
                }
                property JsonObject backgroundMute: JsonObject { // mute games' audio while their window isn't focused
                    property bool enable: true
                    property string classes: "^(steam_app_\\d+|gamescope)$" // window classes treated as games (regex)
                }
                property JsonObject session: JsonObject {
                    property bool holdToConfirm: false // log out, restart and shut down run after a hold, not a click
                }
                property JsonObject games: JsonObject {
                    property bool keepAwake: false // no lock, screen off or sleep while a game is fullscreen (GamesAwake.qml)
                    // One game or local AI job at a time on the graphics card (OneHeavyApp.qml starts the watcher,
                    // scripts/caelestia4/gpu-turn-watch.py; the gpu-turn command reads this file itself)
                    property bool oneHeavyApp: false
                    property bool fansFull: false // all fans at full speed while one works; needs oneHeavyApp
                }
            }

            property JsonObject policies: JsonObject {
                property int ai: 1 // 0: No | 1: Yes | 2: Local
                property int weeb: 1 // 0: No | 1: Open | 2: Closet
            }

            property JsonObject ai: JsonObject {
                property string systemPrompt: "## Style\n- Use casual tone, don't be formal!\n- Always be brief and to the point, unless asked otherwise\n- Don't repeat the user's question\n- Be approachable: Avoid using overly complicated, domain-specific terms and provide analogies when asked to explain a concept\n\n## Context (ignore when irrelevant)\n- You are a helpful and inspiring sidebar assistant on a {DISTRO} Linux system\n- Desktop environment: {DE}\n- Current date & time: {DATETIME}\n- Focused app: {WINDOWCLASS}\n\n## Presentation\n- Use Markdown features in your response: \n  - **Bold** text to **highlight keywords** in your response\n  - **Split long information into small sections** with h2 headers and a relevant emoji at the start of it (for example `## 🐧 Linux`). Bullet points are preferred over long paragraphs, unless you're offering writing support or instructed otherwise by the user.\n- Asked to compare different options? You should firstly use a table to compare the main aspects, then elaborate or include relevant comments from online forums *after* the table. Make sure to provide a final recommendation for the user's use case!\n- Use LaTeX formatting for mathematical and scientific notations whenever appropriate. Enclose all LaTeX '$$' delimiters. NEVER generate LaTeX code in a latex block unless the user explicitly asks for it. DO NOT use LaTeX for regular documents (resumes, letters, essays, CVs, etc.).\n\nThanks!\n"
                property string tool: "functions" // search, functions, or none
                // caelestia4: limits of the assistant's tool loop. Under ai.*, which the model can't set (safety.js)
                property int maxSteps: 8 // follow-up requests per user message, 0 = no limit
                property int maxTurnTokens: 0 // tokens per user message, 0 = no limit
                property int commandTimeout: 120 // seconds a command may run, 0 = no limit
                property int toolOutputLimit: 12000 // characters of a command's output kept, 0 = all
                property JsonObject sandbox: JsonObject {
                    property bool enable: false // run_shell_command inside bubblewrap
                }
                property JsonObject context: JsonObject {
                    property bool desktop: true // tell the model about this desktop's guide and its settings command
                }
                property list<var> extraModels: [
                    {
                        "api_format": "openai", // Most of the time you want "openai". Use "gemini" for Google's models
                        "description": "This is a custom model. Edit the config to add more! | Anyway, this is DeepSeek R1 Distill LLaMA 70B",
                        "endpoint": "https://openrouter.ai/api/v1/chat/completions",
                        "homepage": "https://openrouter.ai/deepseek/deepseek-r1-distill-llama-70b:free", // Not mandatory
                        "icon": "spark-symbolic", // Not mandatory
                        "key_get_link": "https://openrouter.ai/settings/keys", // Not mandatory
                        "key_id": "openrouter",
                        "model": "deepseek/deepseek-r1-distill-llama-70b:free",
                        "name": "Custom: DS R1 Dstl. LLaMA 70B",
                        "requires_key": true
                    }
                ]
                // caelestia4: the sidebar's second backend, a coding agent over ACP (services/acp/AcpClient.qml). Under
                // ai.*, so neither the built-in model nor the agent's settings tools can change the agent or its command
                property string backend: "builtin" // caelestia4: "builtin" (services/Ai.qml) or "acp" (an agent)
                property JsonObject acp: JsonObject { // caelestia4
                    property string agent: "Claude" // caelestia4: the name of the entry of agents to use
                    // caelestia4: command is split on spaces (no shell, ~/ is home); cwd "" is a folder of the shell's own;
                    // startMode is the mode set on a new session (one that asks); local marks an agent allowed when
                    // policies.ai is 2 (local models only); login and install are shown when it is not signed in or not
                    // installed. No key or token here: the agent signs in on its own. terminal continues a session in a
                    // terminal ({session} is its id; split on spaces, no shell); claudeMeta sends Claude's session
                    // options (bypass mode off, the ask and deny rules of computer use)
                    property list<var> agents: [
                        {
                            "name": "Claude",
                            "command": "~/.local/share/caelestia4/acp/claude/node_modules/.bin/claude-agent-acp",
                            "cwd": "",
                            "startMode": "default",
                            "local": false,
                            "login": "Run claude in a terminal, type /login, then send your message again",
                            "install": "~/.config/quickshell/ii/scripts/caelestia4/acp-install.py claude",
                            "terminal": "claude --resume {session}",
                            "claudeMeta": true
                        }
                    ]
                    property bool shellTools: true // caelestia4: offer the shell's settings tools (scripts/caelestia4/shell-mcp.py)
                    property int maxLineKiB: 4096 // caelestia4: a longer line from the agent is dropped (scripts/caelestia4/acp-relay.py)
                    // caelestia4: computer-use MCP servers you added to the agent: each call asks you; off = denied
                    property bool computerUse: false
                    // caelestia4: [{ "name": "hypruse", "stop": "hypruse stop", "match": "hypruse" }]: stop is split
                    // on spaces (no shell), match is the server's program name (agent-panic.py: argv[0], or the
                    // script an interpreter runs)
                    property list<var> handsServers: []
                    property bool panicStopsYdotool: true // caelestia4: with computerUse on, panic stops ydotool too
                    property bool barIndicator: true // caelestia4: the agent-busy bar icon (the hands one shows anyway)
                    property bool terminalHandoff: true // caelestia4: /terminal and Super+Ctrl+Shift+A
                    property JsonObject usage: JsonObject { // caelestia4: the usage meter in the sidebar's status row
                        property bool showLimits: true // caelestia4: the 5-hour and 7-day limits (Claude only)
                        property bool showCost: true // caelestia4: the cost so far (an equivalent) next to the 5-hour %
                    }
                }
                // caelestia4: text from outside (notifications, crash logs, the clipboard, selected text) put in the assistant's
                // input, fenced and never sent by the shell; sending it taints the session
                property JsonObject handoff: JsonObject { // caelestia4
                    property bool notifications: true // caelestia4: "Ask the agent" on notifications (pre-fills only)
                    property bool selection: true // caelestia4: Super+Ctrl+E puts the selected text in the input
                    // caelestia4: apps whose notifications get no button (case and outer spaces ignored), and whose
                    // windows' selected text is not read
                    property list<string> blockApps: ["KeePassXC", "Bitwarden", "1Password", "Proton Pass",
                        "KDE Connect"]
                    property bool crashes: true // caelestia4: report crashes and failed units (crash-report.py)
                    property string crashScope: "shell" // caelestia4: "shell", "units" (caelestia4-*) or "all"
                    property int crashPollMin: 10 // caelestia4: minutes between crash checks (2..120)
                    property int maxChars: 6000 // caelestia4: the longest text put in the input
                }
                // caelestia4: dictation into the assistant's input through Voxtype (services/Dictation.qml), which you
                // install and start yourself. Text comes by Voxtype's file contract; nothing is typed or pasted
                property JsonObject dictation: JsonObject { // caelestia4
                    property bool enabled: false // caelestia4: off: no Voxtype process runs
                    property string command: "voxtype" // caelestia4: a program name or an absolute path, nothing else
                    property int timeoutSec: 120 // caelestia4: a recording is cancelled after this long
                    property int maxChars: 4000 // caelestia4: the longest transcript kept
                    property bool cancelOnClose: true // caelestia4: closing the sidebar cancels a recording
                    property bool holdToTalk: false // caelestia4: Super+Ctrl+D records while held (needs a live check)
                }
                // caelestia4: the Review control on a finished answer, the Team page (review requests, shared rooms)
                // and the local Ollama send. Off by default; nothing is sent without its own Send click
                property JsonObject review: JsonObject {
                    property bool enabled: false
                    // days a review room log with no new post is kept (team-room.py --days, 1-30); expiry runs at
                    // startup and when a new log is made (services/team/TeamController.qml)
                    property int keepDays: 7
                    // the bar's review counts (running reviews, waiting requests: bar/components/StatusIcons.qml)
                    property bool barCounts: true
                }
                // caelestia4: how much of the Claude and Codex plans' limits is used, in the bar (adapters/AiLimits.qml).
                // Off by default: it starts the claude and codex programs, which contact Anthropic and OpenAI
                property JsonObject limits: JsonObject {
                    property bool bar: false
                    property bool claude: true
                    property bool codex: true
                    property int refreshMin: 15 // minutes between two questions (5-120)
                }
            }

            property JsonObject appearance: JsonObject {
                property bool extraBackgroundTint: true
                property int fakeScreenRounding: 2 // 0: None | 1: Always | 2: When not fullscreen
                property JsonObject fonts: JsonObject {
                    property string main: "Google Sans Flex"
                    property string numbers: "Google Sans Flex"
                    property string title: "Google Sans Flex"
                    property string iconNerd: "JetBrains Mono NF"
                    property string monospace: "JetBrains Mono NF"
                    property string reading: "Readex Pro"
                    property string expressive: "Space Grotesk"
                }
                property JsonObject transparency: JsonObject {
                    property bool enable: false
                    property bool automatic: true
                    property real backgroundTransparency: 0.11
                    property real contentTransparency: 0.57
                }
                property JsonObject wallpaperTheming: JsonObject {
                    property bool enableAppsAndShell: true
                    property bool enableQtApps: true
                    property bool enableTerminal: true
                    property JsonObject terminalGenerationProps: JsonObject {
                        property real harmony: 0.6
                        property real harmonizeThreshold: 100
                        property real termFgBoost: 0.35
                        property bool forceDarkMode: false
                    }
                }
                property JsonObject palette: JsonObject {
                    property string type: "auto" // Allowed: auto, scheme-content, scheme-expressive, scheme-fidelity, scheme-fruit-salad, scheme-monochrome, scheme-neutral, scheme-rainbow, scheme-tonal-spot
                    property string accentColor: ""
                }
            }

            property JsonObject audio: JsonObject {
                // Values in %
                property JsonObject protection: JsonObject {
                    // Prevent sudden bangs
                    property bool enable: false
                    property real maxAllowedIncrease: 10
                    property real maxAllowed: 99
                }
            }

            property JsonObject apps: JsonObject {
                property string bluetooth: "kcmshell6 kcm_bluetooth"
                property string changePassword: "kitty -1 --hold=yes fish -i -c 'passwd'"
                property string network: "kcmshell6 kcm_networkmanagement"
                property string manageUser: "kcmshell6 kcm_users"
                property string networkEthernet: "kcmshell6 kcm_networkmanagement"
                property string taskManager: "kitty -1 btop" // caelestia4: was Plasma's System Monitor
                property string terminal: "kitty -1" // This is only for shell actions
                property string update: "kitty -1 --hold=yes fish -i -c 'pkexec pacman -Syu'"
                property string volumeMixer: `~/.config/hypr/hyprland/scripts/launch_first_available.sh "pavucontrol-qt" "pavucontrol"`
            }

            property JsonObject background: JsonObject {
                property JsonObject widgets: JsonObject {
                    // caelestia4: the widgets below come from end4-pC (pcwidgets). x and y are in the coordinates of a
                    // canvas this size (the screen they were placed on, or a preset's own); every screen scales
                    // them to its own size, so a layout keeps its shape on any aspect ratio. 0 = the screen's own size.
                    property JsonObject canvas: JsonObject {
                        property real width: 0
                        property real height: 0
                    }
                    // how much larger widgets are drawn. 0 = the screen's height over the canvas's, so a preset's widgets
                    // take the share of the screen they take in its preview (1 without a canvas)
                    property real scale: 0
                    property bool blurWidgets: false
                    property real blurRadius: 32
                    property JsonObject glass: JsonObject {
                        property bool enable: false // not ported: no liquid glass shader here
                    }
                    property bool shadow: true
                    property JsonObject clock: JsonObject {
                        property bool enable: false // caelestia4: Caelestia's desktop clock is the default (Settings > Desktop > Desktop clock)
                        property bool showOnlyWhenLocked: false
                        property string placementStrategy: "leastBusy" // "free", "leastBusy", "mostBusy"
                        property real x: 100
                        property real y: 100
                        property real z: 0
                        property string style: "cookie"        // Options: "cookie", "digital", "daily", "pixel"
                        property string color: ""
                        property string styleLocked: "cookie"  // Options: "cookie", "digital", "daily", "pixel"
                        property JsonObject cookie: JsonObject {
                            property bool aiStyling: false
                            property int sides: 14
                            property string dialNumberStyle: "full"   // Options: "dots" , "numbers", "full" , "none"
                            property string hourHandStyle: "fill"     // Options: "classic", "fill", "hollow", "hide"
                            property string minuteHandStyle: "medium" // Options "classic", "thin", "medium", "bold", "hide"
                            property string secondHandStyle: "dot"    // Options: "dot", "line", "classic", "hide"
                            property string dateStyle: "bubble"       // Options: "border", "rect", "bubble" , "hide"
                            property bool timeIndicators: true
                            property bool hourMarks: false
                            property bool dateInClock: true
                            property bool constantlyRotate: false
                            property bool useSineCookie: false
                        }
                        property JsonObject digital: JsonObject {
                            property bool adaptiveAlignment: true
                            property bool showDate: true
                            property bool animateChange: true
                            property bool vertical: false
                            property JsonObject font: JsonObject {
                                property string family: "Google Sans Flex"
                                property real weight: 350
                                property real width: 100
                                property real size: 90
                                property real roundness: 0
                            }
                        }
                        property JsonObject daily: JsonObject {
                            property string variant: "badge" // Options: "badge", "morning", "script", "bold"
                        }
                        property JsonObject pixel: JsonObject {
                            property string orientation: "vertical"
                        }
                        property JsonObject quote: JsonObject {
                            property bool enable: false
                            property string text: ""
                            property bool followClock: false
                        }
                    }
                    property JsonObject weather: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "1x3"
                        property bool expanded: false
                    }
                    property JsonObject calendar: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "2x2"
                    }
                    property JsonObject media: JsonObject {
                        property bool enable: false
                        property bool showControls: true
                        property bool showLyrics: false
                        property bool showTitles: true
                        property string backgroundShape: "Cookie4Sided"
                        property string placementStrategy: "free"
                        property real x: 800
                        property real y: 500
                        property real z: 0
                        property string sizeMode: "1x3"
                    }
                    property JsonObject customImage: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property string shape: "Cookie4Sided"
                        property real size: 200
                    }
                    property JsonObject userCard: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "1x2" // 1x1, 1x2, 2x2, 2x3
                    }
                    property JsonObject worldClock: JsonObject {
                        property bool enable: false
                        property list<string> timezones: ["Australia/Sydney", "Asia/Tokyo", "Europe/London", "America/New_York"]
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "2x2" // 2x2, 4x1
                        property bool vertical: false
                        property int clockCount: 4
                    }
                    property JsonObject resources: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property bool vertical: false
                    }
                    property JsonObject notes: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }
                    property JsonObject timers: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property bool vertical: false
                    }
                    property JsonObject todo: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }
                    property JsonObject images: JsonObject { // an image converter (ffmpeg, ImageMagick)
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }
                    property JsonObject imageCard: JsonObject { // a picture in a card: drop one on it
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property string sizeMode: "1x2" // rows x columns: "1x1", "1x2", "1x3", "2x2", "2x3"
                    }
                    property JsonObject sticker: JsonObject { // a cut-out picture (png, svg, webp, gif) with an outline
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property real size: 200
                        property real rotation: 0
                        property string outlineColor: "#ffffff"
                        property real outlineWidth: 8
                    }
                    property JsonObject customText: JsonObject { // double-click to edit
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 300
                        property real z: 0
                        property string content: "Hello world"
                        property string fontFamily: "Pacifico" // caelestia4: was Caveat, which has no Vietnamese letters with two marks
                        property int fontSize: 72
                        property string color: "" // "" = automatic, otherwise an Appearance color name
                        property string alignment: "center" // "left", "center", "right"
                        property bool shadow: true
                    }
                    // caelestia4: end4-pC's visualizer (pcwidgets/visualizer); a ring is placed like any widget, the
                    // other styles run along the bottom of the screen
                    property JsonObject visualizer: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 0
                        property real y: 0
                        property real z: -1000
                        property string style: "bars" // "bars", "mirror", "aurora", "ring", "dots"
                        property string colorSource: "theme" // "theme", "cover" (shader styles)
                        property real sensitivity: 1
                        property int height: 260 // mirror, aurora and dots
                        property int ringSize: 380
                    }
                }
                property bool widgetsLocked: false // right-click a widget to lock or unlock them all
                property bool readableText: true // text on the bare wallpaper as light or dark as the picture under it needs (services/WallpaperTone.qml)
                // caelestia4: the person or object of the wallpaper stands in front of the desktop clock (services/SubjectCut.qml).
                // It needs a model that is only downloaded when the user says yes in Nexus. skip: wallpapers left out
                property JsonObject depth: JsonObject {
                    property bool enable: false
                    property list<string> skip: []
                }
                property bool showGrid: true // a grid while a widget is dragged (they snap to it)
                property bool showSnapLines: true // where a dropped widget's edges are, for a moment
                property bool saveToPreset: true // widgets moved with the mouse are saved into the preset applied last (services/PresetLayout.qml)
                property bool workspacePresets: false // each workspace keeps the preset applied on it (services/WorkspacePresets.qml)
                // caelestia4: "Use its layout too". Off: a preset changes the look only, and the Caelestia bar, frame and
                // dashboard stay. On: the applied preset's own bar and dock replace them (End4PcState.wanted). The
                // person's setting: no preset command writes it
                property bool usePresetLayout: false
                // caelestia4: usePresetLayout was decided once from what a version without it left, so that an update
                // changes nothing on screen (preset-import.py --settle-layout, which alone writes this)
                property bool usePresetLayoutDecided: false
                property bool presetsEnabled: true // caelestia4: off = your own wallpaper, widgets and colours, presets refused (preset-import.py --disable / --enable sets it)
                property string lockWall: "" // caelestia4: a preset's lock screen wallpaper (hyprlock/lockwall.conf), for widgets
                property string wallpaperPath: ""
                property string thumbnailPath: ""
                // caelestia4: a video wallpaper pauses while windows cover its screen (adapters/Wallpapers.qml). Off: it
                // keeps playing under them; the pause while the shell's lock screen is on stays either way
                property bool videoPauseWhenCovered: true
                // caelestia4: another wallpaper every so often (services/WallpaperShuffle.qml)
                property JsonObject wallpaperShuffle: JsonObject {
                    property bool enable: false
                    property int minutes: 30
                    property string from: "folder" // or "favourites"
                    property bool sameShape: false // only pictures of about the screen's shape
                    property bool withPreset: false // also while the preset that is on has a wallpaper
                }
                // caelestia4: show wallpapers at the screen's resolution: Upscayl's AI model (/usr/share/upscayl/models) up,
                // Lanczos down, the whole picture kept (scripts/caelestia4/wallpaper-fit.py)
                property JsonObject wallpaperFit: JsonObject {
                    property bool enable: true
                    property string model: "digital-art-4x"
                    // what fills a screen of another shape: "cover" (cut off), "contain-blur", "seam" (seam carving)
                    property string mode: "cover"
                }
                // caelestia4: a random wallpaper transition at each change (adapters/WallTransition.qml; Nexus → Wallpaper &
                // style → Transition: Random). Off = shell.json background.wallpaperTransition. `pool` holds Caelestia's
                // WallTransition names; the default leaves out the six that draw circles or squares,
                // stretched on a very wide screen (Iris, PolkaDotsCurtain, InkSplash, InkwellDrop, PuzzleRight,
                // RandomSquares)
                property JsonObject transitionRandom: JsonObject {
                    property bool enable: false
                    property list<string> pool: ["ChromaticBloom", "ColourDistance", "Crossfade", "Crosshatch", "Crosswarp",
                        "Directional", "DirectionalWipe", "FadeColour", "Glitch", "GlitchDisplace", "HeatMelt", "Morph",
                        "ParametricGlitch", "Perlin", "Pixelate", "PixelfadeWave", "PlasmaFlow", "Smoke", "SoftWarpFade",
                        "VoronoiShatter", "ZoomBlurPull"]
                    property bool noRepeat: true // never the same one twice in a row
                }
                property bool hideWhenFullscreen: true
                property JsonObject parallax: JsonObject {
                    property bool vertical: false
                    property bool autoVertical: false
                    property bool enableWorkspace: false
                    property real workspaceZoom: 1.07 // Relative to wallpaper size
                    property bool enableSidebar: false
                    property real widgetsFactor: 1.2
                }
            }

            property JsonObject bar: JsonObject {
                property JsonObject media: JsonObject {
                    property string preferredPlayer: "" // pcwidgets' MprisController: a player name to prefer (e.g. spotify)
                }
                property JsonObject autoHide: JsonObject {
                    property bool enable: false
                    property int hoverRegionWidth: 2
                    property bool pushWindows: false
                    property JsonObject showWhenPressingSuper: JsonObject {
                        property bool enable: true
                        property int delay: 140
                    }
                }
                property bool bottom: false // Instead of top
                property int cornerStyle: 0 // 0: Hug | 1: Float | 2: Plain rectangle
                property bool floatStyleShadow: true // Show shadow behind bar when cornerStyle == 1 (Float)
                property bool borderless: false // true for no grouping of items
                property string topLeftIcon: "spark" // Options: "distro" or any icon name in ~/.config/quickshell/ii/assets/icons
                property bool showBackground: true
                property bool verbose: true
                property bool vertical: false
                property JsonObject resources: JsonObject {
                    property bool alwaysShowSwap: true
                    property bool alwaysShowCpu: true
                    property int memoryWarningThreshold: 95
                    property int swapWarningThreshold: 85
                    property int cpuWarningThreshold: 90
                }
                property list<string> screenList: [] // List of screen names, as the 'hyprctl monitors' command shows them
                property JsonObject utilButtons: JsonObject {
                    property bool showScreenSnip: true
                    property bool showColorPicker: false
                    property bool showMicToggle: false
                    property bool showKeyboardToggle: true
                    property bool showDarkModeToggle: true
                    property bool showPerformanceProfileToggle: false
                    property bool showScreenRecord: false
                }
                property JsonObject workspaces: JsonObject {
                    property bool monochromeIcons: true
                    property int shown: 10
                    property bool showAppIcons: true
                    property bool alwaysShowNumbers: false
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
                    property bool clickToShow: false
                }
            }

            property JsonObject battery: JsonObject {
                property int low: 20
                property int critical: 5
                property int full: 101
                property bool automaticSuspend: true
                property int suspend: 3
            }

            property JsonObject bluetooth: JsonObject {
                // Keep the existing agent in charge until the user opts in.
                property bool answerPairingRequests: false
                // obexd takes one receiving agent, so the shell only becomes it when asked to.
                property bool receiveFiles: false
            }

            property JsonObject calendar: JsonObject {
                property string locale: "en-GB"
                // caelestia4: services/CalendarEvents.qml and the calendars that show it
                property string holidays: "auto" // auto | none | a country of services/calendar/holidays.js (VN)
                property bool lunarDates: false // the Vietnamese lunar day under each day of the dashboard's calendar
                property bool weekNumbers: false // in the dashboard's calendar
                property int remindMinutes: 10 // before an event with a time; -1 = no reminders at all
            }

            property JsonObject cheatsheet: JsonObject {
                // Use a nerdfont to see the icons
                // 0: 󰖳  | 1: 󰌽 | 2: 󰘳 | 3:  | 4: 󰨡
                // 5:  | 6:  | 7: 󰣇 | 8:  | 9: 
                // 10:  | 11:  | 12:  | 13:  | 14: 󱄛
                property string superKey: ""
                property bool useMacSymbol: false
                property bool splitButtons: false
                property bool useMouseSymbol: false
                property bool useFnSymbol: false
                property JsonObject fontSize: JsonObject {
                    property int key: 12 // caelestia4: a plain number: a default that follows the text size would be saved as the owner's choice
                    property int comment: 12
                }
            }

            property JsonObject conflictKiller: JsonObject {
                property bool autoKillNotificationDaemons: false
                property bool autoKillTrays: false
            }

            property JsonObject crosshair: JsonObject {
                // Valorant crosshair format. Use https://www.vcrdb.net/builder
                property string code: "0;P;d;1;0l;10;0o;2;1b;0"
            }

            property JsonObject interactions: JsonObject {
                property JsonObject scrolling: JsonObject {
                    property bool fasterTouchpadScroll: false // Enable faster scrolling with touchpad
                    property int mouseScrollDeltaThreshold: 120 // delta >= this then it gets detected as mouse scroll rather than touchpad
                    property int mouseScrollFactor: 120
                    property int touchpadScrollFactor: 450
                    property real touchpadSensitivity: 3.5 // caelestia4: end4-pC's TouchpadScrollArea (world clock city list)
                }
                property JsonObject deadPixelWorkaround: JsonObject { // Hyprland leaves out 1 pixel on the right for interactions
                    property bool enable: false
                }
            }

            property JsonObject language: JsonObject {
                // caelestia4: the shell's copy of Caelestia's general.language ("auto": the system's), for the scripts that
                // read this file. A value written here by hand goes into general.language (ServiceLoader)
                property string ui: "auto"
                property string synced: "auto" // caelestia4: `ui` as ServiceLoader last left it, to tell a hand edit from an old copy
                property JsonObject translator: JsonObject {
                    property string engine: "auto" // Run `trans -list-engines` for available engines. auto should use google
                    property string targetLanguage: "auto" // Run `trans -list-all` for available languages
                    property string sourceLanguage: "auto"
                }
            }

            property JsonObject launcher: JsonObject {
                property list<string> pinnedApps: [ "atlas", "kitty", "cmake-gui"] // caelestia4: Atlas
            }

            property JsonObject light: JsonObject {
                property JsonObject night: JsonObject {
                    property bool automatic: true
                    property string from: "19:00" // Format: "HH:mm", 24-hour time
                    property string to: "06:30"   // Format: "HH:mm", 24-hour time
                    property int colorTemperature: 5000
                }
                property JsonObject antiFlashbang: JsonObject {
                    property bool enable: false
                }
            }

            property JsonObject lock: JsonObject {
                property bool useHyprlock: false
                property bool launchOnStartup: false
                property JsonObject blur: JsonObject {
                    property bool enable: true
                    property real radius: 100
                    property real extraZoom: 1.1
                }
                property bool centerClock: true
                property bool showLockedText: true
                property bool showWidgets: false // pcwidgets: desktop widgets stay visible while locked
                property JsonObject security: JsonObject {
                    property bool unlockKeyring: true
                    property bool requirePasswordToPower: false
                }
                property bool materialShapeChars: true
            }

            property JsonObject media: JsonObject {
                // Attempt to remove dupes (the aggregator playerctl one and browsers' native ones when there's plasma browser integration)
                property bool filterDuplicatePlayers: true
            }

            property JsonObject networking: JsonObject {
                property string userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
            }

            property JsonObject notifications: JsonObject {
                property int timeout: 7000
                property bool urgentInDnd: true // caelestia4: urgent ones still pop up in Do not disturb
                property bool mergeRepeated: true // caelestia4: the same one again counts up on its card (Notifs.repeatOf)
                // caelestia4: upstream 9e1568f renamed notifications.monitor -> forceMonitor in the settings page and
                // NotificationPopup but not here, so both read an undefined object
                property JsonObject forceMonitor: JsonObject {
                    property bool enable: false
                    property string name: "" // Name of the monitor to show notifications on, as the 'hyprctl monitors' command shows it
                }
            }

            property JsonObject osd: JsonObject {
                property int timeout: 1000
            }

            property JsonObject osk: JsonObject {
                property string layout: "qwerty_full"
                property bool pinnedOnStartup: false
            }

            property JsonObject overlay: JsonObject {
                property bool openingZoomAnimation: true
                property bool darkenScreen: true
                property real clickthroughOpacity: 0.8
                property JsonObject floatingImage: JsonObject {
                    property string imageSource: "https://media.tenor.com/H5U5bJzj3oAAAAAi/kukuru.gif"
                    property real scale: 0.5
                }
            }

            property JsonObject overview: JsonObject {
                property bool enable: true
                property real scale: 0.18 // Relative to screen size
                property real rows: 2
                property real columns: 5
                property bool orderRightLeft: false
                property bool orderBottomUp: false
                property bool centerIcons: true
            }

            // caelestia4: end4-pC's profile (its user card); the avatar is ~/.face unless both are set
            property JsonObject profile: JsonObject {
                property string avatarPath: ""
                property string avatarPicture: ""
                property string displayName: "" // empty = the user name
            }
            property JsonObject regionSelector: JsonObject {
                property JsonObject targetRegions: JsonObject {
                    property bool windows: true
                    property bool layers: false
                    property bool content: true
                    property bool showLabel: false
                    property real opacity: 0.3
                    property real contentRegionOpacity: 0.8
                    property int selectionPadding: 5
                }
                property JsonObject rect: JsonObject {
                    property bool showAimLines: true
                }
                property JsonObject circle: JsonObject {
                    property int strokeWidth: 6
                    property int padding: 10
                }
                property JsonObject annotation: JsonObject {
                    property bool useSatty: false
                    property bool inPlace: true // caelestia4: with the shell's own tools (modules/caelestia/shot); useSatty wins
                }
                property JsonObject pins: JsonObject { // caelestia4: pinned pictures (modules/caelestia/shot)
                    property bool overFullscreen: false
                }
            }

            property JsonObject resources: JsonObject {
                property int updateInterval: 3000
                property int historyLength: 60
            }

            property JsonObject tray: JsonObject {
                property bool monochromeIcons: true
                property bool showItemId: false
                property bool invertPinnedItems: true // Makes the below a whitelist for the tray and blacklist for the pinned area
                property list<var> pinnedItems: [ "Fcitx" ]
                property bool filterPassive: true
            }

            property JsonObject musicRecognition: JsonObject {
                property int timeout: 16
                property int interval: 4
            }

            property JsonObject search: JsonObject {
                property int nonAppResultDelay: 30 // This prevents lagging when typing
                property string engineBaseUrl: "https://www.google.com/search?q="
                property list<string> excludedSites: ["quora.com", "facebook.com"]
                property bool sloppy: false // Uses levenshtein distance based scoring instead of fuzzy sort. Very weird.
                // caelestia4: the launcher's list for text without a prefix: apps, open windows, settings, files and
                // sums at once (modules/caelestia/launcher/services/unified.js). Off: apps only
                property JsonObject unified: JsonObject {
                    property bool enable: true
                    property bool windows: true
                    property bool settings: true
                    property bool files: true // file names in `folders`, listed only while the launcher is open
                    property list<string> folders: [] // empty: Desktop, Documents, Downloads, Music, Pictures, Videos
                    property int perKind: 3 // rows of each kind besides apps (1..8)
                }
                property JsonObject prefix: JsonObject {
                    property bool showDefaultActionsWithoutPrefix: true
                    property string action: "/"
                    property string app: ">"
                    property string clipboard: ";"
                    property string emojis: ":"
                    property string math: "="
                    property string shellCommand: "$"
                    property string webSearch: "?"
                }
                property JsonObject imageSearch: JsonObject {
                    property string imageSearchEngineBaseUrl: "https://lens.google.com/uploadbyurl?url="
                    property bool useCircleSelection: false
                }
            }

            property JsonObject sidebar: JsonObject {
                property bool keepRightSidebarLoaded: true
                property string bannerImage: "" // caelestia4: a preset's banner, on end4-pC's user card
                property JsonObject translator: JsonObject {
                    property bool enable: false
                    property int delay: 300 // Delay before sending request. Reduces (potential) rate limits and lag.
                }
                property JsonObject ai: JsonObject {
                    property bool textFadeIn: false
                }
                property JsonObject booru: JsonObject {
                    property bool allowNsfw: false
                    property string defaultProvider: "yandere"
                    property int limit: 20
                    property JsonObject zerochan: JsonObject {
                        property string username: "[unset]"
                    }
                    property JsonObject wallhaven: JsonObject { // caelestia4
                        property string categories: "010" // general/anime/people bits: "010" = anime only, "111" = all
                        property string sorting: "relevance" // for searches: relevance, date_added, views, favorites, toplist, random
                    }
                }
                property JsonObject cornerOpen: JsonObject {
                    property bool enable: true
                    property bool bottom: false
                    property bool valueScroll: true
                    property bool clickless: false
                    property int cornerRegionWidth: 250
                    property int cornerRegionHeight: 5
                    property bool visualize: false
                    property bool clicklessCornerEnd: true
                    property int clicklessCornerVerticalOffset: 1
                }

                property JsonObject quickToggles: JsonObject {
                    property string style: "android" // Options: classic, android
                    property JsonObject android: JsonObject {
                        property int columns: 5
                        property list<var> toggles: [
                            { "size": 2, "type": "network" },
                            { "size": 2, "type": "bluetooth"  },
                            { "size": 1, "type": "idleInhibitor" },
                            { "size": 1, "type": "mic" },
                            { "size": 2, "type": "audio" },
                            { "size": 2, "type": "nightLight" }
                        ]
                    }
                }

                property JsonObject quickSliders: JsonObject {
                    property bool enable: false
                    property bool showMic: false
                    property bool showVolume: true
                    property bool showBrightness: true
                }
            }

            property JsonObject screenRecord: JsonObject {
                property string savePath: Directories.videos.replace("file://","") // strip "file://"
            }

            property JsonObject screenSnip: JsonObject {
                property string savePath: "" // only copy to clipboard when empty
                property bool notify: true // caelestia4: a notification with buttons once one is saved (scripts/images/screenshot.sh)
            }

            property JsonObject sounds: JsonObject {
                property bool battery: false
                property bool pomodoro: false
                property string theme: "freedesktop"
            }

            property JsonObject time: JsonObject {
                // https://doc.qt.io/qt-6/qtime.html#toString
                property string format: "hh:mm"
                property string shortDateFormat: "dd/MM"
                property string dateWithYearFormat: "dd/MM/yyyy"
                property string dateFormat: "ddd, dd/MM"
                property JsonObject pomodoro: JsonObject {
                    property int breakTime: 300
                    property int cyclesBeforeLongBreak: 4
                    property int focus: 1500
                    property int longBreak: 900
                }
                property bool secondPrecision: false
            }

            property JsonObject updates: JsonObject {
                property bool enableCheck: true
                property int checkInterval: 120 // minutes
                property int adviseUpdateThreshold: 75 // packages
                property int stronglyAdviseUpdateThreshold: 200 // packages
                // caelestia4: the shell's Shutdown and Restart install what needs no password first
                // (modules/caelestia/adapters/SessionCommands.qml; off by default)
                property bool updateBeforePowerOff: false
                // caelestia4: a new version of the shell that fails to start three times is replaced by the last one that
                // ran (scripts/caelestia4/shell-guard.sh reads it here; a file it can't read counts as on)
                property bool returnToLastGood: true
            }
            
            // caelestia4: Nexus > System check: the checks whose findings are not to be shown again (their ids)
            property JsonObject systemCheck: JsonObject {
                property list<string> ignored: []
            }

            property JsonObject wallpaperSelector: JsonObject {
                property bool useSystemFileDialog: false
            }
            
            property JsonObject windows: JsonObject {
                property bool showTitlebar: true // Client-side decoration for shell apps
                property bool centerTitle: true
            }

            property JsonObject hacks: JsonObject {
                property int arbitraryRaceConditionDelay: 20 // milliseconds
            }

            property JsonObject workSafety: JsonObject {
                property JsonObject enable: JsonObject {
                    property bool wallpaper: false
                    property bool clipboard: false
                }
                property JsonObject triggerCondition: JsonObject {
                    property list<string> networkNameKeywords: ["airport", "cafe", "college", "company", "eduroam", "free", "guest", "public", "school", "university"]
                    property list<string> fileKeywords: ["anime", "booru", "ecchi", "hentai", "yande.re", "konachan", "breast", "nipples", "pussy", "nsfw", "spoiler", "girl"]
                    property list<string> linkKeywords: ["hentai", "porn", "sukebei", "hitomi.la", "rule34", "gelbooru", "fanbox", "dlsite"]
                }
            }

            property JsonObject waffles: JsonObject {
                // Some spots are kinda janky/awkward. Setting the following to
                // false will make (some) stuff also be like that for accuracy. 
                // Example: the right-click menu of the Start button
                property JsonObject tweaks: JsonObject {
                    property bool switchHandlePositionFix: true
                    property bool smootherMenuAnimations: true
                    property bool smootherSearchBar: true
                }
                property JsonObject bar: JsonObject {
                    property bool bottom: true
                    property bool leftAlignApps: false
                }
                property JsonObject actionCenter: JsonObject {
                    property list<string> toggles: [ "network", "bluetooth", "easyEffects", "powerProfile", "idleInhibitor", "nightLight", "darkMode", "antiFlashbang", "cloudflareWarp", "mic", "musicRecognition", "notifications", "onScreenKeyboard", "gameMode", "screenSnip", "colorPicker" ]
                }
                property JsonObject calendar: JsonObject {
                    property bool force2CharDayOfWeek: true
                }
            }
        }
    }
}
