pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import QtQuick
import QtPositioning
import Caelestia as C // caelestia4: Requests, the in-process HTTP client the Caelestia weather adapter uses too
import Caelestia.I18n // caelestia4: Tr, for the weather words shared with that adapter

import qs.modules.common

Singleton {
    id: root
    // 10 minute
    readonly property int fetchInterval: Config.options.bar.weather.fetchInterval * 60 * 1000
    readonly property string city: Config.options.bar.weather.city
    readonly property bool useUSCS: Config.options.bar.weather.useUSCS
    property bool gpsActive: Config.options.bar.weather.enableGPS

    onCityChanged: {
        root.getData();
    }

    property int requestSeq: 0

    property var location: ({
        valid: false,
        lat: 0,
        lon: 0
    })

    // caelestia4: wttr.in's reply as it came, with the language it was asked in, and what the widgets show, made from it
    // in a binding: the units, the clock setting and the language change the texts at once
    property var reply: null
    readonly property var data: root.reply ? root.refineData(root.reply) : ({
        uv: 0,
        humidity: 0,
        sunrise: 0,
        sunset: 0,
        windDir: 0,
        wCode: 0,
        city: 0,
        wind: 0,
        precip: 0,
        visib: 0,
        press: 0,
        temp: 0,
        tempFeelsLike: 0,
        lastRefresh: 0,
    })

    // caelestia4: the chosen language as wttr.in names it. "zh" alone is answered in English
    readonly property string wttrLang: {
        const code = Translation.languageCode;
        if (code === "zh_CN" || code === "zh_TW")
            return code.toLowerCase().replace("_", "-");
        return code.split("_")[0];
    }
    onWttrLangChanged: {
        if (root.requestSeq > 0) // not while the shell starts: the timer asks then
            root.getData();
    }

    // caelestia4: our own words for the weather code (World Weather Online's), for the time until a reply in a newly
    // chosen language is here, and for what wttr.in leaves in English (most of Korean, some of Japanese). The words are
    // the ones the Caelestia weather (adapters/Weather.qml) uses for the same weather, so both say the same
    function conditionText(code: string): string {
        switch (Number(code)) {
        case 113:
            return Tr.trCtx("Clear", "weather condition");
        case 116:
            return Tr.tr("Partly cloudy");
        case 119:
            return Tr.tr("Cloudy");
        case 122:
            return Tr.tr("Overcast");
        case 143:
        case 248:
        case 260:
            return Tr.tr("Fog");
        case 263:
        case 266:
            return Tr.tr("Drizzle");
        case 185:
        case 281:
        case 284:
            return Tr.tr("Freezing drizzle");
        case 176:
        case 293:
        case 296:
        case 311:
        case 353:
            return Tr.tr("Light rain");
        case 299:
        case 302:
        case 314:
            return Tr.tr("Rain");
        case 305:
        case 308:
        case 356:
        case 359:
            return Tr.tr("Heavy rain");
        case 182:
        case 317:
        case 320:
        case 362:
        case 365:
            return Tr.tr("Sleet");
        case 350:
        case 374:
        case 377:
            return Tr.tr("Hail");
        case 179:
        case 323:
        case 326:
            return Tr.tr("Light snow");
        case 227:
        case 329:
        case 332:
            return Tr.tr("Snow");
        case 230:
        case 335:
        case 338:
            return Tr.tr("Heavy snow");
        case 368:
            return Tr.tr("Light snow showers");
        case 371:
            return Tr.tr("Heavy snow showers");
        case 200:
        case 386:
        case 389:
        case 392:
        case 395:
            return Tr.tr("Thunderstorm");
        }
        return "";
    }

    // wttr.in's texts can end in a space ("Cloudy ")
    function describe(reply: var): string {
        const english = String(reply.current?.weatherDesc?.[0]?.value ?? "").trim();
        if (root.wttrLang === "en")
            return english;
        const current = reply.current ?? {};
        const text = String((current[`lang_${reply.lang}`] ?? current.lang_xx)?.[0]?.value ?? "").trim();
        if (reply.lang === root.wttrLang && text && text !== english)
            return text;
        return root.conditionText(String(current.weatherCode ?? "113")) || english;
    }

    // caelestia4: wttr.in writes "08:05 AM" whatever the language; shown as the clock is set
    function sunTime(text: var): string {
        const m = /^(\d{1,2}):(\d{2})\s*(AM|PM)$/i.exec(String(text ?? "").trim());
        if (!m)
            return "--";
        return Translation.formatTime(new Date(2000, 0, 1, Number(m[1]) % 12 + (/pm/i.test(m[3]) ? 12 : 0), Number(m[2])));
    }

    // caelestia4: the place as the user typed it: wttr.in names a district ("Strand" for London), and in English.
    // Coordinates, GPS and the automatic location have no such name
    function placeName(data: var): string {
        const typed = root.city.trim();
        if (typed && !(root.gpsActive && root.location.valid) && !/^[-+\d.,\s]+$/.test(typed))
            return typed;
        return data?.location?.areaName?.[0]?.value || Translation.tr("City");
    }

    function refineData(data) {
        let temp = {};
        temp.uv = data?.current?.uvIndex || 0;
        temp.humidity = (data?.current?.humidity || 0) + "%";
        temp.sunrise = root.sunTime(data?.astronomy?.sunrise);
        temp.sunset = root.sunTime(data?.astronomy?.sunset);
        temp.windDir = data?.current?.winddir16Point || "N";
        temp.wCode = data?.current?.weatherCode || "113";
        temp.city = root.placeName(data);
        temp.description = root.describe(data);
        temp.descriptionEn = data?.current?.weatherDesc?.[0]?.value || ""; // for matching words (user card)
        temp.cr = (data?.current?.cloudcover ?? 0) + "%";
        temp.temp = "";
        temp.tempFeelsLike = "";
        if (root.useUSCS) {
            temp.wind = (data?.current?.windspeedMiles || 0) + " mph";
            temp.precip = (data?.current?.precipInches || 0) + " in";
            temp.visib = (data?.current?.visibilityMiles || 0) + " mi";
            temp.press = (data?.current?.pressureInches || 0) + " inHg";
            temp.temp += (data?.current?.temp_F || 0);
            temp.tempFeelsLike += (data?.current?.FeelsLikeF || 0);
            temp.temp += "°F";
            temp.tempFeelsLike += "°F";
        } else {
            temp.wind = (data?.current?.windspeedKmph || 0) + " km/h";
            temp.precip = (data?.current?.precipMM || 0) + " mm";
            temp.visib = (data?.current?.visibility || 0) + " km";
            temp.press = (data?.current?.pressure || 0) + " hPa";
            temp.temp += (data?.current?.temp_C || 0);
            temp.tempFeelsLike += (data?.current?.FeelsLikeC || 0);
            temp.temp += "°C";
            temp.tempFeelsLike += "°C";
        }
        temp.lastRefresh = Translation.formatTime(data.fetched) + " • " + Translation.formatPattern(data.fetched, Translation.datePatterns.numericYear);
        return temp;
    }

    function getData() {
        // caelestia4: https (curl takes a bare host as http://, which sent the location in the clear), and the URL goes
        // to bash as $1, never into its code, so a city with a quote, ; or $(...) is only ever a city
        let url = "https://wttr.in";

        if (root.gpsActive && root.location.valid) {
            url += `/${Number(root.location.lat)},${Number(root.location.long)}`;
        } else {
            url += `/${formatCityName(root.city)}`;
        }

        // format as json
        url += "?format=j1";
        // caelestia4: wttr.in translates the description (current_condition.lang_xx) for pcwidgets' weather card
        const lang = root.wttrLang;
        url += `&lang=${encodeURIComponent(lang)}`;
        // caelestia4: fetched in-process (was bash+curl+jq, three processes per refresh). Only the newest request's
        // reply is used, so a city and a language change landing together cannot apply an older reply last
        const seq = ++root.requestSeq;
        C.Requests.get(url, text => {
            if (seq !== root.requestSeq || text.length === 0)
                return;
            try {
                const parsed = JSON.parse(text);
                // only take the current weather, location, astronomy data (what the jq filter kept)
                root.reply = {
                    lang: lang,
                    fetched: new Date(),
                    current: parsed?.current_condition?.[0] ?? null,
                    location: parsed?.nearest_area?.[0] ?? null,
                    astronomy: parsed?.weather?.[0]?.astronomy?.[0] ?? null
                };
            } catch (e) {
                console.error(`[WeatherService] ${e.message}`);
            }
        }, error => {
            // curl -s failed quietly and left the last data shown; so does this
            if (seq === root.requestSeq)
                console.warn(`[WeatherService] ${error}`);
        }, {
            // wttr.in picks its reply format by client; keep the one curl got
            "User-Agent": "curl/8"
        });
    }

    function formatCityName(cityName) {
        // caelestia4: each word URL-encoded (a city name may hold ? & # / or quotes)
        return String(cityName ?? "").trim().split(/\s+/).map(w => encodeURIComponent(w)).join('+');
    }

    Component.onCompleted: {
        if (!root.gpsActive) return;
        console.info("[WeatherService] Starting the GPS service.");
        positionSource.start();
    }

    PositionSource {
        id: positionSource
        updateInterval: root.fetchInterval

        onPositionChanged: {
            // update the location if the given location is valid
            // if it fails getting the location, use the last valid location
            if (position.latitudeValid && position.longitudeValid) {
                root.location.lat = position.coordinate.latitude;
                root.location.long = position.coordinate.longitude;
                root.location.valid = true;
                // console.info(`📍 Location: ${position.coordinate.latitude}, ${position.coordinate.longitude}`);
                root.getData();
                // if can't get initialized with valid location deactivate the GPS
            } else {
                root.gpsActive = root.location.valid ? true : false;
                console.error("[WeatherService] Failed to get the GPS location.");
            }
        }

        onValidityChanged: {
            if (!positionSource.valid) {
                positionSource.stop();
                root.location.valid = false;
                root.gpsActive = false;
                Quickshell.execDetached(["notify-send", Translation.tr("Weather Service"), Translation.tr("Cannot find a GPS service. Using the fallback method instead."), "-a", "Shell"]);
                console.error("[WeatherService] Could not aquire a valid backend plugin.");
            }
        }
    }

    Timer {
        running: !root.gpsActive
        repeat: true
        interval: root.fetchInterval
        triggeredOnStart: !root.gpsActive
        onTriggered: root.getData()
    }
}
