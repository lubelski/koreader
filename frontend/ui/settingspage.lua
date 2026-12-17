--[[--
The Settings page: a page over Home (@{ui.widget.pagescreen}) that holds the settings
the stock menus nest behind Home's dots, at full width, in ten sections.

* **The page** is titled "Settings"; its way back is a bare chevron to Home (or, opened
  from a book list's dots, the list's name). Its body is the house scroll list, one big
  row a section, 109 tall: the section's name, large and bold, its hint under it, and at
  the right how many settings it holds (in ink) and, under that, how many of those are
  changed from their defaults (lighter). With none changed, or none whose default is
  known, the first count stands alone at the row's middle. A tap anywhere on the row
  opens the section.
* **A section's page** is titled with the section's name, "Settings" small above it. Its
  rows are stock's own menu items, at full width (@{ui.widget.settingsrow}), run by their
  own functions as the layered menu runs them (@{ui.widget.layeredmenu}): a switch, a
  choice and an action run their `callback`; a row that goes deeper opens another page
  titled with its label and the page it came from named small above; a select opens the
  house's menu of its choices, hung from its value, and closes when one is chosen; a row
  of cells sets the tapped cell. A row lights at the tap. While a box or a window it
  opened is up, it stays lit; when that closes, the rows are read again.
* Which items are a section's rows is the sort's (@{ui.settingssort}), worked out by
  @{ui.settingsmodel}.

The Light section's first row, stock's Frontlight, opens the house's light box
(@{ui.lightpopover}), hung from the row, in place of the stock front light window.

Building the page goes through `UnifiedInterface.try` where it is called (Home's dots:
@{apps.filemanager.filemanagerlibraryhome}); `SettingsPage.fail_for_test` makes it throw.

@module ui.settingspage
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")
local PageScreen = require("ui/widget/pagescreen")
local ScrollList = require("ui/widget/scrolllist")
local SettingsModel = require("ui/settingsmodel")
local SettingsRow = require("ui/widget/settingsrow")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local logger = require("logger")
local T = require("ffi/util").template
local _ = require("gettext")
local N_ = _.ngettext
local Screen = require("device").screen

local px, line, face = DesignTokens.px, DesignTokens.line, DesignTokens.face
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- As drawn at 536 x 724 (design units). A section's row, y from the row's top; x from the
-- screen's left edge, or `fromRight` from its right edge.
local D = {
    section = { h = 109, x = 20, right = fromRight(20),
                name_size = 20, name_baseline = 50, hint_size = 14, hint_baseline = 74,
                count_size = 13, count_right = fromRight(46), count_baseline = 49, changed_baseline = 69,
                alone_baseline = 59, count_gap = 16,
                chevron = { size = 18, box = 12 } },
    -- The house's menu a select opens: its width, the gap from the open control (the
    -- caret spans it), and the margin it keeps from the screen's edges.
    select_menu = { design_w = 230, anchor_gap = 10, edge = 20 },
    light_gap = 6,
    -- A place's first page (the Tools page): a big row a tool, eight to a screen (fewer
    -- where fewer fit), its name and, under it, a line in plain words; y from the row's top.
    big = { h = 73, per_page = 8, x = 20, right = fromRight(20),
            name_size = 17, name_baseline = 33, line_size = 13, line_baseline = 53, alone_baseline = 42,
            chevron = { size = 18, box = 12 }, gap = 12 },
}

local SettingsPage = {
    fail_for_test = nil,
    fail_place_for_test = nil, -- makes `showPlace` (the Tools page) throw
}
SettingsPage.D = D

-- The windows on the screen now, as a set.
local function windowsNow()
    local set = {}
    for _, window in ipairs(UIManager._window_stack) do set[window.widget] = true end
    return set
end

-- The topmost window above `page` that was not in `before`, if any (not a toast).
local function newWindow(before, page)
    local stack = UIManager._window_stack
    for k = #stack, 1, -1 do
        local widget = stack[k].widget
        if widget == page then return nil end
        if not before[widget] and not widget.toast then return widget end
    end
end

-- A page of rows ---------------------------------------------------------------------------

local RowsPage = {}
RowsPage.__index = RowsPage

--[[--
A page of setting rows over whatever is under it. `o`: `settings` (the SettingsPage
state), `title`, `back_text`, `nodes` (a function returning the page's nodes, read again
on every refresh), `on_back`.
]]
function RowsPage.new(o)
    local self = setmetatable(o, RowsPage)
    self:readRows()
    local options = {
        row_h = SettingsRow.height(),
        top_pad = 0,
        paint_row = function(bb, row, rect, i, cut)
            SettingsRow.paint(bb, row, rect, { lit = not cut and self.lit == i, open = not cut and self.open_select == i,
                cut = cut })
        end,
        cut_row = 1,
        foot_row = ScrollList.footRowChosen(),
        row_keeps = function(pos) return self:endControlAt(pos) end,
    }
    if self.big then
        -- Big rows (`big = { lines }`): eight to a screen, as drawn, with white under them.
        options.row_h = px(D.big.h)
        options.max_per_page = D.big.per_page
        options.cut_row = nil
        options.paint_row = function(bb, row, rect, i, cut)
            RowsPage.paintBig(bb, row, rect, not cut and self.lit == i, self.big.lines[row.item.id])
        end
    end
    self.list = ScrollList.new(self.rows, function(i, pos) self:tapRow(i, pos) end, options)
    -- The stand-in for the menu a stock callback is handed (`touchmenu_instance`).
    local page_self = self
    self.touchmenu = {
        page = 1, item_table_stack = {},
        updateItems = function() page_self:refreshRows() end,
        closeMenu = function() end,
        onClose = function() end,
        backToUpperMenu = function() if page_self.page then page_self.page:goBack() end end,
    }
    self.page = PageScreen:new{
        title = self.title,
        back_text = self.back_text,
        back_home = self.back_home or false,
        body = self.list,
        on_back = function() if self.on_back then self.on_back() end end,
    }
    self.page.onCloseWidget = function(this)
        PageScreen.onCloseWidget(this)
        self.closed = true
    end
    return self
end

function RowsPage:readRows()
    local nodes = self.nodes()
    local rows = {}
    for i, node in ipairs(nodes) do
        local ok, row = pcall(SettingsRow.new, node)
        if ok then
            row.chevron = node.address and SettingsPage.HOUSE_OPENS[node.address] and true or nil
            rows[i] = row
        else
            logger.warn("Settings page: a row failed:", row)
            rows[i] = { node = node, item = node.item, kind = "info", label = "?", enabled = false }
        end
    end
    self.rows = rows
    self.touchmenu_items = {}
    for i, row in ipairs(rows) do self.touchmenu_items[i] = row.item end
    if self.touchmenu then self.touchmenu.item_table = self.touchmenu_items end
end

--[[--
Paint a big row of a place's first page: the tool's name, large and bold, and `line`
under it in grey, or the name alone on the row's middle; a chevron at the right, for
every row (each opens something); the same light rule under every row (stock's
separators are not drawn here).
]]
function RowsPage.paintBig(bb, row, rect, lit, line_text)
    local b = D.big
    local x, right = px(b.x), px(b.right)
    if lit then DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(SettingsRow.D.fill_right) - rect.x, rect.h) end
    local ink = row.enabled and colour.ink or colour.disabled
    local chevron = LibraryPieces.text("›", face(font.regular, b.chevron.size), ink)
    local box = px(b.chevron.box)
    chevron:paintTo(bb, right - box + math.floor((box - chevron:getWidth()) / 2),
        rect.y + math.floor((rect.h - chevron:getSize().h) / 2))
    chevron:free()
    local room = math.max(px(b.name_size), right - box - px(b.gap) - x)
    local name = LibraryPieces.text(row.label or "", face(font.bold, b.name_size), ink, room)
    LibraryPieces.paintAtBaseline(bb, name, x, rect.y + px(line_text and b.name_baseline or b.alone_baseline))
    name:free()
    if line_text then
        local words = LibraryPieces.text(line_text, face(font.regular, b.line_size),
            row.enabled and colour.value or colour.disabled, room)
        LibraryPieces.paintAtBaseline(bb, words, x, rect.y + px(b.line_baseline))
        words:free()
    end
    DesignTokens.paintLightRule(bb, x, rect.y + rect.h - line(1), right - x, line(1))
end

-- Whether a touch at `pos` falls on a row with a control at its right end.
function RowsPage:endControlAt(pos)
    local list = self.list
    if not list.per_page then return false end
    for i = list.first, math.min(#list.rows, list.first + list.per_page - 1) do
        local rect = list:rowRect(i)
        if rect and rect:contains(pos) then return SettingsRow.hasEndControl(list.rows[i]) end
    end
    return false
end

--- Read every row again, and repaint the list where something changed (all of it, if rows came or went).
function RowsPage:refreshRows()
    if self.closed then return end
    local before = {}
    for i, row in ipairs(self.rows) do before[i] = SettingsRow.signature(row) end
    local count = #self.rows
    self:readRows()
    self.list:setRows(self.rows)
    if #self.rows ~= count then
        self.list:refreshAll()
        return
    end
    for i, row in ipairs(self.rows) do
        if before[i] ~= SettingsRow.signature(row) then
            local rect = self.list:rowRect(i)
            if rect then self.page:refresh(rect) end
        end
    end
end

function RowsPage:show()
    UIManager:show(self.page)
end

-- Light row `i` at the tap, and send it to the screen before what the tap does.
function RowsPage:light(i)
    local rect = self.list:rowRect(i)
    if not rect then return end
    self.lit = i
    UIManager:setDirty(self.page, "fast", rect)
    UIManager:forceRePaint()
end

function RowsPage:unlight(i)
    if self.lit ~= i then return end
    self.lit = nil
    local rect = self.list:rowRect(i)
    if rect and not self.closed then self.page:refresh(rect) end
end

--[[--
After a row's callback ran: if it opened a window over the page, keep the row lit until
that closes and read the rows again then; else read them again now.
]]
function RowsPage:afterCallback(i, before)
    if self.closed then return end
    local window = newWindow(before, self.page)
    if window then
        local handleEvent = window.handleEvent
        window.handleEvent = function(this, event)
            if event.handler == "onCloseWidget" then
                UIManager:nextTick(function()
                    self:unlight(i)
                    self:refreshRows()
                end)
            end
            return handleEvent(this, event)
        end
        return
    end
    self:unlight(i)
    self:refreshRows()
end

function RowsPage:tapRow(i, pos)
    local row = self.rows[i]
    if not row or not row.enabled then return end
    local rect = self.list:rowRect(i)
    local kind = row.kind
    local item = row.item
    if kind == "info" then return end
    if kind == "cells" then
        local part, k = SettingsRow.partAt(row, rect, pos)
        local choice = part == "cell" and item.cells.choices[k]
        if choice and choice.value ~= item.cells.get() then
            item.cells.set(choice.value)
            self:refreshRows()
        end
        return
    end
    -- A big row opens a page for whatever goes deeper, a short choice too.
    if kind == "select" and not self.big then return self:openSelect(i) end
    if kind == "select" then return self:openDeeper(i) end
    if kind == "deeper" or kind == "choices" then return self:openDeeper(i) end
    local house = row.node.address and SettingsPage.HOUSE_OPENS[row.node.address]
    if house then
        self:light(i)
        local ok = UnifiedInterface.try("a house box on the Settings page", function()
            return house(self, i, rect)
        end)
        if ok then return end
        self:unlight(i)
    end
    self:runCallback(i)
end

-- Run row `i`'s stock callback, as the layered menu does.
function RowsPage:runCallback(i)
    local item = self.rows[i].item
    self:light(i)
    local before = windowsNow()
    if item.tap_input or item.tap_input_func then
        self.page:onInput(item.tap_input or item.tap_input_func())
        return self:afterCallback(i, before)
    end
    local callback = item.callback_func and item.callback_func() or item.callback
    if callback then
        local ok, err = pcall(callback, self.touchmenu)
        if not ok then logger.err("Settings page: a row's callback failed:", err) end
    end
    self:afterCallback(i, before)
end

-- Open the page a deeper row leads to.
function RowsPage:openDeeper(i)
    local row = self.rows[i]
    self:light(i)
    local node = row.node
    local settings = self.settings
    local deeper = RowsPage.new{
        settings = settings,
        title = row.label,
        back_text = self.title,
        nodes = function() return settings.model:pageRows(node) end,
        on_back = function()
            self:unlight(i)
            self:refreshRows()
        end,
    }
    self.child = deeper
    deeper:show()
    -- What is under it is not repainted, so the lit row is put back now, unseen.
    self.lit = nil
end

-- The proxies a select's menu is given: each runs its choice and closes the menu.
local function choiceItems(choices, menu_ref)
    local items = {}
    for k, choice in ipairs(choices) do
        items[k] = setmetatable({
            callback = function(touchmenu_instance)
                local callback = choice.callback_func and choice.callback_func() or choice.callback
                if callback then callback(touchmenu_instance) end
                if menu_ref.menu then menu_ref.menu:closeAll() end
            end,
            separator = false,
        }, { __index = choice })
    end
    return items
end

--[[--
A select: draw its value and chevron as an open control at the tap, then hang the house's
menu of its choices from it. Choosing closes the menu; the row shows the new value.
]]
function RowsPage:openSelect(i)
    local row = self.rows[i]
    local rect = self.list:rowRect(i)
    if not rect or self.select_menu then return end
    self.open_select = i
    local control = SettingsRow.selectRect(row, rect)
    UIManager:setDirty(self.page, "fast", control)
    UIManager:forceRePaint()
    local LayeredMenu = require("ui/widget/layeredmenu")
    local s = D.select_menu
    local edge = px(s.edge)
    local top = self.page.bar_bottom + px(s.anchor_gap)
    local menu_ref = {}
    local menu = LayeredMenu:new{
        title = row.label,
        untitled = true,
        below_if_room = true,
        item_table = choiceItems(row.choices, menu_ref),
        design_w = s.design_w,
        anchor = control,
        anchor_gap = s.anchor_gap,
        bounds = Geom:new{ x = edge, y = top, w = px(SettingsRow.D.right) - edge, h = Screen:getHeight() - edge - top },
        close_callback = function()
            self.select_menu = nil
            self.open_select = nil
            if not self.closed then
                self.page:refresh(control)
                self:refreshRows()
            end
        end,
    }
    menu_ref.menu = menu
    self.select_menu = menu
    UIManager:show(menu)
end

-- What the page opens in place of stock's window, by address: `fn(rows_page, i, rect)`,
-- returning true when it opened it.
SettingsPage.HOUSE_OPENS = {
    -- The light box the sun opens, hung from the row.
    frontlight = function(page, i, rect)
        local ui = page.settings.ui
        local edge = px(D.select_menu.edge)
        local top = page.page.bar_bottom + edge
        page.light_popover = require("ui/lightpopover").show(ui, rect,
            Geom:new{ x = edge, y = top, w = Screen:getWidth() - 2 * edge, h = Screen:getHeight() - edge - top },
            function()
                page.light_popover = nil
                page:unlight(i)
                page:refreshRows()
            end, D.light_gap)
        return true
    end,
}

-- The sections ----------------------------------------------------------------------------

-- Paint a section's row: its name and hint, the counts, the chevron, the rule under it.
local function paintSection(bb, entry, rect, lit, cut)
    local s = D.section
    local x, right = px(s.x), px(s.right)
    if lit then DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(SettingsRow.D.fill_right) - rect.x, rect.h) end
    local chevron = LibraryPieces.text("›", face(font.regular, s.chevron.size), colour.ink)
    local box = px(s.chevron.box)
    local mid = rect.y + math.floor(rect.h / 2)
    local cy = mid - math.floor(chevron:getSize().h / 2)
    chevron:paintTo(bb, right - box + math.floor((box - chevron:getWidth()) / 2), cy)
    chevron:free()
    -- The counts, right-aligned.
    local count_right = px(s.count_right)
    local settings_text = T(N_("1 setting", "%1 settings", entry.count.settings), entry.count.settings)
    local changed = entry.count.changed or 0
    local count_face = face(font.regular, s.count_size)
    local first = LibraryPieces.text(settings_text, count_face, colour.ink)
    local widest = first:getWidth()
    if changed > 0 then
        LibraryPieces.paintAtBaseline(bb, first, count_right - first:getWidth(), rect.y + px(s.count_baseline))
        local second = LibraryPieces.text(T(N_("1 changed", "%1 changed", changed), changed),
            face(font.italic, s.count_size), colour.value)
        LibraryPieces.paintAtBaseline(bb, second, count_right - second:getWidth(), rect.y + px(s.changed_baseline))
        widest = math.max(widest, second:getWidth())
        second:free()
    else
        LibraryPieces.paintAtBaseline(bb, first, count_right - first:getWidth(), rect.y + px(s.alone_baseline))
    end
    first:free()
    local text_right = count_right - widest - px(s.count_gap)
    local name = LibraryPieces.text(entry.section.title, face(font.bold, s.name_size), colour.ink,
        math.max(px(s.name_size), text_right - x))
    LibraryPieces.paintAtBaseline(bb, name, x, rect.y + px(s.name_baseline))
    name:free()
    local hint = LibraryPieces.text(entry.section.hint, face(font.regular, s.hint_size), colour.value,
        math.max(px(s.hint_size), text_right - x))
    LibraryPieces.paintAtBaseline(bb, hint, x, rect.y + px(s.hint_baseline))
    hint:free()
    if not cut then
        DesignTokens.paintLightRule(bb, x, rect.y + rect.h - line(1), right - x, line(1))
    end
end

--- The sections' rows: `{ section, count }` each, counted now.
function SettingsPage:sectionEntries()
    local entries = {}
    for i, section in ipairs(self.model:allSections()) do
        entries[i] = { section = section, count = self.model:countSection(section) }
    end
    return entries
end

-- Count section `i` again (a setting in it may have changed), and repaint its row if
-- its counts changed. A setting is in one section only, so the others stand.
function SettingsPage:recount(i)
    if self.closed then return end
    local old = self.entries[i]
    if not old then return end
    local entry = { section = old.section, count = self.model:countSection(old.section) }
    self.entries[i] = entry
    if old.count.settings ~= entry.count.settings or old.count.changed ~= entry.count.changed then
        local rect = self.list:rowRect(i)
        if rect then self.page:refresh(rect) end
    end
    self.list:setRows(self.entries)
end

-- Light the section's row at the tap, then open its page.
function SettingsPage:openSection(i)
    local entry = self.entries[i]
    if not entry then return end
    local rect = self.list:rowRect(i)
    if rect then
        self.lit = i
        UIManager:setDirty(self.page, "fast", rect)
        UIManager:forceRePaint()
        self.lit = nil
    end
    local section = entry.section
    local rows_page = RowsPage.new{
        settings = self,
        title = section.title,
        back_text = _("Settings"),
        nodes = function() return section.rows end,
        on_back = function() self:recount(i) end,
    }
    self.section_page = rows_page
    rows_page:show()
end

--[[--
Build the page and show it. `o`: `ui` (the file browser), `house` (the new interface's
own rows, `lists`), `back_text` and `back_home` (where its way back goes: Home by
default), `on_close`. Throws if it cannot be built: the caller goes through
`UnifiedInterface.try`. Returns the page's state.
]]
function SettingsPage.show(o)
    if SettingsPage.fail_for_test then error("made to fail by a test") end
    local self = setmetatable({ ui = o.ui, house = o.house, on_close = o.on_close }, { __index = SettingsPage })
    self.model = SettingsModel.new(o.ui.menu, o.house)
    self.entries = self:sectionEntries()
    self.list = ScrollList.new(self.entries, function(i) self:openSection(i) end, {
        row_h = px(D.section.h),
        top_pad = 0,
        paint_row = function(bb, entry, rect, i, cut) paintSection(bb, entry, rect, self.lit == i, cut) end,
        cut_row = 1,
        foot_row = ScrollList.footRowChosen(),
    })
    local back_home = o.back_home
    if back_home == nil then back_home = not o.back_text end
    self.page = PageScreen:new{
        title = _("Settings"),
        back_text = o.back_text or "",
        back_home = back_home,
        body = self.list,
        on_back = function() if self.on_close then self.on_close() end end,
    }
    self.page.onCloseWidget = function(this)
        PageScreen.onCloseWidget(this)
        self.closed = true
    end
    UIManager:show(self.page)
    return self
end

--[[--
Whether Home's dots should offer the page: throws where `show` is made to fail. It
builds nothing, so the dots open as fast as before; a page that fails at the tap falls
back there (@{apps.filemanager.filemanagerlibraryhome}).
]]
function SettingsPage.check()
    if SettingsPage.fail_for_test then error("made to fail by a test") end
    return true
end

--[[--
A place: one page of a stock menu tab's rows, in stock's order, at full width, with no
sections, hints or counts (the Tools page). Its rows run as a section's do, and a row
that goes deeper opens a page named for it with the place's title small above; pages
nest as far as stock's menus do. `o`: `ui`, `title`, `items` (a function returning the
tab's item table, read again on every refresh, so a row a plug-in adds shows),
`back_text` and `back_home` (Home by default), `on_close`, and optionally `lines` (by a
stock item's id, the line under its name): the first page's rows are then big rows,
eight to a screen (`RowsPage.paintBig`); the pages under it keep the usual rows. Throws
if it cannot be built.
Returns the page's state; its page of rows is `rows_page`.
]]
function SettingsPage.showPlace(o)
    if SettingsPage.fail_place_for_test then error("made to fail by a test") end
    local self = setmetatable({ ui = o.ui, on_close = o.on_close, model = SettingsModel.unsorted() },
        { __index = SettingsPage })
    local back_home = o.back_home
    if back_home == nil then back_home = not o.back_text end
    self.rows_page = RowsPage.new{
        settings = self,
        title = o.title,
        back_text = o.back_text or "",
        back_home = back_home,
        big = o.lines and { lines = o.lines } or nil,
        nodes = function()
            local nodes = {}
            for _, item in ipairs(o.items()) do
                if type(item) == "table" then table.insert(nodes, { item = item }) end
            end
            return nodes
        end,
        on_back = function() if self.on_close then self.on_close() end end,
    }
    self.page = self.rows_page.page
    self.rows_page.page.onCloseWidget = function(this)
        PageScreen.onCloseWidget(this)
        self.rows_page.closed = true
        self.closed = true
    end
    self.rows_page:show()
    return self
end

--- Whether Home's dots should offer a place: throws where `showPlace` is made to fail.
function SettingsPage.checkPlace()
    if SettingsPage.fail_place_for_test then error("made to fail by a test") end
    return true
end

SettingsPage.RowsPage = RowsPage

return SettingsPage
