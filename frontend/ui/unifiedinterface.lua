--[[--
The new interface: one switch for the library home, its book list and ways out,
the reading bars, and the layered menus.

The switch is the setting `unified_interface`. Before it existed, the reading bars
had their own switch, `reading_bars_on_tap`; a device that turned that on is treated
as having the new interface on, until the new switch is set either way.

Every entry point into the new screens goes through `UnifiedInterface.try()`, so an
error there falls back to the old screen for that step and is logged, rather than
crashing or looping at start.

@module ui.unifiedinterface
]]

local logger = require("logger")
local _ = require("gettext")

local UnifiedInterface = {}

local SETTING = "unified_interface"
local OLD_READING_BARS_SETTING = "reading_bars_on_tap"

function UnifiedInterface.isEnabled()
    local on = G_reader_settings:readSetting(SETTING)
    if on == nil then
        return G_reader_settings:isTrue(OLD_READING_BARS_SETTING)
    end
    return on == true
end

function UnifiedInterface.setEnabled(on)
    G_reader_settings:saveSetting(SETTING, on and true or false)
    -- Keep the old key in step, so an older build on the same device agrees.
    G_reader_settings:saveSetting(OLD_READING_BARS_SETTING, on and true or false)
end

--[[--
Run `fn`; if it raises an error, log it with `what` and run `fallback` (the old
screen for that step) instead. Returns what `fn` (or `fallback`) returns.
]]
function UnifiedInterface.try(what, fn, fallback, ...)
    local ok, result = pcall(fn, ...)
    if ok then return result end
    logger.err("New interface:", what, "failed, falling back to the old screen:", result)
    if fallback then
        local fallback_ok, fallback_result = pcall(fallback, ...)
        if fallback_ok then return fallback_result end
        logger.err("New interface: the fallback for", what, "failed too:", fallback_result)
    end
end

--- The switch, as a menu item for both the reader's and the file browser's menus.
-- It sits in their Settings tab, which the new dots also show.
function UnifiedInterface.menuItem()
    return {
        text = _("New home, menus and reading bars"),
        sorting_hint = "setting",
        help_text = _([[Starts on a library home, shows two quiet bars when you tap the page, and opens menus as stacked popovers. The old screens stay one tap away. Takes full effect after a restart.]]),
        checked_func = function() return UnifiedInterface.isEnabled() end,
        callback = function()
            UnifiedInterface.setEnabled(not UnifiedInterface.isEnabled())
        end,
    }
end

return UnifiedInterface
