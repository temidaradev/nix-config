pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Open-Meteo: current conditions, 24h hourly and 7-day forecast for the city
// in settings; cached in ~/.local/state/quickshell/weather.json, retried with backoff.
Singleton {
    id: root
    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/quickshell"
    property string city: ""
    property string place: ""
    property real lat: 0
    property real lon: 0
    property var current: null      // {temp, code, wind, humidity, feels}
    property var daily: []          // [{date, code, min, max}]
    property string error: ""
    readonly property bool ready: current !== null

    function glyph(code, night) {
        if (code === 0) return night ? "󰖔" : "󰖙"
        if (code <= 2) return night ? "󰼱" : "󰖕"
        if (code === 3) return "󰖐"
        if (code <= 48) return "󰖑"
        if (code <= 57) return "󰖗"
        if (code <= 67) return "󰖖"
        if (code <= 77) return "󰖘"
        if (code <= 82) return "󰖖"
        if (code <= 86) return "󰖘"
        return "󰖓"
    }
    function describe(code) {
        const m = { 0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast", 45: "Fog", 48: "Rime fog", 51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle",
                    61: "Light rain", 63: "Rain", 65: "Heavy rain", 66: "Freezing rain", 67: "Freezing rain", 71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains",
                    80: "Showers", 81: "Showers", 82: "Heavy showers", 85: "Snow showers", 86: "Snow showers", 95: "Thunderstorm", 96: "Thunderstorm, hail", 99: "Thunderstorm, hail" }
        return m[code] || "—"
    }

    property var hourly: []         // next 24h: [{time, temp, code, pop, night}]
    property string updated: ""

    readonly property string cacheFile: stateDir + "/weather.json"
    property int _failures: 0

    function _fail(msg) {
        if (!ready) error = msg
        _failures++
        retry.interval = Math.min(300, 15 * Math.pow(2, Math.min(_failures - 1, 4))) * 1000
        retry.restart()
    }

    Component.onCompleted: city = Settings.s.weather.city
    onCityChanged: if (city !== "") cache.reload()

    FileView {
        id: cache
        path: root.cacheFile
        printErrors: false
        onLoaded: {
            try {
                const c = JSON.parse(text())
                if (c.city === root.city) {
                    root.lat = c.lat; root.lon = c.lon; root.place = c.place
                    root.current = c.current; root.daily = c.daily; root.hourly = c.hourly ?? []; root.updated = c.updated ?? ""
                }
            } catch (e) {}
            root.refresh()
        }
        onLoadFailed: root.refresh()
    }

    function refresh() {
        if (lat !== 0 || lon !== 0) forecast.running = true
        else if (city !== "") geocode.running = true
    }

    Timer { id: retry; onTriggered: root.refresh() }

    Process {
        id: geocode
        command: ["curl", "-sf", "--max-time", "10", "https://geocoding-api.open-meteo.com/v1/search?count=1&language=en&name=" + encodeURIComponent(root.city)]
        stdout: StdioCollector {
            onStreamFinished: {
                let r
                try { r = JSON.parse(text).results[0] } catch (e) { root._fail("Weather offline"); return }
                if (!r) { root.error = "Unknown place: " + root.city; return }
                root.lat = r.latitude; root.lon = r.longitude
                root.place = r.name + (r.admin1 && !r.admin1.startsWith(r.name) ? ", " + r.admin1 : "") + (r.country_code ? ", " + r.country_code : "")
                forecast.running = true
            }
        }
    }

    Process {
        id: forecast
        command: ["curl", "-sf", "--max-time", "10", "https://api.open-meteo.com/v1/forecast?latitude=" + root.lat + "&longitude=" + root.lon
                  + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,wind_direction_10m,surface_pressure,precipitation,uv_index,is_day"
                  + "&hourly=temperature_2m,weather_code,precipitation_probability,is_day"
                  + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,sunrise,sunset,uv_index_max"
                  + "&timezone=auto&forecast_days=7&forecast_hours=24"]
        stdout: StdioCollector {
            onStreamFinished: {
                let j
                try { j = JSON.parse(text) } catch (e) { root._fail("Weather offline"); return }
                try {
                    const c = j.current
                    root.current = { temp: Math.round(c.temperature_2m), feels: Math.round(c.apparent_temperature), humidity: c.relative_humidity_2m,
                                     code: c.weather_code, wind: Math.round(c.wind_speed_10m), windDir: c.wind_direction_10m, pressure: Math.round(c.surface_pressure),
                                     precip: c.precipitation, uv: c.uv_index, night: c.is_day === 0 }
                    const d = j.daily
                    root.daily = d.time.map((t, i) => ({ date: t, code: d.weather_code[i], max: Math.round(d.temperature_2m_max[i]), min: Math.round(d.temperature_2m_min[i]),
                                                         pop: d.precipitation_probability_max[i], rain: d.precipitation_sum[i], sunrise: d.sunrise[i], sunset: d.sunset[i], uv: d.uv_index_max[i] }))
                    const h = j.hourly
                    root.hourly = h.time.map((t, i) => ({ time: t, temp: Math.round(h.temperature_2m[i]), code: h.weather_code[i], pop: h.precipitation_probability[i], night: h.is_day[i] === 0 }))
                    root.updated = new Date().toISOString()
                    root.error = ""
                    root._failures = 0
                    cache.setText(JSON.stringify({ city: root.city, lat: root.lat, lon: root.lon, place: root.place, current: root.current, daily: root.daily, hourly: root.hourly, updated: root.updated }))
                } catch (e) { root._fail("Weather unavailable") }
            }
        }
        onExited: code => { if (code !== 0) root._fail("Weather offline") }
    }

    function windName(deg) { return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][Math.round(((deg ?? 0) % 360) / 45) % 8] }

    Timer { interval: (Battery.saving ? 60 : 15) * 60000; running: (root.lat !== 0 || root.lon !== 0) && !Idle.screensOff; repeat: true; onTriggered: forecast.running = true }
    Connections { target: Idle; function onScreensOffChanged() { if (!Idle.screensOff) root.refresh() } }
}
