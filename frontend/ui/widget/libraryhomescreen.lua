--[[--
The library home: the one place the new interface starts, and where leaving a book
goes. A top bar ("Home", search, the sun, dots, battery, clock); the book being read, which
one tap continues; the next four recent books; then four rows that go deeper: All
books, Collections, Files (the file browser), History. The bar's right end is every
bar's: the dots, whose menu holds the main menu's rows, a small battery and a small
clock; and, on Home's bar alone, search and the sun left of the dots.

The screen draws what it is given and says what was tapped; the file browser module
(@{apps.filemanager.filemanagerlibraryhome}) fills it in and acts.

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.libraryhomescreen
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local LibraryPieces = require("ui/widget/librarypieces")
local LibraryTopBar = require("ui/widget/librarytopbar")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("gettext")
local Screen = Device.screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The home, as drawn at 536 x 724 (design units).
local D = {
    left = 20, right = 516,
    label_size = 11,
    now = {
        label_baseline = baselineOf(84, 11),
        top = 70, bottom = 298,              -- the tap target for "continue"
        cover = { x = 20, y = 106, w = 120, h = 172 },
        text_x = 160,
        title = { size = 22, baseline = baselineOf(112, 22) },
        author = { size = 14, baseline = baselineOf(144, 14) },
        detail = { size = 13, baseline = baselineOf(196, 13) }, -- a line about the place in the book
        meter = { y = 228, w = 300 },
        pages = { size = 12, baseline = baselineOf(240, 12) },
        empty = { size = 14, baseline = baselineOf(150, 14) },
    },
    rule_1 = 298,
    recent = {
        label_baseline = baselineOf(314, 11),
        top = 330, bottom = 534,             -- the tap targets for the four books
        x = 20, step = 126, y = 336, w = 104, h = 150,
        title = { size = 12, baseline = baselineOf(492, 12) },
        meter_y = 516,
        new_size = 11,
    },
    rows = {
        top = 541, h = 44,
        label = { size = 16, top = 12 },
        value = { size = 12, right = 490, top = 14 },
        chevron = { size = 18, x = 504, top = 8 },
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

-- Home's title, on its bar; a book list that goes back to Home names it so.
LibraryHomeScreen.TITLE = _("Home")

LibraryHomeScreen.ROWS = {
    { id = "all_books", text = _("All books") },
    { id = "collections", text = _("Collections") },
    { id = "folders", text = _("Files") },
    { id = "history", text = _("History") },
}

function LibraryHomeScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:isTouchDevice() then
        self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = self.dimen } }
    end
    self.top_bar = LibraryTopBar.new{ title = LibraryHomeScreen.TITLE, width = self.dimen.w, home_controls = true }
    self:setContent(self.content or {})
end

--[[--
What the home shows.

@param content table: `now` (a book: { file, title, authors, percent, page, pages,
  status, detail, cover_bb }, or nil), `recent` (up to four such books), `counts`
  ({ all_books = n, collections = n }).
]]
function LibraryHomeScreen:setContent(content)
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
        self.covers.recent[i] = LibraryPieces.coverBox(book.cover_bb, px(D.recent.w), px(D.recent.h))
    end
end

-- Where each part a tap can reach is, in screen px.
function LibraryHomeScreen:targets()
    local t = {}
    if self.content.now then
        t.now = Geom:new{ x = 0, y = px(D.now.top), w = self.dimen.w, h = px(D.now.bottom) - px(D.now.top) }
    end
    for i in ipairs(self.content.recent or {}) do
        local x = px(D.recent.x + (i - 1) * D.recent.step)
        t["recent" .. i] = Geom:new{ x = x - px(4), y = px(D.recent.top), w = px(D.recent.w) + px(8),
            h = px(D.recent.bottom) - px(D.recent.top) }
    end
    for i, row in ipairs(LibraryHomeScreen.ROWS) do
        t["row_" .. row.id] = self:rowRect(i)
    end
    return t
end

function LibraryHomeScreen:rowRect(i)
    return Geom:new{ x = 0, y = px(D.rows.top) + (i - 1) * px(D.rows.h), w = self.dimen.w, h = px(D.rows.h) }
end

--- The block for the book being read (for a grey "opening" state).
function LibraryHomeScreen:nowRegion()
    return Geom:new{ x = 0, y = px(D.now.top), w = self.dimen.w, h = px(D.now.bottom) - px(D.now.top) }
end

function LibraryHomeScreen:paintTo(bb, x, y)
    if self.on_before_paint then self.on_before_paint() end
    local w = self.dimen.w
    bb:paintRect(0, 0, w, self.dimen.h, colour.paper)
    self:paintNow(bb)
    bb:paintRect(px(D.left), px(D.rule_1), px(D.right) - px(D.left), line(1), colour.rule)
    self:paintRecent(bb)
    self:paintRows(bb)
    self.top_bar:paintTo(bb)
end

local function label(bb, str, baseline)
    local widget = LibraryPieces.text(str, face(font.semibold, D.label_size), colour.value)
    LibraryPieces.paintAtBaseline(bb, widget, px(D.left), px(baseline))
    widget:free()
end

function LibraryHomeScreen:paintNow(bb)
    local now = self.content.now
    local n = D.now
    if self.opening == "now" then
        bb:paintRect(0, px(n.top), self.dimen.w, px(n.bottom) - px(n.top), colour.active)
    end
    label(bb, _("READING NOW"), n.label_baseline)
    if not now then
        local widget = LibraryPieces.text(_("Books you open appear here."), face(font.regular, n.empty.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, widget, px(D.left), px(n.empty.baseline))
        widget:free()
        return
    end
    self.covers.now:paintTo(bb, px(n.cover.x), px(n.cover.y))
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
            LibraryPieces.paintAtBaseline(bb, widget, tx, px(p[3].baseline))
            widget:free()
        end
    end
    LibraryPieces.paintMeter(bb, tx, px(n.meter.y), px(n.meter.w), now.percent or 0)
    local pages
    if self.opening == "now" then
        pages = _("Opening")
    elseif now.page and now.pages then
        pages = T(_("%1 of %2"), now.page, now.pages)
    end
    if pages then
        local widget = LibraryPieces.text(pages, face(font.regular, n.pages.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, widget, tx, px(n.pages.baseline))
        widget:free()
    end
end

function LibraryHomeScreen:paintRecent(bb)
    local r = D.recent
    label(bb, _("RECENT"), r.label_baseline)
    for i, book in ipairs(self.content.recent or {}) do
        local x = px(r.x + (i - 1) * r.step)
        if self.opening == "recent" .. i then
            bb:paintRect(x - px(4), px(r.top), px(r.w) + px(8), px(r.bottom) - px(r.top), colour.active)
        end
        self.covers.recent[i]:paintTo(bb, x, px(r.y))
        local title = LibraryPieces.text(book.title, face(font.semibold, r.title.size), colour.ink, px(r.w))
        LibraryPieces.paintAtBaseline(bb, title, x, px(r.title.baseline))
        title:free()
        if self.opening == "recent" .. i then
            local widget = LibraryPieces.text(_("Opening"), face(font.regular, r.new_size), colour.value)
            LibraryPieces.paintAtBaseline(bb, widget, x, px(r.meter_y) + px(4))
            widget:free()
        elseif book.status == "new" then
            local widget = LibraryPieces.text(_("New"), face(font.regular, r.new_size), colour.value)
            LibraryPieces.paintAtBaseline(bb, widget, x, px(r.meter_y) + px(4))
            widget:free()
        else
            LibraryPieces.paintMeter(bb, x, px(r.meter_y), px(r.w), book.percent or 0)
        end
    end
end

function LibraryHomeScreen:paintRows(bb)
    local rows = D.rows
    local counts = self.content.counts or {}
    local left, right = px(D.left), px(D.right)
    for i, row in ipairs(LibraryHomeScreen.ROWS) do
        local rect = self:rowRect(i)
        bb:paintRect(left, rect.y - line(1), right - left, line(1), colour.rule)
        local text = LibraryPieces.text(row.text, face(font.regular, rows.label.size))
        LibraryPieces.paintAtBaseline(bb, text, left, rect.y + px(baselineOf(rows.label.top, rows.label.size)))
        text:free()
        local count = counts[row.id]
        if count then
            local value = LibraryPieces.text(tostring(count), face(font.italic, rows.value.size), colour.value)
            LibraryPieces.paintAtBaseline(bb, value, px(rows.value.right) - value:getWidth(),
                rect.y + px(baselineOf(rows.value.top, rows.value.size)))
            value:free()
        end
        local chevron = LibraryPieces.text("›", face(font.regular, rows.chevron.size))
        LibraryPieces.paintAtBaseline(bb, chevron, px(rows.chevron.x), rect.y + px(baselineOf(rows.chevron.top, rows.chevron.size)))
        chevron:free()
    end
    local last = self:rowRect(#LibraryHomeScreen.ROWS)
    bb:paintRect(left, last.y + last.h - line(1), right - left, line(1), colour.rule)
end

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
    for name, rect in pairs(self:targets()) do
        if rect:contains(pos) then
            if name == "now" then
                self.actions.open(self.content.now.file, "now")
            elseif name:match("^recent") then
                local i = tonumber(name:match("%d+"))
                self.actions.open(self.content.recent[i].file, name)
            else
                self.actions.row((name:gsub("^row_", "")))
            end
            return true
        end
    end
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
    self.top_bar:free()
    if self.on_close then self.on_close() end
end

--- The screen y a toast floats under: the top bar's line.
function LibraryHomeScreen:toastTop()
    return LibraryTopBar.lineBottom()
end

return LibraryHomeScreen
