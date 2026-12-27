-- Event-driven mpv playback guard for Arzon Quickshell My Music.
-- Zero polling timers in idle: reacts strictly to mpv lifecycle events.
-- 1) Distinguishes natural EOF vs stream/network errors vs manual stop.
-- 2) Retries a failed YouTube track once using HLS (m3u8_native) fallback to bypass DASH 403s.
-- 3) Halts playback after 3 consecutive confirmed errors so mpv never skips silently through a playlist.
-- 4) Writes atomic runtime state to /tmp/arzon-wl-mpv-state.json for instant media-probe.sh reads.

local utils = require("mp.utils")

local STATE_PATH = "/tmp/arzon-wl-mpv-state.json"
local PRIMARY_FMT = "bestaudio[acodec=opus]/bestaudio[ext=webm]/bestaudio[protocol=m3u8_native]/bestaudio/best"
local FALLBACK_FMT = "bestaudio[protocol=m3u8_native]/234/233/bestaudio/best"

local consecutive_errors = 0
local retried_url = ""
local active_url = ""
local last_error = ""
local cur_state = "loading"
local halted = false

local function json_escape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
         :gsub('"', '\\"')
         :gsub("\n", " ")
         :gsub("\r", " ")
         :gsub("\t", " ")
    return s
end

local function write_state()
    local vol = mp.get_property_number("volume")
    if vol == nil then vol = 100 end
    vol = math.floor(vol + 0.5)
    local muted = mp.get_property_bool("mute") and "true" or "false"
    local paused = mp.get_property_bool("pause") and "true" or "false"
    local idle = mp.get_property_bool("idle-active") and "true" or "false"
    local dur = mp.get_property_number("duration")
    if dur == nil or dur < 0 then dur = 0 end
    local pos = mp.get_property_number("time-pos")
    if pos == nil or pos < 0 then pos = 0 end

    local payload = string.format(
        '{"state":"%s","error":"%s","consecutive_errors":%d,"vol":%d,"muted":%s,"paused":%s,"idle":%s,"pos":%d,"dur":%d,"url":"%s","ts":%d}\n',
        json_escape(cur_state),
        json_escape(last_error),
        consecutive_errors,
        vol,
        muted,
        paused,
        idle,
        math.floor(pos),
        math.floor(dur),
        json_escape(active_url),
        os.time()
    )

    local tmp = STATE_PATH .. ".tmp." .. tostring(utils.getpid())
    local f = io.open(tmp, "w")
    if f then
        f:write(payload)
        f:close()
        os.rename(tmp, STATE_PATH)
    end
end

mp.register_event("start-file", function()
    if halted then
        mp.command("stop")
        return
    end
    local p = mp.get_property("path") or ""
    if p ~= "" then
        active_url = p
    end
    if p ~= retried_url then
        mp.set_property("ytdl-format", PRIMARY_FMT)
    end
    cur_state = "loading"
    write_state()
end)

mp.register_event("file-loaded", function()
    if halted then
        mp.command("stop")
        return
    end
    local p = mp.get_property("path") or ""
    if p ~= "" then
        active_url = p
    end
    cur_state = mp.get_property_bool("pause") and "paused" or "playing"
    write_state()
end)

mp.register_event("playback-restart", function()
    halted = false
    consecutive_errors = 0
    retried_url = ""
    last_error = ""
    mp.set_property("ytdl-format", PRIMARY_FMT)
    cur_state = mp.get_property_bool("pause") and "paused" or "playing"
    write_state()
end)

mp.register_event("end-file", function(ev)
    if halted then
        return
    end
    local reason = (ev and ev.reason) or ""
    if reason == "eof" then
        consecutive_errors = 0
        retried_url = ""
        last_error = ""
        cur_state = "loading"
        write_state()
        return
    end

    if reason == "stop" or reason == "quit" or reason == "redirect" then
        consecutive_errors = 0
        retried_url = ""
        last_error = ""
        cur_state = "idle"
        write_state()
        return
    end

    if reason == "error" then
        local failed_url = active_url
        -- One automatic HLS fallback retry for YouTube HTTP 403 / DASH errors on the same track
        if failed_url ~= "" and failed_url ~= retried_url and failed_url:find("youtube%.com/watch") then
            retried_url = failed_url
            mp.set_property("ytdl-format", FALLBACK_FMT)
            cur_state = "loading"
            write_state()
            mp.commandv("loadfile", failed_url, "replace")
            return
        end

        consecutive_errors = consecutive_errors + 1
        retried_url = ""
        mp.set_property("ytdl-format", PRIMARY_FMT)

        if consecutive_errors >= 3 then
            halted = true
            cur_state = "stopped_error"
            last_error = "Playback failed — check cookies/network"
            write_state()
            mp.command("playlist-clear")
            mp.set_property_bool("pause", true)
            mp.command("stop")
            return
        end

        cur_state = "error"
        last_error = "Track unavailable — skipped"
        write_state()
    end
end)

mp.observe_property("pause", "bool", function(_, val)
    if not halted and (cur_state == "playing" or cur_state == "paused") then
        cur_state = val and "paused" or "playing"
        write_state()
    end
end)

mp.observe_property("volume", "number", function()
    if not halted then
        write_state()
    end
end)

mp.observe_property("mute", "bool", function()
    if not halted then
        write_state()
    end
end)

mp.register_event("shutdown", function()
    if not halted and cur_state ~= "stopped_error" then
        cur_state = "idle"
        write_state()
    end
end)
