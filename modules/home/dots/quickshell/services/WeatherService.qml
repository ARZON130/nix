pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Free Open-Meteo weather forecast (no API key needed; defaults to Sao Luis, MA)
// + lightweight persistent Reminders for the lean Clock "Today" tab.
Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string cachePath: homeDir + "/.cache/arzon/weather.json"
    readonly property string remindersPath: homeDir + "/.local/state/arzon/qs-reminders.json"

    property bool loaded: false
    property bool fetching: false
    property string errorMsg: ""

    // Current weather
    property int tempC: 0
    property int feelsLikeC: 0
    property int humidity: 0
    property int windKmh: 0
    property int weatherCode: 0
    property bool isDay: true
    property string condition: "Loading..."
    property string icon: "󰖕"
    property int todayHigh: 0
    property int todayLow: 0
    property int sunriseSec: 6 * 3600
    property int sunsetSec: 18 * 3600
    property string sunriseStr: "06:00"
    property string sunsetStr: "18:00"
    property string updatedAt: ""

    // 3-day upcoming forecast [{day, icon, high, low}]
    property var forecast: []

    // Reminders [{id, text, done}]
    property var reminders: []

    function tempNum(celsius) {
        const c = Number(celsius) || 0;
        if (Prefs.weatherUnit === "f")
            return Math.round(c * 9.0 / 5.0 + 32.0);
        return Math.round(c);
    }

    function formatTemp(celsius) {
        return root.tempNum(celsius) + (Prefs.weatherUnit === "f" ? "°F" : "°C");
    }

    function _parseIsoClockSec(isoStr) {
        if (!isoStr || typeof isoStr !== "string")
            return -1;
        const idx = isoStr.indexOf("T");
        if (idx < 0)
            return -1;
        const hm = isoStr.slice(idx + 1).split(":");
        const h = parseInt(hm[0], 10);
        const m = parseInt(hm[1], 10);
        if (isNaN(h) || isNaN(m))
            return -1;
        return h * 3600 + m * 60;
    }

    function solarProgress(dt) {
        const d = dt || new Date();
        const nowSec = d.getHours() * 3600 + d.getMinutes() * 60;
        const rise = root.sunriseSec;
        const set = root.sunsetSec;
        if (set > rise) {
            if (nowSec >= rise && nowSec <= set) {
                return { isDay: true, frac: Math.max(0, Math.min(1, (nowSec - rise) / (set - rise))) };
            }
            const nightLen = (86400 - set) + rise;
            const elapsed = nowSec > set ? (nowSec - set) : ((86400 - set) + nowSec);
            return { isDay: false, frac: Math.max(0, Math.min(1, elapsed / Math.max(1, nightLen))) };
        }
        return { isDay: d.getHours() >= 6 && d.getHours() < 18, frac: nowSec / 86400.0 };
    }

    function wmoInfo(code, day) {
        if (code === 0) return { label: day ? "Clear Sky" : "Clear Night", icon: day ? "󰖙" : "󰖔" };
        if (code === 1 || code === 2) return { label: "Partly Cloudy", icon: day ? "󰖕" : "󰼱" };
        if (code === 3) return { label: "Overcast", icon: "󰖐" };
        if (code === 45 || code === 48) return { label: "Fog", icon: "󰖑" };
        if (code >= 51 && code <= 57) return { label: "Light Drizzle", icon: "󰖗" };
        if (code >= 61 && code <= 62) return { label: "Light Rain", icon: "󰖖" };
        if (code >= 63 && code <= 67) return { label: "Rain", icon: "󰖖" };
        if (code >= 71 && code <= 77) return { label: "Snow", icon: "󰖘" };
        if (code >= 80 && code <= 82) return { label: "Rain Showers", icon: "󰖖" };
        if (code >= 95) return { label: "Thunderstorm", icon: "󰖓" };
        return { label: "Partly Cloudy", icon: "󰖕" };
    }

    function shortWeekday(isoDate) {
        if (!isoDate || isoDate.length < 10)
            return "";
        const parts = isoDate.split("-");
        const dt = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10));
        const names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        return names[dt.getDay()] || "";
    }

    function parseWeatherJson(raw) {
        try {
            const obj = JSON.parse(raw);
            const cur = obj.current;
            if (!cur)
                return false;
            root.tempC = Math.round(cur.temperature_2m || 0);
            root.feelsLikeC = Math.round(cur.apparent_temperature || root.tempC);
            root.humidity = Math.round(cur.relative_humidity_2m || 0);
            root.windKmh = Math.round(cur.wind_speed_10m || 0);
            root.weatherCode = Math.round(cur.weather_code || 0);
            root.isDay = (cur.is_day !== 0);
            const info = root.wmoInfo(root.weatherCode, root.isDay);
            root.condition = info.label;
            root.icon = info.icon;

            const daily = obj.daily;
            const days = [];
            if (daily && Array.isArray(daily.time)) {
                if (daily.temperature_2m_max && daily.temperature_2m_max.length > 0)
                    root.todayHigh = Math.round(daily.temperature_2m_max[0]);
                if (daily.temperature_2m_min && daily.temperature_2m_min.length > 0)
                    root.todayLow = Math.round(daily.temperature_2m_min[0]);
                if (daily.sunrise && daily.sunrise.length > 0) {
                    const rs = root._parseIsoClockSec(daily.sunrise[0]);
                    if (rs >= 0) {
                        root.sunriseSec = rs;
                        root.sunriseStr = String(daily.sunrise[0]).slice(11, 16);
                    }
                }
                if (daily.sunset && daily.sunset.length > 0) {
                    const ss = root._parseIsoClockSec(daily.sunset[0]);
                    if (ss >= 0) {
                        root.sunsetSec = ss;
                        root.sunsetStr = String(daily.sunset[0]).slice(11, 16);
                    }
                }
                for (let i = 1; i < Math.min(4, daily.time.length); i++) {
                    const code = daily.weather_code ? Math.round(daily.weather_code[i] || 0) : 0;
                    days.push({
                        day: root.shortWeekday(daily.time[i]),
                        icon: root.wmoInfo(code, true).icon,
                        high: Math.round((daily.temperature_2m_max || [])[i] || 0),
                        low: Math.round((daily.temperature_2m_min || [])[i] || 0)
                    });
                }
            }
            root.forecast = days;
            const now = new Date();
            const hh = (now.getHours() < 10 ? "0" : "") + now.getHours();
            const mm = (now.getMinutes() < 10 ? "0" : "") + now.getMinutes();
            root.updatedAt = hh + ":" + mm;
            root.loaded = true;
            root.errorMsg = "";
            return true;
        } catch (e) {
            return false;
        }
    }

    function refreshWeather() {
        if (weatherProc.running)
            return;
        root.fetching = true;
        const lat = Prefs.weatherLat;
        const lon = Prefs.weatherLon;
        const url = "https://api.open-meteo.com/v1/forecast?latitude=" + lat
                  + "&longitude=" + lon
                  + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day"
                  + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset&timezone=auto&forecast_days=4";
        weatherProc.command = [
            "sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && out=$(timeout 10 curl -fsSL --max-time 8 \"$2\" 2>/dev/null) && [ -n \"$out\" ] && printf '%s' \"$out\" > \"$1.tmp.$$\" && mv -f \"$1.tmp.$$\" \"$1\" && printf '%s' \"$out\"",
            "arzon-weather", root.cachePath, url
        ];
        weatherProc.running = true;
    }

    Process {
        id: weatherProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.fetching = false;
                const raw = text.trim();
                if (!raw || !root.parseWeatherJson(raw)) {
                    if (!root.loaded)
                        root.errorMsg = "Offline";
                }
            }
        }
    }

    FileView {
        id: weatherCache
        path: root.cachePath
        watchChanges: false
        printErrors: false
        onLoaded: root.parseWeatherJson(weatherCache.text())
    }

    Timer {
        id: weatherTimer
        interval: 30 * 60 * 1000
        repeat: true
        running: !HyprService.screenLocked && !HardwareService.gameMode
        onTriggered: root.refreshWeather()
    }

    // === Persistent Reminders ===
    function saveReminders() {
        const payload = JSON.stringify(root.reminders, null, 2) + "\n";
        Quickshell.execDetached([
            "sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
            "arzon-reminders", root.remindersPath, payload
        ]);
    }

    function addReminder(text) {
        const clean = (text || "").trim();
        if (!clean)
            return;
        const next = root.reminders.slice();
        next.unshift({ id: String(Date.now()), text: clean, done: false });
        root.reminders = next;
        root.saveReminders();
    }

    function toggleReminder(id) {
        const next = root.reminders.map((r) => {
            if (r.id === id)
                return { id: r.id, text: r.text, done: !r.done };
            return r;
        });
        root.reminders = next;
        root.saveReminders();
    }

    function removeReminder(id) {
        root.reminders = root.reminders.filter((r) => r.id !== id);
        root.saveReminders();
    }

    function clearDoneReminders() {
        root.reminders = root.reminders.filter((r) => !r.done);
        root.saveReminders();
    }

    FileView {
        id: remindersFile
        path: root.remindersPath
        watchChanges: true
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(remindersFile.text());
                if (Array.isArray(parsed))
                    root.reminders = parsed;
            } catch (e) {
            }
        }
        onFileChanged: remindersFile.reload()
    }

    Component.onCompleted: root.refreshWeather()
}
