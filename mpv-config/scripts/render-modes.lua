-- Manual rendering modes on top of the automatic profiles in mpv.conf.
-- Ctrl+F8 toggles auto/reference; Ctrl+F9 cycles auto, reference,
-- restoration, performance. Leaving a mode restores the auto settings.
--
-- The auto-* profiles only apply while user-data/render-mode is "auto", so a
-- manual mode stays in effect for the next files in the playlist too.
local mp = require 'mp'
local mode = 'auto'
local applied = nil   -- manual profile currently applied, if any
local order = {auto = 'reference', reference = 'restoration',
               restoration = 'performance', performance = 'auto'}
local pending

mp.set_property('user-data/render-mode', 'auto')

local function apply_manual()
    pending = nil
    if mode ~= 'auto' and applied ~= mode then
        mp.commandv('apply-profile', 'render-' .. mode)
        applied = mode
    end
end

local function select_mode(next_mode)
    if next_mode == mode then return end
    if pending then pending:kill(); pending = nil end
    if applied then
        mp.commandv('apply-profile', 'render-' .. applied, 'restore')
        applied = nil
    end
    local was_auto = mode == 'auto'
    mode = next_mode
    mp.set_property('user-data/render-mode', mode == 'auto' and 'auto' or 'manual')
    if mode ~= 'auto' then
        -- Leaving auto: let the auto profiles undo themselves first, so the
        -- manual profile records the plain baseline to return to later.
        if was_auto then pending = mp.add_timeout(0.15, apply_manual) else apply_manual() end
    end
    mp.osd_message('Rendering: ' .. mode, 2)
end

mp.add_forced_key_binding('Ctrl+F8', 'render-toggle', function()
    select_mode(mode == 'auto' and 'reference' or 'auto')
end)
mp.add_key_binding('Ctrl+F9', 'render-cycle', function()
    select_mode(order[mode] or 'auto')
end)
