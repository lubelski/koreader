--[[--
The list of books ("All books"): a row per book with its cover, title, author, and
how far along it is (a meter and a percentage) or "New". Words across the top filter
by status: Reading, New, Finished, All. The dots on each row open the book's
actions; a tap on the row opens the book. Rows keep their places from page to page.

The screen draws what it is given and says what was tapped; the file browser module
(@{apps.filemanager.filemanagerlibraryhome}) fills it in and acts.

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.librarybooklistscreen
]]

local BookList = require("ui/widget/booklist")
local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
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

-- The list, as drawn at 536 x 724 (design units).
local D = {
    left = 20, right = 516,
    filters = {
        top = 70, bottom = 116,                  -- the tap band
        first_x = 20, step = 96,                 -- where each word starts
        size = 14, baseline = baselineOf(83, 14),
        pill = { dx = -10, y = 76, w = 86, h = 30, corner = 8 },
    },
    rule_y = 116,
    rows = {
        top = 122, h = 82, per_page = 7,
        cover = { x = 20, dy = 6, w = 46, h = 68 },
        text_x = 82,
        title = { size = 16, dy = baselineOf(12, 16) },
        author = { size = 12, dy = baselineOf(35, 12) },
        meter = { dy = 62, w = 180 },
        progress = { x = 274, size = 12, dy = baselineOf(54, 12) },
        dots = { cell_x = 468, cell_dy = 16, cell_w = 44, cell_h = 40, icon_w = 18, icon_h = 4, corner = 8 },
        rule_x = 82,
    },
    footer = { size = 12, baseline = baselineOf(702, 12), top = 696 }, -- drawn at 693, over the last rule
}

-- The filters, in the order they read across the top.
local FILTERS = {
    { id = "reading", text = _("Reading") },
    { id = "new", text = _("New") },
    { id = "complete", text = _("Finished") },
    { id = "all", text = _("All") },
}

local LibraryBookListScreen = InputContainer:extend{
    name = "librarybooklist",
    covers_fullscreen = true,
    title = nil,
    books = nil,      -- every book: { file, title, authors, status, percent, ... }
    filter = "all",
    -- What a tap does: `open(book, row_rect)`, `actions(book, dots_rect)`, `back()`,
    -- `menu(dots_rect)`, `search()`, `filterChanged(filter)`, `cover(file)`.
    actions = nil,
}
LibraryBookListScreen.FILTERS = FILTERS

function LibraryBookListScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:isTouchDevice() then
        self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = self.dimen } }
        self.ges_events.Hold = { GestureRange:new{ ges = "hold", range = self.dimen } }
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    end
    self.top_bar = LibraryTopBar.new{ title = self.title or _("All books"), width = self.dimen.w, show_back = true }
    self.dots_icon = IconWidget:new{ file = "resources/icons/library/dots-grey.svg",
        width = px(D.rows.dots.icon_w), height = px(D.rows.dots.icon_h), alpha = true }
    self.page = 1
    self:setBooks(self.books or {})
end

--- The books matching a filter, in list order.
function LibraryBookListScreen.matching(books, filter)
    local shown = {}
    for _, book in ipairs(books) do
        if filter == "all" or book.status == filter then table.insert(shown, book) end
    end
    return shown
end

function LibraryBookListScreen:setBooks(books)
    self.books = books
    self.shown = LibraryBookListScreen.matching(books, self.filter)
    self.page_count = math.max(1, math.ceil(#self.shown / D.rows.per_page))
    self.page = math.max(1, math.min(self.page or 1, self.page_count))
    self:loadCovers()
end

function LibraryBookListScreen:setFilter(filter)
    self.filter = filter
    self.page = 1
    self:setBooks(self.books)
end

function LibraryBookListScreen:pageBooks()
    local first = (self.page - 1) * D.rows.per_page
    local books = {}
    for i = first + 1, math.min(#self.shown, first + D.rows.per_page) do table.insert(books, self.shown[i]) end
    return books
end

-- Covers for the rows on this page only.
function LibraryBookListScreen:loadCovers()
    self:freeCovers()
    self.covers = {}
    local r = D.rows.cover
    for i, book in ipairs(self:pageBooks()) do
        local bb = self.actions and self.actions.cover and self.actions.cover(book.file)
        self.covers[i] = { bb = bb, box = LibraryPieces.coverBox(bb, px(r.w), px(r.h)) }
    end
end

function LibraryBookListScreen:freeCovers()
    for _, c in ipairs(self.covers or {}) do
        c.box:free()
        if c.bb then c.bb:free() end
    end
    self.covers = nil
end

function LibraryBookListScreen:rowRect(slot)
    return Geom:new{ x = 0, y = px(D.rows.top) + (slot - 1) * px(D.rows.h), w = self.dimen.w, h = px(D.rows.h) }
end

function LibraryBookListScreen:dotsRect(slot)
    local d = D.rows.dots
    local row = self:rowRect(slot)
    return Geom:new{ x = px(d.cell_x), y = row.y + px(d.cell_dy), w = px(d.cell_w), h = px(d.cell_h) }
end

function LibraryBookListScreen:filterRect(i)
    local f = D.filters
    local x = px(f.first_x + (i - 1) * f.step + f.pill.dx)
    return Geom:new{ x = x, y = px(f.top), w = px(f.step), h = px(f.bottom) - px(f.top) }
end

--- The slot (row place on this page) of a book, if shown.
function LibraryBookListScreen:slotOf(file)
    for i, book in ipairs(self:pageBooks()) do
        if book.file == file then return i end
    end
end

function LibraryBookListScreen:paintTo(bb, x, y)
    if self.on_before_paint then self.on_before_paint() end
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, colour.paper)
    self:paintFilters(bb)
    bb:paintRect(0, px(D.rule_y), self.dimen.w, line(1), colour.rule)
    for i, book in ipairs(self:pageBooks()) do self:paintRow(bb, i, book) end
    if #self.shown == 0 then
        local empty = LibraryPieces.text(_("No books here."), face(font.regular, 14), colour.value)
        LibraryPieces.paintAtBaseline(bb, empty, px(D.left), px(D.rows.top) + px(baselineOf(20, 14)))
        empty:free()
    end
    if self.page_count > 1 then
        local footer = LibraryPieces.text(T(_("%1 of %2"), self.page, self.page_count),
            face(font.regular, D.footer.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, footer, math.floor((self.dimen.w - footer:getWidth()) / 2), px(D.footer.baseline))
        footer:free()
    end
    self.top_bar:paintTo(bb)
end

function LibraryBookListScreen:paintFilters(bb)
    local f = D.filters
    for i, filter in ipairs(FILTERS) do
        local word_x = px(f.first_x + (i - 1) * f.step)
        if filter.id == self.filter then
            local pill = f.pill
            local px_x, px_y = word_x + px(pill.dx), px(pill.y)
            bb:paintRoundedRect(px_x, px_y, px(pill.w), px(pill.h), colour.active, px(pill.corner))
            bb:paintBorder(px_x, px_y, px(pill.w), px(pill.h), line(1), colour.ink, px(pill.corner))
        end
        -- State never changes weight: every word is in the same face.
        local word = LibraryPieces.text(filter.text, face(font.regular, f.size))
        LibraryPieces.paintAtBaseline(bb, word, word_x, px(f.baseline))
        word:free()
    end
end

-- What the progress line says: a percentage, or a word for a book with no place yet.
function LibraryBookListScreen.progressText(book)
    if book.opening then return _("Opening") end
    if book.status == "new" then return _("New") end
    if book.status == "complete" then return BookList.getBookStatusString("complete", false, true) end
    if book.status == "abandoned" then return BookList.getBookStatusString("abandoned", false, true) end
    if book.percent then return string.format("%d%%", math.floor(book.percent * 100 + 0.5)) end
    return ""
end

function LibraryBookListScreen:paintRow(bb, slot, book)
    local r = D.rows
    local row = self:rowRect(slot)
    if book.opening or self.active_file == book.file then
        bb:paintRect(0, row.y, self.dimen.w, row.h, colour.active)
    end
    self.covers[slot].box:paintTo(bb, px(r.cover.x), row.y + px(r.cover.dy))
    local tx = px(r.text_x)
    local text_w = px(r.dots.cell_x) - tx - px(8)
    local title = LibraryPieces.text(book.title, face(font.semibold, r.title.size), colour.ink, text_w)
    LibraryPieces.paintAtBaseline(bb, title, tx, row.y + px(r.title.dy))
    title:free()
    if book.authors and book.authors ~= "" then
        local author = LibraryPieces.text(book.authors, face(font.regular, r.author.size), colour.value, text_w)
        LibraryPieces.paintAtBaseline(bb, author, tx, row.y + px(r.author.dy))
        author:free()
    end
    local progress = LibraryBookListScreen.progressText(book)
    local progress_x = px(r.progress.x)
    if book.status == "new" and not book.opening then
        progress_x = tx -- "New" stands where the meter would
    else
        LibraryPieces.paintMeter(bb, tx, row.y + px(r.meter.dy), px(r.meter.w),
            book.status == "complete" and 1 or (book.percent or 0))
    end
    if progress ~= "" then
        local widget = LibraryPieces.text(progress, face(font.regular, r.progress.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, widget, progress_x, row.y + px(r.progress.dy))
        widget:free()
    end
    local dots = self:dotsRect(slot)
    if self.active_file == book.file then
        local corner = px(r.dots.corner)
        bb:paintRoundedRect(dots.x, dots.y, dots.w, dots.h, colour.active, corner)
        bb:paintBorder(dots.x, dots.y, dots.w, dots.h, line(1), colour.ink, corner)
    end
    local size = self.dots_icon:getSize()
    self.dots_icon:paintTo(bb, dots.x + math.floor((dots.w - size.w) / 2), dots.y + math.floor((dots.h - size.h) / 2))
    bb:paintRect(px(r.rule_x), row.y + row.h, px(D.right) - px(r.rule_x), line(1), colour.rule)
end

--- The region of a row, for a refresh of that row alone.
function LibraryBookListScreen:rowRegion(slot)
    local row = self:rowRect(slot)
    row.h = row.h + line(1)
    return row
end

function LibraryBookListScreen:refreshRow(slot)
    UIManager:setDirty(self, "ui", self:rowRegion(slot))
end

function LibraryBookListScreen:turnPage(step)
    local page = self.page + step
    if page < 1 then page = self.page_count elseif page > self.page_count then page = 1 end
    if page == self.page then return end
    self.page = page
    self:loadCovers()
    UIManager:setDirty(self, "ui", Geom:new{ x = 0, y = px(D.rows.top), w = self.dimen.w,
        h = self.dimen.h - px(D.rows.top) })
end

function LibraryBookListScreen:onTap(_, ges)
    local pos = ges.pos
    local bar = self.top_bar.cells
    if bar.back:contains(pos) then return self.actions.back() or true end
    if bar.search:contains(pos) then return self.actions.search() or true end
    if bar.light:contains(pos) then
        if self.actions.light and Device:hasFrontlight() then self.actions.light(bar.light) end
        return true
    end
    if bar.dots:contains(pos) then return self.actions.menu(bar.dots) or true end
    if bar.dev and bar.dev:contains(pos) and self.actions.developer then
        return self.actions.developer(bar.dev) or true
    end
    for i, filter in ipairs(FILTERS) do
        if self:filterRect(i):contains(pos) then
            if filter.id ~= self.filter then
                self:setFilter(filter.id)
                if self.actions.filterChanged then self.actions.filterChanged(filter.id) end
                UIManager:setDirty(self, "ui", Geom:new{ x = 0, y = px(D.filters.top), w = self.dimen.w,
                    h = self.dimen.h - px(D.filters.top) })
            end
            return true
        end
    end
    for slot, book in ipairs(self:pageBooks()) do
        if self:dotsRect(slot):contains(pos) then
            self.actions.actions(book, self:dotsRect(slot), slot)
            return true
        end
        if self:rowRect(slot):contains(pos) then
            self.actions.open(book, slot)
            return true
        end
    end
    if pos.y >= px(D.footer.top) and self.page_count > 1 then
        -- The footer: the left third goes back a page, the rest forward.
        self:turnPage(pos.x < self.dimen.w / 3 and -1 or 1)
    end
    return true
end

-- A long-press on a row is a shortcut to the same actions as its dots.
function LibraryBookListScreen:onHold(_, ges)
    for slot, book in ipairs(self:pageBooks()) do
        if self:rowRect(slot):contains(ges.pos) then
            self.actions.actions(book, self:dotsRect(slot), slot)
            return true
        end
    end
    return true
end

function LibraryBookListScreen:onSwipe(_, ges)
    if ges.direction == "west" then
        self:turnPage(1)
    elseif ges.direction == "east" then
        self:turnPage(-1)
    end
    return true
end

-- Mark a top bar control as open while its menu is up, and repaint that cell.
function LibraryBookListScreen:setBarActive(name, on)
    self.top_bar.active[name] = on or nil
    UIManager:setDirty(self, "ui", self.top_bar.cells[name])
end

--- Draw a book's row as having its actions open (grey row, grey dots).
function LibraryBookListScreen:setActive(file, slot)
    self.active_file = file
    if slot then self:refreshRow(slot) end
end

--- Draw a book's row as opening: grey, and "Opening" where its progress was.
function LibraryBookListScreen:showOpening(book, slot)
    book.opening = true
    self:refreshRow(slot)
    return self:rowRegion(slot)
end

function LibraryBookListScreen:onShow()
    UIManager:setDirty(self, "ui")
end

function LibraryBookListScreen:onShowingReader()
    UIManager:close(self)
end

function LibraryBookListScreen:onCloseWidget()
    self:freeCovers()
    self.top_bar:free()
    self.dots_icon:free()
    if self.on_close then self.on_close() end
end

--- The screen y a toast floats under: the top bar's line.
function LibraryBookListScreen:toastTop()
    return LibraryTopBar.lineBottom()
end

return LibraryBookListScreen
