-- Generate subtitles for the current file with Faster-Whisper-XXL (offline,
-- on the GPU), save them as a matching .srt next to the video, and load them.
--
--   Ctrl+W        transcribe (or load the .srt if it already exists);
--                 press again while running to cancel
--   Ctrl+Shift+W  transcribe again, replacing an existing .srt
--
-- Bindings live in input.conf as script-message whisper-subs / whisper-subs-force.
-- Writes nothing besides the .srt: no history, and its temp logs are deleted.

local utils = require "mp.utils"
local msg = require "mp.msg"
local options = require "mp.options"

local o = {
    exe = "C:/portable/Faster-Whisper-XXL/faster-whisper-xxl.exe",
    model = "large-v3-turbo",
}
options.read_options(o, "whisper-subs")

-- mpv/Matroska language codes -> Whisper language codes
local LANG = {
    eng = "en", en = "en", spa = "es", es = "es", fre = "fr", fra = "fr", fr = "fr",
    ger = "de", deu = "de", de = "de", ita = "it", it = "it", jpn = "ja", ja = "ja",
    kor = "ko", ko = "ko", chi = "zh", zho = "zh", zh = "zh", por = "pt", pt = "pt",
    rus = "ru", ru = "ru", dut = "nl", nld = "nl", nl = "nl", pol = "pl", pl = "pl",
    swe = "sv", sv = "sv", nor = "no", nob = "no", no = "no", dan = "da", da = "da",
    fin = "fi", fi = "fi", tur = "tr", tr = "tr", ara = "ar", ar = "ar", hin = "hi",
    hi = "hi", ukr = "uk", uk = "uk", cze = "cs", ces = "cs", cs = "cs", gre = "el",
    ell = "el", el = "el", heb = "he", he = "he", hun = "hu", hu = "hu", tha = "th",
    th = "th", vie = "vi", vi = "vi", ind = "id", id = "id",
}

local job = nil       -- running job: {cmd, srt, path, name, out, err, started}
local overlay = mp.create_osd_overlay("ass-events")
local timer = nil

local function show(text)
    overlay.data = "{\\an7\\fs22\\bord2\\shad0\\1c&HFFFFFF&\\3c&H000000&}" .. text
    overlay:update()
end

local function hide()
    overlay:remove()
end

local function fmt_time(s)
    s = math.floor(s + 0.5)
    if s >= 3600 then
        return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor((s % 3600) / 60), s % 60)
    end
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function read_tail(file)
    local f = io.open(file, "rb")
    if not f then return "" end
    local size = f:seek("end")
    f:seek("set", math.max(0, size - 4096))
    local data = f:read("*a") or ""
    f:close()
    return data
end

local function progress_text()
    local tail = read_tail(job.err) .. "\n" .. read_tail(job.out)
    local pct, left
    -- Faster-Whisper-XXL prints lines like " 42% | 120/290 | 00:31<<00:43 | ..."
    for p, l in tail:gmatch("(%d+)%%%s*|%s*[%d/]+%s*|%s*[%d:]+<<([%d:]+)") do
        pct, left = p, l
    end
    local elapsed = fmt_time(mp.get_time() - job.started)
    if pct then
        return string.format("Whisper subtitles: %s%%  (about %s left)", pct, left)
    elseif tail:find("model.bin", 1, true) then
        return "Whisper subtitles: downloading model…  " .. elapsed
    end
    return "Whisper subtitles: loading model and audio…  " .. elapsed
end

-- The logs can stay locked for a moment after a cancel, so retry a few times.
local function cleanup_logs(j, tries)
    tries = tries or 0
    local left = false
    for _, f in ipairs({ j.out, j.err, j.pid }) do
        if utils.file_info(f) and not os.remove(f) then left = true end
    end
    if left and tries < 20 then
        mp.add_timeout(0.5, function() cleanup_logs(j, tries + 1) end)
    end
end

local function file_exists(p)
    local info = utils.file_info(p)
    return info and info.is_file
end

local function load_srt(srt)
    for _, t in ipairs(mp.get_property_native("track-list") or {}) do
        if t.type == "sub" and t.external and t["external-filename"] then
            local a = t["external-filename"]:gsub("\\", "/"):lower()
            if a == srt:gsub("\\", "/"):lower() then
                mp.commandv("sub-reload", t.id)
                mp.set_property_number("sid", t.id)
                mp.set_property_bool("sub-visibility", true)
                return
            end
        end
    end
    mp.commandv("sub-add", srt, "select", "Whisper")
    mp.set_property_bool("sub-visibility", true)
end

local function current_audio()
    local aid = mp.get_property_number("aid")
    local n, lang = 0, nil
    for _, t in ipairs(mp.get_property_native("track-list") or {}) do
        if t.type == "audio" and not t.external then
            n = n + 1
            if t.id == aid then return n, t.lang end
        end
    end
    return 1, lang
end

local function finish(success, result, err)
    local j = job
    job = nil
    if timer then timer:kill(); timer = nil end
    hide()
    if not j then return end
    local tail = read_tail(j.err) .. read_tail(j.out)
    cleanup_logs(j)
    if j.cancelled then
        msg.info("cancelled")
        mp.osd_message("Whisper subtitles: cancelled", 3)
        return
    end
    if file_exists(j.srt) then
        if mp.get_property("path") == j.path then
            load_srt(j.srt)
            mp.osd_message("Whisper subtitles loaded  (" .. fmt_time(mp.get_time() - j.started) .. ")", 4)
        else
            mp.osd_message("Whisper subtitles ready for " .. j.name, 4)
        end
    else
        msg.error("Faster-Whisper-XXL failed: " .. tostring(err) .. "\n" .. tail)
        mp.osd_message("Whisper subtitles failed (see console with `)", 5)
    end
end

local function read_pid(j)
    local f = io.open(j.pid, "rb")
    if not f then return nil end
    local s = f:read("*a") or ""
    f:close()
    return tonumber(s:match("%d+"))
end

-- Stops only this job's transcriber (by process id). The helper's child keeps
-- running unless killed directly.
local function kill_job(j, at_shutdown)
    local id = read_pid(j)
    local args
    if id then
        args = { "taskkill", "/F", "/T", "/PID", tostring(id) }
    elseif at_shutdown then
        -- Quit right after starting: the id is not written yet.
        args = { "taskkill", "/F", "/T", "/IM", "faster-whisper-xxl.exe" }
    else
        -- Cancelled right after starting: try again once the id is written.
        j.kill_tries = (j.kill_tries or 0) + 1
        if j.kill_tries <= 20 then mp.add_timeout(0.25, function() kill_job(j) end) end
        return
    end
    mp.command_native({ name = "subprocess", playback_only = false,
        capture_stdout = true, capture_stderr = true, args = args })
end

local function cancel()
    if not job then return end
    job.cancelled = true
    local j = job
    mp.abort_async_command(j.cmd)
    kill_job(j)
end

-- Quitting mpv (SPACE) during a run: stop the transcriber and remove its logs.
mp.register_event("shutdown", function()
    local j = job
    if not j then return end
    job = nil
    j.cancelled = true
    kill_job(j, true)
    for _ = 1, 10 do
        local left = false
        for _, f in ipairs({ j.out, j.err, j.pid }) do
            if utils.file_info(f) and not os.remove(f) then left = true end
        end
        if not left then break end
        mp.command_native({ name = "subprocess", playback_only = false,
            capture_stdout = true, args = { "cmd", "/c", "ping -n 2 127.0.0.1 >nul" } })
    end
end)

-- Remove logs left behind by an earlier run that was interrupted. Logs of a
-- run that is still going stay locked, and os.remove skips them.
do
    local tmp = os.getenv("TEMP")
    for _, f in ipairs(tmp and utils.readdir(tmp, "files") or {}) do
        if f:match("^mpv%-whisper%-%d+%-%d+%.%a+$") then
            os.remove(utils.join_path(tmp, f))
        end
    end
end

local function start(force)
    if job then cancel(); return end

    local path = mp.get_property("path")
    if not path or path:find("://", 1, true) then
        mp.osd_message("Whisper subtitles: only local files are supported", 3)
        return
    end
    if not path:match("^%a:[/\\]") and not path:match("^[/\\][/\\]") then
        path = utils.join_path(mp.get_property("working-directory", ""), path)
    end
    local dir, name = utils.split_path(path)
    local base = name:gsub("%.[^%.]+$", "")
    local srt = utils.join_path(dir, base .. ".srt")

    if file_exists(srt) and not force then
        load_srt(srt)
        mp.osd_message("Loaded existing " .. base .. ".srt  (Ctrl+Shift+W to redo)", 4)
        return
    end
    if not file_exists(o.exe) then
        mp.osd_message("Whisper subtitles: Faster-Whisper-XXL not found", 4)
        return
    end

    local track, lang = current_audio()
    if track > 6 then
        -- Faster-Whisper-XXL can only pick audio tracks 1-6.
        mp.osd_message("Whisper subtitles: audio track " .. track .. " is past the 6 the tool supports", 4)
        return
    end
    local wlang = lang and LANG[lang:lower()]
    local args = {
        "powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
        "-File", utils.join_path(mp.get_script_directory(), "run.ps1"),
    }
    local tmp = os.getenv("TEMP") or dir
    local stamp = tostring(utils.getpid()) .. "-" .. tostring(os.time())
    local out = utils.join_path(tmp, "mpv-whisper-" .. stamp .. ".out")
    local err = utils.join_path(tmp, "mpv-whisper-" .. stamp .. ".err")
    local pid = utils.join_path(tmp, "mpv-whisper-" .. stamp .. ".pid")
    for _, a in ipairs({ out, err, pid, o.exe, path,
        "--model", o.model, "--output_dir", "source", "--output_format", "srt",
        "--ff_track", tostring(track), "--print_progress", "--beep_off" }) do
        args[#args + 1] = a
    end
    if wlang then
        for _, a in ipairs({ "--language", wlang, "--standard" }) do args[#args + 1] = a end
    else
        for _, a in ipairs({ "--max_line_width", "42", "--max_line_count", "2" }) do
            args[#args + 1] = a
        end
    end

    job = { srt = srt, path = mp.get_property("path"), name = name,
            out = out, err = err, pid = pid, started = mp.get_time() }
    job.cmd = mp.command_native_async({
        name = "subprocess", args = args, playback_only = false,
        capture_stdout = true, capture_stderr = true,
    }, finish)
    show("Whisper subtitles: starting…  (Ctrl+W cancels)")
    timer = mp.add_periodic_timer(0.5, function()
        if job then show(progress_text()) end
    end)
end

mp.register_script_message("whisper-subs", function() start(false) end)
mp.register_script_message("whisper-subs-force", function() start(true) end)
