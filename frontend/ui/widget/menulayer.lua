--[[--
One layer of a layered menu: a box with a title and rows.

A layer never navigates in place: going deeper opens another layer over it
(see @{ui.widget.layeredmenu}). It holds still while it is open, except that a
row redraws itself when its state changes.

A layer also stands in for the old TouchMenu instance that menu item callbacks
are given (`touchmenu_instance`): it has `item_table`, `page`, `item_table_stack`,
`updateItems()`, `closeMenu()`, `onClose()` and `backToUpperMenu()`.

@module ui.widget.menulayer
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local MenuLayerRow = require("ui/widget/menulayerrow")
local TextWidget = require("ui/widget/textwidget")
local T = require("ffi/util").template
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The layer, as drawn (design units).
local D = {
    corner = 6, border = 1,
    title_h = 26, title_size = 12, title_baseline = baselineOf(5.5, 12),
    rows_top = 28, bottom_pad = 6,
    hairline = 0.5, inset = 12,
    caret_w = 18, caret_h = 9, caret_base_cover = 16,
    pager_size = 12, pager_baseline = baselineOf(12.5, 12),
    track_right = 8, track_w = 0.5, track_block_w = 4, track_pad = 6,
}

-- Open choice ("Section headings, and where a choose-one group ends"): an old
-- item's `separator` becomes a heavier rule under it, this many design px thick.
local SEPARATOR_RULE = 1

local MenuLayer = {}
MenuLayer.__index = MenuLayer

--[[--
A layer.

@param o table: `menu` (the LayeredMenu), `item_table`, `title`, `width` (screen px),
  `item_table_stack` (the item tables of the layers under it), `opener` (the row
  index in the parent layer that opened it, if any).
]]
function MenuLayer.new(o)
    local layer = setmetatable(o, MenuLayer)
    layer.page = layer.page or 1
    layer.w = o.width
    return layer
end

--- Height in screen px for `n` rows, without paging.
function MenuLayer.heightFor(n)
    return px(D.rows_top) + n * px(MenuLayerRow.HEIGHT) + px(D.bottom_pad)
end

--- Whether some row is taller than the usual (a slider): then the layer never pages.
function MenuLayer:hasTallRows()
    for _, item in ipairs(self.item_table) do
        if MenuLayerRow.heightOf(item) ~= MenuLayerRow.HEIGHT then return true end
    end
    return false
end

function MenuLayer:naturalHeight()
    if not self:hasTallRows() then return MenuLayer.heightFor(#self.item_table) end
    local h = px(D.rows_top) + px(D.bottom_pad)
    for _, item in ipairs(self.item_table) do h = h + px(MenuLayerRow.heightOf(item)) end
    return h
end

--[[--
Fix the layer's size, at most `max_h` tall. A menu longer than that is shown a
page at a time (an open choice: "Moving through a long list"). The first and last
row places then hold the "earlier" and "later" rows, on every page, so rows keep
their places from page to page.
]]
function MenuLayer:fitTo(max_h)
    local n = #self.item_table
    local row_h = px(MenuLayerRow.HEIGHT)
    local fits = math.floor((max_h - px(D.rows_top) - px(D.bottom_pad)) / row_h)
    self.offsets = nil
    if self:hasTallRows() then
        -- Rows of more than one height (a slider): laid out one under another, never
        -- paged (such menus are short).
        self.offsets, self.heights = {}, {}
        local top = 0
        for i, item in ipairs(self.item_table) do
            self.offsets[i], self.heights[i] = top, px(MenuLayerRow.heightOf(item))
            top = top + self.heights[i]
        end
        self.paged, self.slots, self.per_page = false, n, n
        self.shown_count, self.page_count, self.page = n, 1, 1
        self.h = px(D.rows_top) + top + px(D.bottom_pad)
        self:buildRows()
        return
    end
    if n <= fits then
        self.paged = false
        self.slots = n
        self.per_page = n
    else
        self.paged = true
        self.slots = math.max(3, fits)
        self.per_page = self.slots - 2
    end
    self.shown_count = n
    self.page_count = math.max(1, math.ceil(n / math.max(1, self.per_page)))
    self.page = math.max(1, math.min(self.page, self.page_count))
    self.h = MenuLayer.heightFor(self.slots)
    self:buildRows()
end

function MenuLayer:firstIndex()
    return (self.page - 1) * self.per_page + 1
end

-- Rows for the items on the current page.
function MenuLayer:buildRows()
    self:freeRows()
    self.rows = {}
    local first = self:firstIndex()
    for i = first, math.min(#self.item_table, first + self.per_page - 1) do
        local item = self.item_table[i]
        item.idx = i -- as TouchMenu does: some callbacks use it
        self.rows[i] = MenuLayerRow.new(item, self.w, self)
    end
    self.title_widget = self.title_widget or TextWidget:new{
        text = (self.title or ""):upper(), face = face(font.bold, D.title_size), fgcolor = colour.ink,
        max_width = self.w - 2 * px(D.inset), padding = 0,
    }
end

--- The slot (1 = first row place) where item `i` is drawn, if on this page.
function MenuLayer:slotOf(i)
    local first = self:firstIndex()
    if i < first or i > first + self.per_page - 1 or i > #self.item_table then return nil end
    return (i - first + 1) + (self.paged and 1 or 0)
end

function MenuLayer:slotRect(slot)
    if self.offsets then
        return Geom:new{ x = self.x, y = self.y + px(D.rows_top) + self.offsets[slot], w = self.w, h = self.heights[slot] }
    end
    return Geom:new{
        x = self.x, y = self.y + px(D.rows_top) + (slot - 1) * px(MenuLayerRow.HEIGHT),
        w = self.w, h = px(MenuLayerRow.HEIGHT),
    }
end

function MenuLayer:rowRect(i)
    local slot = self:slotOf(i)
    return slot and self:slotRect(slot)
end

-- A row with the rules at its top and bottom edges: what changes when it turns grey
-- (the rules beside a grey row are left out).
function MenuLayer:rowRegion(i)
    local rect = self:rowRect(i)
    if not rect then return nil end
    rect.h = rect.h + line(SEPARATOR_RULE)
    return rect
end

function MenuLayer:box()
    return Geom:new{ x = self.x, y = self.y, w = self.w, h = self.h }
end

-- The box, its shadow and its caret: all the layer draws on.
function MenuLayer:outerRegion()
    local s = px(DesignTokens.layer_shadow.far)
    local region = Geom:new{ x = self.x, y = self.y, w = self.w + s, h = self.h + s }
    if self.caret then
        region = region:combine(self:caretRect())
    end
    return region
end

function MenuLayer:caretRect()
    local cw, ch = px(D.caret_w), px(D.caret_h)
    local y = self.caret.direction == "up" and self.y - ch or self.y + self.h
    return Geom:new{ x = self.caret.x - math.floor(cw / 2), y = y, w = cw, h = ch }
end

function MenuLayer:contains(pos)
    return self:box():contains(pos) or (self.caret ~= nil and self:caretRect():contains(pos))
end

--- What is at `pos`: "title", "earlier", "later", or "row" with the item index.
function MenuLayer:hit(pos)
    local rows_top = self.y + px(D.rows_top)
    if pos.y < rows_top then return "title" end
    if self.offsets then
        for i = #self.offsets, 1, -1 do
            if pos.y >= rows_top + self.offsets[i] then
                if pos.y >= rows_top + self.offsets[i] + self.heights[i] then return "padding" end
                return "row", i
            end
        end
    end
    local slot = math.floor((pos.y - rows_top) / px(MenuLayerRow.HEIGHT)) + 1
    if slot < 1 or slot > self.slots then return "padding" end
    if self.paged then
        if slot == 1 then return "earlier" end
        if slot == self.slots then return "later" end
        slot = slot - 1
    end
    local i = self:firstIndex() + slot - 1
    if i > #self.item_table then return "padding" end
    return "row", i
end

function MenuLayer:isActive(i)
    if self.opened_row == i then return true end
    local dialog = self.dialogs and self.dialogs[i]
    return dialog ~= nil and require("ui/uimanager"):isWidgetShown(dialog)
end

-- Darken, a row at a time, the part of a rounded rect that is not inside another.
local function roundedSpan(rx, ry, rw, rh, r, y)
    if y < ry or y >= ry + rh then return nil end
    local inset = 0
    local dy
    if y < ry + r then dy = ry + r - y - 0.5
    elseif y >= ry + rh - r then dy = y - (ry + rh - r) + 0.5 end
    if dy then inset = math.floor(r - math.sqrt(math.max(0, r * r - dy * dy)) + 0.5) end
    return rx + inset, rx + rw - inset
end

local function paintShadow(bb, x, y, w, h, r, offset, strength)
    local sx, sy = x + offset, y + offset
    for row = sy, sy + h - 1 do
        local l, rgt = roundedSpan(sx, sy, w, h, r, row)
        if l then
            local bl, br = roundedSpan(x, y, w, h, r, row)
            if not bl then
                bb:darkenRect(l, row, rgt - l, 1, strength)
            else
                if l < bl then bb:darkenRect(l, row, bl - l, 1, strength) end
                if rgt > br then bb:darkenRect(math.max(br, l), row, rgt - math.max(br, l), 1, strength) end
            end
        end
    end
end

--- Paint the layers' shadow under a rounded box (also used by the modal).
function MenuLayer.paintBoxShadow(bb, x, y, w, h, r)
    local shadow = DesignTokens.layer_shadow
    for pass = 0, shadow.passes - 1 do
        local offset = px(shadow.near + (shadow.far - shadow.near) * pass / (shadow.passes - 1))
        paintShadow(bb, x, y, w, h, r, offset, shadow.step)
    end
end

function MenuLayer:paintTo(bb)
    local x, y, w, h = self.x, self.y, self.w, self.h
    local r, bw = px(D.corner), line(D.border)
    MenuLayer.paintBoxShadow(bb, x, y, w, h, r)
    bb:paintRoundedRect(x, y, w, h, colour.paper, r)
    bb:paintBorder(x, y, w, h, bw, colour.ink, r)
    if self.caret then self:paintCaret(bb, bw) end

    -- Title bar.
    local title = self.title_widget
    title:paintTo(bb, x + math.floor((w - title:getWidth()) / 2), y + px(D.title_baseline) - title:getBaseline())
    bb:paintRect(x + bw, y + px(D.title_h), w - 2 * bw, line(1), colour.ink)

    -- Rows: fill for an active row, then the rules between rows, then the rows.
    local first = self:firstIndex()
    local last = math.min(#self.item_table, first + self.per_page - 1)
    for i = first, last do
        if self:isActive(i) then
            local rect = self:rowRect(i)
            bb:paintRect(x + bw, rect.y, w - 2 * bw, rect.h, colour.active)
        end
    end
    local inset = px(D.inset)
    for i = first + 1, last do
        if not self:isActive(i) and not self:isActive(i - 1) then
            local rect = self:rowRect(i)
            local thick = self.item_table[i - 1].separator and line(SEPARATOR_RULE) or line(D.hairline)
            bb:paintRect(x + inset, rect.y, w - 2 * inset, thick, colour.ink)
        end
    end
    for i = first, last do
        local rect = self:rowRect(i)
        self.rows[i]:paintTo(bb, x, rect.y)
    end
    if self.paged then self:paintPager(bb) end
end

function MenuLayer:paintCaret(bb, bw)
    local rect = self:caretRect()
    local up = self.caret.direction == "up"
    if not self.caret_icon then
        self.caret_icon = IconWidget:new{
            file = "resources/icons/layeredmenu/caret-" .. (up and "up" or "down") .. ".svg",
            width = rect.w, height = rect.h, alpha = true,
        }
    end
    self.caret_icon:paintTo(bb, rect.x, rect.y)
    -- Open the box's border under the caret's base.
    local cover = px(D.caret_base_cover)
    local edge_y = up and self.y or self.y + self.h - bw
    bb:paintRect(self.caret.x - math.floor(cover / 2), edge_y, cover, bw, colour.paper)
end

-- The "earlier" and "later" rows of a paged layer, and the track at the right.
function MenuLayer:paintPager(bb)
    local before = self:firstIndex() - 1
    local after = #self.item_table - (self:firstIndex() + self.per_page - 1)
    local inset = px(D.inset)
    local function pagerRow(slot, str)
        local rect = self:slotRect(slot)
        if str then
            local widget = TextWidget:new{ text = str, face = face(font.italic, D.pager_size), fgcolor = colour.value, padding = 0 }
            widget:paintTo(bb, self.x + math.floor((self.w - widget:getWidth()) / 2),
                rect.y + px(D.pager_baseline) - widget:getBaseline())
            widget:free()
        end
    end
    pagerRow(1, before > 0 and T(_("↑ %1 earlier"), before) or nil)
    pagerRow(self.slots, after > 0 and T(_("↓ %1 later"), math.max(0, after)) or nil)
    local first_rect, last_rect = self:slotRect(1), self:slotRect(self.slots)
    bb:paintRect(self.x + inset, first_rect.y + first_rect.h, self.w - 2 * inset, line(D.hairline), colour.ink)
    bb:paintRect(self.x + inset, last_rect.y, self.w - 2 * inset, line(D.hairline), colour.ink)
    -- Track: a hairline, with a block for the part in view.
    local track_x = self.x + self.w - px(D.track_right)
    local top, bottom = self.y + px(D.title_h) + px(D.track_pad), self.y + self.h - px(D.track_pad)
    bb:paintRect(track_x, top, line(D.track_w), bottom - top, colour.ink)
    local n = #self.item_table
    local block_top = top + math.floor((bottom - top) * before / n)
    local block_h = math.max(px(D.track_block_w), math.floor((bottom - top) * math.min(self.per_page, n - before) / n))
    local block_w = px(D.track_block_w)
    bb:paintRect(track_x - math.floor(block_w / 2), block_top, block_w, block_h, colour.ink)
end

--- Re-read every row's state. Returns the rects of rows that changed, or
-- `"relayout"` when the number of items changed.
function MenuLayer:refreshRows()
    if #self.item_table ~= self.shown_count then
        return "relayout"
    end
    local changed = {}
    for i, row in pairs(self.rows) do
        local before = row:signature()
        row.item = self.item_table[i]
        row:evaluate()
        if row:signature() ~= before then
            table.insert(changed, self:rowRect(i))
        end
    end
    return changed
end

function MenuLayer:freeRows()
    if self.rows then
        for _, row in pairs(self.rows) do row:free() end
    end
    self.rows = nil
end

function MenuLayer:free()
    self:freeRows()
    if self.title_widget then self.title_widget:free() end
    self.title_widget = nil
    if self.caret_icon then self.caret_icon:free() end
    self.caret_icon = nil
end

-- What callbacks written for TouchMenu call on their `touchmenu_instance`.
function MenuLayer:updateItems()
    self.menu:refreshAll()
end

function MenuLayer:closeMenu()
    self.menu:closeAll()
end

function MenuLayer:onClose()
    self.menu:closeAll()
end

function MenuLayer:backToUpperMenu()
    self.menu:closeLayersFrom(self)
end

return MenuLayer
