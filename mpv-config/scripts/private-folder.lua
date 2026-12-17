-- Privacy for chosen folders: no watch history and no resume data. Other scripts
-- read user-data/private-file. Bookmarks (bookmarker-menu.lua), favorites
-- (favorites.lua) and A-B loops (ab-loop-manager.lua) for these files are kept
-- inside the private folder itself (user-data/private-folders, private-root).
-- The folders are listed one per line in ~~/private-folders.txt, which is
-- gitignored so the paths stay on this machine.
local function normalize(p)
    return (p or ""):gsub("\\", "/"):lower()
end

local PRIVATE = {}
do
    local f = io.open(mp.command_native({"expand-path", "~~/private-folders.txt"}), "r")
    if f then
        for line in f:lines() do
            local dir = normalize(line:match("^%s*(.-)%s*$"))
            if dir ~= "" and not dir:match("^#") then
                if dir:sub(-1) ~= "/" then dir = dir .. "/" end
                PRIVATE[#PRIVATE + 1] = dir
            end
        end
        f:close()
    end
end

-- The private folder a path is in, or nil
local function private_root(path)
    local p = normalize(path)
    if not p:match("^%a:/") then
        p = normalize(mp.get_property("working-directory", "") .. "/" .. (path or ""))
    end
    for _, dir in ipairs(PRIVATE) do
        if p:sub(1, #dir) == dir then return dir end
    end
    return nil
end

mp.set_property_native("user-data/private-folders", PRIVATE)

local saved_history = nil

mp.add_hook("on_load", 50, function()
    local root = private_root(mp.get_property("path"))
    local private = root ~= nil
    mp.set_property("user-data/private-file", private and "yes" or "no")
    mp.set_property_native("user-data/private-root", root or "")
    if private then
        if saved_history == nil then saved_history = mp.get_property("save-watch-history", "no") end
        mp.set_property("save-watch-history", "no")
        mp.set_property_bool("save-position-on-quit", false)
    elseif saved_history ~= nil then
        mp.set_property("save-watch-history", saved_history)
        saved_history = nil
    end
end)
