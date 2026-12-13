--[[--
Modal contents made of rows: values to read, items to arrange, and a long list to pick
from. Rows are the menus' row kinds (@{ui.widget.menulayerrow}), so type and marks match
the menus.

* `ModalList.values{ title, rows = { { key, value, separator = bool }, ... } }`: read
  values, one "Done".
* `ModalList.arrange{ title, items = { { text = }, ... }, on_move = function(items) end }`:
  up and down on each row; each move applies at once (`on_move`), one "Done".
* `ModalList.pick{ title, items = { { id, text }, ... }, current = id, search_hint,
  on_set = function(id) end }`: a search field, the current choice first with the
  active grey fill, then "choose one" rows and a row saying how many more. "Cancel"
  and "Set".

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.modallist
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")
local MenuLayerRow = require("ui/widget/menulayerrow")
local ModalBox = require("ui/widget/modalbox")
local T = require("ffi/util").template
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

local D = {
    inset = 22,                     -- rows' text and rules sit this far inside the box
    row_h = 40,
    top_pad = 7, bottom_pad = 23,   -- around the rows, as drawn for values
    arrange = { row_h = 56, top_pad = 8, label_size = 15, arrow_size = 20,
                up_x = 376, down_x = 424, arrow_w = 20, cell_w = 48 },
    pick = { field_top = 12, field_h = 38, field_corner = 6, field_pad = 14, rows_top = 60,
             hint_size = 15, more_size = 13 },
}

-- Paint a hairline between rows, inside the box's inset.
local function hairline(bb, x, y, w, thick)
    bb:paintRect(x + px(D.inset), y, w - 2 * px(D.inset), thick or line(0.5), colour.ink)
end

-- A menu row, drawn at the modal's inset (the menu's row is inset 14; the modal's 22).
local function paintRow(bb, row, x, y)
    row:paintTo(bb, x + px(D.inset) - px(14), y)
end

local function newRow(item, w)
    return MenuLayerRow.new(item, w - 2 * (px(D.inset) - px(14)))
end

local function wrap(fields, into)
    if into then
        for k, v in pairs(fields) do into[k] = v end
        local box = setmetatable(into, ModalBox)
        box:init()
        return box
    end
    return ModalBox:new(fields)
end

local ModalList = { D = D }

-- Read values --------------------------------------------------------------------

local Values = {}
Values.__index = Values

function Values:height(w)
    self:build(w)
    return px(D.top_pad) + #self.rows * px(D.row_h) + px(D.bottom_pad)
end

function Values:build(w)
    if self.built_w == w then return end
    self:free()
    self.built_w = w
    self.row_widgets = {}
    for i, r in ipairs(self.rows) do
        local value = r[2] ~= nil and tostring(r[2]):gsub("\n", " ") or nil
        self.row_widgets[i] = newRow({ text = tostring(r[1] or ""):gsub("\n", " "), value = value, row_kind = "info" }, w)
    end
end

function Values:paintTo(bb, x, y, w)
    local top = y + px(D.top_pad)
    for i, row in ipairs(self.row_widgets) do
        local row_y = top + (i - 1) * px(D.row_h)
        if i > 1 then hairline(bb, x, row_y, w, self.rows[i - 1].separator and line(1) or nil) end
        paintRow(bb, row, x, row_y)
    end
end

function Values:free()
    for _, row in ipairs(self.row_widgets or {}) do row:free() end
    self.row_widgets = nil
    self.built_w = nil
end

--- How many rows a modal of values can hold before the full screen is better.
ModalList.MAX_ROWS = 10

function ModalList.values(o, into)
    local content = setmetatable({ rows = o.rows }, Values)
    return wrap({ title = o.title, subtitle = o.subtitle, closing = "done", content = content,
        on_done = o.on_done, on_closed = o.on_closed }, into)
end

-- Arrange items ------------------------------------------------------------------

local Arrange = {}
Arrange.__index = Arrange

function Arrange:height()
    local a = D.arrange
    return px(a.top_pad) + #self.items * px(a.row_h) + px(D.bottom_pad)
end

function Arrange:rowRect(i, area)
    local a = D.arrange
    return Geom:new{ x = area.x + line(1), y = area.y + px(a.top_pad) + (i - 1) * px(a.row_h),
        w = area.w - 2 * line(1), h = px(a.row_h) }
end

function Arrange:paintTo(bb, x, y, w)
    local a = D.arrange
    local area = Geom:new{ x = x, y = y, w = w, h = self:height() }
    for i, item in ipairs(self.items) do
        local rect = self:rowRect(i, area)
        if self.moved == i then DesignTokens.paintActiveFill(bb, rect.x, rect.y, rect.w, rect.h) end
        if i > 1 and self.moved ~= i and self.moved ~= i - 1 then hairline(bb, x, rect.y, w) end
        local label = LibraryPieces.text(item.text or "", face(font.regular, a.label_size), colour.ink,
            px(a.up_x) - px(D.inset) - px(16))
        local baseline = rect.y + math.floor(rect.h / 2) + math.floor(label:getBaseline() / 2) - px(2)
        LibraryPieces.paintAtBaseline(bb, label, x + px(D.inset), baseline)
        label:free()
        for _, arrow in ipairs({ { "↑", a.up_x, i > 1 }, { "↓", a.down_x, i < #self.items } }) do
            local glyph = LibraryPieces.text(arrow[1], face(font.regular, a.arrow_size), arrow[3] and colour.ink or colour.disabled)
            LibraryPieces.paintAtBaseline(bb, glyph, x + px(arrow[2]) + math.floor((px(a.arrow_w) - glyph:getWidth()) / 2), baseline)
            glyph:free()
        end
    end
end

function Arrange:onTap(pos, area)
    local a = D.arrange
    for i in ipairs(self.items) do
        local rect = self:rowRect(i, area)
        if pos.y >= rect.y and pos.y < rect.y + rect.h then
            local function inCell(cx) return math.abs(pos.x - (area.x + px(cx) + px(a.arrow_w) / 2)) <= px(a.cell_w) / 2 end
            local to
            if inCell(a.up_x) and i > 1 then to = i - 1
            elseif inCell(a.down_x) and i < #self.items then to = i + 1 end
            if to then self:move(i, to, area) end
            return
        end
    end
end

--- Move item `from` to `to` (next to it), apply at once, and repaint the rows that changed.
function Arrange:move(from, to, area)
    local before = self.moved
    table.insert(self.items, to, table.remove(self.items, from))
    self.moved = to
    if self.on_move then self.on_move(self.items) end
    local first, last = math.min(from, to), math.max(from, to)
    if before then first, last = math.min(first, before), math.max(last, before) end
    local top, bottom = self:rowRect(first, area), self:rowRect(last, area)
    self.box:refresh(Geom:new{ x = area.x, y = top.y - line(1), w = area.w, h = bottom.y + bottom.h - top.y + 2 * line(1) })
end

function ModalList.arrange(o, into)
    local content = setmetatable({ items = o.items, on_move = o.on_move }, Arrange)
    local box = wrap({ title = o.title, subtitle = o.subtitle, closing = "done", content = content,
        on_done = o.on_done, on_closed = o.on_closed }, into)
    content.box = box
    return box
end

-- Pick from a long list ------------------------------------------------------------

local Pick = {}
Pick.__index = Pick

function Pick:height(w, max_h)
    self.w = w
    local p = D.pick
    -- As many rows as fit: the current choice, a page of others, and the "more" row.
    local rows = math.floor((max_h - px(p.rows_top) - px(D.bottom_pad)) / px(D.row_h))
    self.slots = math.max(3, rows)
    self.per_page = self.slots - 2
    return px(p.rows_top) + self.slots * px(D.row_h) + px(D.bottom_pad)
end

function Pick:filtered()
    if self.query and self.query ~= "" then
        local q = self.query:lower()
        local found = {}
        for _, item in ipairs(self.items) do
            if item.id ~= self.current and item.text:lower():find(q, 1, true) then table.insert(found, item) end
        end
        return found
    end
    if not self.others then
        self.others = {}
        for _, item in ipairs(self.items) do
            if item.id ~= self.current then table.insert(self.others, item) end
        end
    end
    return self.others
end

function Pick:fieldRect(area)
    local p = D.pick
    return Geom:new{ x = area.x + px(D.inset), y = area.y + px(p.field_top), w = area.w - 2 * px(D.inset), h = px(p.field_h) }
end

function Pick:slotRect(slot, area)
    return Geom:new{ x = area.x + line(1), y = area.y + px(D.pick.rows_top) + (slot - 1) * px(D.row_h),
        w = area.w - 2 * line(1), h = px(D.row_h) }
end

function Pick:itemById(id)
    for _, item in ipairs(self.items) do if item.id == id then return item end end
end

function Pick:paintTo(bb, x, y, w)
    local p = D.pick
    local area = Geom:new{ x = x, y = y, w = w, h = 0 }
    -- The search field.
    local field = self:fieldRect(area)
    bb:paintBorder(field.x, field.y, field.w, field.h, line(1), colour.mark, px(p.field_corner))
    if self.input then
        local size = self.input:getSize()
        self.input:paintTo(bb, field.x + px(p.field_pad), field.y + math.floor((field.h - size.h) / 2))
    end
    -- The current choice, first, with the active fill; then a page of the others.
    local rows = {}
    local current = self:itemById(self.current)
    if current then table.insert(rows, current) end
    local list = self:filtered()
    local first = (self.page - 1) * self.per_page + 1
    for i = first, math.min(#list, first + self.per_page - 1) do table.insert(rows, list[i]) end
    self:freeRows()
    self.row_widgets = {}
    for slot, item in ipairs(rows) do
        local rect = self:slotRect(slot, area)
        if slot == 1 and current then DesignTokens.paintActiveFill(bb, rect.x, rect.y, rect.w, rect.h) end
        if slot > 2 or (slot == 2 and not current) then hairline(bb, x, rect.y, w) end
        local row = newRow({ text = item.text, radio = true, checked = (item.id == self.chosen), callback = function() end }, w)
        self.row_widgets[slot] = row
        paintRow(bb, row, x, rect.y)
    end
    self.slot_items = rows
    -- How many more.
    local after = #list - (first + self.per_page - 1)
    local more_rect = self:slotRect(self.slots, area)
    local more_text
    if after > 0 then
        more_text = T(_("↓ %1 more"), after)
    elseif self.page > 1 then
        more_text = _("↑ Back to the first")
    elseif #list == 0 and self.query and self.query ~= "" then
        more_text = _("Nothing matches")
    end
    if more_text then
        local more = LibraryPieces.text(more_text, face(font.italic, p.more_size), colour.value)
        LibraryPieces.paintAtBaseline(bb, more, x + px(D.inset), more_rect.y + px(baselineOf(8, p.more_size)))
        more:free()
    end
end

function Pick:onTap(pos, area)
    if self:fieldRect(area):contains(pos) then
        if self.on_field_tap then self.on_field_tap() end
        return
    end
    local more_rect = self:slotRect(self.slots, area)
    if more_rect:contains(pos) then
        local list = self:filtered()
        local after = #list - (self.page * self.per_page)
        if after > 0 then self.page = self.page + 1 elseif self.page > 1 then self.page = 1 else return end
        self:refreshRows(area)
        return
    end
    for slot, item in ipairs(self.slot_items or {}) do
        if self:slotRect(slot, area):contains(pos) then
            if self.chosen ~= item.id then
                self.chosen = item.id
                self:refreshRows(area)
            end
            return
        end
    end
end

function Pick:refreshRows(area)
    local top = self:slotRect(1, area)
    local bottom = self:slotRect(self.slots, area)
    self.box:refresh(Geom:new{ x = area.x, y = top.y, w = area.w, h = bottom.y + bottom.h - top.y })
end

function Pick:setQuery(query)
    if query == self.query then return end
    self.query = query
    self.page = 1
    self:refreshRows(self.box:contentArea())
end

function Pick:freeRows()
    for _, row in pairs(self.row_widgets or {}) do row:free() end
    self.row_widgets = nil
end

function Pick:free()
    self:freeRows()
    if self.input then self.input:onCloseWidget() end
    self.input = nil
end

--[[--
The long pick. The search field brings up the keyboard; the modal then moves to the
top of the screen and holds fewer rows, so both fit.
]]
function ModalList.pick(o, into)
    local content = setmetatable({ items = o.items, current = o.current, chosen = o.current, page = 1 }, Pick)
    local box = wrap({ title = o.title, subtitle = o.subtitle, closing = "commit", action_text = o.action_text or _("Set"),
        content = content,
        on_action = function() if o.on_set and content.chosen ~= nil then o.on_set(content.chosen) end end,
        on_cancel = o.on_cancel, on_closed = o.on_closed }, into)
    content.box = box
    local InputText = require("ui/widget/inputtext")
    local field = content:fieldRect(box:contentArea())
    content.input = InputText:new{
        text = "", hint = o.search_hint or _("Search"),
        face = face(font.regular, D.pick.hint_size),
        width = field.w - 2 * px(D.pick.field_pad),
        bordersize = 0, padding = 0, margin = 0,
        parent = box, focused = false, scroll = false,
        edit_callback = function()
            if content.input then content:setQuery(content.input:getText()) end
        end,
        enter_callback = function() if content.input then content.input:onCloseKeyboard() end end,
    }
    content.on_field_tap = function()
        if box.placement ~= "top" then
            -- Make room for the keyboard: the modal goes to the top, with fewer rows.
            local keyboard = content.input.keyboard
            box.room_below = keyboard and keyboard.dimen and keyboard.dimen.h or math.floor(box.dimen.h / 2)
            box.placement = "top"
            box:relayout()
        end
        content.input:focus()
        content.input:onShowKeyboard()
    end
    return box
end

return ModalList
