-- Audio toggles with short on-screen confirmations.
--   audio-exclusive-toggle: WASAPI exclusive (bit-perfect to the DAC) vs shared,
--                           so other apps can play sound alongside mpv.
--   dialogue-boost:         evens out loudness so quiet dialogue is easier to hear.
local DIALOGUE = "@dialogue:lavfi=[dynaudnorm=f=200:g=15:p=0.9:m=8]"

mp.register_script_message("audio-exclusive-toggle", function()
    local on = not mp.get_property_bool("audio-exclusive", false)
    mp.set_property_bool("audio-exclusive", on)
    mp.command("ao-reload")
    mp.osd_message(on and "Audio: exclusive (bit-perfect)" or "Audio: shared with other apps")
end)

local function boost_on()
    for _, f in ipairs(mp.get_property_native("af") or {}) do
        if f.label == "dialogue" then return true end
    end
    return false
end

mp.register_script_message("dialogue-boost", function()
    mp.command("no-osd af toggle " .. DIALOGUE)
    mp.osd_message(boost_on() and "Dialogue boost: on" or "Dialogue boost: off")
end)
