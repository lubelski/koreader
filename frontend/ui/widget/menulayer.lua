--[[--
One layer of a layered menu: a box with a title and rows.

The first layer of a bar's dots menu has a head in place of its title (`head`): a row
56 tall of cells side by side, each an icon with a word under it, then a 1 unit ink
line the layer's full width, then the rows as usual. With no rows the layer ends under
the head, its own border taking the line's place. Home's dots' menu has neither title nor
head (`untitled`): its rows start at the box's top.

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
local LibraryPieces = require("ui/widget/librarypieces")
local MenuLayerRow = require("ui/widget/menulayerrow")
local TextWidget = require("ui/widget/textwidget")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The layer, as drawn (design units).
local D = {
    corner = 0, border = 1,
    title_h = 26, title_size = 12, title_baseline = baselineOf(5.5, 12),
    rows_top = 28, bottom_pad = 6,
    hairline = 0.5, inset = 12,
    caret_w = 18, caret_h = 9, caret_base_cover = 16,
    -- The strips that turn the page of a long menu: shorter than a row, a chevron alone.
    pager_h = 28, pager_chevron = { half = 7, t = 1.5 },
    track_right = 8, track_w = 0.5, track_block_w = 4, track_pad = 6,
    -- A head in place of the title (`head`): cells side by side, each an icon with a
    -- word under it, centred in the cell; then a 1 unit ink line.
    head = { h = 56, icon = 19, icon_top = 10, word_size = 10, word_baseline = 46, rule = 1 },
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
  index in the parent layer that opened it, if any), `head` (optional: the head's
  cells, `{ { icon, text, enabled }, ... }`, drawn in place of the title), `untitled`
  (optional: no title bar, the rows start at the box's top; a first layer is untitled
  when its menu is).
]]
function MenuLayer.new(o)
    local layer = setmetatable(o, MenuLayer)
    layer.page = layer.page or 1
    layer.w = o.width
    if layer.untitled == nil then
        layer.untitled = (o.menu and o.menu.untitled and not o.opener and not layer.head) and true or false
    end
    -- Where the rows start, under the title or the head and its line, or at the top.
    if layer.head then
        layer.rows_top = px(D.head.h) + line(D.head.rule)
    elseif layer.untitled then
        layer.rows_top = 0
    else
        layer.rows_top = px(D.rows_top)
    end
    return layer
end

MenuLayer.D = D

--- Height in screen px for `n` rows, without paging.
function MenuLayer.heightFor(n)
    return px(D.rows_top) + n * px(MenuLayerRow.HEIGHT) + px(D.bottom_pad)
end

-- This layer's height for `n` rows, without paging. A head with no rows under it is
-- the whole layer.
function MenuLayer:heightForRows(n)
    if self.head and n == 0 then return self.rows_top end
    return self.rows_top + n * px(MenuLayerRow.HEIGHT) + px(D.bottom_pad)
end

--- Whether some row is taller than the usual (a slider): then the layer never pages.
function MenuLayer:hasTallRows()
    for _, item in ipairs(self.item_table) do
        if MenuLayerRow.heightOf(item) ~= MenuLayerRow.HEIGHT then return true end
    end
    return false
end

function MenuLayer:naturalHeight()
    if not self:hasTallRows() then return self:heightForRows(#self.item_table) end
    local h = self.rows_top + px(D.bottom_pad)
    for _, item in ipairs(self.item_table) do h = h + px(MenuLayerRow.heightOf(item)) end
    return h
end

--[[--
Fix the layer's size, at most `max_h` tall. A menu longer than that is shown a
page at a time. A strip above the rows and one below them then turn the page: each is
shorter than a row and holds only a chevron, shown when there is more that way. The
strips keep their room on every page, so rows keep their places from page to page.
]]
function MenuLayer:fitTo(max_h)
    local n = #self.item_table
    local row_h = px(MenuLayerRow.HEIGHT)
    local fits = math.floor((max_h - self.rows_top - px(D.bottom_pad)) / row_h)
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
        self.h = self.rows_top + top + px(D.bottom_pad)
        self:buildRows()
        return
    end
    if n <= fits then
        self.paged = false
        self.slots = n
        self.per_page = n
    else
        self.paged = true
        -- A strip at each end, and whole rows between them.
        local room = max_h - self.rows_top - px(D.bottom_pad) - 2 * px(D.pager_h)
        self.per_page = math.max(1, math.floor(room / row_h))
        self.slots = self.per_page + 2
    end
    self.shown_count = n
    self.page_count = math.max(1, math.ceil(n / math.max(1, self.per_page)))
    self.page = math.max(1, math.min(self.page, self.page_count))
    if self.paged then
        self.h = self.rows_top + 2 * px(D.pager_h) + self.per_page * row_h + px(D.bottom_pad)
    else
        self.h = self:heightForRows(self.slots)
    end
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
    if self.head then
        self:buildHead()
        return
    end
    self.title_widget = self.title_widget or TextWidget:new{
        text = (self.title or ""):upper(), face = face(font.bold, D.title_size), fgcolor = colour.ink,
        max_width = self.w - 2 * px(D.inset), padding = 0,
    }
end

-- The head's icons and words, made once.
function MenuLayer:buildHead()
    if self.head_widgets then return end
    self.head_widgets = {}
    local n = #self.head
    for k, cell in ipairs(self.head) do
        local room = math.floor(self.w / n) - 2 * px(D.inset)
        self.head_widgets[k] = {
            icon = IconWidget:new{ file = cell.icon, width = px(D.head.icon), height = px(D.head.icon), alpha = true },
            word = LibraryPieces.text(cell.text or "", face(font.regular, D.head.word_size), colour.ink, room),
        }
    end
end

--- The screen rect of the head's cell `k`: an equal share of the layer's width, the
-- head's height, inside the border.
function MenuLayer:headCellRect(k)
    local n = #self.head
    local bw = line(D.border)
    local left = self.x + math.floor((k - 1) * self.w / n)
    local right = self.x + math.floor(k * self.w / n)
    local x = k == 1 and left + bw or left
    local x2 = k == n and right - bw or right
    return Geom:new{ x = x, y = self.y + bw, w = x2 - x, h = px(D.head.h) - bw }
end

function MenuLayer:paintHead(bb)
    local bw = line(D.border)
    for k, cell in ipairs(self.head) do
        local rect = self:headCellRect(k)
        if self.head_lit == k then DesignTokens.paintActiveFill(bb, rect.x, rect.y, rect.w, rect.h) end
        local widgets = self.head_widgets[k]
        local icon, word = widgets.icon, widgets.word
        icon.dim = cell.enabled == false or nil
        local size = icon:getSize()
        icon:paintTo(bb, rect.x + math.floor((rect.w - size.w) / 2), self.y + px(D.head.icon_top))
        word.fgcolor = cell.enabled == false and colour.disabled or colour.ink
        LibraryPieces.paintAtBaseline(bb, word, rect.x + math.floor((rect.w - word:getWidth()) / 2),
            self.y + px(D.head.word_baseline))
    end
    -- The line under the head, the layer's full width; with no rows the border is the line.
    if #self.item_table > 0 then
        bb:paintRect(self.x + bw, self.y + px(D.head.h), self.w - 2 * bw, line(D.head.rule), colour.ink)
    end
end

--- The slot (1 = first row place) where item `i` is drawn, if on this page.
function MenuLayer:slotOf(i)
    local first = self:firstIndex()
    if i < first or i > first + self.per_page - 1 or i > #self.item_table then return nil end
    return (i - first + 1) + (self.paged and 1 or 0)
end

function MenuLayer:slotRect(slot)
    if self.offsets then
        return Geom:new{ x = self.x, y = self.y + self.rows_top + self.offsets[slot], w = self.w, h = self.heights[slot] }
    end
    local top, row_h = self.y + self.rows_top, px(MenuLayerRow.HEIGHT)
    if self.paged then
        -- The first and last places are the strips that turn the page.
        local pager_h = px(D.pager_h)
        if slot == 1 then
            return Geom:new{ x = self.x, y = top, w = self.w, h = pager_h }
        elseif slot == self.slots then
            return Geom:new{ x = self.x, y = top + pager_h + self.per_page * row_h, w = self.w, h = pager_h }
        end
        return Geom:new{ x = self.x, y = top + pager_h + (slot - 2) * row_h, w = self.w, h = row_h }
    end
    return Geom:new{ x = self.x, y = top + (slot - 1) * row_h, w = self.w, h = row_h }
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
    local s = px(DesignTokens.layer_shadow.depth)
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

--- What is at `pos`: "title", "earlier" or "later" (a paged layer's strips), "row"
-- with the item index, or "head" with the head's cell.
function MenuLayer:hit(pos)
    local rows_top = self.y + self.rows_top
    if self.head and pos.y < self.y + px(D.head.h) then
        for k = 1, #self.head do
            local rect = self:headCellRect(k)
            if pos.x >= rect.x and pos.x < rect.x + rect.w then return "head", k end
        end
        return "title"
    end
    if pos.y < rows_top then return "title" end
    if self.offsets then
        for i = #self.offsets, 1, -1 do
            if pos.y >= rows_top + self.offsets[i] then
                if pos.y >= rows_top + self.offsets[i] + self.heights[i] then return "padding" end
                return "row", i
            end
        end
    end
    local row_h = px(MenuLayerRow.HEIGHT)
    local slot
    if self.paged then
        -- The strips: the one at the foot takes the padding under it too.
        local y, pager_h = pos.y - rows_top, px(D.pager_h)
        if y < pager_h then return "earlier" end
        slot = math.floor((y - pager_h) / row_h) + 1
        if slot > self.per_page then
            return pos.y < self.y + self.h and "later" or "padding"
        end
    else
        slot = math.floor((pos.y - rows_top) / row_h) + 1
        if slot < 1 or slot > self.slots then return "padding" end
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

-- Whether row `i` takes the dotted fill across its width: an active row, unless it is a
-- slider, whose door alone is drawn open.
function MenuLayer:isFilled(i)
    return self:isActive(i) and not (self.rows and self.rows[i] and self.rows[i].kind == "slider")
end

--- Paint the layers' shadow under a box (also used by the modal).
function MenuLayer.paintBoxShadow(bb, x, y, w, h)
    DesignTokens.paintBoxShadow(bb, x, y, w, h)
end

function MenuLayer:paintTo(bb)
    local x, y, w, h = self.x, self.y, self.w, self.h
    local r, bw = px(D.corner), line(D.border)
    MenuLayer.paintBoxShadow(bb, x, y, w, h)
    bb:paintRoundedRect(x, y, w, h, colour.paper, r)
    bb:paintBorder(x, y, w, h, bw, colour.ink, r)
    if self.caret then self:paintCaret(bb, bw) end

    if self.head then
        self:paintHead(bb)
    elseif not self.untitled then
        -- Title bar.
        local title = self.title_widget
        title:paintTo(bb, x + math.floor((w - title:getWidth()) / 2), y + px(D.title_baseline) - title:getBaseline())
        bb:paintRect(x + bw, y + px(D.title_h), w - 2 * bw, line(1), colour.ink)
    end

    -- Rows: fill for an active row, then the rules between rows, then the rows.
    local first = self:firstIndex()
    local last = math.min(#self.item_table, first + self.per_page - 1)
    for i = first, last do
        if self:isFilled(i) then
            local rect = self:rowRect(i)
            DesignTokens.paintActiveFill(bb, x + bw, rect.y, w - 2 * bw, rect.h)
        end
    end
    local inset = px(D.inset)
    for i = first + 1, last do
        if not self:isFilled(i) and not self:isFilled(i - 1) then
            local rect = self:rowRect(i)
            local thick = self.item_table[i - 1].separator and line(SEPARATOR_RULE) or line(D.hairline)
            bb:paintRect(x + inset, rect.y, w - 2 * inset, thick, colour.ink)
        end
    end
    for i = first, last do
        local rect = self:rowRect(i)
        local row = self.rows[i]
        if row.kind == "slider" and row.door_x and (row.door_open or false) ~= self:isActive(i) then
            row.door_open = self:isActive(i)
        end
        row:paintTo(bb, x, rect.y)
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

--- Whether there are rows before this page, and after it.
function MenuLayer:hasMore()
    local first = self:firstIndex()
    return first > 1, #self.item_table > first + self.per_page - 1
end

-- The strips of a paged layer that turn its page, and the track at the right. A strip
-- holds a chevron when there is more that way, and nothing when there is not: no words.
function MenuLayer:paintPager(bb)
    local before = self:firstIndex() - 1
    local earlier, later = self:hasMore()
    local inset = px(D.inset)
    local half, t = px(D.pager_chevron.half), math.max(2, px(D.pager_chevron.t))
    local function strip(slot, up, shown)
        if not shown then return end
        local rect = self:slotRect(slot)
        DesignTokens.paintChevron(bb, self.x + math.floor(self.w / 2), rect.y + math.floor((rect.h - half - t) / 2), half, t, up)
    end
    strip(1, true, earlier)
    strip(self.slots, false, later)
    local first_rect, last_rect = self:slotRect(1), self:slotRect(self.slots)
    bb:paintRect(self.x + inset, first_rect.y + first_rect.h, self.w - 2 * inset, line(D.hairline), colour.ink)
    bb:paintRect(self.x + inset, last_rect.y, self.w - 2 * inset, line(D.hairline), colour.ink)
    -- Track: a hairline, with a block for the part in view.
    local track_x = self.x + self.w - px(D.track_right)
    local band = self.head and px(D.head.h) or (self.untitled and 0 or px(D.title_h))
    local top, bottom = self.y + band + px(D.track_pad), self.y + self.h - px(D.track_pad)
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
    for _, widgets in ipairs(self.head_widgets or {}) do
        widgets.icon:free()
        widgets.word:free()
    end
    self.head_widgets = nil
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
