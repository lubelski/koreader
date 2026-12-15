--[[--
A list that scrolls vertically, by the page, with the new interface's scroll bar.

At rest, a thin bar sits in the layout at the right edge: a light rail with a black
thumb one pixel wider than the rail on each side, showing which part of the list is
on screen. On touch (a tap or a drag at the right edge) a wider control shows over
the list: a white column with a 1 px left border and a faint shadow to its left,
abutting the bar above with no gap, holding an up and a down arrow, a rail, and a
squarer handle with a thin border and three grip lines. Nothing is written on it: the
handle's place and size say where the screen sits in the list.

Scrolling moves a page of rows at a time, since an e-ink screen cannot animate: the
arrows and a swipe up or down on the list each move one page; a tap on the rail goes
to the page at that place, however far; a drag of the handle lands on the page nearest
where the finger lifts. A tap on the list hides the control.

Nothing here is grey: light rules and rails are dotted, so the panel can draw the list
and the control with its fast refresh (doc/Interface_leans.md).

A body for @{ui.widget.pagescreen}. Rows are `{ text, value, depth, current }`;
`on_select(i, pos)` runs when row `i` is tapped at `pos`.

Other screens put their own rows on it (the book list, @{ui.widget.librarybooklistscreen}):
they give a row painter, a row height and how many rows a page holds, and the list
keeps the paging, the bar and the control the same everywhere. A screen may also place
a page's items itself (`slot_rect`), such as a grid of covers: the paging, the bar and
the control are then the same as for rows. Its host is whatever sets `list.page` to an
object with `refresh(rect)`.

@module ui.widget.scrolllist
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- As drawn at 536 x 724 (design units); y from the top of the list.
local D = {
    top_pad = 1,
    row = { h = 46, x = 24, right = 506, size = 16, baseline = baselineOf(13, 16),
            value_size = 13, value_baseline = baselineOf(15, 13), indent = 16, value_gap = 12,
            fill_right = 526 },
    -- At rest: a rail 3 wide and a thumb 4 wide, both square, at the right edge.
    rest = { rail_x = 529, rail_w = 3, thumb_x = 528.5, thumb_w = 4, bottom_pad = 4, touch_w = 28, min_thumb = 12 },
    -- In use: the control over the list.
    control = { x = 472, shadow = { { w = 1, every = 4 }, { w = 2, every = 8 } },
                arrow_w = 13, arrow_h = 11, arrow_top = 13, arrow_bottom = 17, arrow_tap = 36,
                rail_x = 502, rail_w = 4, rail_top = 37, rail_bottom = 44,
                handle_x = 484, handle_w = 40, handle_min_h = 40, handle_corner = 2,
                grip_w = 20, grip_h = 1.5, grip_gap = 8 },
}

local ScrollList = {}
ScrollList.__index = ScrollList
ScrollList.D = D

--[[--
A list of `rows`; `on_select(i, pos)` runs on a tap on row `i`.

@param o table, optional, for rows other than text rows (screen px):
  `row_h`; `top_pad` (from the top of the rect to the first row); `per_page` (rows a
  page, else as many as fit); `paint_row(bb, row, rect, i)`; `on_scroll()`, after the
  list moves to another page; `row_keeps(pos)`, true where a touch in the bar's strip
  at the right edge belongs to the row under it (a control on the row) while the bar
  is at rest; `rail_x`, where the bar at rest stands (its left edge) when the list is
  not the screen's width (a box's body); `control = false`, no wider control: the
  bar only shows where the list is, and a touch at the edge is a touch on the list;
  `slot_rect(slot)`, the screen rect of the item in place `slot` (1 for the first on
  the page), for items not stacked as rows (a grid), in place of `row_h`.
]]
function ScrollList.new(rows, on_select, o)
    return setmetatable({ rows = rows, on_select = on_select, first = 1, control_shown = false,
        options = o or {} }, ScrollList)
end

function ScrollList:layout(rect)
    local o = self.options
    self.rect = rect
    self.row_h = o.row_h or px(D.row.h)
    self.list_top = rect.y + (o.top_pad or px(D.top_pad))
    self.per_page = o.per_page or math.max(1, math.floor((rect.y + rect.h - self.list_top) / self.row_h))
    self:goToRow(self.first)
end

--- Put other rows on the list, keeping the page if it is still there.
function ScrollList:setRows(rows)
    self.rows = rows
    if self.per_page then self:goToRow(self.first) end
end

--- How many pages the list has, and which one is on screen.
function ScrollList:pageCount() return math.max(1, math.ceil(#self.rows / self.per_page)) end
function ScrollList:pageIndex() return math.floor((self.first - 1) / self.per_page) + 1 end
function ScrollList:scrolls() return #self.rows > self.per_page end

--- Show the page holding row `i`.
function ScrollList:goToRow(i)
    local page = math.floor((math.max(1, math.min(#self.rows, i)) - 1) / self.per_page) + 1
    self.first = (page - 1) * self.per_page + 1
end

--- Move `step` pages (1 down, -1 up). Returns true if the list moved.
-- No wrap: at either end it stays.
function ScrollList:turn(step)
    local page = math.max(1, math.min(self:pageCount(), self:pageIndex() + step))
    return self:showFrom((page - 1) * self.per_page + 1)
end

-- Show the page that starts at row `first`, and repaint the list.
function ScrollList:showFrom(first)
    if first == self.first then return false end
    self.first = first
    if self.options.on_scroll then self.options.on_scroll() end
    self:refreshAll()
    return true
end

function ScrollList:refreshAll()
    if self.page then self.page:refresh(self.rect) end
end

function ScrollList:rowRect(i)
    local slot = i - self.first
    if slot < 0 or slot >= self.per_page or i > #self.rows then return nil end
    if self.options.slot_rect then return self.options.slot_rect(slot + 1) end
    return Geom:new{ x = self.rect.x, y = self.list_top + slot * self.row_h, w = self.rect.w, h = self.row_h }
end

-- The thin bar at rest: its rail and its thumb.
function ScrollList:restRail()
    local r = D.rest
    local top = self.rect.y + line(1)
    return Geom:new{ x = self.options.rail_x or px(r.rail_x), y = top, w = px(r.rail_w),
        h = self.rect.y + self.rect.h - px(r.bottom_pad) - top }
end

function ScrollList:proportion(rail, min_h)
    local n = #self.rows
    local h = math.max(min_h, math.floor(rail.h * math.min(1, self.per_page / n) + 0.5))
    local top = rail.y + math.floor((rail.h - h) * (self.first - 1) / math.max(1, n - self.per_page) + 0.5)
    if n <= self.per_page then top = rail.y end
    return top, h
end

-- The control in use: its column, arrows, rail and handle.
function ScrollList:controlBox()
    local x = px(D.control.x)
    return Geom:new{ x = x, y = self.rect.y, w = self.rect.x + self.rect.w - x, h = self.rect.h }
end

function ScrollList:controlRail()
    local c = D.control
    local box = self:controlBox()
    return Geom:new{ x = px(c.rail_x), y = box.y + px(c.rail_top), w = px(c.rail_w),
        h = box.h - px(c.rail_top) - px(c.rail_bottom) }
end

function ScrollList:handleRect()
    local c = D.control
    local rail = self:controlRail()
    local top, h = self:proportion(rail, px(c.handle_min_h))
    return Geom:new{ x = px(c.handle_x), y = top, w = px(c.handle_w), h = h }
end

-- What the area just around the control's left edge covers (its shadow).
function ScrollList:controlRegion()
    local box = self:controlBox()
    local s = 0
    for _, band in ipairs(D.control.shadow) do s = s + px(band.w) end
    return Geom:new{ x = box.x - s, y = box.y, w = box.w + s, h = box.h }
end

-- A text row: the label, indented by depth, its value at the right, a dotted rule under it.
local function paintTextRow(bb, row, rect)
    local r = D.row
    if row.current then
        DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(r.fill_right) - rect.x, rect.h)
    end
    local value_left = px(r.right)
    if row.value then
        local value = LibraryPieces.text(tostring(row.value), face(font.italic, r.value_size), colour.ink)
        value_left = px(r.right) - value:getWidth()
        LibraryPieces.paintAtBaseline(bb, value, value_left, rect.y + px(r.value_baseline))
        value:free()
    end
    local x = px(r.x) + px(r.indent) * math.max(0, (row.depth or 1) - 1)
    local label = LibraryPieces.text(row.text or "", face(font.regular, r.size), colour.ink,
        math.max(px(r.size), value_left - px(r.value_gap) - x))
    LibraryPieces.paintAtBaseline(bb, label, x, rect.y + px(r.baseline))
    label:free()
    DesignTokens.paintLightRule(bb, px(r.x), rect.y + rect.h - line(1), px(r.right) - px(r.x), line(1))
end

--- The rows on screen, then the bar at rest when the list is longer than a page.
function ScrollList:paintTo(bb)
    local paint_row = self.options.paint_row or paintTextRow
    for i = self.first, math.min(#self.rows, self.first + self.per_page - 1) do
        paint_row(bb, self.rows[i], self:rowRect(i), i)
    end
    if self:scrolls() then
        local rail = self:restRail()
        DesignTokens.paintLightRule(bb, rail.x, rail.y, rail.w, rail.h)
        local top, h = self:proportion(rail, px(D.rest.min_thumb))
        local over = ScrollList.thumbOverhang(rail)
        bb:paintRect(rail.x - over, top, rail.w + 2 * over, h, colour.ink)
    end
end

--- How far the thumb at rest reaches past its rail on each side: never less than 1 px.
function ScrollList.thumbOverhang(rail)
    return math.max(1, math.floor((px(D.rest.thumb_w) - rail.w) / 2))
end

-- An arrow head, filled, pointing up or down, centred in `cx`.
local function paintArrow(bb, cx, y, w, h, up)
    for k = 0, h - 1 do
        local row_w = math.max(1, math.floor(w * (up and (k + 1) or (h - k)) / h + 0.5))
        bb:paintRect(cx - math.floor(row_w / 2), y + k, row_w, 1, colour.ink)
    end
end

--- The control, painted over the bar's shadow so it abuts the bar with no gap.
function ScrollList:paintOver(bb)
    if not self.control_shown or not self:scrolls() then return end
    local c = D.control
    local box = self:controlBox()
    -- A faint shadow to its left, then the column with its 1 px left border.
    local x = box.x
    local dark = DesignTokens.darkening() -- paper in night mode, so the shadow still darkens
    for _, band in ipairs(c.shadow) do
        -- Dots, not a grey: one pixel in `band.every`, thinner away from the control.
        for col = x - px(band.w), x - 1 do
            for row = box.y + (col * 2) % band.every, box.y + box.h - 1, band.every do
                bb:paintRect(col, row, 1, 1, dark)
            end
        end
        x = x - px(band.w)
    end
    bb:paintRect(box.x, box.y, box.w, box.h, colour.paper)
    bb:paintRect(box.x, box.y, line(1), box.h, colour.ink)
    local cx = px(c.rail_x) + math.floor(px(c.rail_w) / 2)
    paintArrow(bb, cx, box.y + px(c.arrow_top), px(c.arrow_w), px(c.arrow_h), true)
    paintArrow(bb, cx, box.y + box.h - px(c.arrow_bottom) - px(c.arrow_h), px(c.arrow_w), px(c.arrow_h), false)
    local rail = self:controlRail()
    DesignTokens.paintLightRule(bb, rail.x, rail.y, rail.w, rail.h)
    local handle = self:handleRect()
    local corner = px(c.handle_corner)
    bb:paintRoundedRect(handle.x, handle.y, handle.w, handle.h, colour.paper, corner)
    bb:paintBorder(handle.x, handle.y, handle.w, handle.h, line(1), colour.ink, corner)
    local gw, gh, gap = px(c.grip_w), line(c.grip_h), px(c.grip_gap)
    local gx = handle.x + math.floor((handle.w - gw) / 2)
    local mid = handle.y + math.floor(handle.h / 2)
    for k = -1, 1 do bb:paintRect(gx, mid + k * gap - math.floor(gh / 2), gw, gh, colour.ink) end
end

-- Where a touch at `pos` falls: "control", "edge" (the bar at rest) or "list".
function ScrollList:zoneAt(pos)
    if not self:scrolls() or self.options.control == false then return "list" end
    if self.control_shown and self:controlBox():contains(pos) then return "control" end
    if not self.control_shown and pos.x >= self.rect.x + self.rect.w - px(D.rest.touch_w)
            and not (self.options.row_keeps and self.options.row_keeps(pos)) then
        return "edge"
    end
    return "list"
end

function ScrollList:showControl(shown)
    if self.control_shown == shown then return end
    self.control_shown = shown
    if self.page then self.page:refresh(self:controlRegion()) end
end

-- A tap on the control: an arrow moves one page; a tap on the rail goes to the page
-- at that place, however far; the handle does nothing.
function ScrollList:tapControl(pos)
    local c = D.control
    local box = self:controlBox()
    if pos.y < box.y + px(c.arrow_tap) then return self:turn(-1) end
    if pos.y >= box.y + box.h - px(c.arrow_tap) then return self:turn(1) end
    local handle = self:handleRect()
    if pos.y < handle.y or pos.y >= handle.y + handle.h then return self:dragHandleTo(pos.y) end
end

function ScrollList:onTap(pos)
    local zone = self:zoneAt(pos)
    if zone == "edge" then
        self:showControl(true)
        return true
    end
    if zone == "control" then
        self:tapControl(pos)
        return true
    end
    self:showControl(false)
    for i = self.first, math.min(#self.rows, self.first + self.per_page - 1) do
        if self:rowRect(i):contains(pos) then
            if self.on_select then self.on_select(i, pos) end
            return true
        end
    end
    return true
end

--- Land the handle where a drag of it ended: on the page nearest that place.
function ScrollList:dragHandleTo(y)
    local rail, handle = self:controlRail(), self:handleRect()
    local span = math.max(1, rail.h - handle.h)
    local fraction = math.max(0, math.min(1, (y - math.floor(handle.h / 2) - rail.y) / span))
    local last_page = self:pageCount()
    local page = math.floor(fraction * (last_page - 1) + 0.5) + 1
    self:showFrom((page - 1) * self.per_page + 1)
end

-- A drag that starts on the bar or the control moves the handle; on the list, a swipe turns a page.
function ScrollList:dragged(start, finish, direction)
    local zone = self:zoneAt(start)
    if zone == "edge" or zone == "control" then
        self.control_shown = true
        local handle = self:handleRect()
        if zone == "edge" or (start.y >= handle.y and start.y < handle.y + handle.h) then
            self:dragHandleTo(finish.y)
        end
        self:refreshAll()
        return true
    end
    if direction == "north" then return self:turn(1) end
    if direction == "south" then return self:turn(-1) end
end

function ScrollList:onSwipe(ges)
    return self:dragged(ges.pos, ges.end_pos or ges.pos, ges.direction)
end

function ScrollList:onPan(ges)
    if not self.drag_start then self.drag_start = ges.start_pos or ges.pos end
    return true
end

function ScrollList:onPanRelease(ges)
    local start = self.drag_start
    self.drag_start = nil
    if not start then return end
    local dy = ges.pos.y - start.y
    if self:zoneAt(start) == "list" and math.abs(dy) < px(D.row.h) / 2 then return end -- a press, not a drag
    return self:dragged(start, ges.pos, dy < 0 and "north" or "south")
end
ScrollList.onHold = function(self, ges) self.drag_start = ges.pos return true end
ScrollList.onHoldRelease = ScrollList.onPanRelease

function ScrollList:free() end

return ScrollList
