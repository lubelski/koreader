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

A second way to turn the pages, for lists of rows, is a setting ("Lists": "Scroll bar",
the default, or "Foot row"; `ScrollList.footRowChosen()`), which a screen passes as the
option `foot_row`. With it, the bar at rest is not drawn and the wider control never
comes up: a row 40 tall at the foot of the list's rect holds the place in words ("8 – 14
of 21"), the bar's rail and thumb laid on their side (a tap on the rail goes to that
place), and four buttons together at the right: first page, back a page, forward a page,
last page. A button with nowhere to go (the first two on the first page, the last two on
the last) is not drawn and a tap there does nothing; its cell keeps its place, so
nothing moves. A swipe up or down still turns the page. A list that fits on one page has
no foot row, as it has no bar: the room stays empty. Long text (one row a page) keeps
the bar: its screens do not pass the option.

A screen may also ask for the cut of the next row (`cut_row`): where a page leaves room
under its last whole row and more follow, the first row of the next page is drawn in
that room, cut off at the list's lower edge (the foot of the rect, or the top of the
foot row). A page still holds the same whole rows and turns by whole pages; a tap on
the cut row turns to the next page. On the last page nothing follows and the room
stays white, so white means the end. Room under `D.cut.min_room` is left white: a
sliver of a row says nothing.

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
local T = require("ffi/util").template
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- As drawn at 536 x 724 (design units); y from the top of the list. A row runs from the
-- screen's left to its right edge (`fromRight`), and the bar and the control stand at the
-- right edge.
local D = {
    top_pad = 1,
    row = { h = 46, x = 24, right = fromRight(30), size = 16, baseline = baselineOf(13, 16),
            value_size = 13, value_baseline = baselineOf(15, 13), indent = 16, value_gap = 12,
            fill_right = fromRight(10) },
    -- At rest: a rail 3 wide and a thumb 4 wide, both square, at the right edge.
    rest = { rail_x = fromRight(7), rail_w = 3, thumb_w = 4, bottom_pad = 4, touch_w = 28, min_thumb = 12 },
    -- In use: the control over the list.
    control = { x = fromRight(64), shadow = { { w = 1, every = 4 }, { w = 2, every = 8 } },
                arrow_w = 13, arrow_h = 11, arrow_top = 13, arrow_bottom = 17, arrow_tap = 36,
                rail_x = fromRight(34), rail_w = 4, rail_top = 37, rail_bottom = 44,
                handle_x = fromRight(52), handle_w = 40, handle_min_h = 40, handle_corner = 2,
                grip_w = 20, grip_h = 1.5, grip_gap = 8 },
    -- The foot row (`foot_row`): x from the list's left edge or, `fromRight`, its right
    -- edge; y from the row's top. The place in words; the rail and thumb of the bar at
    -- rest, on their side, taking the room between the words and the rule; a thin upright
    -- rule; then four button cells, each the row's full height, at the right.
    foot = { h = 40, line = 1,
             words = { x = 20, size = 14, baseline = baselineOf(11, 14), gap = 10 },
             rail = { x = 130, right = fromRight(220), mid = 20, h = 3, thumb_h = 4, reach = 8 },
             rule = { x = fromRight(204), top = 10, bottom = 30, w = 0.5 },
             buttons = { x = fromRight(196), w = 44 },
             chevron = { w = 6, h = 12, t = 1.5, mid = 20 }, bar = { w = 1.5, gap = 2.5 } },
    -- The cut of the next row (`cut_row`): drawn only where at least this much of it shows.
    cut = { min_room = 24 },
}

local ScrollList = {}
ScrollList.__index = ScrollList
ScrollList.D = D

-- The setting that picks how the house lists of rows turn their pages: "scroll_bar"
-- (also when unset) or "foot_row".
ScrollList.PAGING_SETTING = "list_paging"

--- Whether the foot row is chosen over the scroll bar, for the screens that offer it.
function ScrollList.footRowChosen()
    return G_reader_settings ~= nil and G_reader_settings:readSetting(ScrollList.PAGING_SETTING) == "foot_row"
end

-- The foot row's buttons, left to right: what each does, and whether it has somewhere to go.
ScrollList.FOOT_BUTTONS = { "first", "back", "forward", "last" }

--[[--
A list of `rows`; `on_select(i, pos)` runs on a tap on row `i`.

@param o table, optional, for rows other than text rows (screen px):
  `row_h`; `top_pad` (from the top of the rect to the first row); `per_page` (rows a
  page, else as many as fit; `max_per_page`, as many as fit up to this many);
  `paint_row(bb, row, rect, i)`; `on_scroll()`, after the list moves to another page;
  `row_keeps(pos)`, true where a touch in the bar's strip at the right edge belongs to
  the row under it (a control on the row) while the bar is at rest; `rail_x`, where
  the bar at rest stands (its left edge) when the list is not the screen's width (a
  box's body); `control = false`, no wider control: the bar only shows where the list
  is, and a touch at the edge is a touch on the list;
  `slot_rect(slot)`, the screen rect of the item in place `slot` (1 for the first on
  the page), for items not stacked as rows (a grid), in place of `row_h`; `foot_row`,
  the foot row at the foot of the rect in place of the bar and the control (rows fit in
  what is left above it, unless `per_page` is given); `cut_row`, how many items make
  the next row (1 for rows, a grid's columns), to draw that row cut off in the room
  under the page's last whole row. `paint_row` then gets a fifth argument, true for an
  item of the cut row, which has no controls of its own.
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
    local bottom = rect.y + rect.h
    self.foot = nil
    if o.foot_row then
        self.foot = Geom:new{ x = rect.x, y = bottom - px(D.foot.h), w = rect.w, h = px(D.foot.h) }
        bottom = self.foot.y
    end
    self.per_page = o.per_page or math.max(1, math.floor((bottom - self.list_top) / self.row_h))
    if o.max_per_page then self.per_page = math.min(self.per_page, o.max_per_page) end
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
    return self:slotRect(slot + 1)
end

-- The screen rect of place `slot` (1 for the first on the page), past the page's end too.
function ScrollList:slotRect(slot)
    if self.options.slot_rect then return self.options.slot_rect(slot) end
    return Geom:new{ x = self.rect.x, y = self.list_top + (slot - 1) * self.row_h, w = self.rect.w, h = self.row_h }
end

--- Where the list's rows stop: the foot of its rect, or the top of the foot row.
function ScrollList:lowerEdge()
    return self.foot and self.foot.y or self.rect.y + self.rect.h
end

--- The items of the cut row under this page (indices into `rows`), or none: on the
-- last page, without `cut_row`, or where less than `D.cut.min_room` of it would show.
function ScrollList:cutItems()
    local n, items = self.options.cut_row, {}
    local next_first = self.first + self.per_page
    if not n or not self.per_page or next_first > #self.rows then return items end
    if self:lowerEdge() - self:slotRect(self.per_page + 1).y < px(D.cut.min_room) then return items end
    for i = next_first, math.min(#self.rows, next_first + n - 1) do table.insert(items, i) end
    return items
end

--- The part of item `i` of the cut row that shows, or nil.
function ScrollList:cutRect(i)
    local rect = self:slotRect(i - self.first + 1)
    local h = math.min(rect.h, self:lowerEdge() - rect.y)
    if h <= 0 then return nil end
    return Geom:new{ x = rect.x, y = rect.y, w = rect.w, h = h }
end

-- The thin bar at rest: its rail and its thumb.
function ScrollList:restRail()
    local r = D.rest
    local top = self.rect.y + line(1)
    return Geom:new{ x = self.options.rail_x or px(r.rail_x), y = top, w = px(r.rail_w),
        h = self.rect.y + self.rect.h - px(r.bottom_pad) - top }
end

function ScrollList:proportion(rail, min_h)
    return self:along(rail.y, rail.h, min_h)
end

-- Where the thumb (or handle) sits along a rail that starts at `start` and is `length`
-- long, and how long it is: the part of the list on screen.
function ScrollList:along(start, length, min_len)
    local n = #self.rows
    local len = math.max(min_len, math.floor(length * math.min(1, self.per_page / n) + 0.5))
    local at = start + math.floor((length - len) * (self.first - 1) / math.max(1, n - self.per_page) + 0.5)
    if n <= self.per_page then at = start end
    return at, len
end

-- The page nearest `fraction` (0 to 1) of the way along the list.
function ScrollList:pageNear(fraction)
    fraction = math.max(0, math.min(1, fraction))
    return math.floor(fraction * (self:pageCount() - 1) + 0.5) + 1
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

--- The rows on screen, then the bar at rest (or the foot row) when the list is longer than a page.
function ScrollList:paintTo(bb)
    local paint_row = self.options.paint_row or paintTextRow
    for i = self.first, math.min(#self.rows, self.first + self.per_page - 1) do
        paint_row(bb, self.rows[i], self:rowRect(i), i)
    end
    local cut = self:cutItems()
    if #cut > 0 then
        -- Drawn on a view of the screen that ends at the lower edge, so the row is cut there.
        local edge = math.min(bb:getHeight(), self:lowerEdge())
        local view = bb:viewport(0, 0, bb:getWidth(), edge)
        for _, i in ipairs(cut) do paint_row(view, self.rows[i], self:slotRect(i - self.first + 1), i, true) end
    end
    if self.foot then
        if self:scrolls() then self:paintFoot(bb) end
    elseif self:scrolls() then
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

--- The control, painted last so it abuts the bar above it with no gap.
function ScrollList:paintOver(bb)
    if self.foot or not self.control_shown or not self:scrolls() then return end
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

-- Where a touch at `pos` falls: "control", "edge" (the bar at rest), "foot" (the foot
-- row) or "list".
function ScrollList:zoneAt(pos)
    if not self:scrolls() then return "list" end
    if self.foot then return self.foot:contains(pos) and "foot" or "list" end
    if self.options.control == false then return "list" end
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
    if zone == "foot" then
        self:tapFoot(pos)
        return true
    end
    self:showControl(false)
    for i = self.first, math.min(#self.rows, self.first + self.per_page - 1) do
        if self:rowRect(i):contains(pos) then
            if self.on_select then self.on_select(i, pos) end
            return true
        end
    end
    -- The cut of the next row: a tap there turns to its page.
    for _, i in ipairs(self:cutItems()) do
        local rect = self:cutRect(i)
        if rect and rect:contains(pos) then
            self:turn(1)
            return true
        end
    end
    return true
end

--- Land the handle where a drag of it ended: on the page nearest that place.
function ScrollList:dragHandleTo(y)
    local rail, handle = self:controlRail(), self:handleRect()
    local span = math.max(1, rail.h - handle.h)
    local page = self:pageNear((y - math.floor(handle.h / 2) - rail.y) / span)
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
    local zone = self:zoneAt(start)
    if (zone == "list" or zone == "foot") and math.abs(dy) < px(D.row.h) / 2 then return end -- a press, not a drag
    return self:dragged(start, ges.pos, dy < 0 and "north" or "south")
end
ScrollList.onHold = function(self, ges) self.drag_start = ges.pos return true end
ScrollList.onHoldRelease = ScrollList.onPanRelease

-- The foot row ---------------------------------------------------------------------

--- The place in words: the first and last item on screen and how many there are.
function ScrollList.placeText(first, last, n)
    if first == last then return T(_("%1 of %2"), first, n) end
    return T(_("%1 – %2 of %3"), first, last, n)
end

--- The foot row's rail, on its side.
function ScrollList:footRail()
    local r, foot = D.foot.rail, self.foot
    local h = px(r.h)
    return Geom:new{ x = foot.x + px(r.x), y = foot.y + px(r.mid) - math.floor(h / 2),
        w = px(r.right, foot.w) - px(r.x), h = h }
end

--- The foot row's thumb: the part of the list on screen, a little thicker than the rail.
function ScrollList:footThumb()
    local rail = self:footRail()
    local over = math.max(1, math.floor((px(D.foot.rail.thumb_h) - rail.h) / 2))
    local x, w = self:along(rail.x, rail.w, px(D.rest.min_thumb))
    return Geom:new{ x = x, y = rail.y - over, w = w, h = rail.h + 2 * over }
end

-- A tap on the rail lands here: the rail and a little more at each end, the row's height.
function ScrollList:footRailTarget()
    local r, foot = D.foot.rail, self.foot
    local top = foot.y + line(D.foot.line)
    local x = foot.x + px(r.x - r.reach)
    return Geom:new{ x = x, y = top, w = foot.x + px(r.right, foot.w) + px(r.reach) - x, h = foot.y + foot.h - top }
end

--- Button `k`'s cell (1 first, 2 back, 3 forward, 4 last): its tap target, the row's height.
function ScrollList:footButtonRect(k)
    local b, foot = D.foot.buttons, self.foot
    local top = foot.y + line(D.foot.line)
    local first = foot.x + px(b.x, foot.w)
    local x = first + px((k - 1) * b.w)
    return Geom:new{ x = x, y = top, w = first + px(k * b.w) - x, h = foot.y + foot.h - top }
end

--- Whether button `k` has somewhere to go: back and first not on the first page, forward
-- and last not on the last.
function ScrollList:footButtonGoes(k)
    if k <= 2 then return self:pageIndex() > 1 end
    return self:pageIndex() < self:pageCount()
end

-- A chevron of two strokes pointing left or right, `w` wide and `h` tall from (left,
-- top), each stroke `t` across: painted, so it holds no grey.
local function paintSideChevron(bb, left, top, w, h, t, right)
    local half = math.floor(h / 2)
    for k = 0, 2 * half do
        local off = math.floor(math.abs(k - half) * (w - t) / half + 0.5)
        local x = right and left + w - t - off or left + off
        bb:paintRect(x, top + k, t, 1, colour.ink)
    end
end

-- Button `k`'s mark, centred in its cell: a chevron, and for first and last an upright
-- bar beside it, on the side it goes to.
function ScrollList:paintFootButton(bb, k)
    local f = D.foot
    local cell = self:footButtonRect(k)
    if self.lit_button == k then DesignTokens.paintActiveFill(bb, cell.x, cell.y, cell.w, cell.h) end
    local cw, ch, t = px(f.chevron.w), 2 * math.floor(px(f.chevron.h) / 2), line(f.chevron.t)
    local bar_w, gap = line(f.bar.w), px(f.bar.gap)
    local edge = k == 1 or k == 4
    local group = cw + (edge and bar_w + gap or 0)
    local left = cell.x + math.floor((cell.w - group) / 2)
    local top = self.foot.y + px(f.chevron.mid) - math.floor(ch / 2)
    local right = k >= 3
    if k == 1 then
        bb:paintRect(left, top, bar_w, ch + 1, colour.ink)
        left = left + bar_w + gap
    end
    paintSideChevron(bb, left, top, cw, ch, t, right)
    if k == 4 then bb:paintRect(left + cw + gap, top, bar_w, ch + 1, colour.ink) end
end

--- The foot row: its ink line, the words, the rail and thumb, the thin upright rule, the buttons.
function ScrollList:paintFoot(bb)
    local f, foot = D.foot, self.foot
    bb:paintRect(foot.x, foot.y, foot.w, line(f.line), colour.ink)
    local rail = self:footRail()
    local n = #self.rows
    local last = math.min(n, self.first + self.per_page - 1)
    local words = LibraryPieces.text(ScrollList.placeText(self.first, last, n), face(font.regular, f.words.size),
        colour.ink, rail.x - px(f.words.gap) - (foot.x + px(f.words.x)))
    LibraryPieces.paintAtBaseline(bb, words, foot.x + px(f.words.x), foot.y + px(f.words.baseline))
    words:free()
    DesignTokens.paintLightRule(bb, rail.x, rail.y, rail.w, rail.h)
    local thumb = self:footThumb()
    bb:paintRect(thumb.x, thumb.y, thumb.w, thumb.h, colour.ink)
    DesignTokens.paintLightRule(bb, foot.x + px(f.rule.x, foot.w), foot.y + px(f.rule.top), line(f.rule.w),
        px(f.rule.bottom) - px(f.rule.top))
    for k = 1, #ScrollList.FOOT_BUTTONS do
        if self:footButtonGoes(k) then self:paintFootButton(bb, k) end
    end
end

--- Run button `k` (as a tap on it does): returns true if the list moved.
function ScrollList:pressFootButton(k)
    if not self:footButtonGoes(k) then return false end
    local name = ScrollList.FOOT_BUTTONS[k]
    if name == "back" then return self:turn(-1) end
    if name == "forward" then return self:turn(1) end
    local page = name == "first" and 1 or self:pageCount()
    return self:showFrom((page - 1) * self.per_page + 1)
end

-- A tap on the foot row: a button lights at the tap, then turns the page; a tap on the
-- rail goes to the page at that place (on the thumb, it does nothing, as on the handle);
-- the words, the rule and a button with nowhere to go do nothing.
function ScrollList:tapFoot(pos)
    for k = 1, #ScrollList.FOOT_BUTTONS do
        if self:footButtonRect(k):contains(pos) then
            if not self:footButtonGoes(k) then return false end
            if self.page then
                self.lit_button = k
                self.page:refresh(self:footButtonRect(k))
                require("ui/uimanager"):forceRePaint()
                self.lit_button = nil
            end
            return self:pressFootButton(k)
        end
    end
    if self:footRailTarget():contains(pos) then
        local rail, thumb = self:footRail(), self:footThumb()
        if pos.x >= thumb.x and pos.x < thumb.x + thumb.w then return false end
        local page = self:pageNear((pos.x - math.floor(thumb.w / 2) - rail.x) / math.max(1, rail.w - thumb.w))
        return self:showFrom((page - 1) * self.per_page + 1)
    end
    return false
end

function ScrollList:free() end

return ScrollList
