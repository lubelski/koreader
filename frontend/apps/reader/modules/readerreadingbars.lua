--[[--
The reading bars, part of the new interface (see @{ui.unifiedinterface}).

When the new interface is on, the tap that used to open the top menu and the
bottom settings panel shows two quiet bars over the page instead: the book and its
controls at the top, the place in the book at the bottom. Tapping the page again
hides them. The bars' own controls open the old screens as they are, so the old
way is always one tap further on. The chevron leaves the book for the library home.

When the new interface is off, nothing changes.

@module apps.reader.modules.readerreadingbars
]]

local Device = require("device")
local LayeredMenu = require("ui/widget/layeredmenu")
local ReadingBarsWidget = require("ui/widget/readingbarswidget")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local WaysOut = require("ui/waysout")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

-- How the page fills in after the designed wait: a page of text wants "partial".
local PAGE_FILL_REFRESH = "partial"

-- A few items of the reader menu, by id, tagged with the kind of row they are,
-- as examples of the `row_kind` field (the old tables cannot say that a callback
-- opens a dialog).
local EXAMPLE_ROW_KINDS = {
    go_to = "dialog",
    skim_to = "dialog",
    book_info = "dialog",
}

-- The core zones whose tap opens the old top menu or bottom panel.
local REPLACED_ZONES = {
    { id = "readermenu_tap", defaults = "DTAP_ZONE_MENU" },
    { id = "readermenu_ext_tap", defaults = "DTAP_ZONE_MENU_EXT" },
    { id = "readerconfigmenu_tap", defaults = "DTAP_ZONE_CONFIG" },
    { id = "readerconfigmenu_ext_tap", defaults = "DTAP_ZONE_CONFIG_EXT" },
}

local ReadingBars = WidgetContainer:extend{
    name = "readingbars",
    bars = nil,       -- the bars widget, while shown
    cover_bb = nil,   -- the book cover, nil before it is read, false if none
}

function ReadingBars.isEnabled()
    return UnifiedInterface.isEnabled()
end

function ReadingBars:init()
    self.ui.menu:registerToMainMenu(self)
end

function ReadingBars:addToMainMenu(menu_items)
    menu_items.unified_interface = UnifiedInterface.menuItem()
end

-- Register a tap zone over each core zone it replaces. Each one is tried before
-- those, and when the setting is off it declines, so the core zone runs as before.
function ReadingBars:registerZones()
    if not Device:isTouchDevice() then return end
    local overrides = {}
    for _, zone in ipairs(REPLACED_ZONES) do table.insert(overrides, zone.id) end
    local zones = {}
    for _, zone in ipairs(REPLACED_ZONES) do
        local ratio = G_defaults:readSetting(zone.defaults)
        table.insert(zones, {
            id = "readingbars_" .. zone.id,
            ges = "tap",
            screen_zone = { ratio_x = ratio.x, ratio_y = ratio.y, ratio_w = ratio.w, ratio_h = ratio.h },
            overrides = overrides,
            handler = function() return self:onTapMenuZone() end,
        })
    end
    self.ui:registerTouchZones(zones)
end

function ReadingBars:onReaderReady()
    self:registerZones()
end

function ReadingBars:onSetDimensions()
    self:closeLayeredMenu()
    self:dismiss(true)
    self:registerZones()
end

function ReadingBars:onTapMenuZone()
    if not ReadingBars.isEnabled() then return end
    -- Honour "activate menu on swipe only": then a tap here turns the page, as before.
    if self.ui.menu.activation_menu == "swipe" then return end
    self:show()
    return true
end

function ReadingBars:getCover()
    if self.cover_bb == nil then
        self.cover_bb = self.ui.bookinfo and self.ui.bookinfo:getCoverImage(self.ui.document) or false
    end
    return self.cover_bb or nil
end

function ReadingBars:show()
    if self.bars then return end
    self.bars = ReadingBarsWidget:new{
        ui = self.ui,
        icons_dir = "resources/icons/readingbars",
        cover_bb = self:getCover(),
        actions = {
            dismiss = function() self:dismiss() end,
            back = function() self:leaveBook() end,
            text = function(name) self:openOver(name, function() self.ui.config:onShowConfigMenu() end) end,
            light = function(name) self:openOver(name, function() Device:showLightDialog() end) end,
            menu = function(name) self:openOver(name, function() self:showLayeredMenu() end) end,
            contents = function(name) self:openOver(name, function() self.ui.toc:onShowToc() end) end,
        },
    }
    UIManager:show(self.bars)
end

--[[--
The book has opened after the designed wait (ui/bookwait), whose screen already shows
the bars: show the real bars, and refresh the page area between them (it fills in)
and the bars themselves (the bottom one now says the chapter and page).
]]
function ReadingBars:showAfterWait()
    self:show()
    local bars = self.bars
    if not bars then return end
    local top = bars.top_region.y + bars.top_region.h
    UIManager:setDirty(nil, PAGE_FILL_REFRESH, require("ui/geometry"):new{
        x = 0, y = top, w = bars.dimen.w, h = bars.bottom_region.y - top })
end

-- Hide the bars, refreshing only where they were.
function ReadingBars:dismiss(no_refresh)
    local bars = self.bars
    if not bars then return end
    self.bars = nil
    UIManager:close(bars)
    if not no_refresh then
        bars:refreshBars(nil)
    end
end

-- Leave the book for the library home. Always that, never back within the book,
-- and never to the book's folder.
function ReadingBars:leaveBook()
    self:dismiss(true)
    local file = self.ui.document and self.ui.document.file
    UnifiedInterface.try("leaving the book for home", function()
        local FileManager = require("apps/filemanager/filemanager")
        local home_dir = G_reader_settings:readSetting("home_dir") or Device.home_dir
        self.ui:onClose()
        -- The file browser shows the library home over itself when it starts.
        FileManager:showFiles(home_dir, file)
    end, function()
        if self.ui.document then self.ui:onHome() end
    end)
end

-- Open one of the old screens over the bars, and mark its control as open
-- while that screen is shown.
function ReadingBars:openOver(name, open)
    local bars = self.bars
    local before = {}
    for i = 1, #UIManager._window_stack do before[UIManager._window_stack[i].widget] = true end
    open()
    if not bars or self.bars ~= bars then return end
    for i = #UIManager._window_stack, 1, -1 do
        local widget = UIManager._window_stack[i].widget
        if not before[widget] and not widget.toast then
            bars:setActive(name, widget)
            return
        end
    end
end

-- Tag items in a menu tree (static sub-menus only) with the example row kinds.
local function tagRowKinds(item_table)
    for _, item in ipairs(item_table) do
        if item.id and EXAMPLE_ROW_KINDS[item.id] and not item.row_kind then
            item.row_kind = EXAMPLE_ROW_KINDS[item.id]
        end
        if type(item.sub_item_table) == "table" then tagRowKinds(item.sub_item_table) end
    end
end

-- The reader's menu tree (the old top menu's tabs and everything under them) as
-- a layered menu, anchored to the dots. Swiping down still opens the old menu.
function ReadingBars:showLayeredMenu()
    local menu = self.ui.menu
    if not menu.tab_item_table then menu:setUpdateItemTable() end
    for _, tab in ipairs(menu.tab_item_table) do tagRowKinds(tab) end
    local bars = self.bars
    self.layered_menu = LayeredMenu:new{
        title = _("Menu"),
        item_table = WaysOut.appendTo(LayeredMenu.itemsFromTabs(menu.tab_item_table)),
        design_w = 274,
        anchor = bars.cells.menu,
        bounds = bars:layerBounds(),
        close_callback = function() self.layered_menu = nil end,
    }
    UIManager:show(self.layered_menu)
    -- Menu items written for the old menu close it through ReaderMenu; close ours too.
    if not menu._readingbars_close_hooked then
        menu._readingbars_close_hooked = true
        local onCloseReaderMenu = menu.onCloseReaderMenu
        menu.onCloseReaderMenu = function(this, ...)
            if self.layered_menu then self.layered_menu:closeAll() end
            return onCloseReaderMenu(this, ...)
        end
    end
end

function ReadingBars:closeLayeredMenu()
    if self.layered_menu then self.layered_menu:closeAll() end
end

-- Keep what the bars say true when the page moves under them.
function ReadingBars:onPageUpdate()
    if self.bars then self.bars:onPageMoved() end
end
ReadingBars.onPosUpdate = ReadingBars.onPageUpdate

function ReadingBars:onCloseDocument()
    self:closeLayeredMenu()
    self:dismiss(true)
    if self.cover_bb then self.cover_bb:free() end
    self.cover_bb = nil
end

return ReadingBars
