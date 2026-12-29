-- Event-driven mpv playback guard for Arzon Quickshell My Music.
-- Zero polling timers in idle: reacts strictly to mpv lifecycle events.
-- 1) Distinguishes natural EOF vs stream/network errors vs manual stop.
-- 2) Retries a failed YouTube track once using HLS (m3u8_native) fallback WITHOUT clearing the playlist
--    (uses playlist-play-index in-place + retry_in_flight guard against queued next-track start/stop events;
--    never calls loadfile ... replace on a multi-track playlist).
-- 3) Resets consecutive error count whenever a track actually plays (file-loaded with audio / playback-restart)
--    and restores the primary Opus/WebM ytdl-format on every track advance.
-- 4) Halts playback cleanly with stopped_error only after 3 consecutive confirmed errors.
-- 5) Writes atomic PID-stamped runtime state to /tmp/arzon-wl-mpv-state.json (or --script-opts=arzon-state-file=...).

local utils = require("mp.utils")

local STATE_PATH = mp.get_opt("arzon-state-file") or "/tmp/arzon-wl-mpv-state.json"
local PRIMARY_FMT = "bestaudio[acodec=opus][protocol=https]/bestaudio[ext=webm][protocol=https]/bestaudio[ext=m4a][protocol=https]/bestaudio[protocol=https]/bestaudio[protocol!=m3u8_native]/bestaudio/best"
local FALLBACK_FMT = "bestaudio[ext=m4a][protocol=https]/140/bestaudio[protocol=https]/bestaudio[protocol=m3u8_native]/234/233/bestaudio/best"
local PRIMARY_YTDL_OPTS = "extractor-args=youtube:player_skip=js,no-playlist="
local FALLBACK_YTDL_OPTS = "no-playlist="

local my_pid = utils.getpid()
local consecutive_errors = 0
local retried_url = ""
local retried_pos = -1
local retry_in_flight = false
local active_url = ""
local active_pos = -1
local last_error = ""
local cur_state = "loading"
local halted = false
local is_hls_stream = false
local pinned_hls_dur = 0

local function json_escape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
         :gsub('"', '\\"')
         :gsub("\n", " ")
         :gsub("\r", " ")
         :gsub("\t", " ")
    return s
end

local function state_owned_by_other_pid()
    local f = io.open(STATE_PATH, "r")
    if not f then
        return false
    end
    local content = f:read("*a") or ""
    f:close()
    local pid_str = content:match('"pid"%s*:%s*(%d+)')
    if pid_str then
        local other = tonumber(pid_str)
        if other and other ~= my_pid then
            return true
        end
    end
    return false
end

local function write_state(force_if_owner_only)
    if force_if_owner_only and state_owned_by_other_pid() then
        return
    end
    local vol = mp.get_property_number("volume")
    if vol == nil then vol = 100 end
    vol = math.floor(vol + 0.5)
    local muted = mp.get_property_bool("mute") and "true" or "false"
    local paused = mp.get_property_bool("pause") and "true" or "false"
    local idle = mp.get_property_bool("idle-active") and "true" or "false"
    local dur = mp.get_property_number("duration")
    if dur == nil or dur < 0 then dur = 0 end
    if is_hls_stream and pinned_hls_dur > 0 and dur > pinned_hls_dur + 3 then
        dur = pinned_hls_dur
    end
    local pos = mp.get_property_number("time-pos")
    if pos == nil or pos < 0 then pos = 0 end
    local pl_pos = mp.get_property_number("playlist-pos")
    if pl_pos == nil then pl_pos = active_pos end
    local pl_cnt = mp.get_property_number("playlist-count")
    if pl_cnt == nil then pl_cnt = 0 end

    local payload = string.format(
        '{"pid":%d,"state":"%s","error":"%s","consecutive_errors":%d,"vol":%d,"muted":%s,"paused":%s,"idle":%s,"is_hls":%s,"pos":%d,"dur":%d,"playlist_pos":%d,"playlist_count":%d,"url":"%s","ts":%d}\n',
        my_pid,
        json_escape(cur_state),
        json_escape(last_error),
        consecutive_errors,
        vol,
        muted,
        paused,
        idle,
        is_hls_stream and "true" or "false",
        math.floor(pos),
        math.floor(dur),
        math.floor(pl_pos),
        math.floor(pl_cnt),
        json_escape(active_url),
        os.time()
    )

    local tmp = STATE_PATH .. ".tmp." .. tostring(my_pid)
    local f = io.open(tmp, "w")
    if f then
        f:write(payload)
        f:close()
        os.rename(tmp, STATE_PATH)
    end
end

local function is_youtube_url(u)
    if not u or u == "" then
        return false
    end
    return u:find("youtube%.com/watch") ~= nil or u:find("youtu%.be/") ~= nil
end

-- Run strictly BEFORE ytdl_hook (priority 10) so --prefetch-playlist=yes or prior fallback
-- retries never leak FALLBACK_FMT (HLS) onto subsequent playlist items.
mp.add_hook("on_load", 5, function()
    if halted then
        return
    end
    local p = mp.get_property("stream-open-filename") or mp.get_property("path") or ""
    local pos = mp.get_property_number("playlist-pos")
    if pos == nil then pos = -1 end
    if retried_url ~= "" and p == retried_url and (retried_pos < 0 or pos == retried_pos) then
        mp.set_property("ytdl-format", FALLBACK_FMT)
        mp.set_property("ytdl-raw-options", FALLBACK_YTDL_OPTS)
    else
        mp.set_property("ytdl-format", PRIMARY_FMT)
        mp.set_property("ytdl-raw-options", PRIMARY_YTDL_OPTS)
    end
end)

mp.register_event("start-file", function()
    if halted then
        mp.command("stop")
        return
    end
    is_hls_stream = false
    pinned_hls_dur = 0
    local p = mp.get_property("path") or ""
    local pos = mp.get_property_number("playlist-pos")
    if pos == nil then pos = -1 end

    -- While an in-place HLS retry is jumping back to retried_pos, ignore the transient queued
    -- start-file event for the next playlist entry that playlist-play-index is cancelling.
    if retry_in_flight then
        if pos == retried_pos and p == retried_url then
            retry_in_flight = false
            active_url = p
            active_pos = pos
            mp.set_property("ytdl-format", FALLBACK_FMT)
            mp.set_property("ytdl-raw-options", FALLBACK_YTDL_OPTS)
            cur_state = "loading"
            write_state(false)
        end
        return
    end

    if p ~= "" then
        active_url = p
    end
    if pos >= 0 then
        active_pos = pos
    end
    -- Restore primary Opus/WebM format whenever moving to any item other than the active HLS retry target
    if (retried_pos >= 0 and active_pos ~= retried_pos) or (retried_url ~= "" and p ~= retried_url) then
        retried_url = ""
        retried_pos = -1
        mp.set_property("ytdl-format", PRIMARY_FMT)
        mp.set_property("ytdl-raw-options", PRIMARY_YTDL_OPTS)
    end
    cur_state = "loading"
    write_state(false)
end)

mp.register_event("file-loaded", function()
    if halted or retry_in_flight then
        if halted then mp.command("stop") end
        return
    end
    local p = mp.get_property("path") or ""
    local pos = mp.get_property_number("playlist-pos")
    if p ~= "" then
        active_url = p
    end
    if pos ~= nil and pos >= 0 then
        active_pos = pos
    end
    -- Confirm valid media loaded (duration > 0 or active audio stream) -> reset failure streak immediately
    local dur = mp.get_property_number("duration") or 0
    local aid = mp.get_property("aid") or "no"
    local ffmt = string.lower(mp.get_property("file-format") or "")
    is_hls_stream = (ffmt:find("hls", 1, true) ~= nil)
    if is_hls_stream and dur > 0 and pinned_hls_dur == 0 then
        pinned_hls_dur = math.floor(dur)
    end
    if dur > 0 or (aid ~= "no" and aid ~= "") then
        consecutive_errors = 0
        retried_url = ""
        retried_pos = -1
        last_error = ""
        mp.set_property("ytdl-format", PRIMARY_FMT)
        mp.set_property("ytdl-raw-options", PRIMARY_YTDL_OPTS)
    end
    cur_state = mp.get_property_bool("pause") and "paused" or "playing"
    write_state(false)
end)

mp.register_event("playback-restart", function()
    if retry_in_flight then
        return
    end
    halted = false
    consecutive_errors = 0
    retried_url = ""
    retried_pos = -1
    last_error = ""
    mp.set_property("ytdl-format", PRIMARY_FMT)
    mp.set_property("ytdl-raw-options", PRIMARY_YTDL_OPTS)
    cur_state = mp.get_property_bool("pause") and "paused" or "playing"
    write_state(false)
end)

mp.register_event("end-file", function(ev)
    if halted then
        return
    end
    local reason = (ev and ev.reason) or ""
    local pl_cnt = mp.get_property_number("playlist-count") or 0

    -- Ignore the stop event generated when playlist-play-index cancels the transient next-entry load
    if retry_in_flight then
        if reason == "stop" or reason == "redirect" then
            return
        end
    end

    if reason == "eof" then
        consecutive_errors = 0
        retried_url = ""
        retried_pos = -1
        retry_in_flight = false
        last_error = ""
        mp.set_property("ytdl-format", PRIMARY_FMT)
        mp.set_property("ytdl-raw-options", PRIMARY_YTDL_OPTS)
        local loop_pl = mp.get_property("loop-playlist") or "no"
        local has_next = (pl_cnt > 0 and active_pos >= 0 and (active_pos + 1 < pl_cnt or loop_pl ~= "no"))
        cur_state = has_next and "loading" or "idle"
        write_state(false)
        return
    end

    if reason == "stop" or reason == "quit" or reason == "redirect" then
        consecutive_errors = 0
        retried_url = ""
        retried_pos = -1
        retry_in_flight = false
        last_error = ""
        mp.set_property("ytdl-format", PRIMARY_FMT)
        mp.set_property("ytdl-raw-options", PRIMARY_YTDL_OPTS)
        cur_state = "idle"
        write_state(true)
        return
    end

    if reason == "error" then
        local failed_url = active_url
        local failed_pos = active_pos

        -- One automatic HLS fallback retry for YouTube errors WITHOUT wiping the playlist
        if is_youtube_url(failed_url) and not (failed_url == retried_url and failed_pos == retried_pos) then
            retried_url = failed_url
            retried_pos = failed_pos
            mp.set_property("ytdl-format", FALLBACK_FMT)
            mp.set_property("ytdl-raw-options", FALLBACK_YTDL_OPTS)
            cur_state = "loading"
            write_state(false)
            if pl_cnt > 1 and failed_pos >= 0 and failed_pos < pl_cnt then
                retry_in_flight = true
                mp.commandv("playlist-play-index", tostring(failed_pos))
            else
                mp.commandv("loadfile", failed_url, "replace")
            end
            return
        end

        consecutive_errors = consecutive_errors + 1
        retried_url = ""
        retried_pos = -1
        retry_in_flight = false
        mp.set_property("ytdl-format", PRIMARY_FMT)
        mp.set_property("ytdl-raw-options", PRIMARY_YTDL_OPTS)

        if consecutive_errors >= 3 then
            halted = true
            cur_state = "stopped_error"
            last_error = "Playback failed — check cookies/network"
            write_state(false)
            mp.command("playlist-clear")
            mp.set_property_bool("pause", true)
            mp.command("stop")
            return
        end

        cur_state = "error"
        last_error = "Track unavailable — skipped"
        write_state(false)
        -- mpv naturally advances to failed_pos + 1 on error when keep-open=no & playlist intact
    end
end)

mp.observe_property("pause", "bool", function(_, val)
    if not halted and (cur_state == "playing" or cur_state == "paused") then
        cur_state = val and "paused" or "playing"
        write_state(false)
    end
end)

mp.observe_property("volume", "number", function()
    if not halted then
        write_state(false)
    end
end)

mp.observe_property("mute", "bool", function()
    if not halted then
        write_state(false)
    end
end)

mp.register_event("shutdown", function()
    if not halted and cur_state ~= "stopped_error" then
        cur_state = "idle"
        write_state(true)
    end
end)
