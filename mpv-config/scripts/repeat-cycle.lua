-- Repeat cycle: off -> repeat file -> repeat playlist -> off.
-- Used by F10 (Scimitar button 11) and the ModernZ repeat button.
local function mode()
    if mp.get_property("loop-file", "no") ~= "no" then return "file" end
    if mp.get_property("loop-playlist", "no") ~= "no" then return "playlist" end
    return "off"
end

local function apply(m)
    mp.set_property("loop-file", m == "file" and "inf" or "no")
    mp.set_property("loop-playlist", m == "playlist" and "inf" or "no")
    local label = { off = "Repeat off", file = "Repeat file", playlist = "Repeat playlist" }
    mp.osd_message(label[m])
end

mp.register_script_message("repeat-cycle", function()
    local nxt = { off = "file", file = "playlist", playlist = "off" }
    apply(nxt[mode()])
end)
mp.register_script_message("repeat-cycle-back", function()
    local prev = { off = "playlist", file = "off", playlist = "file" }
    apply(prev[mode()])
end)
