import QtQuick
import Caelestia.Config
import Caelestia.I18n

// caelestia4: Nexus registry entries for the "language" page (merged by Registry.qml). See RegPanels.qml for the format
QtObject {
    readonly property var entries: ({
            // Language & region (pages/LanguageAndRegion.qml)
            // caelestia4: the one language of the shell. ServiceLoader copies it into end-4's language.ui. The names are
            // plain texts on purpose: each language is written in itself, whatever the shell speaks (Qt would call
            // en_US "American English"). A language that only end-4's parts have shows on the page while it is chosen
            "c:general.language": {
                route: "language",
                section: Tr.mark("Language"),
                title: Tr.mark("Language"),
                desc: Tr.mark("The whole shell: the panels, these settings, the widgets, the assistant and the lock screen"),
                keywords: [Tr.mark("language"), Tr.mark("locale"), Tr.mark("translation"), Tr.mark("ui"), Tr.mark("assistant"), Tr.mark("overlay"), Tr.mark("widgets"), Tr.mark("lock screen"), Tr.mark("english"), Tr.mark("vietnamese"), Tr.mark("japanese"), Tr.mark("korean"), Tr.mark("chinese"), "Tiếng Việt", "日本語", "한국어", "中文", "简体中文", "繁體中文"],
                type: "enum",
                options: [
                    {
                        value: "",
                        label: Tr.mark("Automatic")
                    },
                    {
                        value: "en_US",
                        label: "English"
                    },
                    {
                        value: "vi_VN",
                        label: "Tiếng Việt"
                    },
                    {
                        value: "ja_JP",
                        label: "日本語"
                    },
                    {
                        value: "ko_KR",
                        label: "한국어"
                    },
                    {
                        value: "zh_CN",
                        label: "简体中文"
                    },
                    {
                        value: "zh_TW",
                        label: "繁體中文"
                    }
                ]
            },
            // caelestia4: read by services/CalendarEvents.qml. "auto" follows the system's region and the shell's language
            "e4:calendar.holidays": {
                route: "language",
                section: Tr.mark("Calendar"),
                title: Tr.mark("Holidays"),
                desc: Tr.mark("Marks public holidays in the dashboard's calendar, the desktop calendar and the bar's clock card. Worked out on this computer; extra days off announced each year are not included"),
                keywords: [Tr.mark("calendar"), Tr.mark("holiday"), Tr.mark("public holiday"), Tr.mark("day off"), Tr.mark("tet"), Tr.mark("vietnam")],
                type: "enum",
                options: [
                    {
                        value: "auto",
                        label: Tr.mark("Automatic")
                    },
                    {
                        value: "none",
                        label: Tr.mark("None")
                    },
                    {
                        value: "VN",
                        label: Tr.mark("Vietnam")
                    }
                ]
            },
            "e4:calendar.lunarDates": {
                route: "language",
                section: Tr.mark("Calendar"),
                title: Tr.mark("Lunar dates"),
                desc: Tr.mark("Show the Vietnamese lunar day under each day of the dashboard's calendar"),
                keywords: [Tr.mark("calendar"), Tr.mark("lunar"), Tr.mark("moon"), Tr.mark("vietnam"), Tr.mark("date")],
                type: "bool"
            },
            "e4:calendar.weekNumbers": {
                route: "language",
                section: Tr.mark("Calendar"),
                title: Tr.mark("Week numbers"),
                desc: Tr.mark("Show the number of each week beside the dashboard's calendar"),
                keywords: [Tr.mark("calendar"), Tr.mark("week"), Tr.mark("number"), Tr.mark("iso")],
                type: "bool"
            },
            "e4:calendar.remindMinutes": {
                route: "language",
                section: Tr.mark("Calendar"),
                title: Tr.mark("Remind me"),
                desc: Tr.mark("How long before an event with a time. An event without one reminds you at 8:00 that day"),
                keywords: [Tr.mark("calendar"), Tr.mark("reminder"), Tr.mark("event"), Tr.mark("notification"), Tr.mark("alarm")],
                type: "enum",
                options: [
                    {
                        value: -1,
                        label: Tr.mark("Off")
                    },
                    {
                        value: 0,
                        label: Tr.mark("At the start")
                    },
                    {
                        value: 5,
                        label: Tr.mark("5 minutes before")
                    },
                    {
                        value: 10,
                        label: Tr.mark("10 minutes before")
                    },
                    {
                        value: 15,
                        label: Tr.mark("15 minutes before")
                    },
                    {
                        value: 30,
                        label: Tr.mark("30 minutes before")
                    },
                    {
                        value: 60,
                        label: Tr.mark("1 hour before")
                    },
                    {
                        value: 1440,
                        label: Tr.mark("1 day before")
                    }
                ]
            },
            "c:services.weatherLocation": {
                route: "language",
                section: Tr.mark("Weather"),
                title: Tr.mark("Weather location"),
                desc: Tr.mark("City name, or empty to detect it automatically. With GPS on, the desktop widgets and lock screen use GPS instead"),
                keywords: [Tr.mark("weather"), Tr.mark("city"), Tr.mark("location"), Tr.mark("place"), Tr.mark("forecast")],
                type: "string"
            },
            "c:services.weatherUnits": {
                route: "language",
                section: Tr.mark("Units"),
                title: Tr.mark("Weather temperatures"),
                desc: Tr.mark("Units for the weather forecast"),
                keywords: [Tr.mark("temperature"), Tr.mark("celsius"), Tr.mark("fahrenheit"), Tr.mark("kelvin"), Tr.mark("weather"), Tr.mark("units")],
                type: "enum",
                options: [
                    {
                        value: TemperatureUnit.Auto,
                        label: Tr.mark("Automatic")
                    },
                    {
                        value: TemperatureUnit.Celsius,
                        label: Tr.mark("°C")
                    },
                    {
                        value: TemperatureUnit.Fahrenheit,
                        label: Tr.mark("°F")
                    },
                    {
                        value: TemperatureUnit.Kelvin,
                        label: Tr.mark("K")
                    }
                ]
            },
            "c:services.sensorUnits": {
                route: "language",
                section: Tr.mark("Units"),
                title: Tr.mark("System temperatures"),
                desc: Tr.mark("Units for CPU and GPU temperatures"),
                keywords: [Tr.mark("temperature"), Tr.mark("celsius"), Tr.mark("fahrenheit"), Tr.mark("kelvin"), Tr.mark("cpu"), Tr.mark("gpu"), Tr.mark("sensors"), Tr.mark("units")],
                type: "enum",
                options: [
                    {
                        value: TemperatureUnit.Auto,
                        label: Tr.mark("Automatic")
                    },
                    {
                        value: TemperatureUnit.Celsius,
                        label: Tr.mark("°C")
                    },
                    {
                        value: TemperatureUnit.Fahrenheit,
                        label: Tr.mark("°F")
                    },
                    {
                        value: TemperatureUnit.Kelvin,
                        label: Tr.mark("K")
                    }
                ]
            },
            "c:services.dataUnits": {
                route: "language",
                section: Tr.mark("Units"),
                title: Tr.mark("Data sizes"),
                desc: Tr.mark("Units for data sizes and network speeds"),
                keywords: [Tr.mark("data"), Tr.mark("size"), Tr.mark("bytes"), Tr.mark("kib"), Tr.mark("mib"), Tr.mark("kb"), Tr.mark("mb"), Tr.mark("binary"), Tr.mark("decimal"), Tr.mark("network speed"), Tr.mark("units")],
                type: "enum",
                options: [
                    {
                        value: DataUnit.Binary,
                        label: Tr.mark("Binary (KiB, MiB)")
                    },
                    {
                        value: DataUnit.Decimal,
                        label: Tr.mark("Decimal (KB, MB)")
                    }
                ]
            },
            "c:services.clockFormat": {
                route: "language",
                section: Tr.mark("Time & date"),
                title: Tr.mark("Clock format"),
                desc: Tr.mark("How times are shown across the shell"),
                keywords: [Tr.mark("clock"), Tr.mark("time"), Tr.mark("12-hour"), Tr.mark("24-hour"), Tr.mark("am"), Tr.mark("pm"), Tr.mark("format")],
                type: "enum",
                options: [
                    {
                        value: ClockFormat.Auto,
                        label: Tr.mark("Automatic")
                    },
                    {
                        value: ClockFormat.TwelveHour,
                        label: Tr.mark("12-hour")
                    },
                    {
                        value: ClockFormat.TwentyFourHour,
                        label: Tr.mark("24-hour")
                    }
                ]
            },
            // caelestia4: with the weather location (it was an Advanced section of two rows). The location row stays
            // usable with GPS on: Caelestia's own weather (adapters/Weather.qml) still reads it
            "e4:bar.weather.enableGPS": {
                route: "language",
                section: Tr.mark("Weather"),
                title: Tr.mark("Find weather location by GPS"),
                desc: Tr.mark("The desktop widgets, the lock screen and a preset's bar find the place by GPS (GeoClue) instead of the weather location. Off: they use the weather location"),
                keywords: [Tr.mark("weather"), Tr.mark("gps"), Tr.mark("location"), Tr.mark("geoclue"), Tr.mark("position"), Tr.mark("automatic")],
                type: "bool"
            },
            "e4:time.dateFormat": {
                route: "language",
                section: Tr.mark("Time & date"),
                title: Tr.mark("Long date format"),
                desc: Tr.mark("How the date reads on the desktop's digital clock and a preset's bar clock"),
                keywords: [Tr.mark("date"), Tr.mark("format"), Tr.mark("day"), Tr.mark("month"), Tr.mark("year"), Tr.mark("clock"), Tr.mark("desktop"), Tr.mark("widget"), Tr.mark("bar"), Tr.mark("end-4"), Tr.mark("preset")],
                type: "string",
                // caelestia4: Qt date formats (QLocale::toString), written by services/Translation.qml's formatPattern: the
                // first one, the default, takes the order of the language. The page (LanguageAndRegion.qml) shows each
                // as today's date and has a "Custom…" item for any other format
                options: [
                    {
                        value: "ddd, dd/MM",
                        label: Tr.mark("Short date, in the order of your language")
                    },
                    {
                        value: "ddd, d/M",
                        label: Tr.mark("Short day, day/month")
                    },
                    {
                        value: "M/d (ddd)",
                        label: Tr.mark("Month/day, short day")
                    },
                    {
                        value: "dddd, d MMMM",
                        label: Tr.mark("Day name, day and month name")
                    },
                    {
                        value: "dd/MM/yyyy",
                        label: Tr.mark("Day/month/year")
                    },
                    {
                        value: "MM/dd/yyyy",
                        label: Tr.mark("Month/day/year")
                    },
                    {
                        value: "yyyy-MM-dd",
                        label: Tr.mark("Year-month-day")
                    },
                    {
                        value: "yyyy/MM/dd (ddd)",
                        label: Tr.mark("Year/month/day, short day")
                    },
                    {
                        value: "d MMM yyyy",
                        label: Tr.mark("Day, short month name, year")
                    }
                ]
            },
            // caelestia4: services/DateTime.qml's shortDate, shown under the clock of a preset's vertical end-4 bar
            // (modules/end4pc/bar/ClockWidget.qml). The page shows each option as today's date, with "Custom…"
            "e4:time.shortDateFormat": {
                route: "language",
                section: Tr.mark("Time & date"),
                title: Tr.mark("Short date format"),
                desc: Tr.mark("How the date reads under the clock on a preset's vertical bar"),
                keywords: [Tr.mark("date"), Tr.mark("format"), Tr.mark("short"), Tr.mark("day"), Tr.mark("month"), Tr.mark("clock"), Tr.mark("bar"), Tr.mark("end-4"), Tr.mark("preset"), Tr.mark("vertical")],
                type: "string",
                options: [
                    {
                        value: "dd/MM",
                        label: Tr.mark("In the order of your language")
                    },
                    {
                        value: "d/M",
                        label: Tr.mark("Day/month")
                    },
                    {
                        value: "MM/dd",
                        label: Tr.mark("Month/day")
                    },
                    {
                        value: "dd.MM",
                        label: Tr.mark("Day.month")
                    },
                    {
                        value: "d MMM",
                        label: Tr.mark("Day, short month name")
                    },
                    {
                        value: "MMM d",
                        label: Tr.mark("Short month name, day")
                    }
                ]
            }
        })
}
