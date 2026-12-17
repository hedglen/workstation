-- Toggle full English subtitles. Default playback only shows forced English
-- subs; this picks a full (non-forced) English track, preferring non-SDH, and
-- pressing again returns to whatever was showing before.
local previous = nil

local function is_english(t)
    local lang = (t.lang or ""):lower()
    if lang == "en" or lang == "eng" or lang:match("^en%-") then return true end
    local title = (t.title or ""):lower()
    return title:find("english", 1, true) ~= nil
end

local function find_track()
    local best, fallback, external
    for _, t in ipairs(mp.get_property_native("track-list") or {}) do
        if t.type == "sub" and not t.forced then
            local title = (t.title or ""):lower()
            if is_english(t) then
                if not title:find("forced", 1, true) then
                    local sdh = title:find("sdh", 1, true) or t["hearing-impaired"]
                    if not sdh and not best then best = t end
                    if not fallback then fallback = t end
                end
            elseif t.external and not t.lang and not external then
                external = t
            end
        end
    end
    return best or fallback or external
end

mp.register_script_message("english-subs", function()
    local current = mp.get_property("sid", "no")
    if previous ~= nil then
        mp.set_property("sid", previous)
        previous = nil
        mp.osd_message("Subtitles: back to default")
        return
    end
    local t = find_track()
    if not t then mp.osd_message("No full English subtitles in this file"); return end
    previous = current
    mp.set_property_number("sid", t.id)
    mp.set_property_bool("sub-visibility", true)
    mp.osd_message("Subtitles: " .. (t.title or t.lang or "English"))
end)

-- Subtitles on/off (ModernZ subtitle button). Off remembers the track;
-- on brings it back, or picks full English, or the first subtitle track.
local last_sid = nil
mp.register_script_message("subs-toggle", function()
    local sid = mp.get_property("sid", "no")
    if sid ~= "no" and sid ~= "auto" and mp.get_property_bool("sub-visibility", true) then
        last_sid = sid
        previous = nil
        mp.set_property("sid", "no")
        mp.osd_message("Subtitles off")
        return
    end
    local target = last_sid and tonumber(last_sid)
    if not target then
        local t = find_track()
        if t then target = t.id end
    end
    if not target then
        for _, t in ipairs(mp.get_property_native("track-list") or {}) do
            if t.type == "sub" then target = t.id; break end
        end
    end
    if not target then mp.osd_message("No subtitles in this file"); return end
    mp.set_property_number("sid", target)
    mp.set_property_bool("sub-visibility", true)
    local title
    for _, t in ipairs(mp.get_property_native("track-list") or {}) do
        if t.type == "sub" and t.id == target then title = t.title or t.lang end
    end
    mp.osd_message("Subtitles on" .. (title and (": " .. title) or ""))
end)

mp.register_event("file-loaded", function() previous = nil; last_sid = nil end)
