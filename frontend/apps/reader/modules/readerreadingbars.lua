--[[--
The reading bars, part of the new interface (see @{ui.unifiedinterface}).

When the new interface is on, the tap that used to open the top menu and the
bottom settings panel shows two quiet bars over the page instead: the book and its
controls at the top, the place in the book at the bottom. Tapping the page again
hides them. The bars' own controls open the old screens as they are, so the old
way is always one tap further on. The chevron leaves the book for the library home.

Taps on the page, while the new interface is on, follow rails: a strip down each side
turns the page (left back, right forward, mirrored for right-to-left reading), and a
tap anywhere in the middle shows or hides the bars. A link is followed only when it is
tapped in the middle; in a rail a tap always turns the page, even on a link.

After a jump to a link, the bars come up and their chapter line offers the way back
("Back to page N"), through KOReader's own location history, for a few page turns.

While a book is being laid out again after a change to its text settings, the top bar
shows the step's mark, and a tap on it opens a box that says what is happening
(@{ui.layoutmark}); the page's corner then shows nothing for it.

When the new interface is off, nothing changes.

@module apps.reader.modules.readerreadingbars
]]

local BD = require("ui/bidi")
local Device = require("device")
local LayeredMenu = require("ui/widget/layeredmenu")
local LayoutMark = require("ui/layoutmark")
local ReadingBarsWidget = require("ui/widget/readingbarswidget")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local WaysOut = require("ui/waysout")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local time = require("ui/time")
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

-- The rails: how wide each one is, in design units (96 of 536, 18% of the width).
local RAIL_W = 96
-- Open choice: the corner taps (by default: page flipping top left, a bookmark top
-- right, the light bottom left) sit inside the rails. True: the rails win there too,
-- so a tap in a rail always turns the page. False: a corner with an action keeps it.
local RAILS_OVER_CORNERS = true
-- How many page turns the way back ("Back to page N") stays for after a jump.
local WAY_BACK_TURNS = 3
-- How long after a tap on a link a jump counts as that link's (PDF links jump a
-- moment after the tap, once their box has flashed).
local LINK_JUMP_SECONDS = 3

local CORNER_ZONES = { "tap_top_left_corner", "tap_top_right_corner", "tap_left_bottom_corner", "tap_right_bottom_corner" }

-- The tap zones the rails take over. The rails handle the whole page themselves, and
-- follow links and open highlights in the middle by asking those modules directly.
local RAILS_OVERRIDE = {
    "tap_link",               -- links: followed only from the middle
    "readerhighlight_tap",    -- existing highlights: opened only from the middle
    "readerfooter_tap",       -- the status bar's own strip: the bars show the same
    "readermenu_tap", "readermenu_ext_tap",             -- the top strip: shows the bars
    "readerconfigmenu_tap", "readerconfigmenu_ext_tap", -- the bottom strip: shows the bars
    "tap_forward", "tap_backward",                      -- the page-turn zones: the rails
}
-- Zones that must still come first: a tap that stops an inertial scroll (PDF scroll mode).
local RAILS_AFTER = { "inertial_scrolling_tap" }

local ReadingBars = WidgetContainer:extend{
    name = "readingbars",
    bars = nil,       -- the bars widget, while shown
    cover_bb = nil,   -- the book cover, nil before it is read, false if none
    way_back = nil,   -- after a jump: { page = the page to go back to, turns_left = n }
}

ReadingBars.RAIL_W = RAIL_W
ReadingBars.WAY_BACK_TURNS = WAY_BACK_TURNS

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
    local rails_override = {}
    for _, id in ipairs(RAILS_OVERRIDE) do table.insert(rails_override, id) end
    if RAILS_OVER_CORNERS then
        for _, id in ipairs(CORNER_ZONES) do table.insert(rails_override, id) end
    end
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
    for _, id in ipairs(REPLACED_ZONES) do table.insert(rails_override, "readingbars_" .. id.id) end
    table.insert(zones, {
        id = "readingbars_rails",
        ges = "tap",
        screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 },
        overrides = rails_override,
        handler = function(ges) return self:onTapPage(ges) end,
    })
    self.ui:registerTouchZones(zones)
    -- Zones the rails come after (the graph keeps these across re-registrations).
    local after = {}
    for _, id in ipairs(RAILS_AFTER) do table.insert(after, id) end
    if not RAILS_OVER_CORNERS then
        for _, id in ipairs(CORNER_ZONES) do table.insert(after, id) end
    end
    for _, id in ipairs(after) do self.ui.touch_zone_dg:addNodeDep("readingbars_rails", id) end
    self.ui:registerTouchZones({}) -- order the zones again
end

function ReadingBars:onReaderReady()
    self:registerZones()
    self.stack_seen, self.page_seen = nil, nil
    -- Start following the history once the book is settled at its page.
    UIManager:nextTick(function()
        if self.ui.document and self.ui.link and self.ui.link.location_stack then
            self.stack_seen, self.page_seen = #self.ui.link.location_stack, self.ui:getCurrentPage()
        end
    end)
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

--[[--
Which rail `pos` is in, as a page turn: -1 (back), 1 (forward) or nil (the middle).
The left rail goes back and the right one forward, swapped when the page turns run
the other way (right-to-left reading, or "Invert page turn taps and swipes"), as the
stock zones are.
]]
function ReadingBars:railAt(pos)
    local w = Device.screen:getWidth()
    local rail = ReadingBarsWidget.px(RAIL_W)
    local side
    if pos.x < rail then side = -1 elseif pos.x >= w - rail then side = 1 else return nil end
    if (self.ui.view.inverse_reading_order or false) ~= BD.mirroredUILayout() then side = -side end
    return side
end

-- Turn the page as the stock tap zones do (a screen at a time in scroll modes).
function ReadingBars:turnPage(direction)
    local mover = self.ui.rolling or self.ui.paging
    if mover then mover:onGotoViewRel(direction) end
    return true
end

--[[--
A tap on the page, while the new interface is on and the bars are hidden (the bars
take taps themselves while shown). Declines (returns nil) while off, and while text is
being selected, so the stock zones run as before.
]]
function ReadingBars:onTapPage(ges)
    if not ReadingBars.isEnabled() then return end
    local highlight = self.ui.highlight
    if highlight and (highlight.hold_pos or highlight.select_mode) then return end
    local taps_turn = G_reader_settings:nilOrFalse("page_turns_disable_tap")
    local direction = taps_turn and self:railAt(ges.pos)
    if direction then return self:turnPage(direction) end
    -- The middle: a link, then an existing highlight, then the bars.
    if self.ui.link then
        local stack = self.ui.link.location_stack
        self.link_tapped = { at = time.now(), stack_len = stack and #stack or 0 }
        if self.ui.link:onTap(nil, ges) then return true end
        self.link_tapped = nil
    end
    if highlight and highlight:onTap(nil, ges) then return true end
    -- With "activate menu on swipe only", a tap does not bring up menus: it turns forward,
    -- as the stock forward zone did across most of the page.
    if self.ui.menu.activation_menu == "swipe" then
        if taps_turn then return self:turnPage(1) end
        return
    end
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
        way_back_page = function() return self.way_back and self.way_back.page end,
        actions = {
            dismiss = function() self:dismiss() end,
            -- No page_tap: a tap on the page while the bars are up only puts them
            -- away. It turns no page and follows no link, rails included.
            way_back = function() self:goBack() end,
            back = function() self:leaveBook() end,
            text = function(name) self:openOver(name, function() self:showTextMenu() end) end,
            light = function(name) self:openOver(name, function() self:showLightPopover() end) end,
            menu = function(name) self:openOver(name, function() self:showLayeredMenu() end) end,
            contents = function(name) self:openOver(name, function() self:showContents() end) end,
            dev = function(name) self:openOver(name, function() self:showDeveloperMenu() end) end,
            layout = function(name) self:openOver(name, function() self:showLayoutBox() end) end,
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

-- Hide the bars, refreshing only where they were. After a menu has been open the
-- whole screen gets one full, flashing refresh instead: menus and their dots leave
-- more behind on the panel than the bars alone, and this is the moment the reader
-- goes back to reading.
function ReadingBars:dismiss(no_refresh)
    local bars = self.bars
    if not bars then return end
    self.bars = nil
    UIManager:close(bars)
    local menu_was_open = self.menu_was_open
    self.menu_was_open = nil
    if no_refresh then return end
    if menu_was_open then
        UIManager:setDirty("all", "full")
    else
        bars:refreshBars(nil)
    end
end

-- Leave the book for the library home, never back within the book; or, for a book
-- opened from Files, for Files at the folder it was opened from.
function ReadingBars:leaveBook()
    self:dismiss(true)
    local file = self.ui.document and self.ui.document.file
    UnifiedInterface.try("leaving the book for home", function()
        local FileManager = require("apps/filemanager/filemanager")
        local home_dir = G_reader_settings:readSetting("home_dir") or Device.home_dir
        local from_files = require("apps/filemanager/filespage").return_to
        self.ui:onClose()
        -- The file browser shows the library home over itself when it starts, or Files
        -- when the book was opened from there.
        FileManager:showFiles(from_files and from_files.path or home_dir, file)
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
    if bars then bars:press(name) end
    self.menu_was_open = true
    open()
    if not bars or self.bars ~= bars then return end
    for i = #UIManager._window_stack, 1, -1 do
        local widget = UIManager._window_stack[i].widget
        if not before[widget] and not widget.toast then
            bars:setActive(name, widget)
            -- A tap on another control while this one's menu is open goes straight
            -- to that control: no closing tap first.
            widget.pass_outside_tap = function(pos) return bars:tapOtherControl(name, pos) end
            return
        end
    end
    bars:unpress(name)
end

-- The contents mark opens the contents as a page (ui/contentspage); with no contents,
-- or if that fails, the stock contents list.
function ReadingBars:showContents()
    UnifiedInterface.try("the contents page", function()
        if not require("ui/contentspage").show(self.ui) then self.ui.toc:onShowToc() end
    end, function() self.ui.toc:onShowToc() end)
end

-- "Aa" opens the Text menu (ui/textmenu) for a reflowable book; for a fixed-layout
-- file, or if the menu fails, the stock bottom panel.
function ReadingBars:showTextMenu()
    local bars = self.bars
    local TextMenu = require("ui/textmenu")
    if not TextMenu.isFor(self.ui) then return self.ui.config:onShowConfigMenu() end
    UnifiedInterface.try("the text menu", function()
        self.text_menu = TextMenu.show(self.ui, bars.cells.text, bars:layerBounds(),
            function() self.text_menu = nil end)
    end, function() self.ui.config:onShowConfigMenu() end)
end

-- The sun opens the light popover (ui/lightpopover); if that fails, the stock dialog.
function ReadingBars:showLightPopover()
    local bars = self.bars
    UnifiedInterface.try("the light popover", function()
        self.light_popover = require("ui/lightpopover").show(self.ui, bars.cells.light, bars:layerBounds(),
            function() self.light_popover = nil end)
    end, function() Device:showLightDialog() end)
end

-- Tag items in a menu tree (static sub-menus only) with the example row kinds.
-- Developer mode's mark opens the developer menu (ui/developermenu).
function ReadingBars:showDeveloperMenu()
    local bars = self.bars
    self.developer_menu = require("ui/developermenu").show(self.ui, bars.cells.dev, bars:layerBounds(),
        function() self.developer_menu = nil end)
end

-- The layout mark opens a box that says where the layout stands (ui/layoutmark), in the
-- step it was tapped in. If the box fails, nothing opens and the mark goes out again.
function ReadingBars:showLayoutBox()
    local state = self.bars and self.bars:layoutState()
    if not state then return end
    UnifiedInterface.try("the layout box", function()
        local box
        box = LayoutMark.box(state, {
            on_closed = function() if self.layout_box == box then self.layout_box = nil end end,
        })
        self.layout_box = box
        UIManager:show(box)
    end)
end

--[[--
The book stepped on in being laid out again (sent by ReaderRolling with the new
interface on): with the bars up, the mark changes in place. An open box keeps the step
it was opened in.
]]
function ReadingBars:onRenderingStateChanged()
    if self.bars then self.bars:refreshLayoutMark() end
end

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
    if self.light_popover then self.light_popover:closeAll() end
    if self.text_menu then self.text_menu:closeAll() end
    if self.developer_menu then self.developer_menu:closeAll() end
    if self.layout_box then self.layout_box:close() end
end

-- The page to go back to for a saved location.
function ReadingBars:pageOf(location)
    if location.xpointer then return self.ui.document:getPageFromXPointer(location.xpointer) end
    return location[1] and location[1].page
end

--[[--
Follow KOReader's location history ("Go back to previous location") as the page moves:
a new entry means a jump, which offers the way back for `WAY_BACK_TURNS` turns; a
shorter history means the reader went back. Returns true if this move was a link's jump.
]]
function ReadingBars:trackWayBack()
    local link = self.ui.link
    if not link or not link.location_stack then return end
    local n = #link.location_stack
    local page = self.ui:getCurrentPage()
    local seen_n, seen_page = self.stack_seen, self.page_seen
    self.stack_seen, self.page_seen = n, page
    if seen_n == nil then return end
    if n > seen_n then
        local back_page = self:pageOf(link.location_stack[n])
        if back_page and back_page ~= page then
            self.way_back = { page = back_page, turns_left = WAY_BACK_TURNS }
        end
        local tapped = self.link_tapped
        self.link_tapped = nil
        return tapped ~= nil and tapped.stack_len < n
            and time.to_s(time.now() - tapped.at) <= LINK_JUMP_SECONDS
    elseif n < seen_n then
        self.way_back = nil
    elseif page ~= seen_page and self.way_back then
        self.way_back.turns_left = self.way_back.turns_left - 1
        if self.way_back.turns_left <= 0 then self.way_back = nil end
    end
end

--- Go back to where the reader was before the jump.
function ReadingBars:goBack()
    self.way_back = nil
    if self.ui.link then self.ui.link:onGoBackLink() end
end

-- Keep what the bars say true when the page moves under them. After a link's jump,
-- the bars come up, so the way back is seen at once.
function ReadingBars:onPageUpdate()
    if not ReadingBars.isEnabled() then return end
    local jumped = self:trackWayBack()
    if self.bars then
        self.bars:onPageMoved()
    elseif jumped and self.way_back then
        -- After the jump's own repaint, so the bars sit over the new page.
        UIManager:nextTick(function() if self.ui.document and not self.bars then self:show() end end)
    end
end
ReadingBars.onPosUpdate = ReadingBars.onPageUpdate

function ReadingBars:onCloseDocument()
    self:closeLayeredMenu()
    self:dismiss(true)
    if self.cover_bb then self.cover_bb:free() end
    self.cover_bb = nil
end

return ReadingBars
