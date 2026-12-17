--[[--
The library home: the one place the new interface starts, and where leaving a book
goes. A top bar ("Home", search, the sun, dots, battery, clock); under it, one body of
blocks: the book being read, which one tap continues; the next four recent books; then
the rows that open places, one table (`ROWS`): All books, Collections, Files (the file
browser), History, Settings. The bar's right end is every bar's: the dots, whose menu
holds the main menu's rows, a small battery and a small clock; and, on Home's bar
alone, search and the sun left of the dots.

The body turns by whole pages on the house scroll list (@{ui.widget.scrolllist}), as
the Files page does: each block has a height, a page holds as many whole blocks as fit
under the bar, and each page is one row of the scroll list, so the house's bar at rest
and its wider control show where Home is when it does not fit one screen. A swipe up or
down turns the page; the bar above does not move. Where a page leaves room under its
last block and more follows, the next block shows there, cut off at the screen's foot,
by the scroll list's own rule (`D.cut.min_room`); a tap on it turns the page. Nothing
here is placed at a fixed y on the screen: a later block, or more recent books, is a
change to the blocks, not to their places.

The screen draws what it is given and says what was tapped; the file browser module
(@{apps.filemanager.filemanagerlibraryhome}) fills it in and acts.

Sizes are the design's (drawn at 536 x 724), in the table `D`; a block's y values are
from its own top.

@module ui.widget.libraryhomescreen
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local LibraryPieces = require("ui/widget/librarypieces")
local LibraryTopBar = require("ui/widget/librarytopbar")
local ScrollList = require("ui/widget/scrolllist")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("gettext")
local Screen = Device.screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The home, as drawn at 536 x 724 (design units). Each block's y values are from the
-- block's top; as drawn, the first page's blocks start under the bar's line (y 65). An x
-- is from the screen's left edge, or `fromRight` from its right edge; a width between
-- two of them (the rules, a title, the meter) takes the room between them.
local D = {
    left = 20, right = fromRight(20), fill_right = fromRight(10),
    label_size = 11,
    -- The book being read: from under the bar to the rule under it, which it draws.
    now = {
        h = 234,
        label_baseline = baselineOf(19, 11),
        top = 5, bottom = 233,               -- the tap target for "continue"
        cover = { x = 20, y = 41, w = 120, h = 172 },
        text_x = 160,
        title = { size = 22, baseline = baselineOf(47, 22) },
        author = { size = 14, baseline = baselineOf(79, 14) },
        detail = { size = 13, baseline = baselineOf(131, 13) }, -- a line about the place in the book
        meter = { y = 163, right = fromRight(76) }, -- from `text_x`
        pages = { size = 12, baseline = baselineOf(175, 12) },
        empty = { size = 14, baseline = baselineOf(85, 14) },
        rule = 233,
    },
    -- The recent books, to the first row's rule: up to four, as many as fit `step` apart
    -- from `x` to `right` (the last one's right edge), then spread to reach it
    -- (`LibraryHomeScreen:recentShape`).
    recent = {
        h = 241,
        label_baseline = baselineOf(15, 11),
        top = 31, bottom = 235,              -- the tap targets for the four books
        x = 20, right = fromRight(34), step = 126, y = 37, w = 104, h_cover = 150,
        title = { size = 12, baseline = baselineOf(193, 12) },
        meter_y = 217,
        new_size = 11,
    },
    -- A row: its rule at its top (where a block is above it on the page), then the row,
    -- `inset` under the rule. The last row on a page closes with a rule under it.
    rows = {
        h = 44, inset = 1,
        label = { size = 16, top = 12 },
        value = { size = 12, right = fromRight(46), top = 14 },
        chevron = { size = 18, x = fromRight(32), top = 8 },
    },
}

local LibraryHomeScreen = InputContainer:extend{
    name = "libraryhome",
    covers_fullscreen = true,
    -- The content: see `setContent`.
    content = nil,
    -- What a tap does: `open(file)`, `search(cell)`, `light(cell)`, `menu(anchor_rect)`,
    -- `developer(anchor_rect)`, `row(id)`.
    actions = nil,
}
LibraryHomeScreen.D = D

-- Home's title, on its bar; a book list that goes back to Home names it so.
LibraryHomeScreen.TITLE = _("Home")

-- The rows that open places, in their order on Home. One row a line: a place is one line
-- here, and `FileManagerLibraryHome:openRow` says what it opens.
LibraryHomeScreen.ROWS = {
    { id = "all_books", text = _("All books") },
    { id = "collections", text = _("Collections") },
    { id = "folders", text = _("Files") },
    { id = "history", text = _("History") },
    { id = "tools", text = _("Tools") },
    { id = "settings", text = _("Settings") },
}

function LibraryHomeScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:isTouchDevice() then
        for event, ges in pairs({ Tap = "tap", Swipe = "swipe", Pan = "pan", PanRelease = "pan_release",
                                  Hold = "hold", HoldRelease = "hold_release" }) do
            self.ges_events[event] = { GestureRange:new{ ges = ges, range = self.dimen } }
        end
    end
    self.top_bar = LibraryTopBar.new{ title = LibraryHomeScreen.TITLE, width = self.dimen.w, home_controls = true }
    local top = LibraryTopBar.height()
    self.body_rect = Geom:new{ x = 0, y = top, w = self.dimen.w, h = self.dimen.h - top }
    self.list = ScrollList.new({}, function(_, pos) self:tapBody(pos) end, {
        row_h = self.body_rect.h,
        top_pad = 0,
        per_page = 1,
        paint_row = function(bb, _page, _rect, k) self:paintPage(bb, k) end,
    })
    self.list.page = self -- the list asks this screen to refresh(rect)
    self.list:layout(self.body_rect)
    self:setContent(self.content or {})
end

--[[--
What the home shows. Home shows the page it was on, or its first page with `first_page`.

@param content table: `now` (a book: { file, title, authors, percent, page, pages,
  status, detail, cover_bb }, or nil), `recent` (up to four such books), `counts`
  ({ all_books = n, collections = n }).
]]
function LibraryHomeScreen:setContent(content, first_page)
    self:freeContent()
    self.content = content
    self.covers = {}
    local now = content.now
    if now then
        local c = D.now.cover
        self.covers.now = LibraryPieces.coverBox(now.cover_bb, px(c.w), px(c.h))
    end
    self.covers.recent = {}
    for i, book in ipairs(content.recent or {}) do
        self.covers.recent[i] = LibraryPieces.coverBox(book.cover_bb, px(D.recent.w), px(D.recent.h_cover))
    end
    self:repage(first_page and 1 or self.list.first)
end

-- The blocks -------------------------------------------------------------------

--- Home's blocks, top to bottom: `{ kind = "now" }`, `{ kind = "recent" }`, then a
-- `{ kind = "row", row = ROWS[i], index = i }` for each row.
function LibraryHomeScreen.blocks()
    local blocks = { { kind = "now" }, { kind = "recent" } }
    for i, row in ipairs(LibraryHomeScreen.ROWS) do
        table.insert(blocks, { kind = "row", row = row, index = i })
    end
    return blocks
end

--- A block's height, in screen px.
function LibraryHomeScreen.heightOf(block)
    if block.kind == "now" then return px(D.now.h) end
    if block.kind == "recent" then return px(D.recent.h) end
    return px(D.rows.h)
end

--[[--
Break `blocks` into pages of whole blocks, each no taller than `room` px:
`{ { first = i, last = j }, ... }`, as the Files listing pages its rows.
]]
function LibraryHomeScreen.paginate(blocks, room)
    local pages = {}
    local first, used = 1, 0
    for i, block in ipairs(blocks) do
        local h = LibraryHomeScreen.heightOf(block)
        if used > 0 and used + h > room then
            table.insert(pages, { first = first, last = i - 1 })
            first, used = i, 0
        end
        used = used + h
    end
    if #blocks >= first then table.insert(pages, { first = first, last = #blocks }) end
    return pages
end

-- Lay the blocks out in pages again, showing page `page` (or the last there is).
function LibraryHomeScreen:repage(page)
    self.blocks = LibraryHomeScreen.blocks()
    self.pages = LibraryHomeScreen.paginate(self.blocks, self.body_rect.h)
    self.list:setRows(self.pages)
    self.list.first = math.max(1, math.min(#self.pages, page or 1))
end

--- The page on screen, and how many there are.
function LibraryHomeScreen:pageIndex() return self.list.first end
function LibraryHomeScreen:pageCount() return #self.pages end

--- Show Home's first page, repainting the body if it moved.
function LibraryHomeScreen:firstPage()
    self.list.control_shown = false
    if self.list.first ~= 1 then
        self.list.first = 1
        self:refresh(self.body_rect)
    end
end

--- The blocks of page `k` (default: the page on screen), each with its screen rect:
-- `{ { i, block, rect }, ... }`.
function LibraryHomeScreen:placed(k)
    local page = self.pages[k or self.list.first]
    local out = {}
    local y = self.body_rect.y
    for i = page.first, page.last do
        local block = self.blocks[i]
        local h = LibraryHomeScreen.heightOf(block)
        table.insert(out, { i = i, block = block, rect = Geom:new{ x = 0, y = y, w = self.dimen.w, h = h } })
        y = y + h
    end
    return out
end

-- The block on screen of `kind` (and row `index`), with its rect.
function LibraryHomeScreen:placedBlock(kind, index)
    for _, p in ipairs(self:placed()) do
        if p.block.kind == kind and (not index or p.block.index == index) then return p end
    end
end

--- The tap target of row `i` (of `ROWS`) if it is on the page on screen, in screen px.
function LibraryHomeScreen:rowRect(i)
    local p = self:placedBlock("row", i)
    if not p then return nil end
    return Geom:new{ x = 0, y = p.rect.y + px(D.rows.inset), w = self.dimen.w, h = px(D.rows.h) }
end

--- The block for the book being read (its tap target, and its grey "opening" state),
-- if it is on the page on screen.
function LibraryHomeScreen:nowRegion()
    local p = self:placedBlock("now")
    if not p then return nil end
    return Geom:new{ x = 0, y = p.rect.y + px(D.now.top), w = self.dimen.w, h = px(D.now.bottom) - px(D.now.top) }
end

-- Where each part a tap can reach on the page on screen is, in screen px.
function LibraryHomeScreen:targets()
    local t = {}
    if self.content.now then t.now = self:nowRegion() end
    local recent = self:placedBlock("recent")
    if recent then
        local count, step = self:recentShape()
        for i = 1, count do
            local x = px(D.recent.x + (i - 1) * step)
            t["recent" .. i] = Geom:new{ x = x - px(4), y = recent.rect.y + px(D.recent.top), w = px(D.recent.w) + px(8),
                h = px(D.recent.bottom) - px(D.recent.top) }
        end
    end
    for i, row in ipairs(LibraryHomeScreen.ROWS) do
        t["row_" .. row.id] = self:rowRect(i)
    end
    return t
end

-- Painting -----------------------------------------------------------------------

function LibraryHomeScreen:paintTo(bb, x, y)
    if self.on_before_paint then self.on_before_paint() end
    local w = self.dimen.w
    bb:paintRect(0, 0, w, self.dimen.h, colour.paper)
    self.list:paintTo(bb)
    self.list:paintOver(bb)
    self.top_bar:paintTo(bb)
end

--- Repaint part of the home, refreshing only `rect` (the scroll list asks this).
function LibraryHomeScreen:refresh(rect)
    UIManager:setDirty(self, "ui", rect)
end

-- Paint the block `block`, its top at `top`; `above`: whether a block is above it on
-- the page; `closes`: whether it is the page's last.
function LibraryHomeScreen:paintBlock(bb, block, top, above, closes)
    if block.kind == "now" then return self:paintNow(bb, top) end
    if block.kind == "recent" then return self:paintRecent(bb, top) end
    self:paintRow(bb, block, top, above, closes)
end

--[[--
A page: its blocks one under another from the top of the body, and, where it leaves
room enough under its last block and another page follows, that page's first block
cut off at the screen's foot.
]]
function LibraryHomeScreen:paintPage(bb, k)
    local placed = self:placed(k)
    for n, p in ipairs(placed) do
        self:paintBlock(bb, p.block, p.rect.y, n > 1, n == #placed)
    end
    local cut = self:cutBlock(k)
    if cut then
        local edge = math.min(bb:getHeight(), self.body_rect.y + self.body_rect.h)
        local view = bb:viewport(0, 0, bb:getWidth(), edge)
        self:paintBlock(view, cut.block, cut.rect.y, true, false)
    end
end

--- The cut of the next page's first block under page `k` (default: the page on screen),
-- with its rect, or nil: on the last page, or where less than the scroll list's
-- `D.cut.min_room` of it would show.
function LibraryHomeScreen:cutBlock(k)
    k = k or self.list.first
    local next_page = self.pages[k + 1]
    if not next_page then return nil end
    local placed = self:placed(k)
    local last = placed[#placed]
    local y = last.rect.y + last.rect.h
    local bottom = self.body_rect.y + self.body_rect.h
    if bottom - y < px(ScrollList.D.cut.min_room) then return nil end
    local block = self.blocks[next_page.first]
    return { block = block, rect = Geom:new{ x = 0, y = y, w = self.dimen.w, h = bottom - y } }
end

local function label(bb, str, baseline)
    local widget = LibraryPieces.text(str, face(font.semibold, D.label_size), colour.value)
    LibraryPieces.paintAtBaseline(bb, widget, px(D.left), baseline)
    widget:free()
end

-- The book being read, its block's top at `top` (screen px).
function LibraryHomeScreen:paintNow(bb, top)
    local now = self.content.now
    local n = D.now
    if self.opening == "now" then
        bb:paintRect(0, top + px(n.top), self.dimen.w, px(n.bottom) - px(n.top), colour.active)
    end
    label(bb, _("READING NOW"), top + px(n.label_baseline))
    bb:paintRect(px(D.left), top + px(n.rule), px(D.right) - px(D.left), line(1), colour.rule)
    if not now then
        local widget = LibraryPieces.text(_("Books you open appear here."), face(font.regular, n.empty.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, widget, px(D.left), top + px(n.empty.baseline))
        widget:free()
        return
    end
    self.covers.now:paintTo(bb, px(n.cover.x), top + px(n.cover.y))
    local tx = px(n.text_x)
    local max_w = px(D.right) - tx
    local pieces = {
        { now.title, font.bold, n.title, colour.ink },
        { now.authors, font.regular, n.author, colour.value },
        { now.detail, font.regular, n.detail, colour.ink },
    }
    for _, p in ipairs(pieces) do
        if p[1] and p[1] ~= "" then
            local widget = LibraryPieces.text(p[1], face(p[2], p[3].size), p[4], max_w)
            LibraryPieces.paintAtBaseline(bb, widget, tx, top + px(p[3].baseline))
            widget:free()
        end
    end
    LibraryPieces.paintMeter(bb, tx, top + px(n.meter.y), px(n.meter.right) - tx, now.percent or 0)
    local pages
    if self.opening == "now" then
        pages = _("Opening")
    elseif now.page and now.pages then
        pages = T(_("%1 of %2"), now.page, now.pages)
    end
    if pages then
        local widget = LibraryPieces.text(pages, face(font.regular, n.pages.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, widget, tx, top + px(n.pages.baseline))
        widget:free()
    end
end

--[[--
How many of the recent books show, and the design units from one to the next. The count
gives first: up to four places fit at the design's spacing between `x` and `right`, and
the books fill them from the left; then the spacing, so the places reach `right`. On a
screen with fewer units across the last place goes; with more, the four spread out. On
the Clara BW at its default scale: four places, 126 apart.
]]
function LibraryHomeScreen:recentShape()
    local r = D.recent
    local room = DesignTokens.screenW() - r.right.from_right - r.x
    local places = DesignTokens.fit(room, r.w, r.step, 1, 4)
    local step = places > 1 and (room - r.w) / (places - 1) or r.step
    return math.min(places, #(self.content.recent or {})), step
end

-- The recent books, their block's top at `top` (screen px).
function LibraryHomeScreen:paintRecent(bb, top)
    local r = D.recent
    label(bb, _("RECENT"), top + px(r.label_baseline))
    local count, step = self:recentShape()
    for i = 1, count do
        local book = self.content.recent[i]
        local x = px(r.x + (i - 1) * step)
        if self.opening == "recent" .. i then
            bb:paintRect(x - px(4), top + px(r.top), px(r.w) + px(8), px(r.bottom) - px(r.top), colour.active)
        end
        self.covers.recent[i]:paintTo(bb, x, top + px(r.y))
        local title = LibraryPieces.text(book.title, face(font.semibold, r.title.size), colour.ink, px(r.w))
        LibraryPieces.paintAtBaseline(bb, title, x, top + px(r.title.baseline))
        title:free()
        if self.opening == "recent" .. i then
            local widget = LibraryPieces.text(_("Opening"), face(font.regular, r.new_size), colour.value)
            LibraryPieces.paintAtBaseline(bb, widget, x, top + px(r.meter_y) + px(4))
            widget:free()
        elseif book.status == "new" then
            local widget = LibraryPieces.text(_("New"), face(font.regular, r.new_size), colour.value)
            LibraryPieces.paintAtBaseline(bb, widget, x, top + px(r.meter_y) + px(4))
            widget:free()
        else
            LibraryPieces.paintMeter(bb, x, top + px(r.meter_y), px(r.w), book.percent or 0)
        end
    end
end

--[[--
A row, its block's top at `top` (screen px): the rule at its top where a block is above
it on the page (`above`), its label, its count, its chevron; the rule under it where it
closes the page (`closes`). Every row is the same kind of row: nothing sets one apart.
Lit (the dotted fill) from the tap until what it opens is drawn.
]]
function LibraryHomeScreen:paintRow(bb, block, top, above, closes)
    local rows = D.rows
    local row = block.row
    local left, right = px(D.left), px(D.right)
    local y = top + px(rows.inset)
    if self.lit_row == row.id then
        DesignTokens.paintActiveFill(bb, 0, y, px(D.fill_right), px(rows.h) - line(1))
    end
    if above then bb:paintRect(left, top, right - left, line(1), colour.rule) end
    local text = LibraryPieces.text(row.text, face(font.regular, rows.label.size))
    LibraryPieces.paintAtBaseline(bb, text, left, y + px(baselineOf(rows.label.top, rows.label.size)))
    text:free()
    local count = (self.content.counts or {})[row.id]
    if count then
        local value = LibraryPieces.text(tostring(count), face(font.italic, rows.value.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, value, px(rows.value.right) - value:getWidth(),
            y + px(baselineOf(rows.value.top, rows.value.size)))
        value:free()
    end
    local chevron = LibraryPieces.text("›", face(font.regular, rows.chevron.size))
    LibraryPieces.paintAtBaseline(bb, chevron, px(rows.chevron.x), y + px(baselineOf(rows.chevron.top, rows.chevron.size)))
    chevron:free()
    if closes then bb:paintRect(left, top + px(rows.h), right - left, line(1), colour.rule) end
end

-- Taps and gestures ----------------------------------------------------------------

function LibraryHomeScreen:onTap(_, ges)
    local pos = ges.pos
    local bar = self.top_bar.cells
    if bar.search:contains(pos) then
        self.actions.search(bar.search)
        return true
    end
    if bar.light:contains(pos) then
        -- As in the reading bars: without a light the sun is dim and does nothing.
        if self.actions.light and Device:hasFrontlight() then self.actions.light(bar.light) end
        return true
    end
    if bar.dots:contains(pos) then
        self.actions.menu(bar.dots)
        return true
    end
    if bar.dev and bar.dev:contains(pos) and self.actions.developer then
        self.actions.developer(bar.dev)
        return true
    end
    -- The body: the scroll list's bar and control first, then the blocks (tapBody).
    if self.body_rect:contains(pos) then self.list:onTap(pos) end
    return true
end

-- A tap on the page on screen: a block's part, or the cut of the next page's first block.
function LibraryHomeScreen:tapBody(pos)
    for name, rect in pairs(self:targets()) do
        if rect:contains(pos) then
            if name == "now" then
                self.actions.open(self.content.now.file, "now")
            elseif name:match("^recent") then
                local i = tonumber(name:match("%d+"))
                self.actions.open(self.content.recent[i].file, name)
            else
                local id = (name:gsub("^row_", ""))
                self:litRow(id, rect)
                self.actions.row(id)
            end
            return true
        end
    end
    local cut = self:cutBlock()
    if cut and cut.rect:contains(pos) then self.list:turn(1) end
    return true
end

-- Light row `id` (its dotted fill) at the tap, before what it opens is built (lean 7).
function LibraryHomeScreen:litRow(id, rect)
    if not UIManager:isWidgetShown(self) then return end
    self.lit_row = id
    UIManager:setDirty(self, "fast", rect)
    UIManager:forceRePaint()
    self.lit_row = nil
    UIManager:setDirty(self, "ui", rect)
end

-- Swipes and drags on the body go to the scroll list: up or down turns the page, a drag
-- on its bar moves the handle.
function LibraryHomeScreen:onSwipe(_, ges)
    if self.body_rect:contains(ges.pos) then self.list:onSwipe(ges) end
    return true
end

function LibraryHomeScreen:onPan(_, ges)
    if self.body_rect:contains(ges.start_pos or ges.pos) then self.list:onPan(ges) end
    return true
end

function LibraryHomeScreen:onPanRelease(_, ges)
    self.list:onPanRelease(ges)
    return true
end

function LibraryHomeScreen:onHold(_, ges)
    if self.body_rect:contains(ges.pos) then self.list:onHold(ges) end
    return true
end

function LibraryHomeScreen:onHoldRelease(_, ges)
    self.list:onHoldRelease(ges)
    return true
end

--- Draw the tapped book as opening (grey, "Opening"), refreshing only its block.
function LibraryHomeScreen:showOpening(which)
    self.opening = which
    local region
    if which == "now" then
        region = self:nowRegion()
    else
        region = self:targets()[which]
    end
    if region then UIManager:setDirty(self, "ui", region) end
    return region
end

-- Mark a top bar control as open while its menu is up, and repaint that cell.
function LibraryHomeScreen:setBarActive(name, on)
    self.top_bar.active[name] = on or nil
    UIManager:setDirty(self, "ui", self.top_bar.cells[name])
end

function LibraryHomeScreen:onShow()
    UIManager:setDirty(self, "ui")
    self.top_bar:startClock(function() return UIManager:isWidgetShown(self) end,
        function(rect) UIManager:setDirty(self, "ui", rect) end)
end

function LibraryHomeScreen:freeContent()
    if not self.covers then return end
    if self.covers.now then self.covers.now:free() end
    for _, box in ipairs(self.covers.recent or {}) do box:free() end
    self.covers = nil
end

function LibraryHomeScreen:onCloseWidget()
    self.top_bar:stopClock()
    self:freeContent()
    self.list:free()
    self.top_bar:free()
    if self.on_close then self.on_close() end
end

--- The screen y a toast floats under: the top bar's line.
function LibraryHomeScreen:toastTop()
    return LibraryTopBar.lineBottom()
end

return LibraryHomeScreen
