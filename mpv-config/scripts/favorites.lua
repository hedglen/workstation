-- Favorited paths stored locally in mpv's active config, not in Git.
-- Files in a private folder (private-folder.lua) have their own favorites.txt
-- inside that folder: Scimitar 4 while one of them plays opens that list, and
-- the main list never contains private files.
-- ModernZ-compatible removal uses mpv's built-in selection interface.
local input = require "mp.input"
local main_file = mp.command_native({"expand-path", "~~/favorites.txt"})

-- The favorites file for what is playing: the private folder's own, or the main one.
local function store()
    local root = mp.get_property_native("user-data/private-root")
    if type(root) == "string" and root ~= "" then return root .. "favorites.txt", true end
    return main_file, false
end
local function read(file)
    local a, f = {}, io.open(file, "r")
    if not f then return a end
    for line in f:lines() do
        if line ~= "" then table.insert(a, line) end
    end
    f:close()
    return a
end
local function write(file, a)
    local f = io.open(file, "w")
    if not f then mp.osd_message("Favorites: unable to write file"); return false end
    for _, p in ipairs(a) do f:write(p, "\n") end
    f:close()
    return true
end
local function add()
    local p = mp.get_property("path")
    if not p or p == "" then return end
    local file, private = store()
    local a = read(file)
    for _, v in ipairs(a) do if v == p then mp.osd_message("Already a favorite"); return end end
    table.insert(a, p)
    if write(file, a) then mp.osd_message(private and "Added private favorite" or "Added favorite") end
end
local function open()
    local file, private = store()
    local a = read(file)
    if #a == 0 then mp.osd_message(private and "No private favorites yet" or "No favorites yet"); return end
    -- This playlist is explicit (Scimitar button 4), not automatic folder scanning.
    mp.commandv("loadlist", file, "replace")
end
local function remove()
    local file, private = store()
    local a = read(file)
    if #a == 0 then mp.osd_message("No favorites to remove"); return end
    local labels = {}
    for i, p in ipairs(a) do
        labels[i] = p:match("[^/\\]+$") or p
    end
    input.select({
        prompt = private and "Remove private favorite:" or "Remove favorite:",
        items = labels,
        submit = function(index)
            if not index or not a[index] then return end
            table.remove(a, index)
            if write(file, a) then mp.osd_message("Removed favorite") end
        end,
    })
end
mp.register_script_message("favorites-open", open)
mp.register_script_message("favorites-add", add)
mp.register_script_message("favorites-remove-menu", remove)
