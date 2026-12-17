--[[--
A folder's listing in the house style: the body of the Files page
(@{apps.filemanager.filespage}) and of the page for choosing a folder
(@{ui.widget.folderchooserpage}).

* Under the page's bar, a strip says where this is: the folder's path in the fixed-width
  face, bold, with a slash at its end, cut at its left with "…" when it is too long; at
  the right, how many things the folder holds ("9 items"). An ink line under it.
* Then a row per entry, each as tall as its kind needs:
  - `up`: "../", the menu's row height (40). Goes up a folder.
  - `folder`: its name in the fixed-width face, bold, with a slash at its end; at the
    right how many things it holds; then the row's dots. 40 tall.
  - `book`: a file KOReader can open: its cover at the left (as the book list draws
    one, filled late when the cover cache has none yet), then the file's name in the
    fixed-width face, bold; the book's title and author in the house's face, where
    they are known; the file's type and size in the fixed-width face; then the row's
    dots. The book list's row height (82).
  - `file`: any other file: its name and size, laid out as a folder's row, not bold.
* A page holds as many whole rows as fit, so pages hold different numbers of rows. The
  list turns by whole pages on a @{ui.widget.scrolllist} with one row a page (each
  row of the scroll list is a page of entries), as the text page does, so the house
  bar and control are the scroll list's own.
* Optionally, one cell at the foot (`foot`): what the folder chooser's Choose is.

A tap on a row calls `on_open(i)`, a tap on its dots `on_dots(i, dots_rect)`; the
caller lights the row (`litFor`) or marks the dots open (`setDotsOpen`). The listing
draws what it is given and says what was tapped.

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.fileslisting
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local ScrollList = require("ui/widget/scrolllist")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The fixed-width face KOReader ships (Droid Sans Mono), for names, paths and sizes.
local MONO = "smallinfont"

-- As drawn at 536 x 724 (design units); y from the top of a row or of the strip, x from
-- the screen's left edge or, `fromRight`, from its right edge.
local D = {
    left = 20, right = fromRight(20), fill_right = fromRight(10),
    strip = { h = 38, size = 14, count_size = 12, baseline = baselineOf(12, 14), gap = 16 },
    -- `../`, a folder and a plain file: the menu's row.
    row = { h = 40, size = 14, baseline = baselineOf(12, 14), value_size = 12 },
    -- A book's file: the book list's row, its cover where the book list puts it.
    book = {
        h = 82,
        cover = { x = 20, dy = 7, w = 46, h = 68 },
        text_x = 82,
        name = { size = 14, baseline = baselineOf(11, 14) },
        title = { size = 12, baseline = baselineOf(33, 12) },
        detail = { size = 12, baseline = baselineOf(53, 12) },
    },
    -- A row's dots: the book list's cell, centred on the row's height, so they make one
    -- column down the page whatever the rows' kinds.
    dots = { cell_x = fromRight(68), w = 44, h = 40, icon_w = 18, icon_h = 4, gap = 8 },
    -- The folder chooser's one cell: as a box's footer cell.
    foot = { h = 48, size = 14, baseline = baselineOf(15, 14), pad_x = 24 },
}

local FilesListing = {}
FilesListing.__index = FilesListing
FilesListing.D = D
FilesListing.MONO = MONO

--- What the strip says of a folder holding `n` things.
function FilesListing.countText(n)
    return T(N_("1 item", "%1 items", n), n)
end

--[[--
The path as the strip (and the folder chooser's cell) shows it: as it is on disk, with
a slash at its end. A render replaces it, so a render shows no local path.
]]
function FilesListing.pathText(path)
    path = path or ""
    if path:sub(-1) == "/" then return path end
    return path .. "/"
end

--[[--
The entries for a stock file list's items (`FileChooser:genItemTable`, which has already
sorted them, left out hidden files and put "../" first where the stock browser does),
each `{ kind, name, path, item }`. The stock chooser's "choose current folder" row is
left out: the folder chooser's cell does that. With `folders_only`, files are left out.
]]
function FilesListing.entriesFrom(item_table, folders_only)
    local DocumentRegistry = require("document/documentregistry")
    local entries = {}
    for _, item in ipairs(item_table or {}) do
        local path = item.path or ""
        local is_file = item.is_file or (item.attr and item.attr.mode == "file")
        -- PathChooser's "Long-press here to choose current folder" (its path ends "/.") is
        -- left out: the folder chooser's cell chooses the folder shown.
        local kind
        if path:sub(-2) == "/." then
            kind = nil
        elseif item.is_go_up then
            kind = "up"
        elseif is_file then
            kind = not folders_only and (DocumentRegistry:hasProvider(path) and "book" or "file") or nil
        else
            kind = "folder"
        end
        if kind == "up" then
            table.insert(entries, { kind = kind, name = "../", path = path, item = item })
        elseif kind == "folder" then
            local name = item.text or ""
            if name:sub(-1) ~= "/" then name = name .. "/" end
            table.insert(entries, { kind = kind, name = name, path = path, item = item })
        elseif kind then
            local _, name = require("util").splitFilePathName(path)
            table.insert(entries, { kind = kind, name = name ~= "" and name or item.text, path = path, item = item })
        end
    end
    return entries
end

--- How many things the entries are, "../" aside.
function FilesListing.itemCount(entries)
    local n = 0
    for _, entry in ipairs(entries) do
        if entry.kind ~= "up" then n = n + 1 end
    end
    return n
end

--- The height of an entry's row, in screen px.
function FilesListing.heightOf(entry)
    return entry.kind == "book" and px(D.book.h) or px(D.row.h)
end

--[[--
Break `entries` into pages of whole rows, each no taller than `room` px:
`{ { first = i, last = j }, ... }`. A list with no entries has one empty page.
]]
function FilesListing.paginate(entries, room)
    local pages = {}
    local first, used = 1, 0
    for i, entry in ipairs(entries) do
        local h = FilesListing.heightOf(entry)
        if used > 0 and used + h > room then
            table.insert(pages, { first = first, last = i - 1 })
            first, used = i, 0
        end
        used = used + h
    end
    if #entries >= first then table.insert(pages, { first = first, last = #entries }) end
    if #pages == 0 then pages[1] = { first = 1, last = 0 } end
    return pages
end

--[[--
A listing. `o`:
* `entries`: `{ { kind, name, path, value, title_line, detail }, ... }`; `fill(entry)` is
  called once for each entry before it is first drawn, to fill in what costs a read
  (`value`, `title_line`, `detail`).
* `path_text`, `count_text` (nil: no count): what the strip says.
* `dots`: whether rows other than `../` have dots.
* `on_open(i)`, `on_dots(i, dots_rect)`.
* `cover(file)`: a cover's BlitBuffer (the listing frees it) or nil; `not_in_cache(file)`
  and `fill_cache(files, done)`, for the late filling of covers.
* `foot`: `{ label, path_text, on_tap() }`, a cell at the foot.
* `first_entry`: the entry whose page shows first.
]]
function FilesListing.new(o)
    local self = setmetatable({ options = o, entries = o.entries or {}, path_text = o.path_text or "",
        count_text = o.count_text, foot = o.foot, covers = {}, asked = {}, want_entry = o.first_entry or 1 }, FilesListing)
    return self
end

function FilesListing:layout(rect)
    self.rect = rect
    self.strip_rect = Geom:new{ x = rect.x, y = rect.y, w = rect.w, h = px(D.strip.h) }
    local top = rect.y + px(D.strip.h) + line(1)
    local foot_h = self.foot and (px(D.foot.h) + line(1)) or 0
    self.list_rect = Geom:new{ x = rect.x, y = top, w = rect.w, h = rect.y + rect.h - foot_h - top }
    if self.foot then
        self.foot_rect = Geom:new{ x = rect.x, y = rect.y + rect.h - px(D.foot.h), w = rect.w, h = px(D.foot.h) }
    end
    local want = self.list and self:firstEntry() or self.want_entry
    self.list = ScrollList.new({}, function(i, pos) self:tapPage(i, pos) end, {
        row_h = self.list_rect.h,
        top_pad = 0,
        per_page = 1,
        paint_row = function(bb, page, page_rect) self:paintPage(bb, page, page_rect) end,
        on_scroll = function() self:freeCovers() end,
        -- A row's dots win over the bar's strip where the two overlap.
        row_keeps = function(pos) return self:dotsAt(pos) ~= nil end,
    })
    self.list.page = self
    self.list:layout(self.list_rect)
    self:repage(want)
end

-- Break the entries into pages again, showing the page that holds entry `want`.
function FilesListing:repage(want)
    self.pages = FilesListing.paginate(self.entries, self.list_rect.h)
    self.list:setRows(self.pages)
    self.list.first = self:pageOf(want or 1)
end

--- The page holding entry `i` (the first page for none).
function FilesListing:pageOf(i)
    for k, page in ipairs(self.pages or {}) do
        if i >= page.first and i <= page.last then return k end
    end
    return 1
end

--- The page on screen, and the first entry on it.
function FilesListing:pageIndex() return self.list.first end
function FilesListing:pageCount() return #self.pages end
function FilesListing:firstEntry() return self.pages[self.list.first].first end

--- The entries on the page on screen, each with its rect: `{ { i, rect }, ... }`.
function FilesListing:shown()
    local page = self.pages[self.list.first]
    local out = {}
    local y = self.list_rect.y
    for i = page.first, page.last do
        local h = FilesListing.heightOf(self.entries[i])
        table.insert(out, { i = i, rect = Geom:new{ x = self.list_rect.x, y = y, w = self.list_rect.w, h = h } })
        y = y + h
    end
    return out
end

--- Entry `i`'s rect, if it is on the page on screen.
function FilesListing:entryRect(i)
    for _, s in ipairs(self:shown()) do
        if s.i == i then return s.rect end
    end
end

function FilesListing:hasDots(entry)
    return self.options.dots and entry.kind ~= "up"
end

--- A row's dots: their tap target, at the row's right end, centred on its height.
function FilesListing.dotsRect(rect)
    local d = D.dots
    return Geom:new{ x = px(d.cell_x), y = rect.y + math.floor((rect.h - px(d.h)) / 2), w = px(d.w), h = px(d.h) }
end

--- The entry whose dots hold `pos`, and their rect, if any.
function FilesListing:dotsAt(pos)
    if not self.pages then return nil end
    for _, s in ipairs(self:shown()) do
        local entry = self.entries[s.i]
        if self:hasDots(entry) then
            local dots = FilesListing.dotsRect(s.rect)
            if dots:contains(pos) then return s.i, dots end
        end
    end
end

--[[--
Show `entries` (the folder changed, or what is in it): the strip says `path_text` and
`count_text`, and the page shown is the one that holds entry `want`.
]]
function FilesListing:setEntries(entries, path_text, count_text, want)
    self.entries = entries
    self.path_text = path_text or self.path_text
    self.count_text = count_text
    self.lit, self.dots_open = nil, nil
    self.list.control_shown = false
    self:freeCovers()
    self:repage(want)
end

--- Show the page holding entry `i`.
function FilesListing:showEntry(i)
    self.list.first = self:pageOf(i)
    self:freeCovers()
end

-- Painting ----------------------------------------------------------------------

-- A text in the fixed-width face, bold or not, cut at `max_width` (at its left with `left`).
local function mono(str, size, bold, fg, max_width, left)
    return TextWidget:new{ text = str or "", face = face(MONO, size), bold = bold or false, fgcolor = fg or colour.ink,
        max_width = max_width, truncate_left = left or false, padding = 0 }
end

function FilesListing:paintTo(bb)
    self:paintStrip(bb)
    self.list:paintTo(bb)
    if self.foot then self:paintFoot(bb) end
end

function FilesListing:paintOver(bb)
    self.list:paintOver(bb)
end

-- The strip: the path at the left, cut at its left; the count at the right; the line.
function FilesListing:paintStrip(bb)
    local s = D.strip
    local r = self.strip_rect
    local baseline = r.y + px(s.baseline)
    local right = px(D.right)
    if self.count_text then
        local count = mono(self.count_text, s.count_size, false, colour.ink)
        right = right - count:getWidth()
        LibraryPieces.paintAtBaseline(bb, count, right, baseline)
        count:free()
        right = right - px(s.gap)
    end
    local x = px(D.left)
    local path = mono(self.path_text, s.size, true, colour.ink, math.max(px(s.size), right - x), true)
    LibraryPieces.paintAtBaseline(bb, path, x, baseline)
    path:free()
    bb:paintRect(r.x, r.y + r.h, r.w, line(1), colour.ink)
end

function FilesListing:paintPage(bb, page)
    for _, s in ipairs(self:shown()) do
        local ok, err = pcall(self.paintEntry, self, bb, self.entries[s.i], s.i, s.rect)
        if not ok then logger.err("New interface: painting a row of Files failed:", err) end
    end
    self:fillMissingCovers()
end

-- The cover of a book's file, read once while its page is on screen.
function FilesListing:cover(entry)
    local c = self.covers[entry.path]
    if c then return c end
    local o = self.options
    local bb = o.cover and o.cover(entry.path)
    local b = D.book.cover
    c = { bb = bb, box = LibraryPieces.coverBox(bb, px(b.w), px(b.h)) }
    self.covers[entry.path] = c
    if not bb and not self.asked[entry.path] and o.not_in_cache and o.not_in_cache(entry.path) then
        self.asked[entry.path] = true
        self.missing = self.missing or {}
        table.insert(self.missing, entry.path)
    end
    return c
end

-- Covers the cache has nothing for yet: fill it in the background, then draw the page again.
function FilesListing:fillMissingCovers()
    local missing = self.missing
    self.missing = nil
    if not missing or not self.options.fill_cache then return end
    UIManager:nextTick(function()
        self.options.fill_cache(missing, function()
            self:freeCovers()
            if self.page then self:refresh(self.list_rect) end
        end)
    end)
end

function FilesListing:freeCovers()
    for _, c in pairs(self.covers) do
        c.box:free()
        if c.bb then c.bb:free() end
    end
    self.covers = {}
end

-- The right end of a row's text: before its dots, or the margin.
function FilesListing:textRight(entry)
    if self:hasDots(entry) then return px(D.dots.cell_x) - px(D.dots.gap) end
    return px(D.right)
end

function FilesListing:paintDots(bb, i, rect)
    local dots = FilesListing.dotsRect(rect)
    local open = self.dots_open == i
    if open then DesignTokens.paintOpenControl(bb, dots) end
    local key = open and "dots_open_icon" or "dots_icon"
    if not self[key] then
        self[key] = IconWidget:new{ file = open and "resources/icons/library/dots.svg" or "resources/icons/library/dots-grey.svg",
            width = px(D.dots.icon_w), height = px(D.dots.icon_h), alpha = true }
    end
    local icon = self[key]
    local size = icon:getSize()
    icon:paintTo(bb, dots.x + math.floor((dots.w - size.w) / 2), dots.y + math.floor((dots.h - size.h) / 2))
end

function FilesListing:paintEntry(bb, entry, i, rect)
    if not entry.filled and self.options.fill then
        entry.filled = true
        self.options.fill(entry)
    end
    if self.lit == i then
        DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(D.fill_right) - rect.x, rect.h)
    end
    local right = self:textRight(entry)
    if entry.kind == "book" then
        self:paintBook(bb, entry, rect, right)
    else
        local r = D.row
        local baseline = rect.y + px(r.baseline)
        local x = px(D.left)
        if entry.value and entry.value ~= "" then
            local value = mono(entry.value, r.value_size, false, colour.ink, math.floor((right - x) / 2))
            LibraryPieces.paintAtBaseline(bb, value, right - value:getWidth(), baseline)
            right = right - value:getWidth() - px(D.dots.gap)
            value:free()
        end
        local name = mono(entry.name, r.size, entry.kind == "folder", colour.ink, math.max(px(r.size), right - x))
        LibraryPieces.paintAtBaseline(bb, name, x, baseline)
        name:free()
    end
    if self:hasDots(entry) then self:paintDots(bb, i, rect) end
    DesignTokens.paintLightRule(bb, px(D.left), rect.y + rect.h - line(1), px(D.right) - px(D.left), line(1))
end

function FilesListing:paintBook(bb, entry, rect, right)
    local b = D.book
    self:cover(entry).box:paintTo(bb, px(b.cover.x), rect.y + px(b.cover.dy))
    local x = px(b.text_x)
    local w = math.max(px(b.name.size), right - x)
    local name = mono(entry.name, b.name.size, true, colour.ink, w)
    LibraryPieces.paintAtBaseline(bb, name, x, rect.y + px(b.name.baseline))
    name:free()
    if entry.title_line and entry.title_line ~= "" then
        local title = LibraryPieces.text(entry.title_line, face(font.regular, b.title.size), colour.ink, w)
        LibraryPieces.paintAtBaseline(bb, title, x, rect.y + px(b.title.baseline))
        title:free()
    end
    if entry.detail and entry.detail ~= "" then
        local detail = mono(entry.detail, b.detail.size, false, colour.value, w)
        LibraryPieces.paintAtBaseline(bb, detail, x, rect.y + px(b.detail.baseline))
        detail:free()
    end
end

-- The foot's cell: a line over it, then its label and the folder's path, centred; the
-- path cut at its left when the two do not fit.
function FilesListing:paintFoot(bb)
    local f = D.foot
    local r = self.foot_rect
    bb:paintRect(r.x, r.y - line(1), r.w, line(1), colour.ink)
    if self.foot_lit then DesignTokens.paintActiveFill(bb, r.x, r.y, r.w, r.h) end
    local baseline = r.y + px(f.baseline)
    local label = LibraryPieces.text(self.foot.label .. " ", face(font.semibold, f.size), colour.ink)
    local room = r.w - 2 * px(f.pad_x) - label:getWidth()
    local path = mono(self.path_text, f.size, true, colour.ink, math.max(px(f.size), room), true)
    local x = r.x + math.floor((r.w - label:getWidth() - path:getWidth()) / 2)
    LibraryPieces.paintAtBaseline(bb, label, x, baseline)
    LibraryPieces.paintAtBaseline(bb, path, x + label:getWidth(), baseline)
    label:free()
    path:free()
end

-- Taps and gestures ------------------------------------------------------------

--- Repaint part of the listing: the page holding it does.
function FilesListing:refresh(rect)
    if self.page then self.page:refresh(rect) end
end

function FilesListing:tapPage(_, pos)
    local i, dots = self:dotsAt(pos)
    if i then
        if self.options.on_dots then self.options.on_dots(i, dots) end
        return
    end
    for _, s in ipairs(self:shown()) do
        if s.rect:contains(pos) then
            if self.options.on_open then self.options.on_open(s.i) end
            return
        end
    end
end

function FilesListing:onTap(pos)
    if self.foot_rect and self.foot_rect:contains(pos) then
        if self.foot.on_tap then self.foot.on_tap() end
        return true
    end
    if self.list_rect:contains(pos) then return self.list:onTap(pos) end
    return true
end

function FilesListing:onSwipe(ges)
    if self.list_rect:contains(ges.pos) then self.list:onSwipe(ges) end
    return true
end

function FilesListing:onPan(ges)
    if self.list_rect:contains(ges.start_pos or ges.pos) then self.list:onPan(ges) end
    return true
end

function FilesListing:onPanRelease(ges) self.list:onPanRelease(ges) return true end
function FilesListing:onHoldRelease(ges) self.list:onHoldRelease(ges) return true end

-- A long press on a row with dots is a shortcut to them; on the bar it starts a drag of
-- the handle, as on the other pages.
function FilesListing:onHold(ges)
    if not self.list_rect:contains(ges.pos) then return true end
    if self.list:zoneAt(ges.pos) ~= "list" then return self.list:onHold(ges) end
    for _, s in ipairs(self:shown()) do
        local entry = self.entries[s.i]
        if s.rect:contains(ges.pos) and self:hasDots(entry) then
            if self.options.on_dots then self.options.on_dots(s.i, FilesListing.dotsRect(s.rect)) end
            return true
        end
    end
    return true
end

--[[--
Light entry `i` (its fill) for a moment at the tap, then run `fn`, as a list page lights
a row. `window` is what to repaint (the page's window).
]]
function FilesListing:litFor(i, window, fn)
    local rect = self:entryRect(i)
    if window and rect then
        self.lit = i
        UIManager:setDirty(window, "fast", rect)
        UIManager:forceRePaint()
        self.lit = nil
        UIManager:setDirty(window, "ui", rect)
    end
    fn()
end

--- Light the foot's cell at the tap, then run `fn`.
function FilesListing:footLitFor(window, fn)
    if window and self.foot_rect then
        self.foot_lit = true
        UIManager:setDirty(window, "fast", self.foot_rect)
        UIManager:forceRePaint()
        self.foot_lit = nil
    end
    fn()
end

--- Mark entry `i`'s dots open (nil: none), repainting only the open control.
function FilesListing:setDotsOpen(i)
    local before = self.dots_open
    self.dots_open = i
    for _, k in ipairs({ before, i }) do
        local rect = k and self:entryRect(k)
        if rect then self:refresh(DesignTokens.openControlRect(FilesListing.dotsRect(rect))) end
    end
end

function FilesListing:free()
    self:freeCovers()
    for _, key in ipairs({ "dots_icon", "dots_open_icon" }) do
        if self[key] then self[key]:free() end
        self[key] = nil
    end
end

return FilesListing
