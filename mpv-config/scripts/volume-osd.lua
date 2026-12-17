-- Quiet volume display: changes volume without mpv's big OSD bar/text and
-- shows a small "Vol 42%" in the top-left corner for a moment.
local overlay = mp.create_osd_overlay("ass-events")
local timer

local function show()
    local vol = math.floor((mp.get_property_number("volume", 0)) + 0.5)
    local mute = mp.get_property_bool("mute") and "  (muted)" or ""
    overlay.res_x, overlay.res_y = 1920, 1080
    overlay.data = string.format("{\\an7\\pos(30,24)\\fs26\\bord1.5\\shad0\\1a&H30&\\3a&H60&}Vol %d%%%s", vol, mute)
    overlay:update()
    if timer then timer:kill() end
    timer = mp.add_timeout(0.8, function() overlay:remove() end)
end

mp.register_script_message("vol-step", function(step)
    local n = tonumber(step)
    if not n then return end
    mp.command("no-osd add volume " .. n)
    -- property update is synchronous, so read it right away
    show()
end)
