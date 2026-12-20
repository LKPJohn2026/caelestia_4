pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for services/Weather.qml, copied over the shell copy by run.sh: the real one asks wttr.in for
// the weather, and the test makes no request. Only the members the end-4 bar's weather item and popup read.
Singleton {
    property var data: ({
        uv: 0,
        humidity: "0%",
        sunrise: "06:00",
        sunset: "18:00",
        windDir: "N",
        wCode: "113",
        city: "City",
        description: "Clear",
        descriptionEn: "Clear",
        cr: "0%",
        wind: "0 km/h",
        precip: "0 mm",
        visib: "10 km",
        press: "1013 hPa",
        temp: "20°C",
        tempFeelsLike: "20°C",
        lastRefresh: ""
    })
    property int getDataCalls: 0
    function getData(): void {
        getDataCalls += 1;
    }
}
