-- Save and restore the Windows mpv window independently of per-file playback state.
local mp = require "mp"
local utils = require "mp.utils"
local has_ffi, ffi = pcall(require, "ffi")
if not has_ffi or ffi.os ~= "Windows" then return end

ffi.cdef[[
typedef struct { long left, top, right, bottom; } MpvWindowRect;
typedef struct {
    unsigned long size;
    MpvWindowRect bounds, work;
    unsigned long flags;
    char name[32];
} MpvMonitorInfo;
typedef struct {
    unsigned long size;
    char name[32], description[128];
    unsigned long flags;
    char interface_id[128], key[128];
} MpvDisplayDevice;
typedef int (__stdcall *MpvMonitorCallback)(void *, void *, MpvWindowRect *, intptr_t);
int __stdcall EnumDisplayMonitors(void *, const MpvWindowRect *, MpvMonitorCallback, intptr_t);
int __stdcall EnumDisplayDevicesA(const char *, unsigned long, MpvDisplayDevice *, unsigned long);
void * __stdcall MonitorFromWindow(void *, unsigned long);
int __stdcall GetMonitorInfoA(void *, MpvMonitorInfo *);
int __stdcall GetWindowRect(void *, MpvWindowRect *);
int __stdcall IsWindowVisible(void *);
int __stdcall IsIconic(void *);
int __stdcall IsZoomed(void *);
int __stdcall SetWindowPos(void *, void *, int, int, int, int, unsigned int);
int __stdcall MoveFileExA(const char *, const char *, unsigned long);
]]

local win = ffi.load("user32")
local kernel = ffi.load("kernel32")
if mp.get_property_native("options/wid", -1) ~= -1 then return end
local path = mp.command_native({"expand-path", "~~/window-state.json"})
local temp = path .. "." .. utils.getpid() .. ".tmp"

local function read_state()
    local file = io.open(path, "rb")
    if not file then return end
    local state = utils.parse_json(file:read("*a") or "")
    file:close()
    if type(state) ~= "table" or type(state.monitor) ~= "string" then return end
    if state.mode ~= "windowed" and state.mode ~= "maximized" and state.mode ~= "fullscreen" then
        return
    end
    if state.normal then
        local rect = state.normal
        if type(rect) ~= "table" then return end
        for _, field in ipairs({"x", "y", "width", "height"}) do
            local value = rect[field]
            if type(value) ~= "number" or value ~= math.floor(value) or math.abs(value) > 100000 then
                return
            end
        end
        if rect.width <= 0 or rect.height <= 0 then return end
    end
    return state
end

local function monitor_info(handle)
    local info = ffi.new("MpvMonitorInfo")
    info.size = ffi.sizeof(info)
    if win.GetMonitorInfoA(handle, info) == 0 then return end

    local name = ffi.string(info.name)
    local device = ffi.new("MpvDisplayDevice")
    device.size = ffi.sizeof(device)
    local id = name
    if win.EnumDisplayDevicesA(name, 0, device, 1) ~= 0 then
        local interface = ffi.string(device.interface_id)
        if interface ~= "" then id = interface end
    end
    return id, info
end

local function find_monitor(saved_id)
    local matching, primary, index = nil, nil, 0
    local callback = ffi.cast("MpvMonitorCallback", function(handle)
        local id, info = monitor_info(handle)
        if info then
            if info.flags == 1 then primary = {info = info, index = index} end
            if id == saved_id then matching = {info = info, index = index} end
        end
        index = index + 1
        return 1
    end)
    win.EnumDisplayMonitors(nil, nil, callback, 0)
    callback:free()
    return matching or primary
end

local state = read_state()
local function set_on_command_line(option)
    return mp.get_property_native("option-info/" .. option .. "/set-from-commandline", false)
end

local restore = state and not (
    set_on_command_line("screen") or set_on_command_line("fs-screen") or
    set_on_command_line("geometry") or set_on_command_line("fullscreen") or
    set_on_command_line("window-maximized")
) and find_monitor(state.monitor)
local previous_json
local pending_normal = false
if restore then
    -- mpv uses the same monitor enumeration when selecting the initial window.
    mp.set_property("options/screen", tostring(restore.index))
    -- Open directly in the saved mode and size, before the window exists, so
    -- startup is one step instead of small window -> resize -> fullscreen.
    if state.normal then
        mp.set_property("options/geometry",
            string.format("%dx%d", state.normal.width, state.normal.height))
    end
    if state.mode == "fullscreen" then
        mp.set_property_native("options/fullscreen", true)
    elseif state.mode == "maximized" then
        mp.set_property_native("options/window-maximized", true)
    end
end
if not set_on_command_line("auto-window-resize") then
    mp.set_property_native("options/auto-window-resize", false)
end

local function place_normal(window, target)
    if state.normal then
        local work = target.info.work
        local rect = state.normal
        local width = math.min(rect.width, work.right - work.left)
        local height = math.min(rect.height, work.bottom - work.top)
        local x = math.max(work.left, math.min(work.left + rect.x, work.right - width))
        local y = math.max(work.top, math.min(work.top + rect.y, work.bottom - height))
        -- Preserve Z order and focus while moving and sizing the window.
        win.SetWindowPos(window, nil, x, y, width, height, 0x0014)
    end
end

local restored_target
local function restore_window(window, target)
    if state.mode == "windowed" then
        place_normal(window, target)
    else
        -- Fullscreen/maximized were set as startup options; move the normal
        -- window into place the first time the user leaves that mode.
        restored_target = target
        pending_normal = true
    end
end

local function leave_mode()
    if not pending_normal then return end
    if mp.get_property_native("fullscreen", false) or
        mp.get_property_native("window-maximized", false) then return end
    pending_normal = false
    mp.add_timeout(0.1, function()
        local id = mp.get_property_native("window-id")
        if type(id) == "number" and id > 0 then
            place_normal(ffi.cast("void *", id), restored_target)
        end
    end)
end

local function capture(window)
    local id, info = monitor_info(win.MonitorFromWindow(window, 2))
    if not info then return end
    local normal = state and state.normal
    local mode = "windowed"
    if mp.get_property_native("fullscreen", false) then
        mode = "fullscreen"
    elseif win.IsZoomed(window) ~= 0 then
        mode = "maximized"
    else
        local rect = ffi.new("MpvWindowRect")
        if win.GetWindowRect(window, rect) == 0 then return end
        normal = {
            x = rect.left - info.work.left,
            y = rect.top - info.work.top,
            width = rect.right - rect.left,
            height = rect.bottom - rect.top
        }
    end
    return {monitor = id, mode = mode, normal = normal}
end

local function save_state(force)
    local captured = false
    local id = mp.get_property_native("window-id")
    if type(id) == "number" and id > 0 then
        local window = ffi.cast("void *", id)
        if win.IsWindowVisible(window) ~= 0 and win.IsIconic(window) == 0 then
            if restore then
                restore_window(window, restore)
                restore = nil
                return
            end
            state = capture(window) or state
            captured = true
        end
    end
    if not state or restore or not (captured or (force and previous_json)) then return end
    local json = utils.format_json(state)
    if not json or (json == previous_json and not force) then return end

    local file = io.open(temp, "wb")
    if not file then return end
    local written = file:write(json, "\n")
    local closed = file:close()
    -- Replace the entire state in one step, including when another mpv process is open.
    if written and closed and kernel.MoveFileExA(temp, path, 1) ~= 0 then
        previous_json = json
    else
        os.remove(temp)
    end
end

mp.add_periodic_timer(0.25, function() save_state(false) end)
mp.observe_property("window-id", "native", function() save_state(false) end)
mp.observe_property("fullscreen", "bool", function() leave_mode(); save_state(false) end)
mp.observe_property("window-maximized", "bool", function() leave_mode(); save_state(false) end)
mp.register_event("shutdown", function() save_state(true) end)
