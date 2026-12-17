-- Independent A/B/reset semantics. Scimitar button 12 is mapped to F11 in iCUE.
-- Each file's A-B loop is remembered in ~~/ab-loops.json until it is cleared
-- (Scimitar 8). Opening the file again restores the loop and starts at A.
-- Files in a private folder (private-folder.lua) keep their loops in that
-- folder's own ab-loops.json instead.
local utils = require "mp.utils"
local main_store = mp.command_native({"expand-path", "~~/ab-loops.json"})

-- The loops file for what is playing: the private folder's own, or the main one.
local function store()
    local root = mp.get_property_native("user-data/private-root")
    if type(root) == "string" and root ~= "" then return root .. "ab-loops.json" end
    return main_store
end

-- The key a file is saved under: its full path with forward slashes, lower case.
local function file_key()
    local p = mp.get_property("path")
    if not p or p == "" then return nil end
    if p:find("^%a[%w+.-]*://") then return p end -- URLs as they are
    p = p:gsub("\\", "/")
    if not p:match("^%a:/") and not p:match("^/") then
        p = (mp.get_property("working-directory", "") .. "/" .. p):gsub("\\", "/")
    end
    return p:lower()
end

local function read_all(path)
    local f = io.open(path, "rb")
    if not f then return {} end
    local t = utils.parse_json(f:read("*a") or "")
    f:close()
    return type(t) == "table" and t or {}
end

local function write_all(path, t)
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "wb")
    if not f then mp.msg.warn("can't write " .. tmp); return end
    f:write(next(t) and utils.format_json(t) or "{}")
    f:close()
    os.remove(path)
    os.rename(tmp, path)
end

local function point(prop)
    local v = mp.get_property(prop, "no")
    if v == "no" then return nil end
    return tonumber(v)
end

-- Remember this file's loop, or forget it once both points are cleared.
local function save()
    local k = file_key()
    if not k then return end
    local path = store()
    local all = read_all(path)
    local a, b = point("ab-loop-a"), point("ab-loop-b")
    if a or b then all[k] = {a = a, b = b} else all[k] = nil end
    write_all(path, all)
end

local function clock(t)
    t = math.floor(t + 0.5)
    local h, m, s = math.floor(t / 3600), math.floor(t % 3600 / 60), t % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

local function mark_a()
    local p = mp.get_property_number("time-pos")
    if not p then return end
    mp.set_property_number("ab-loop-a", p)
    mp.osd_message(string.format("A-B start: %.2f s", p))
    save()
end
local function mark_b()
    local p = mp.get_property_number("time-pos")
    if not p then return end
    -- No A set yet: loop from the start of the file to B, and jump back now.
    if mp.get_property("ab-loop-a", "no") == "no" then
        mp.set_property_number("ab-loop-a", 0)
        mp.set_property_number("ab-loop-b", p)
        mp.commandv("seek", "0", "absolute+exact")
        mp.osd_message(string.format("A-B loop: start to %.2f s", p))
        save()
        return
    end
    mp.set_property_number("ab-loop-b", p)
    mp.osd_message(string.format("A-B end: %.2f s", p))
    save()
end
local function reset()
    mp.set_property("ab-loop-a", "no")
    mp.set_property("ab-loop-b", "no")
    mp.osd_message("A-B loop cleared")
    save()
end

-- On every file: drop any loop left over from the previous file, then bring
-- back this file's saved loop, if it has one.
mp.register_event("file-loaded", function()
    mp.set_property("ab-loop-a", "no")
    mp.set_property("ab-loop-b", "no")
    local k = file_key()
    if not k then return end
    local saved = read_all(store())[k]
    if type(saved) ~= "table" then return end
    local a, b = tonumber(saved.a), tonumber(saved.b)
    if not a and not b then return end
    local dur = mp.get_property_number("duration")
    if dur and ((a and a >= dur) or (b and b > dur + 1)) then return end -- not the same file any more
    if a then mp.set_property_number("ab-loop-a", a) end
    if b then mp.set_property_number("ab-loop-b", b) end
    -- Start inside the loop, unless the file was opened at a set time (a bookmark jump).
    if a and a > 0 and mp.get_property("start", "none") == "none" then
        mp.commandv("seek", a, "absolute+exact")
    end
    mp.osd_message("A-B loop restored: " .. clock(a or 0) .. " to " .. (b and clock(b) or "end"))
end)

for _, key in ipairs({"F21", "KP3", "KP_PGDWN"}) do
    mp.add_forced_key_binding(key, "mark-a-" .. key, mark_a)
end
for _, key in ipairs({"F24", "F11"}) do
    mp.add_forced_key_binding(key, "mark-b-" .. key, mark_b)
end
for _, key in ipairs({"F20", "KP2", "KP_DOWN"}) do
    mp.add_forced_key_binding(key, "reset-ab-" .. key, reset)
end
mp.register_script_message("mark-a", mark_a)
mp.register_script_message("mark-b", mark_b)
mp.register_script_message("reset", reset)
