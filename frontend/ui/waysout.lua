--[[--
Ways out: the last group of rows in the first layer of the new interface's dots
menu, the same on every screen. Sleep and Exit act at once; Restart and USB
storage ask first, and their rows end in "…".

@module ui.waysout
]]

local Device = require("device")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local WaysOut = {}

--- Restart, after asking.
function WaysOut.askToRestart()
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = _("Restart KOReader?"),
        ok_text = _("Restart"),
        ok_callback = function()
            UIManager:broadcastEvent(Event:new("Restart"))
        end,
    })
end

--[[--
The rows, as menu items (see @{ui.widget.menulayerrow}). The device decides which
appear: Sleep where it can suspend, USB storage where it can share its storage,
Restart where KOReader can restart itself. Exit is always there.
]]
function WaysOut.items()
    local items = {}
    if Device:canSuspend() then
        table.insert(items, {
            text = _("Sleep"),
            callback = function() UIManager:suspend() end,
        })
    end
    if Device:canToggleMassStorage() then
        table.insert(items, {
            text = _("USB storage"),
            row_kind = "dialog",
            callback = function()
                require("ui/elements/mass_storage"):start(true)
            end,
        })
    end
    if Device:canRestart() then
        table.insert(items, {
            text = _("Restart KOReader"),
            row_kind = "dialog",
            callback = function() WaysOut.askToRestart() end,
        })
    end
    table.insert(items, {
        text = _("Exit KOReader"),
        callback = function() UIManager:broadcastEvent(Event:new("Exit")) end,
    })
    return items
end

--- `items`, then a separator, then the ways out.
function WaysOut.appendTo(items)
    local all = {}
    for _, item in ipairs(items) do table.insert(all, item) end
    if #all > 0 then
        -- A copy, so the separator does not stick to a table the old menu also shows.
        local last = {}
        for k, v in pairs(all[#all]) do last[k] = v end
        last.separator = true
        all[#all] = last
    end
    for _, item in ipairs(WaysOut.items()) do table.insert(all, item) end
    return all
end

return WaysOut
