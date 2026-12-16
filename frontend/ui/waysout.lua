--[[--
Ways out: the last group of rows in the first layer of the new interface's dots
menu in a book. Sleep and Exit act at once; Restart and USB storage ask first, and
their rows end in "…". Home's dots' menu takes the same rows (`rows`) and places them
itself: Sleep last, the rest in its System layer.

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
Each row, as a menu item (see @{ui.widget.menulayerrow}), by name: `sleep`, `usb`,
`restart`, `exit`. The device decides which there are: Sleep where it can suspend, USB
storage where it can share its storage, Restart where KOReader can restart itself.
Exit is always there. Home's dots' menu places them itself (Sleep, and the rest in its
System layer).
]]
function WaysOut.rows()
    local rows = {}
    if Device:canSuspend() then
        rows.sleep = {
            text = _("Sleep"),
            callback = function() UIManager:suspend() end,
        }
    end
    if Device:canToggleMassStorage() then
        rows.usb = {
            text = _("USB storage"),
            row_kind = "dialog",
            callback = function()
                require("ui/elements/mass_storage"):start(true)
            end,
        }
    end
    if Device:canRestart() then
        rows.restart = {
            text = _("Restart KOReader"),
            row_kind = "dialog",
            callback = function() WaysOut.askToRestart() end,
        }
    end
    rows.exit = {
        text = _("Exit KOReader"),
        callback = function() UIManager:broadcastEvent(Event:new("Exit")) end,
    }
    return rows
end

--- The rows in their order: Sleep, USB storage, Restart, Exit, each where the device has it.
function WaysOut.items()
    local rows = WaysOut.rows()
    local items = {}
    for _, name in ipairs({ "sleep", "usb", "restart", "exit" }) do
        if rows[name] then table.insert(items, rows[name]) end
    end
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
