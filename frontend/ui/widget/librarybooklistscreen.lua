--[[--
The list of books ("All books"): a row per book with its cover, title, author, and
how far along it is (a meter and a percentage) or "New". Words across the top filter
by status: Reading, New, On hold, Finished, All. The chosen one has an ink bar under
it; every word keeps its face and place whatever is chosen, so a change of filter
moves only the bar. After them, a small chevron opens the collections
(@{ui.widget.collectionfiltermenu}): a collection is a filter too, and once chosen its
name stands on the strip, with the chevron after it. The dots on each row open the book's actions; a tap on the row
opens the book. Rows keep their places from page to page.

The rows scroll a page at a time with the house scroll bar: the list is a
@{ui.widget.scrolllist} with this screen's row painter, so the paging, the thin bar at
rest and the wider control in use are the contents page's own. While a book's actions
are open, only its dots are marked, as an open control in a bar is
(`DesignTokens.paintOpenControl`).

The screen draws what it is given and says what was tapped; the file browser module
(@{apps.filemanager.filemanagerlibraryhome}) fills it in and acts.

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.librarybooklistscreen
]]

local BookList = require("ui/widget/booklist")
local CollectionFilterMenu = require("ui/widget/collectionfiltermenu")
local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LibraryPieces = require("ui/widget/librarypieces")
local LibraryTopBar = require("ui/widget/librarytopbar")
local ScrollList = require("ui/widget/scrolllist")
local UIManager = require("ui/uimanager")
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
        first_x = 20, gap = 30,                  -- the first word's start; from one word's end to the next's start
        size = 14, baseline = baselineOf(83, 14),
        -- Under the chosen word, its foot on the rule: the word plus `reach` at each
        -- end, and never under `min_w`.
        bar = { h = 3, reach = 8, min_w = 40 },
        -- The strip's filters end here (a line and the layout control are to the right).
        stop = 484,
        -- The chevron after the last word: 9 wide, 4.5 high, a 1.5 line, its middle
        -- `mid` above the words' baseline, so it stands level with them.
        chevron = { w = 9, h = 4.5, t = 1.5, mid = 5 },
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
        -- The tap target; open, the open control is centred on it (DesignTokens.paintOpenControl).
        dots = { cell_x = 468, cell_dy = 16, cell_w = 44, cell_h = 40, icon_w = 18, icon_h = 4 },
        rule_x = 82,
    },
}

-- The filters, in the order they read across the top, named as the rest of the
-- library names a group of books by status.
local FILTERS = {}
for i, id in ipairs({ "reading", "new", "abandoned", "complete", "all" }) do
    FILTERS[i] = { id = id, text = BookList.getBookStatusString(id) }
end

-- A collection's filter is its name after this.
local COLLECTION = "collection:"

local LibraryBookListScreen = InputContainer:extend{
    name = "librarybooklist",
    covers_fullscreen = true,
    title = nil,
    books = nil,      -- every book: { file, title, authors, status, percent, ... }
    filter = "all",   -- a status (FILTERS), or a collection's (collectionFilter)
    collections = nil, -- every collection, in the order the menu lists them: { { id, text }, ... }
    -- What a tap does: `open(book, row_rect)`, `actions(book, dots_rect)`, `back()`,
    -- `menu(dots_rect)`, `search()`, `filterChanged(filter)`, `cover(file)`.
    actions = nil,
}
LibraryBookListScreen.FILTERS = FILTERS

--- The filter for the collection named `name`.
function LibraryBookListScreen.collectionFilter(name)
    return COLLECTION .. name
end

--- The collection a filter is for, or nil for a status.
function LibraryBookListScreen.collectionOf(filter)
    if type(filter) == "string" and filter:sub(1, #COLLECTION) == COLLECTION then
        return filter:sub(#COLLECTION + 1)
    end
end

--- Whether `id` names one of the filters: a status, or one of `collections`.
function LibraryBookListScreen.isFilter(id, collections)
    for _, filter in ipairs(FILTERS) do
        if filter.id == id then return true end
    end
    local name = LibraryBookListScreen.collectionOf(id)
    for _, collection in ipairs(name and collections or {}) do
        if collection.id == name then return true end
    end
    return false
end

function LibraryBookListScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:isTouchDevice() then
        for event, ges in pairs({ Tap = "tap", Hold = "hold", HoldRelease = "hold_release", Swipe = "swipe",
                                  Pan = "pan", PanRelease = "pan_release" }) do
            self.ges_events[event] = { GestureRange:new{ ges = ges, range = self.dimen } }
        end
    end
    self.collections = self.collections or {}
    self:layoutFilters()
    self.top_bar = LibraryTopBar.new{ title = self.title or _("All books"), width = self.dimen.w, show_back = true }
    -- The row's dots: grey at rest; in ink while open, as the bar's dots, to read on the dots.
    local function dots(file)
        return IconWidget:new{ file = file, width = px(D.rows.dots.icon_w), height = px(D.rows.dots.icon_h), alpha = true }
    end
    self.dots_icon = dots("resources/icons/library/dots-grey.svg")
    self.dots_open_icon = dots("resources/icons/library/dots.svg")
    -- The rows, from under the filters' rule to the foot of the screen; the first row
    -- where the design puts it, and the same number on every page.
    local rect = Geom:new{ x = 0, y = px(D.rule_y) + line(1), w = self.dimen.w }
    rect.h = self.dimen.h - rect.y
    self.list = ScrollList.new({}, function(i, pos) self:tapRow(i, pos) end, {
        row_h = px(D.rows.h),
        top_pad = px(D.rows.top) - rect.y,
        per_page = D.rows.per_page,
        paint_row = function(bb, book, _row_rect, i) self:paintRow(bb, i - self.list.first + 1, book) end,
        on_scroll = function() self:loadCovers() end,
        -- A row's dots win over the bar's strip where the two overlap.
        row_keeps = function(pos) return self:dotsSlotAt(pos) ~= nil end,
    })
    self.list.page = self -- the list asks this screen to refresh(rect)
    self.list:layout(rect)
    self:setBooks(self.books or {})
end

--- The books matching a filter, in list order. For a collection, a book's
-- `collections` (a set of names) says what it is in.
function LibraryBookListScreen.matching(books, filter)
    local shown = {}
    local name = LibraryBookListScreen.collectionOf(filter)
    for _, book in ipairs(books) do
        local match
        if name then
            match = book.collections ~= nil and book.collections[name] ~= nil
        else
            match = filter == "all" or book.status == filter
        end
        if match then table.insert(shown, book) end
    end
    return shown
end

--- Show `books`, keeping the page if it is still there (a change to a book keeps it).
function LibraryBookListScreen:setBooks(books)
    self.books = books
    self.shown = LibraryBookListScreen.matching(books, self.filter)
    self.list:setRows(self.shown)
    self:loadCovers()
end

--- Filter by status; the list goes back to its first page, with its bar at rest.
function LibraryBookListScreen:setFilter(filter)
    self.filter = filter
    self:layoutMore()
    self.list.first = 1
    self.list.control_shown = false
    self:setBooks(self.books)
end

--- The books on the page on screen, in slot order.
function LibraryBookListScreen:pageBooks()
    local first = self.list.first
    local books = {}
    for i = first, math.min(#self.shown, first + D.rows.per_page - 1) do table.insert(books, self.shown[i]) end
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
    return Geom:new{ x = 0, y = self.list.list_top + (slot - 1) * self.list.row_h, w = self.dimen.w, h = self.list.row_h }
end

function LibraryBookListScreen:dotsRect(slot)
    local d = D.rows.dots
    local row = self:rowRect(slot)
    return Geom:new{ x = px(d.cell_x), y = row.y + px(d.cell_dy), w = px(d.cell_w), h = px(d.cell_h) }
end

--- The slot whose dots cell holds `pos`, if any.
function LibraryBookListScreen:dotsSlotAt(pos)
    for slot = 1, #self:pageBooks() do
        if self:dotsRect(slot):contains(pos) then return slot end
    end
end

--- Where the dots of the row in `slot` are drawn open: what marking them repaints.
function LibraryBookListScreen:openDotsRect(slot)
    return DesignTokens.openControlRect(self:dotsRect(slot))
end

--- Set the collections (when they may have changed): `{ { id, text }, ... }`, in the
-- order the menu lists them.
function LibraryBookListScreen:setCollections(collections)
    self.collections = collections
    self:layoutMore()
end

--- The collections the menu offers: all but the one on the strip.
function LibraryBookListScreen:otherCollections()
    local chosen = LibraryBookListScreen.collectionOf(self.filter)
    local others = {}
    for _, collection in ipairs(self.collections) do
        if collection.id ~= chosen then table.insert(others, collection) end
    end
    return others
end

-- What follows the status words: the chosen collection's name, as a sixth word in
-- `filter_words` (cut with "…" to the room before `stop`), and the chevron
-- (`self.chevron`, `{ x, w }`), when a collection is left to offer.
function LibraryBookListScreen:layoutMore()
    local f = D.filters
    local last = self.filter_words[#FILTERS]
    local x = last.x + last.w + px(f.gap)
    local stop = px(f.stop) - math.floor(px(f.gap) / 2)
    local others = #self:otherCollections() > 0
    local chevron_w = px(f.chevron.w)
    self.filter_words[#FILTERS + 1] = nil
    local name = LibraryBookListScreen.collectionOf(self.filter)
    if name then
        local text = name
        for _, collection in ipairs(self.collections) do
            if collection.id == name then text = collection.text end
        end
        local room = stop - x - (others and px(f.gap) + chevron_w or 0)
        local word = LibraryPieces.text(text, face(font.regular, f.size), colour.ink, room)
        self.filter_words[#FILTERS + 1] = { x = x, w = word:getWidth(), text = text, room = room }
        word:free()
        x = x + self.filter_words[#FILTERS + 1].w + px(f.gap)
    end
    self.chevron = others and { x = x, w = chevron_w } or nil
end

-- Where each filter's word goes, set by its own width: `self.filter_words[i]` is
-- `{ x, w }` in pixels.
function LibraryBookListScreen:layoutFilters()
    local f = D.filters
    local word_face = face(font.regular, f.size)
    local x = px(f.first_x)
    self.filter_words = {}
    for i, filter in ipairs(FILTERS) do
        local w = LibraryPieces.widthOf(filter.text, word_face)
        self.filter_words[i] = { x = x, w = w }
        x = x + w + px(f.gap)
    end
    self:layoutMore()
end

-- The chevron's strokes, as painted: `t` is the line across a stroke, so the run down
-- a 45 degree stroke is √2 times that.
local function chevronRun()
    return math.max(2, px(D.filters.chevron.t * math.sqrt(2)))
end

--- The chevron as painted, in screen px (nil when it does not show).
function LibraryBookListScreen:chevronMark()
    if not self.chevron then return nil end
    local c = D.filters.chevron
    local half = math.floor(self.chevron.w / 2)
    local w, h = 2 * half + 1, half + chevronRun()
    return Geom:new{ x = self.chevron.x, y = px(D.filters.baseline - c.mid - c.h / 2), w = w, h = h }
end

--- The chevron's tap target: the strip's band, from half a gap after the word before
-- it to where the strip's filters stop.
function LibraryBookListScreen:chevronRect()
    if not self.chevron then return nil end
    local f = D.filters
    local x = self.chevron.x - math.floor(px(f.gap) / 2)
    return Geom:new{ x = x, y = px(f.top), w = px(f.stop) - x, h = px(f.bottom) - px(f.top) }
end

--- The tap target of filter `i`: the strip's full band, reaching half the gap to
-- each neighbour (the first from the screen's left edge, the last half a gap past
-- its word). Neighbours meet and do not overlap.
function LibraryBookListScreen:filterRect(i)
    local f, words = D.filters, self.filter_words
    local half = math.floor(px(f.gap) / 2)
    local x = i == 1 and 0 or words[i - 1].x + words[i - 1].w + half
    local right = words[i].x + words[i].w + half
    return Geom:new{ x = x, y = px(f.top), w = right - x, h = px(f.bottom) - px(f.top) }
end

--- The bar under filter `i` when it is chosen: ink, its foot on the rule, centred
-- on the word, the word's width plus `reach` at each end and never under `min_w`.
function LibraryBookListScreen:barRect(i)
    local bar, word = D.filters.bar, self.filter_words[i]
    local w = math.max(word.w + 2 * px(bar.reach), px(bar.min_w))
    local h = px(bar.h)
    return Geom:new{ x = word.x + math.floor((word.w - w) / 2), y = px(D.rule_y) - h, w = w, h = h }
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
    self.list:paintTo(bb) -- the rows (paintRow), and the bar at rest when there is more than a page
    if #self.shown == 0 then
        local empty = LibraryPieces.text(_("No books here."), face(font.regular, 14), colour.value)
        LibraryPieces.paintAtBaseline(bb, empty, px(D.left), px(D.rows.top) + px(baselineOf(20, 14)))
        empty:free()
    end
    self.top_bar:paintTo(bb)
    self.list:paintOver(bb) -- the scroll control, while it is in use
end

-- The words, and the bar under the chosen one. No fill, corner or border: only the
-- bar says which is chosen, so a change of filter moves nothing else.
function LibraryBookListScreen:paintFilters(bb)
    local f = D.filters
    local word_face = face(font.regular, f.size)
    for i, place in ipairs(self.filter_words) do
        local filter = FILTERS[i]
        -- The sixth word is the chosen collection's name: it is there only when chosen.
        if not filter or filter.id == self.filter then
            local bar = self:barRect(i)
            bb:paintRect(bar.x, bar.y, bar.w, bar.h, colour.ink)
        end
        -- State never changes weight: every word is in the same face.
        local word = LibraryPieces.text(filter and filter.text or place.text, word_face, colour.ink, place.room)
        LibraryPieces.paintAtBaseline(bb, word, place.x, px(f.baseline))
        word:free()
    end
    -- The chevron: bare, and the same whether its menu is open or not.
    local mark = self:chevronMark()
    if mark then
        local half = math.floor(mark.w / 2)
        DesignTokens.paintChevron(bb, mark.x + half, mark.y, half, chevronRun(), false)
    end
end

--- Open the collections' menu under the chevron, listing those not on the strip.
function LibraryBookListScreen:openCollections()
    local others = self:otherCollections()
    if #others == 0 or self.collection_menu then return end
    self.collection_menu = CollectionFilterMenu:new{
        names = others,
        anchor = self:chevronMark(),
        on_pick = function(name) self:chooseFilter(LibraryBookListScreen.collectionFilter(name)) end,
        close_callback = function() self.collection_menu = nil end,
    }
    UIManager:show(self.collection_menu)
end

--- Choose a filter, as a tap does: the list shows it from its first page, the file
-- browser hears of it, and the strip and the list are repainted.
function LibraryBookListScreen:chooseFilter(filter)
    if filter == self.filter then return end
    self:setFilter(filter)
    if self.actions.filterChanged then self.actions.filterChanged(filter) end
    UIManager:setDirty(self, "ui", Geom:new{ x = 0, y = px(D.filters.top), w = self.dimen.w,
        h = self.dimen.h - px(D.filters.top) })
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
    if book.opening then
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
    local icon = self.dots_icon
    if self.active_file == book.file then
        -- Its actions are open: the dots alone are marked, as an open control in a bar.
        DesignTokens.paintOpenControl(bb, dots)
        icon = self.dots_open_icon
    end
    local size = icon:getSize()
    icon:paintTo(bb, dots.x + math.floor((dots.w - size.w) / 2), dots.y + math.floor((dots.h - size.h) / 2))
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

--- Repaint part of the screen, refreshing only `rect`: the scroll list asks for this.
function LibraryBookListScreen:refresh(rect)
    UIManager:setDirty(self, "ui", rect)
end

-- A tap on row `i` of the list (the list has hidden its control): the dots open the
-- book's actions, the rest of the row opens the book.
function LibraryBookListScreen:tapRow(i, pos)
    local book, slot = self.shown[i], i - self.list.first + 1
    if self:dotsRect(slot):contains(pos) then
        self.actions.actions(book, self:dotsRect(slot), slot)
    else
        self.actions.open(book, slot)
    end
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
    for i in ipairs(self.filter_words) do
        if self:filterRect(i):contains(pos) then
            if FILTERS[i] then
                self:chooseFilter(FILTERS[i].id)
            else
                self:openCollections() -- the chosen collection's name: the others
            end
            return true
        end
    end
    local chevron = self:chevronRect()
    if chevron and chevron:contains(pos) then
        self:openCollections()
        return true
    end
    -- The list: its scroll bar and control, then the rows (tapRow).
    if self.list.rect:contains(pos) then self.list:onTap(pos) end
    return true
end

-- A long-press on a row is a shortcut to the same actions as its dots. On the scroll
-- bar or its control it starts a drag of the handle, as on the contents page.
function LibraryBookListScreen:onHold(_, ges)
    if not self.list.rect:contains(ges.pos) then return true end
    if self.list:zoneAt(ges.pos) ~= "list" then return self.list:onHold(ges) end
    for slot, book in ipairs(self:pageBooks()) do
        if self:rowRect(slot):contains(ges.pos) then
            self.list:showControl(false)
            self.actions.actions(book, self:dotsRect(slot), slot)
            return true
        end
    end
    return true
end

-- Swipes and drags that start on the list go to it: up or down turns the page, a drag
-- on the bar moves the handle. Left and right do nothing.
function LibraryBookListScreen:onSwipe(_, ges)
    if self.list.rect:contains(ges.pos) then self.list:onSwipe(ges) end
    return true
end

function LibraryBookListScreen:onPan(_, ges)
    if self.list.rect:contains(ges.start_pos or ges.pos) then self.list:onPan(ges) end
    return true
end

function LibraryBookListScreen:onPanRelease(_, ges)
    self.list:onPanRelease(ges)
    return true
end

function LibraryBookListScreen:onHoldRelease(_, ges)
    self.list:onHoldRelease(ges)
    return true
end

-- Mark a top bar control as open while its menu is up, and repaint that cell.
function LibraryBookListScreen:setBarActive(name, on)
    self.top_bar.active[name] = on or nil
    UIManager:setDirty(self, "ui", self.top_bar.cells[name])
end

--- Mark a book's dots as open while its actions are up (nil: none), repainting only
-- the dots' open control, as the top bar does for its cells (`setBarActive`).
function LibraryBookListScreen:setActive(file, slot)
    self.active_file = file
    if slot then UIManager:setDirty(self, "ui", self:openDotsRect(slot)) end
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
    if self.collection_menu then self.collection_menu:close() end
    self:freeCovers()
    self.top_bar:free()
    self.dots_icon:free()
    self.dots_open_icon:free()
    self.list:free()
    if self.on_close then self.on_close() end
end

--- The screen y a toast floats under: the top bar's line.
function LibraryBookListScreen:toastTop()
    return LibraryTopBar.lineBottom()
end

return LibraryBookListScreen
