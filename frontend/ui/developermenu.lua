--[[--
The developer menu: what a tap on the "DEV" mark opens, in the reading bars and in the
library's top bar, while developer mode is on (see @{ui.developermode}).

A layered menu (@{ui.widget.layeredmenu}) with:

* Keep awake: no standby or suspend on its own, and Wi-Fi kept up, on power or not.
* Remote requests: the once-a-second look for restart and screenshot requests.
* SSH server: running or not; while it runs, its address in place of On.
* Menu drawing: an experiment, one layer deeper, in how layered menus ask the screen
  to show them (`DeveloperMode.menuDrawing`, @{ui.menudrawingtrial}): As now, DU, GL16,
  A2, Trigger with the menu, Wait for the trigger. The choice is saved at once and
  applies to the next menu opened. Where the screen cannot take GL16, its row says so.
* Dither menus: on unless switched off; off, a layered menu's refreshes go out without
  the hardware dithering flag (`DeveloperMode.menuDithering`). For the next menu opened.
* Header's small line: one layer deeper, the size of the name above a page's title, 12
  (as drawn) down to 8 units (`DeveloperMode.headerSmallLineSize`); and Small line in
  capitals, a switch, off unless set. For the next page or list opened
  (@{ui.widget.waybackheader}).
* Restart KOReader, at once.
* Take a screenshot: once the menu is gone, the screen goes to KOReader's screenshot
  folder.
* Developer mode: switching it off closes the menu and takes the mark away.

ONE-BIT TRIAL: and "1-bit menu", just before Developer mode: a trial that draws this
menu in black and white only (@{ui.onebit.onebitmenu}).

@module ui.developermenu
]]

local DeveloperMode = require("ui/developermode")
local MenuDrawingTrial = require("ui/menudrawingtrial")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("gettext")

local DeveloperMenu = {}

-- The popover's width, in design units.
DeveloperMenu.DESIGN_W = 300

-- What each way of drawing menus is called in the menu. GL16 says where this screen
-- cannot take it, and the menu then asks for plain "ui".
function DeveloperMenu.menuDrawingLabel(way)
    if way == "gl16" and not MenuDrawingTrial.canGL16() then
        return _("GL16 (sends ui here)")
    end
    local labels = {
        as_now = _("As now"),
        one_bit = _("DU"),
        gl16 = _("GL16"),
        a2 = _("A2"),
        together = _("Trigger with the menu"),
        wait = _("Wait for the trigger"),
    }
    return labels[way]
end

-- The choose-one rows under Menu drawing.
local function menuDrawingItems()
    local items = {}
    for _, way in ipairs(DeveloperMode.MENU_DRAWINGS) do
        table.insert(items, {
            text = DeveloperMenu.menuDrawingLabel(way),
            radio = true,
            checked_func = function() return DeveloperMode.menuDrawing() == way end,
            callback = function() DeveloperMode.setMenuDrawing(way) end,
        })
    end
    return items
end

-- What a size of the header's small line is called in the menu: its design units.
function DeveloperMenu.smallLineLabel(size)
    return T(_("%1 units"), size)
end

-- The choose-one rows under Header's small line.
local function smallLineItems()
    local items = {}
    for _, size in ipairs(DeveloperMode.HEADER_SMALL_LINE_SIZES) do
        table.insert(items, {
            text = DeveloperMenu.smallLineLabel(size),
            radio = true,
            checked_func = function() return DeveloperMode.headerSmallLineSize() == size end,
            callback = function() DeveloperMode.setHeaderSmallLineSize(size) end,
        })
    end
    return items
end

--[[--
The menu's rows, for `ui` (a ReaderUI or FileManager, for its screenshot folder).
`holder.menu`, once set, is the menu they are in: switching developer mode off closes it.
]]
function DeveloperMenu.items(ui, holder)
    holder = holder or {}
    local items = {
        {
            text = _("Keep awake"),
            checked_func = function() return DeveloperMode.keepsAwake() end,
            callback = function() DeveloperMode.setKeepAwake(not DeveloperMode.keepsAwake()) end,
        },
        {
            text = _("Remote requests"),
            checked_func = function() return DeveloperMode.takesRequests() end,
            callback = function() DeveloperMode.setRequests(not DeveloperMode.takesRequests()) end,
        },
        {
            text = _("SSH server"),
            enabled_func = function() return DeveloperMode.hasSSHServer() end,
            checked_func = function() return DeveloperMode.isSSHRunning() end,
            value_func = function()
                if DeveloperMode.isSSHRunning() then return DeveloperMode.address() end
            end,
            callback = function() DeveloperMode.setSSH(not DeveloperMode.isSSHRunning()) end,
        },
        {
            text = _("Menu drawing"),
            value_func = function() return DeveloperMenu.menuDrawingLabel(DeveloperMode.menuDrawing()) end,
            sub_item_table_func = menuDrawingItems,
        },
        {
            -- Off: no refresh a layered menu asks for carries the dithering flag.
            text = _("Dither menus"),
            checked_func = function() return DeveloperMode.menuDithering() end,
            callback = function() DeveloperMode.setMenuDithering(not DeveloperMode.menuDithering()) end,
        },
        {
            -- How small the name above a page's title can go (ui/widget/waybackheader).
            text = _("Header's small line"),
            value_func = function() return DeveloperMenu.smallLineLabel(DeveloperMode.headerSmallLineSize()) end,
            sub_item_table_func = smallLineItems,
        },
        {
            text = _("Small line in capitals"),
            checked_func = function() return DeveloperMode.headerSmallLineCapitals() end,
            callback = function()
                DeveloperMode.setHeaderSmallLineCapitals(not DeveloperMode.headerSmallLineCapitals())
            end,
            separator = true,
        },
        {
            text = _("Restart KOReader"),
            row_kind = "action",
            -- After the menu has closed.
            callback = function() UIManager:nextTick(DeveloperMode.restart) end,
        },
        {
            text = _("Take a screenshot"),
            row_kind = "action",
            -- Once the screen under the menu has been drawn again.
            callback = function()
                UIManager:tickAfterNext(function()
                    DeveloperMode.guard("taking a screenshot", DeveloperMode.saveScreenshot, ui)
                end)
            end,
            separator = true,
        },
        {
            text = _("Developer mode"),
            checked_func = function() return DeveloperMode.isEnabled() end,
            check_callback_closes_menu = true,
            callback = function()
                DeveloperMode.setEnabled(not DeveloperMode.isEnabled())
                -- The menu belongs to the mark, which is gone now.
                if holder.menu and not DeveloperMode.isEnabled() then holder.menu:closeAll() end
                -- The mark goes from every screen under the menu.
                UIManager:setDirty("all", "ui")
            end,
        },
    }
    -- ONE-BIT TRIAL: the "1-bit menu" switch, just before Developer mode (ui/onebit/onebitmenu).
    table.insert(items, #items, require("ui/onebit/onebitmenu").switchItem(holder))
    return items
end

--[[--
Show the menu anchored to `anchor` (the mark's cell), inside `bounds`. Returns the
layered menu. `close_callback` runs when it closes; `anchor_gap` (design units) is
the gap from the mark's cell to the box, where the caller has one.
]]
function DeveloperMenu.show(ui, anchor, bounds, close_callback, anchor_gap)
    local LayeredMenu = require("ui/widget/layeredmenu")
    local holder = {}
    local menu = LayeredMenu:new{
        title = _("Developer"),
        item_table = DeveloperMenu.items(ui, holder),
        design_w = DeveloperMenu.DESIGN_W,
        anchor = anchor,
        anchor_gap = anchor_gap,
        bounds = bounds,
        close_callback = close_callback,
        -- ONE-BIT TRIAL: drawn in 1 bit and refreshed "fast" when its switch is on.
        one_bit = require("ui/onebit/onebitmenu").isOn() or nil,
    }
    holder.menu = menu
    UIManager:show(menu)
    return menu
end

return DeveloperMenu
