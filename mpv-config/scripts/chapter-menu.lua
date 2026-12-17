-- F3 chapter picker for the current file. Uses mp.input (mpv 0.39+);
-- falls back to a plain on-screen chapter list on older builds.
local msg = require "mp.msg"
local ok, input = pcall(require, "mp.input")
if not ok then msg.warn("mp.input unavailable; F3 will show a text list") end

local function fmt(t)
    t = math.floor(t or 0)
    return string.format("%d:%02d:%02d", math.floor(t / 3600), math.floor(t % 3600 / 60), t % 60)
end

local function show()
    local chapters = mp.get_property_native("chapter-list") or {}
    if #chapters == 0 then mp.osd_message("No chapters in this file"); return end
    local items = {}
    for i, c in ipairs(chapters) do
        local title = (c.title and c.title ~= "") and c.title or ("Chapter " .. i)
        items[i] = fmt(c.time) .. "   " .. title
    end
    if ok and input and input.select then
        input.select({
            prompt = "Chapter:",
            items = items,
            default_item = (mp.get_property_number("chapter", 0) or 0) + 1,
            submit = function(i) if i then mp.set_property_number("chapter", i - 1) end end,
        })
    else
        mp.commandv("show-text", "${chapter-list}", "4000")
    end
end

mp.register_script_message("chapter-menu", show)
