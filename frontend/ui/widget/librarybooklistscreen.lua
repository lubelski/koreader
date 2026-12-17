--[[--
The list of books: a row per book with its cover, title, author, and how far along it
is (a meter and a percentage) or "New". One screen for All books, History and a
collection's books: which books, in what order and under what title is the source's
(@{apps.filemanager.librarybooksources}); a book in History whose file is gone says
"Not on device" where the meter would be. Words across the top filter
by status: All, Reading, New, On hold, Finished. The chosen one has an ink bar under
it; every word keeps its face and place whatever is chosen, so a change of filter
moves only the bar. After them, a small chevron opens the collections
(@{ui.widget.collectionfiltermenu}): a collection is a filter too, and once chosen its
name stands on the strip, with the chevron after it. The dots on each row open the book's actions; a tap on the row
opens the book. Rows keep their places from page to page.

A collection's books and History (`strip = "funnel"`) have another strip: in place of
the words, a funnel at the left, then what the list holds ("3 books"; with a status on,
the status and then how many it shows: "Reading  1 book"). The funnel opens the menu of filters and
sorts (`actions.filterMenu`), is drawn open while it is up (`setFunnelActive`), and is
filled while a status other than All is on. The strip's right end is the same.

It has a second layout, a grid of covers, four across and two rows a page: each cover
with its title under it, then a line with the meter (or "New") and the book's dots.
The dots at the right end of the filter strip open the View menu, whose Layout row
switches between the two (`setLayout`). Both layouts page on the same scroll list.

The rows scroll a page at a time with the house scroll bar: the list is a
@{ui.widget.scrolllist} with this screen's row painter, so the paging, the thin bar at
rest and the wider control in use are the contents page's own; with the foot row chosen
instead (the setting "Lists"), the list's rows are 80 tall, so seven still fit above it.
Where a page leaves room
under its last whole row and more books follow, the next row (the next page's first)
shows there, cut off at the list's lower edge, without dots; a tap on it turns the page.
The last page leaves the room white. While a book's actions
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
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template
local Screen = Device.screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The list, as drawn at 536 x 724 (design units). An x is from the screen's left edge, or
-- `fromRight` from its right edge; the meter takes the room between the text and the
-- progress words. Rows a page, and the grid's columns and rows, are as many as the screen
-- holds (`buildList`, `gridShape`).
local D = {
    left = 20, right = fromRight(20),
    filters = {
        top = 70, bottom = 116,                  -- the tap band
        first_x = 20, gap = 30,                  -- the first word's start; from one word's end to the next's start
        size = 14, baseline = baselineOf(83, 14),
        -- Under the chosen word, its foot on the rule: the word plus `reach` at each
        -- end, and never under `min_w`.
        bar = { h = 3, reach = 8, min_w = 40 },
        -- The chevron after the last word: 9 wide, 4.5 high, a 1.5 line, its middle
        -- `mid` above the words' baseline, so it stands level with them.
        chevron = { w = 9, h = 4.5, t = 1.5, mid = 5 },
    },
    rule_y = 116,
    rows = {
        top = 122, h = 82,                       -- as many a page as fit: seven on the Clara BW
        foot_row_h = 80,                         -- with the foot row (a setting): seven still fit above it
        cover = { x = 20, dy = 6, w = 46, h = 68 },
        text_x = 82,
        title = { size = 16, dy = baselineOf(12, 16) },
        author = { size = 12, dy = baselineOf(35, 12) },
        meter = { dy = 62, right = fromRight(274) }, -- from `text_x`
        progress = { x = fromRight(262), size = 12, dy = baselineOf(54, 12) },
        -- The tap target; open, the open control is centred on it (DesignTokens.paintOpenControl).
        dots = { cell_x = fromRight(68), cell_dy = 16, cell_w = 44, cell_h = 40, icon_w = 18, icon_h = 4 },
        rule_x = 82,
    },
    -- The right end of the filter strip: a thin line, then the View menu's dots. Their
    -- tap target runs from the line to the screen's right edge, the strip's full height.
    strip = { line_x = fromRight(52), line_top = 78, line_bottom = 106, dots_cx = fromRight(28), dots_cy = 92.5 },
    -- A collection's strip: the funnel's cell (its mark centred in it, the open control
    -- centred on it) at `cell_x`, level with the strip's dots; then what the list holds,
    -- from `count_x`, in the words' type, or, with a status on, the status in the
    -- semibold face and `count_gap` after it the count in the secondary type.
    funnel = { cell_x = 10, cell_w = 44, cell_h = 40, icon_w = 18, icon_h = 16,
               count_x = 62, count_gap = 10, secondary_size = 12 },
    -- The grid: as drawn, four covers across, two rows a page. A place on the page (its
    -- tap target) runs from `cell_left` left of its cover and `cell_top` above it, one step
    -- wide and one step high, so a book's dots never reach into the next book's place.
    -- Across, as many covers as fit `step_x` apart from `cover.x` to `right` (the last
    -- cover's right edge), then spread to reach it; down, as many rows as fit
    -- (`gridShape`).
    grid = {
        cover = { x = 20, y = 134, w = 107, h = 158, spine = 3 },
        right = fromRight(22),
        step_x = 129, step_y = 254, cell_left = 9, cell_top = 12,
        title = { dy = 9, size = 12, line_h = 16, lines = 2 },
        foot_dy = 54,                            -- the foot line's middle, under the cover's foot
        meter_w = 72, new_size = 11, new_dy = 4, -- "New" and "Opening": baseline under the foot line
        dots = { w = 44, h = 40 },               -- the tap target, centred on the dots
        -- Opening, the book is marked as the home marks a recent cover: grey round it.
        opening = { dx = 4, top = 6, below_foot = 18 },
    },
}

-- The filters, in the order they read across the top, All first, named as the rest
-- of the library names a group of books by status.
local FILTERS = {}
for i, id in ipairs({ "all", "reading", "new", "abandoned", "complete" }) do
    FILTERS[i] = { id = id, text = BookList.getBookStatusString(id) }
end

-- A collection's filter is its name after this.
local COLLECTION = "collection:"

local LibraryBookListScreen = InputContainer:extend{
    name = "librarybooklist",
    covers_fullscreen = true,
    title = nil,
    back_text = nil,  -- the name of the place the way back goes to, small above the title
    back_home = nil,  -- the way back goes to Home: a bare chevron, no small line
    books = nil,      -- every book: { file, title, authors, status, percent, ... }
    filter = "all",   -- a status (FILTERS), or a collection's (collectionFilter)
    collections = nil, -- every collection, in the order the menu lists them: { { id, text }, ... }
    layout = "list",  -- or "grid"
    strip = nil,      -- "funnel": the funnel and the count in place of the words (a collection's books, History)
    -- What a tap does: `open(book, row_rect)`, `actions(book, dots_rect)`, `back()`,
    -- `menu(dots_rect)` (the bar's dots), `view(dots_cell)`, `filterChanged(filter)`,
    -- `cover(file)`, `filterMenu(funnel_cell)`, `developer(mark_cell)`.
    actions = nil,
}
LibraryBookListScreen.FILTERS = FILTERS
LibraryBookListScreen.LAYOUTS = { "list", "grid" }
LibraryBookListScreen.D = D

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
    self.top_bar = LibraryTopBar.new{ title = self.title or _("All books"), width = self.dimen.w, show_back = true,
        back_text = self.back_text, back_home = self.back_home }
    -- The row's dots: grey at rest; in ink while open, as the bar's dots, to read on the dots.
    local function dots(file)
        return IconWidget:new{ file = file, width = px(D.rows.dots.icon_w), height = px(D.rows.dots.icon_h), alpha = true }
    end
    self.dots_icon = dots("resources/icons/library/dots-grey.svg")
    self.dots_open_icon = dots("resources/icons/library/dots.svg") -- also the strip's dots, in ink
    if self.strip == "funnel" then
        local f = D.funnel
        local function funnel(file)
            return IconWidget:new{ file = file, width = px(f.icon_w), height = px(f.icon_h), alpha = true }
        end
        self.funnel_icon = funnel("resources/icons/library/funnel.svg")
        self.funnel_filled_icon = funnel("resources/icons/library/funnel-filled.svg")
    end
    if self.layout ~= "grid" then self.layout = "list" end
    self:buildList(1)
    self:setBooks(self.books or {})
end

--[[--
The scroll list for the layout in force, showing the page that holds book `first`.
The rows (or the grid's places) run from under the filters' rule to the foot of the
screen; the first where the design puts it, and the same number on every page.
]]
function LibraryBookListScreen:buildList(first)
    if self.list then self.list:free() end
    local rect = Geom:new{ x = 0, y = px(D.rule_y) + line(1), w = self.dimen.w }
    rect.h = self.dimen.h - rect.y
    local options = {
        paint_row = function(bb, book, _row_rect, i, cut)
            local slot = i - self.list.first + 1
            if self.layout == "grid" then self:paintCell(bb, slot, book, cut) else self:paintRow(bb, slot, book, cut) end
        end,
        -- The next row, cut off under the page's last whole row: a book in the list, a row of covers in the grid.
        cut_row = self.layout == "grid" and self:gridShape().columns or 1,
        on_scroll = function() self:loadCovers() end,
        -- A book's dots win over the bar's strip where the two overlap.
        row_keeps = function(pos) return self:dotsSlotAt(pos) ~= nil end,
        foot_row = ScrollList.footRowChosen(),
    }
    if self.layout == "grid" then
        local shape = self:gridShape()
        options.per_page = shape.columns * shape.rows
        options.slot_rect = function(slot) return self:cellRect(slot) end
    else
        options.row_h = px(options.foot_row and D.rows.foot_row_h or D.rows.h)
        options.top_pad = px(D.rows.top) - rect.y
        -- As many as fit above the foot of the screen (or the foot row): seven as drawn.
        local room = rect.y + rect.h - px(D.rows.top) - (options.foot_row and px(ScrollList.D.foot.h) or 0)
        options.per_page = math.max(1, math.floor(room / options.row_h))
    end
    self.list = ScrollList.new(self.shown or {}, function(i, pos) self:tapRow(i, pos) end, options)
    self.list.first = first or 1
    self.list.page = self -- the list asks this screen to refresh(rect)
    self.list:layout(rect)
end

--[[--
Show the books as a "list" or a "grid". The filter stays, and so does the first book
that was on screen: the new layout shows the page that holds it. Only the part under
the filters' rule changes.
]]
function LibraryBookListScreen:setLayout(layout)
    if layout ~= "grid" then layout = "list" end
    if layout == self.layout then return end
    self.layout = layout
    self:buildList(self.list.first)
    self:loadCovers()
    UIManager:setDirty(self, "ui", self.list.rect)
end

--- The setting "Lists" may have changed: turn pages with the scroll bar or the foot row,
-- as it now says, keeping the first book that was on screen.
function LibraryBookListScreen:pagingChanged()
    if (self.list.foot ~= nil) == ScrollList.footRowChosen() then return end
    self:buildList(self.list.first)
    self:loadCovers()
    UIManager:setDirty(self, "ui", self.list.rect)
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

--- Show `books` in a new order (a new sort): the filter stays, the list goes back to its
-- first page with its bar at rest, and only the list is repainted.
function LibraryBookListScreen:setOrder(books)
    self.list.first = 1
    self.list.control_shown = false
    self:setBooks(books)
    UIManager:setDirty(self, "ui", self.list.rect)
end

--- The books on the page on screen, in slot order.
function LibraryBookListScreen:pageBooks()
    local first = self.list.first
    local books = {}
    for i = first, math.min(#self.shown, first + self.list.per_page - 1) do table.insert(books, self.shown[i]) end
    return books
end

--- The books of the cut row under this page (the next page's first row), in slot order
-- after the page's own: none on the last page.
function LibraryBookListScreen:cutBooks()
    local books = {}
    for _, i in ipairs(self.list:cutItems()) do table.insert(books, self.shown[i]) end
    return books
end

-- Covers for the books on this page and in the cut row under it only. In the grid, a cover's border is one screen
-- pixel, with the book's spine, a thicker line, down its left side.
function LibraryBookListScreen:loadCovers()
    self:freeCovers()
    self.covers = {}
    local r, edges = D.rows.cover, nil
    if self.layout == "grid" then
        r = D.grid.cover
        edges = { left = px(r.spine), top = 1, right = 1, bottom = 1 }
    end
    local books = self:pageBooks()
    for _, book in ipairs(self:cutBooks()) do table.insert(books, book) end
    local actions = self.actions or {}
    local missing = {}
    self.asked = self.asked or {}
    for i, book in ipairs(books) do
        local bb = actions.cover and actions.cover(book.file)
        self.covers[i] = { bb = bb, box = LibraryPieces.coverBox(bb, px(r.w), px(r.h), edges) }
        if not bb and not self.asked[book.file] and actions.not_in_cache and actions.not_in_cache(book.file) then
            self.asked[book.file] = true
            table.insert(missing, book.file)
        end
    end
    if #missing > 0 and actions.fill_cache then
        -- Fill the cover cache in the background, as Collections does, then draw this
        -- page's covers again. Each book is asked for once while the list is open.
        UIManager:nextTick(function()
            actions.fill_cache(missing, function()
                if not UIManager:isWidgetShown(self) then return end
                self:loadCovers()
                UIManager:setDirty(self, "ui", self.list.rect)
            end)
        end)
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

--[[--
The grid's shape on this screen: `columns` and `rows` a page, and `step_x`, the design
units from one cover to the next across. The count gives first: as many covers as fit
`D.grid.step_x` apart before the grid's right edge; then the spacing, so the last column
ends at that edge. Down, as many rows as end above the foot of the screen (or the foot
row). On the Clara BW at its default scale: four across, 129 apart, two rows.
]]
function LibraryBookListScreen:gridShape()
    local g = D.grid
    local room = DesignTokens.screenW() - g.right.from_right - g.cover.x
    local columns = DesignTokens.fit(room, g.cover.w, g.step_x, 1)
    local step_x = columns > 1 and (room - g.cover.w) / (columns - 1) or g.step_x
    local foot = ScrollList.footRowChosen() and ScrollList.D.foot.h or 0
    local book_h = g.cover.h + g.foot_dy + g.opening.below_foot
    local rows = DesignTokens.fit(DesignTokens.screenH() - foot - g.cover.y, book_h, g.step_y, 1)
    return { columns = columns, rows = rows, step_x = step_x }
end

-- The grid: the design place (x, y of the cover) of the book in `slot`, and the shape.
local function gridCover(screen, slot)
    local g, shape = D.grid, screen:gridShape()
    local col, row = (slot - 1) % shape.columns, math.floor((slot - 1) / shape.columns)
    return g.cover.x + col * shape.step_x, g.cover.y + row * g.step_y, shape
end

--- A book's dots: their tap target, on which the open control is centred.
function LibraryBookListScreen:dotsRect(slot)
    if self.layout == "grid" then
        local g = D.grid
        local x, y = gridCover(self, slot)
        -- The dots end at the cover's right edge, on the foot line.
        local cx = x + g.cover.w - D.rows.dots.icon_w / 2
        local cy = y + g.cover.h + g.foot_dy
        return LibraryBookListScreen.span(cx - g.dots.w / 2, cy - g.dots.h / 2, g.dots.w, g.dots.h)
    end
    local d = D.rows.dots
    local row = self:rowRect(slot)
    return Geom:new{ x = px(d.cell_x), y = row.y + px(d.cell_dy), w = px(d.cell_w), h = px(d.cell_h) }
end

--- A design rect in screen px, its edges rounded where the design's edges fall, so
-- rects that meet in the design meet on the screen too.
function LibraryBookListScreen.span(x, y, w, h)
    local left, top = px(x), px(y)
    return Geom:new{ x = left, y = top, w = px(x + w) - left, h = px(y + h) - top }
end

--- The grid's place `slot` on the page: its tap target, one step wide and high, and
-- never past the screen's right edge.
function LibraryBookListScreen:cellRect(slot)
    local g = D.grid
    local x, y, shape = gridCover(self, slot)
    local rect = LibraryBookListScreen.span(x - g.cell_left, y - g.cell_top, shape.step_x, g.step_y)
    rect.w = math.min(rect.w, self.dimen.w - rect.x)
    return rect
end

--- The grid's book in `slot`: its cover, title and foot line, with a margin round them.
-- A tap there opens the book (its dots aside), a long press its actions; opening, it is grey.
function LibraryBookListScreen:bookRect(slot)
    if self.layout ~= "grid" then return self:rowRect(slot) end
    local g = D.grid
    local o = g.opening
    local x, y = gridCover(self, slot)
    return LibraryBookListScreen.span(x - o.dx, y - o.top, g.cover.w + 2 * o.dx, g.cover.h + g.foot_dy + o.below_foot + o.top)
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
-- `filter_words` (cut with "…" to the room before the strip's thin line), and the chevron
-- (`self.chevron`, `{ x, w }`), when a collection is left to offer.
function LibraryBookListScreen:layoutMore()
    if self.strip == "funnel" then
        self.chevron = nil -- no words, no names and no chevron: the funnel's menu has the filters
        return
    end
    local f = D.filters
    local last = self.filter_words[#FILTERS]
    local x = last.x + last.w + px(f.gap)
    local stop = px(D.strip.line_x) - math.floor(px(f.gap) / 2)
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

--- Where the strip's dots are drawn: the cell the open control is centred on.
function LibraryBookListScreen:viewDotsCell()
    local s, c = D.strip, DesignTokens.open_control
    return Geom:new{ x = px(s.dots_cx) - px(c.w / 2), y = px(s.dots_cy - c.h / 2), w = px(c.w), h = px(c.h) }
end

--- The strip's dots' tap target: from the thin line to the screen's right edge, the
-- strip's full height. No filter's tap target reaches past the line.
function LibraryBookListScreen:viewDotsRect()
    local x = px(D.strip.line_x) + line(1)
    return Geom:new{ x = x, y = px(D.filters.top), w = self.dimen.w - x, h = px(D.filters.bottom) - px(D.filters.top) }
end

--- A collection's strip: the funnel's cell, level with the strip's dots. Its mark is
-- centred in it, and its open control centred on it.
function LibraryBookListScreen:funnelCell()
    local f = D.funnel
    return LibraryBookListScreen.span(f.cell_x, D.strip.dots_cy - f.cell_h / 2, f.cell_w, f.cell_h)
end

--- The funnel's tap target: the strip's full band, from the screen's left edge to the
-- strip's thin line, as the collections' chevron's reached to it. What the list holds
-- is part of it; the strip's dots start past the line.
function LibraryBookListScreen:funnelRect()
    if self.strip ~= "funnel" then return nil end
    local f = D.filters
    return Geom:new{ x = 0, y = px(f.top), w = px(D.strip.line_x), h = px(f.bottom) - px(f.top) }
end

--- What a count of books is worded as, as the Collections page words it: "1 book",
-- "N books", or "No books".
function LibraryBookListScreen.countText(n)
    if n == 0 then return _("No books") end
    return T(N_("1 book", "%1 books", n), n)
end

--- What a collection's strip says after the funnel: `status` (the status's word while
-- one other than All is on, else nil) and `count` (how many books the list shows).
function LibraryBookListScreen:funnelWords()
    local status
    for _, filter in ipairs(FILTERS) do
        if filter.id == self.filter and filter.id ~= "all" then status = filter.text end
    end
    return status, LibraryBookListScreen.countText(#(self.shown or {}))
end

-- A collection's strip: the funnel (open while its menu is up, filled while a status is
-- on), then the count, or the status and the count. Cut to the room before the line.
function LibraryBookListScreen:paintFunnelStrip(bb)
    local f = D.funnel
    local cell = self:funnelCell()
    if self.funnel_open then DesignTokens.paintOpenControl(bb, cell) end
    local icon = self.filter ~= "all" and self.funnel_filled_icon or self.funnel_icon
    local size = icon:getSize()
    icon:paintTo(bb, cell.x + math.floor((cell.w - size.w) / 2), cell.y + math.floor((cell.h - size.h) / 2))
    local status, count = self:funnelWords()
    local x = px(f.count_x)
    local stop = px(D.strip.line_x) - math.floor(px(D.filters.gap) / 2)
    local baseline = px(D.filters.baseline)
    if status then
        local word = LibraryPieces.text(status, face(font.semibold, D.filters.size), colour.ink, stop - x)
        LibraryPieces.paintAtBaseline(bb, word, x, baseline)
        x = x + word:getWidth() + px(f.count_gap)
        word:free()
        if x < stop then
            local secondary = LibraryPieces.text(count, face(font.regular, f.secondary_size), colour.value, stop - x)
            LibraryPieces.paintAtBaseline(bb, secondary, x, baseline)
            secondary:free()
        end
    else
        local word = LibraryPieces.text(count, face(font.regular, D.filters.size), colour.ink, stop - x)
        LibraryPieces.paintAtBaseline(bb, word, x, baseline)
        word:free()
    end
end

--- Mark the funnel as open while its menu is up, repainting only its open control.
function LibraryBookListScreen:setFunnelActive(on)
    self.funnel_open = on or nil
    UIManager:setDirty(self, "ui", DesignTokens.openControlRect(self:funnelCell()))
end

-- Where each filter's word goes, set by its own width: `self.filter_words[i]` is
-- `{ x, w }` in pixels.
function LibraryBookListScreen:layoutFilters()
    local f = D.filters
    local word_face = face(font.regular, f.size)
    local x = px(f.first_x)
    self.filter_words = {}
    if self.strip == "funnel" then return self:layoutMore() end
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
-- it to the strip's thin line, where the filters stop.
function LibraryBookListScreen:chevronRect()
    if not self.chevron then return nil end
    local f = D.filters
    local x = self.chevron.x - math.floor(px(f.gap) / 2)
    return Geom:new{ x = x, y = px(f.top), w = px(D.strip.line_x) - x, h = px(f.bottom) - px(f.top) }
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
    self:paintStripEnd(bb)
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
    if self.strip == "funnel" then return self:paintFunnelStrip(bb) end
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

-- The right end of the strip: a thin line, then the View menu's dots, in ink; marked as
-- an open control while the menu is up.
function LibraryBookListScreen:paintStripEnd(bb)
    local s = D.strip
    bb:paintRect(px(s.line_x), px(s.line_top), line(1), px(s.line_bottom) - px(s.line_top), colour.rule)
    local cell = self:viewDotsCell()
    if self.view_open then DesignTokens.paintOpenControl(bb, cell) end
    local icon = self.dots_open_icon
    local size = icon:getSize()
    icon:paintTo(bb, cell.x + math.floor((cell.w - size.w) / 2), cell.y + math.floor((cell.h - size.h) / 2))
end

-- What the progress line says: a percentage, or a word for a book with no place yet,
-- or for one whose file is gone (`missing`, in History).
function LibraryBookListScreen.progressText(book)
    if book.opening then return _("Opening") end
    if book.missing then return _("Not on device") end
    if book.status == "new" then return _("New") end
    if book.status == "complete" then return BookList.getBookStatusString("complete", false, true) end
    if book.status == "abandoned" then return BookList.getBookStatusString("abandoned", false, true) end
    if book.percent then return string.format("%d%%", math.floor(book.percent * 100 + 0.5)) end
    return ""
end

function LibraryBookListScreen:paintRow(bb, slot, book, cut)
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
    if (book.status == "new" or book.missing) and not book.opening then
        progress_x = tx -- "New" (or "Not on device") stands where the meter would
    else
        LibraryPieces.paintMeter(bb, tx, row.y + px(r.meter.dy), px(r.meter.right) - tx,
            book.status == "complete" and 1 or (book.percent or 0))
    end
    if progress ~= "" then
        local widget = LibraryPieces.text(progress, face(font.regular, r.progress.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, widget, progress_x, row.y + px(r.progress.dy))
        widget:free()
    end
    -- While its actions are open, the dots alone are marked, as an open control in a bar.
    -- The cut of the next row has none: a tap there turns the page.
    if not cut then self:paintDots(bb, slot, book) end
    -- The last row on a page over the foot row has no rule: the foot row's line follows it.
    if not (self.list.foot and self.list:scrolls() and slot == self.list.per_page) then
        bb:paintRect(px(r.rule_x), row.y + row.h, px(D.right) - px(r.rule_x), line(1), colour.rule)
    end
end

--[[--
A book in the grid: its cover, then its title (up to two lines, cut with "…"), then
the foot line: the meter, or "New", at the left, and the book's dots at the right,
ending at the cover's right edge. Opening, it is grey all round, as on the home.
]]
function LibraryBookListScreen:paintCell(bb, slot, book, cut)
    local g = D.grid
    local x, y = gridCover(self, slot)
    if book.opening then
        local mark = self:bookRect(slot)
        bb:paintRect(mark.x, mark.y, mark.w, mark.h, colour.active)
    end
    self.covers[slot].box:paintTo(bb, px(x), px(y))
    local foot = y + g.cover.h
    local title_face = face(font.semibold, g.title.size)
    local line_height = g.title.line_h / g.title.size - 1
    local line_px = math.floor((1 + line_height) * title_face.size + 0.5)
    local title = TextBoxWidget:new{
        text = book.title or "", face = title_face, fgcolor = colour.ink, width = px(g.cover.w),
        line_height = line_height, height = g.title.lines * line_px, height_overflow_show_ellipsis = true,
    }
    title:paintTo(bb, px(x), px(baselineOf(foot + g.title.dy, g.title.size)) - title:getBaseline())
    title:free()
    local foot_y = px(foot + g.foot_dy)
    if book.opening or book.status == "new" or book.missing then
        local word = LibraryPieces.text(LibraryBookListScreen.progressText(book), face(font.regular, g.new_size),
            colour.value, px(g.cover.w) - px(D.rows.dots.icon_w) - px(4))
        LibraryPieces.paintAtBaseline(bb, word, px(x), foot_y + px(g.new_dy))
        word:free()
    else
        LibraryPieces.paintMeter(bb, px(x), foot_y, px(g.meter_w), book.status == "complete" and 1 or (book.percent or 0))
    end
    if not cut then self:paintDots(bb, slot, book) end
end

-- A book's dots: grey, or an open control with the dots in ink while its actions are up.
function LibraryBookListScreen:paintDots(bb, slot, book)
    local dots = self:dotsRect(slot)
    local icon = self.dots_icon
    if self.active_file == book.file then
        DesignTokens.paintOpenControl(bb, dots)
        icon = self.dots_open_icon
    end
    local size = icon:getSize()
    icon:paintTo(bb, dots.x + math.floor((dots.w - size.w) / 2), dots.y + math.floor((dots.h - size.h) / 2))
end

--- The region of a book, for a refresh of it alone.
function LibraryBookListScreen:rowRegion(slot)
    if self.layout == "grid" then return self:bookRect(slot) end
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

-- A tap on book `i` (the list has hidden its control): the dots open the book's
-- actions, the rest of the row, or the grid's cover and title, opens the book.
function LibraryBookListScreen:tapRow(i, pos)
    local book, slot = self.shown[i], i - self.list.first + 1
    if self:dotsRect(slot):contains(pos) then
        self.actions.actions(book, self:dotsRect(slot), slot)
    elseif self:bookRect(slot):contains(pos) then
        self.actions.open(book, slot)
    end
end

function LibraryBookListScreen:onTap(_, ges)
    local pos = ges.pos
    local bar = self.top_bar.cells
    if bar.back:contains(pos) then return self.actions.back() or true end
    if bar.dots:contains(pos) then return self.actions.menu(bar.dots) or true end
    if bar.dev and bar.dev:contains(pos) and self.actions.developer then
        return self.actions.developer(bar.dev) or true
    end
    if self:viewDotsRect():contains(pos) then
        if self.actions.view then self.actions.view(self:viewDotsCell()) end
        return true
    end
    local funnel = self:funnelRect()
    if funnel and funnel:contains(pos) then
        if self.actions.filterMenu then self.actions.filterMenu(self:funnelCell()) end
        return true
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

-- A long-press on a row, or anywhere on a book in the grid, is a shortcut to the same
-- actions as its dots. On the scroll
-- bar or its control it starts a drag of the handle, as on the contents page.
function LibraryBookListScreen:onHold(_, ges)
    if not self.list.rect:contains(ges.pos) then return true end
    if self.list:zoneAt(ges.pos) ~= "list" then return self.list:onHold(ges) end
    for slot, book in ipairs(self:pageBooks()) do
        if self:bookRect(slot):contains(ges.pos) then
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

--- Mark the strip's dots as open while the View menu is up, repainting only them.
function LibraryBookListScreen:setViewActive(on)
    self.view_open = on or nil
    UIManager:setDirty(self, "ui", DesignTokens.openControlRect(self:viewDotsCell()))
end

--- Mark a book's dots as open while its actions are up (nil: none), repainting only
-- the dots' open control, as the top bar does for its cells (`setBarActive`).
function LibraryBookListScreen:setActive(file, slot)
    self.active_file = file
    if slot then UIManager:setDirty(self, "ui", self:openDotsRect(slot)) end
end

--- Draw a book as opening: grey, and "Opening" where its progress was.
function LibraryBookListScreen:showOpening(book, slot)
    book.opening = true
    self:refreshRow(slot)
    return self:rowRegion(slot)
end

function LibraryBookListScreen:onShow()
    UIManager:setDirty(self, "ui")
    self.top_bar:startClock(function() return UIManager:isWidgetShown(self) end,
        function(rect) UIManager:setDirty(self, "ui", rect) end)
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
    if self.funnel_icon then self.funnel_icon:free() end
    if self.funnel_filled_icon then self.funnel_filled_icon:free() end
    self.list:free()
    if self.on_close then self.on_close() end
end

--- The screen y a toast floats under: the top bar's line.
function LibraryBookListScreen:toastTop()
    return LibraryTopBar.lineBottom()
end

return LibraryBookListScreen
