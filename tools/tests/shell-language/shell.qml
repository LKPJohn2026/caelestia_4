//@ pragma UseQApplication
import QtQuick
import Quickshell
import Caelestia.Config as CC
import Caelestia.I18n
import qs.services as Svc
import qs.modules.common
import qs.modules.caelestia

// Test-only (run.sh): see there. Each step changes a setting, and the next tick checks what came of it
ShellRoot {
    id: root

    property int fails: 0
    property int step: 0
    readonly property var general: CC.GlobalConfig.general
    readonly property var language: Config.options.language
    readonly property date when: new Date(2026, 11, 24, 15, 4)

    function check(ok: bool, what: string): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            fails++;
    }

    function same(got: string, want: string, what: string): void {
        check(got === want, ok(got, want, what));
    }

    function ok(got: string, want: string, what: string): string {
        return got === want ? `${what}: ${got}` : `${what}: got "${got}", wanted "${want}"`;
    }

    // Both settings, and the language the end-4 half reads
    function both(value: string, code: string, what: string): void {
        same(`${general.language}|${language.ui}|${Svc.Translation.languageCode}`, `${value}|${value || "auto"}|${code}`, what);
    }

    function dates(wanted: var): void {
        const T = Svc.Translation;
        const name = T.locale.name;
        for (const [kind, want] of Object.entries(wanted))
            same(kind === "default" ? T.formatPattern(when, "ddd, dd/MM") : kind === "short" ? T.formatPattern(when, "dd/MM") : kind === "time" ? T.formatTime(when) : kind === "hours" ? hours() : T.formatDate(when, kind), want, `${name} ${kind}`);
    }

    // Hours alone: midnight, 9:00, noon and 14:00
    function hours(): string {
        return [0, 9, 12, 14].map(h => Svc.Translation.formatHour(new Date(2026, 11, 24, h))).join(", ");
    }

    ServiceLoader {}

    // Run with MIXED=1: LANG=fr_FR, English second in LANGUAGE, and LC_TIME of another language
    readonly property var mixedSteps: [
        () => {
            both("", "fr_FR", "a system in French with English second stays French");
            dates({
                monthDay: "12月24日",
                weekdayMonthDay: "12月24日木曜日",
                default: "12月24日(木)"
            });
            general.language = "nonsense";
        },
        () => {
            same(`${general.language}|${language.ui}|${Svc.Translation.languageCode}`, "nonsense|auto|fr_FR", "a general.language that is no language is the system's, in the scripts too");
        }
    ]

    readonly property var steps: Quickshell.env("MIXED") ? mixedSteps : [
        () => {
            both("ja_JP", "ja_JP", "a language picked for end-4's parts alone becomes the shell's");
            dates({
                hours: "00:00, 09:00, 12:00, 14:00"
            });
            CC.GlobalConfig.services.clockFormat = CC.ClockFormat.TwelveHour;
        },
        () => {
            dates({
                monthYear: "2026年12月",
                monthDay: "12月24日",
                weekdayMonthDay: "12月24日木曜日",
                weekdayShort: "木",
                weekdayNarrow: "木",
                default: "12月24日(木)",
                short: "12/24",
                time: "午後3:04",
                hours: "午前12時, 午前9時, 午後12時, 午後2時"
            });
            check(Svc.Translation.timeParts(when).markerFirst, "ja_JP: the marker comes first");
            const T = Svc.Translation;
            same([T.duration(0), T.duration(93784), T.duration(93784, 3), T.duration(86700, 3), T.duration(90), T.duration(3725, 3)].join(", "),
                "0分, 1日2時間, 1日2時間3分, 1日5分, 1分30秒, 1時間2分5秒", "ja_JP lengths of time");
            language.ui = "ko_KR";
        },
        () => {
            both("ko_KR", "ko_KR", "language.ui edited by hand is taken over");
            dates({
                monthYear: "2026년 12월",
                full: "2026년 12월 24일 목요일",
                default: "12월 24일 (목)",
                time: "오후 3:04",
                hours: "오전 12시, 오전 9시, 오후 12시, 오후 2시"
            });
            language.ui = "nonsense";
        },
        () => {
            both("ko_KR", "ko_KR", "a language.ui that is no language is put back");
            general.language = "zh_CN";
        },
        () => {
            both("zh_CN", "zh_CN", "general.language is copied to language.ui");
            dates({
                weekdayMonthDay: "12月24日星期四",
                weekdayNarrow: "四",
                default: "12月24日 周四",
                time: "下午3:04",
                hours: "上午12时, 上午9时, 下午12时, 下午2时"
            });
            general.language = "zh_TW";
        },
        () => {
            both("zh_TW", "zh_TW", "the other Chinese");
            dates({
                hours: "上午12時, 上午9時, 下午12時, 下午2時"
            });
            language.ui = "fr_FR";
        },
        () => {
            both("fr_FR", "fr_FR", "a language only end-4's parts have");
            dates({
                weekdayMonthDay: "jeudi 24 décembre",
                monthYear: "décembre 2026"
            });
            language.ui = "auto";
        },
        () => {
            both("", "vi_VN", "back to Automatic: the system's");
            dates({
                monthYear: "Tháng 12, 2026",
                weekdayMonthDay: "Thứ Năm, 24 tháng 12",
                weekdayNarrow: "T5",
                default: "Thứ 5, 24/12",
                time: "3:04 CH",
                hours: "12 SA, 9 SA, 12 CH, 2 CH"
            });
            language.ui = "ja_JP";
            general.language = "en_US";
        },
        () => {
            both("en_US", "en_US", "both changed: general.language wins");
            same(Tr.language, "en_US", "English is a choice on a Vietnamese system");
            check(Tr.supportedLanguages.includes("en_US"), "English is among the supported languages");
            dates({
                monthYear: "December 2026",
                weekdayMonthDay: "Thursday, December 24",
                weekdayNarrow: "Th",
                default: "Thu, 12/24",
                time: "3:04 PM",
                hours: "12 AM, 9 AM, 12 PM, 2 PM"
            });
            const T = Svc.Translation;
            same([T.duration(0), T.duration(93784), T.duration(93784, 3), T.duration(86700, 3), T.duration(90)].join(", "),
                "0 min, 1 d 2 h, 1 d 2 h 3 min, 1 d 5 min, 1 min 30 s", "lengths of time");
        }
    ]

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            if (root.step < root.steps.length) {
                root.steps[root.step++]();
                return;
            }
            // one more tick after the last step, for the files to be written
            console.log("LANGUAGE DONE fails=" + root.fails);
            Qt.quit();
        }
    }
}
