--[[--
A book's information, as a box (the new interface's in place of the stock "Book
information" page).

The house box (@{ui.widget.modalbox}), placed as drawn: 28 in from each side, its top
at 40 and its foot at 652, with no footer: it only shows things, so the close mark (or
a tap on the shade) is the way out. Inside:

* the cover, the whole title (wrapped, never cut), the author, and the progress as
  the book list shows it (a meter and a percentage, or New, Finished, On hold);
* the description, when there is one, as a paragraph;
* facts in groups (THE BOOK, READING, THE FILE). A fact with nothing to say is left
  out, never "N/A", and a group with no facts is left out.

When the content is taller than the box it turns by the page (a swipe up or down),
with the house thin scroll bar at the body's right edge. A page breaks before a group
that does not fit whole; a description breaks between lines. The paging and the bar
are @{ui.widget.scrolllist}'s, with one row a page.

Read only: nothing here changes the book.

Sizes are the design's (drawn at 536 x 724), in the table `D`, from the body's top
left. `BookInfo:show` opens it (through `UnifiedInterface.try`, so an error falls
back to the stock page).

@module apps.filemanager.bookinformationbox
]]

local BD = require("ui/bidi")
local BookList = require("ui/widget/booklist")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")
local ScrollList = require("ui/widget/scrolllist")
local TextBoxWidget = require("ui/widget/textboxwidget")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local T = require("ffi/util").template
local _ = require("gettext")
local N_ = _.ngettext

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight, fromBottom = DesignTokens.fromRight, DesignTokens.fromBottom
local colour = DesignTokens.colour
local font = DesignTokens.font

-- As drawn at 536 x 724 (design units); x and y from the body's top left, or `fromRight`
-- from the body's right edge (the box's foot: `fromBottom`, from the screen's foot).
local D = {
    box = { top = 40, bottom = fromBottom(72) },         -- the box's foot is held to the screen's foot
    left = 20, text_x = 112, right_inset = 30,       -- text runs from `left` to the body's width less `right_inset`
    cover = { x = 20, y = 16, w = 76, h = 112 },
    title = { size = 20, pitch = 25, baseline = baselineOf(14, 20) },
    author = { size = 14, pitch = 18, after_title = 26 },
    -- The meter's centre line, level with the cover's foot, or under a long title.
    meter = { y = 118, right = fromRight(208), after_text = 34, under = 10 }, -- from `text_x`
    progress = { x = fromRight(194), size = 12, below_meter = 3.6 },   -- from the body's right edge
    description = { size = 14.5, pitch = 22, first = 31.5, after = 20.5 },
    head_after = 16,                                 -- from the cover's foot to the first group's rule
    group = { label_size = 10, label_baseline = 22, letter_gap = 1.2, first_row = 53.5, after = 18.5 },
    fact = { name_size = 13, value_size = 14.5, pitch = 20, row = 30 },
    page = { continued_top = 12, bottom = 8 },      -- room above a page that starts mid-text, and under every page
    rail_from_right = 10,                            -- the bar at rest, from the body's right edge
}

local BookInformationBox = { D = D }

-- Facts ---------------------------------------------------------------------------

local function present(v)
    if not v then return nil end
    v = util.trim(tostring(v))
    if v == "" then return nil end
    return v
end

-- A list kept in a book's metadata one entry a line (authors, keywords), as one line.
local function joinLines(v)
    v = present(v)
    if not v then return nil end
    local parts = {}
    for _, part in ipairs(util.splitToArray(v, "\n")) do
        part = util.trim(part)
        if part ~= "" then table.insert(parts, BD.auto(part)) end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

--- A language's name ("English"), from its code ("en", "en-GB", "en_GB"); else the code.
function BookInformationBox.languageName(code)
    code = present(code)
    if not code then return nil end
    local Language = require("ui/language")
    local names = Language.language_names or {}
    local underscored = code:gsub("-", "_")
    local base = underscored:match("^([^_]+)")
    return names[code] or names[underscored] or (base and names[base:lower()]) or code
end

--- The file's date in words, without the time: "12 December 2026".
function BookInformationBox.dateText(seconds)
    if not seconds then return nil end
    local month = os.date("%B", seconds)
    local months = require("datetime").longMonthTranslation or {}
    -- @translators A date: %1 the day of the month, %2 the month's name, %3 the year. Reorder as your language writes dates.
    return T(_("%1 %2 %3"), tonumber(os.date("%d", seconds)), months[month] or month, os.date("%Y", seconds))
end

--- A file's size, rounded: "440 kB", "2.5 MB" (a decimal only under 10).
function BookInformationBox.sizeText(size)
    local text = util.getFriendlySize(size) or ""
    return (text:gsub("^(%d+%.?%d*)", function(n)
        n = tonumber(n)
        if n >= 10 then return string.format("%d", math.floor(n + 0.5)) end
        return (string.format("%.1f", n):gsub("%.0$", ""))
    end))
end

--- A series and its number: "Name #3", or the name alone.
function BookInformationBox.seriesText(series, index)
    series = present(series)
    if not series then return nil end
    local n = tonumber(index)
    if not n or n == 0 then return BD.auto(series) end
    if n == math.floor(n) then n = string.format("%d", n) end
    return T(_("%1 #%2"), BD.auto(series), n)
end

--[[--
What the box shows, from plain values (every one may be nil):

`title`, `authors`, `description` (may be HTML), `series`, `series_index`, `keywords`,
`language`, `pages`, `status` ("new", "reading", "abandoned", "complete"), `percent`
(0..1), `page`, `rating` (1..5), `review`, `collections` (names), `filename`,
`filetype`, `size` (bytes), `folder` (as shown), `modified` (seconds).

Returns { title, authors, description, status, percent, progress_text,
groups = { { id, label, facts = { { name, value }, ... } }, ... } }, with no empty fact
and no empty group.
]]
function BookInformationBox.factsFrom(o)
    local facts = {
        title = present(o.title) or (o.filename and filemanagerutil.splitFileNameType(o.filename)) or "",
        authors = joinLines(o.authors),
        status = o.status or "new",
        percent = tonumber(o.percent),
    }
    local description = present(o.description)
    if description then description = present(util.htmlToPlainTextIfHtml(description)) end
    facts.description = description
    local LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
    facts.progress_text = LibraryBookListScreen.progressText({ status = facts.status, percent = facts.percent })

    local function group(id, label, list)
        local kept = {}
        for _, fact in ipairs(list) do
            if fact[2] ~= nil then table.insert(kept, { name = fact[1], value = fact[2] }) end
        end
        if #kept > 0 then table.insert(facts.groups, { id = id, label = label, facts = kept }) end
    end
    facts.groups = {}
    local pages = tonumber(o.pages)
    if pages and pages <= 0 then pages = nil end
    group("book", _("THE BOOK"), {
        { _("Series"), BookInformationBox.seriesText(o.series, o.series_index) },
        { _("Subjects"), joinLines(o.keywords) },
        { _("Language"), BookInformationBox.languageName(o.language) },
        { _("Length"), pages and T(N_("1 page", "%1 pages", pages), pages) or nil },
    })
    local page = tonumber(o.page)
    local rating = tonumber(o.rating)
    local collections = o.collections and #o.collections > 0 and table.concat(o.collections, ", ") or nil
    group("reading", _("READING"), {
        { _("Status"), BookList.getBookStatusString(facts.status, false, true) },
        { _("Place"), page and pages and T(_("Page %1 of %2"), page, pages) or nil },
        { _("Rating"), rating and rating > 0 and BookList.getBookRatingString(math.min(5, rating)) or nil },
        { _("Review"), present(o.review) },
        { _("Collections"), collections },
    })
    local kind
    if present(o.filetype) then
        kind = o.filetype:upper()
        if o.size then kind = kind .. ", " .. BookInformationBox.sizeText(o.size) end
    end
    group("file", _("THE FILE"), {
        { _("Name"), present(o.filename) and BD.filename(o.filename) or nil },
        { _("Kind"), kind },
        { _("Folder"), present(o.folder) },
        { _("Modified"), BookInformationBox.dateText(o.modified) },
    })
    return facts
end

--[[--
What the box shows for a book, read from where the stock page reads it. `bookinfo` is
the file browser's or the reader's book information module; the other two are
`BookInfo:show`'s arguments. Returns nil for a file that is not there any more (a
book in history that was deleted), which the stock page shows from its archive.
]]
function BookInformationBox.gather(bookinfo, doc_settings_or_file, book_props)
    local has_sidecar = type(doc_settings_or_file) == "table"
    local file = has_sidecar and doc_settings_or_file:readSetting("doc_path") or doc_settings_or_file
    local attr = file and lfs.attributes(file)
    if not attr or attr.mode ~= "file" then return nil end
    local ui = bookinfo.ui
    local is_current = bookinfo.document ~= nil and bookinfo.document.file == file
    local doc_settings = has_sidecar and doc_settings_or_file or nil
    if not doc_settings and is_current then doc_settings = ui.doc_settings end
    if not doc_settings and BookList.hasBookBeenOpened(file) then doc_settings = BookList.getDocSettings(file) end

    local props = bookinfo.extendProps(book_props or bookinfo:getDocProps(file), file)
    local o = {
        title = props.title, authors = props.authors, description = props.description,
        series = props.series, series_index = props.series_index, keywords = props.keywords,
        language = props.language,
    }
    local summary = doc_settings and doc_settings:readSetting("summary") or {}
    if is_current then
        -- The open book: its place now, not the one saved when it was last closed.
        o.pages = doc_settings:readSetting("doc_pages") or ui.document:getPageCount()
        o.page = ui:getCurrentPage()
        if o.page and o.pages and o.pages > 0 then o.percent = o.page / o.pages end
        o.status = summary.status or "reading"
    else
        local info = BookList.getBookInfo(file)
        o.status = BookList.getBookStatus(file)
        o.percent = info.percent_finished
        o.pages = props.pages or info.pages
        if doc_settings and o.percent and o.pages then
            o.page = math.max(1, math.floor(o.percent * o.pages + 0.5))
        end
    end
    o.rating = summary.rating
    o.review = summary.note
    o.collections = require("apps/filemanager/librarybookactions").collectionsOf(file)
    local folder, filename = util.splitFilePathName(file)
    o.filename = filename
    o.filetype = select(2, filemanagerutil.splitFileNameType(filename))
    o.size = attr.size
    o.folder = BD.dirpath(filemanagerutil.abbreviate(folder))
    o.modified = attr.modification
    local facts = BookInformationBox.factsFrom(o)
    facts.file = file
    return facts
end

-- Layout --------------------------------------------------------------------------

-- A paragraph that wraps, with lines `pitch` apart. Returns the widget, its line count,
-- and where a line's baseline sits in it.
local function paragraph(text, font_name, size, pitch, fg, width)
    local widget = TextBoxWidget:new{
        text = text, face = face(font_name, size), fgcolor = fg, width = width,
        line_height = px(pitch) / px(size) - 1,
    }
    widget:getSize() -- lays it out and renders every line
    local n = math.max(1, #(widget.vertical_string_list or {}))
    return widget, n, widget.line_glyph_baseline
end

local Content = {}
Content.__index = Content

--[[--
Lay the content out for a body `w` wide: `pieces` (what is painted, each with its top
and bottom in the whole column), and `breaks` (where a page may start: before a group,
between a description's lines, and, only for a group taller than a page, between its
rows).
]]
function Content:build(w)
    if self.built_w == w then return end
    self:freeWidgets()
    self.built_w = w
    self.widgets, self.pieces, self.breaks = {}, {}, {}
    local facts = self.facts
    local text_right = w - px(D.right_inset)
    local function keep(widget) table.insert(self.widgets, widget) return widget end
    local function piece(top, bottom, paint)
        local p = { top = top, bottom = bottom, paint = paint }
        table.insert(self.pieces, p)
        return p
    end

    -- The head: cover, title, author, progress.
    local c = D.cover
    self.cover_box = LibraryPieces.coverBox(self.cover_bb, px(c.w), px(c.h))
    local tx = px(D.text_x)
    local title, title_n, title_base = paragraph(BD.auto(facts.title), font.bold, D.title.size, D.title.pitch,
        colour.ink, text_right - tx)
    keep(title)
    local first_base = px(D.title.baseline)
    local last_base = first_base + (title_n - 1) * title.line_height_px
    local author, author_base
    if facts.authors then
        local n
        author, n, author_base = paragraph(facts.authors, font.regular, D.author.size, D.author.pitch,
            colour.value, text_right - tx)
        keep(author)
        local author_first = last_base + px(D.author.after_title)
        author.place_y = author_first - author_base
        last_base = author_first + (n - 1) * author.line_height_px
    end
    local meter_y = math.max(px(D.meter.y), last_base + px(D.meter.after_text))
    local head_bottom = math.max(px(c.y + c.h), meter_y + px(D.meter.under))
    self.title_first_base = first_base
    piece(0, head_bottom, function(bb, x, y)
        self.cover_box:paintTo(bb, x + px(c.x), y + px(c.y))
        title:paintTo(bb, x + tx, y + first_base - title_base)
        if author then author:paintTo(bb, x + tx, y + author.place_y) end
        local words_x = x + px(D.progress.x, w)
        if facts.status == "new" then
            words_x = x + tx -- "New" stands where the meter would, as in the list
        else
            LibraryPieces.paintMeter(bb, x + tx, y + meter_y, px(D.meter.right, w) - tx,
                facts.status == "complete" and 1 or (facts.percent or 0))
        end
        if facts.progress_text ~= "" then
            local words = LibraryPieces.text(facts.progress_text, face(font.regular, D.progress.size), colour.value)
            LibraryPieces.paintAtBaseline(bb, words, words_x, y + meter_y + px(D.progress.below_meter))
            words:free()
        end
    end)

    -- Lines of a paragraph as pieces: each one painted from the paragraph's own render.
    local function linesOf(widget, n, base, x_left, first_baseline, kind, extra)
        local lh = widget.line_height_px
        for i = 1, n do
            local src_y = (i - 1) * lh
            local top = first_baseline - base + src_y
            if i > 1 then table.insert(self.breaks, { y = top, kind = kind }) end
            local h = lh + (i == n and (widget.line_glyph_extra_height or 0) or 0)
            piece(top, top + h, function(bb, x, y)
                bb:blitFrom(widget._bb, x + x_left, y + top, 0, src_y, widget.width, h)
                if i == 1 and extra then extra(bb, x, y) end
            end)
        end
        return first_baseline + (n - 1) * lh
    end

    -- The description.
    local y
    if facts.description then
        local d = D.description
        local widget, n, base = paragraph(facts.description, font.regular, d.size, d.pitch, colour.ink,
            text_right - px(D.left))
        keep(widget)
        table.insert(self.breaks, { y = head_bottom, kind = "line" })
        local last = linesOf(widget, n, base, px(D.left), head_bottom + px(d.first), "line")
        y = last + px(d.after)
    else
        y = head_bottom + px(D.head_after)
    end

    -- The groups.
    local g, f = D.group, D.fact
    local label_face = face(font.semibold, g.label_size)
    local name_face = face(font.regular, f.name_size)
    for _, group in ipairs(facts.groups) do
        local top = y
        table.insert(self.breaks, { y = top, kind = "group" })
        piece(top, top + line(1), function(bb, x, py)
            DesignTokens.paintLightRule(bb, x + px(D.left), py + top, text_right - px(D.left), line(1))
        end).rule = true -- not drawn at the very top of a page
        local label_base = top + px(g.label_baseline)
        piece(label_base - px(g.label_size), label_base + px(4), function(bb, x, py)
            BookInformationBox.paintSpaced(bb, group.label, label_face, x + px(D.left), py + label_base, px(g.letter_gap))
        end)
        local base = top + px(g.first_row)
        for k, fact in ipairs(group.facts) do
            if k > 1 then base = base + px(f.row) end
            local widget, n, wbase = paragraph(fact.value, font.regular, f.value_size, f.pitch, colour.ink, text_right - tx)
            keep(widget)
            local row_base = base
            if k > 1 then table.insert(self.breaks, { y = row_base - wbase, kind = "forced" }) end
            base = linesOf(widget, n, wbase, tx, row_base, "forced", function(bb, x, py)
                local name = LibraryPieces.text(fact.name, name_face, colour.value, tx - px(D.left) - px(4))
                LibraryPieces.paintAtBaseline(bb, name, x + px(D.left), py + row_base)
                name:free()
            end)
        end
        y = base + px(g.after)
    end
    self.column_h = self.pieces[#self.pieces].bottom
end

--- Paint `text` with `gap` px between its letters (the groups' small capital labels).
function BookInformationBox.paintSpaced(bb, text, text_face, x, baseline, gap)
    for _, char in ipairs(util.splitToChars(text)) do
        local glyph = LibraryPieces.text(char, text_face, colour.value)
        LibraryPieces.paintAtBaseline(bb, glyph, x, baseline)
        x = x + glyph:getWidth() + gap
        glyph:free()
    end
end

--[[--
Pages of the column for a body `h` tall: { { from, to, pad } }, where a page shows the
pieces whose top is in [from, to) moved up by `from` and down by `pad`.
]]
function Content:paginate(h)
    local pages = {}
    local last_bottom = self.column_h
    local from, pad = 0, 0
    local bottom_room = px(D.page.bottom)
    local function maxBottomBefore(y)
        local m = 0
        for _, p in ipairs(self.pieces) do
            if p.top >= from and p.top < y and p.bottom > m then m = p.bottom end
        end
        return m
    end
    while #pages < 100 do
        local room = h - pad - bottom_room
        if last_bottom - from <= room then
            table.insert(pages, { from = from, to = math.huge, pad = pad })
            break
        end
        local soft, forced
        for _, b in ipairs(self.breaks) do
            if b.y > from then
                if maxBottomBefore(b.y) - from <= room then
                    if b.kind == "forced" then forced = b else soft = b end
                end
            end
        end
        local cut = soft or forced
        if not cut then
            -- Nothing fits (a line taller than the body): take the next place a page may start.
            for _, b in ipairs(self.breaks) do
                if b.y > from then cut = b break end
            end
        end
        if not cut then
            table.insert(pages, { from = from, to = math.huge, pad = pad })
            break
        end
        table.insert(pages, { from = from, to = cut.y, pad = pad })
        from = cut.y
        pad = cut.kind == "group" and 0 or px(D.page.continued_top)
    end
    return pages
end

function Content:height(w, max_h)
    self:build(w)
    self.pages = self:paginate(max_h)
    self.scroll = nil -- laid out again on the next paint
    return max_h
end

--- The page `page` at `rect`: its pieces, but a group's rule at the very top of a page.
function Content:paintPage(bb, page, rect)
    for _, p in ipairs(self.pieces) do
        if p.top >= page.from and p.top < page.to and not (p.rule and p.top == page.from and page.from > 0) then
            p.paint(bb, rect.x, rect.y - page.from + page.pad)
        end
    end
end

function Content:list(area)
    if not self.scroll then
        self.scroll = ScrollList.new(self.pages, nil, {
            per_page = 1, top_pad = 0, row_h = area.h, control = false,
            paint_row = function(bb, page, rect) self:paintPage(bb, page, rect) end,
        })
        self.scroll.page = { refresh = function(_, rect) if self.box then self.box:refresh(rect) end end }
    end
    if not self.scroll.rect or self.scroll.rect.x ~= area.x or self.scroll.rect.y ~= area.y then
        self.scroll.options.rail_x = area.x + area.w - px(D.rail_from_right)
        self.scroll.options.row_h = area.h
        self.scroll:layout(area)
    end
    return self.scroll
end

function Content:paintTo(bb, x, y, w)
    local area = Geom:new{ x = x, y = y, w = w, h = self.box and self.box.content_h or 0 }
    self:list(area):paintTo(bb)
end

function Content:onSwipe(ges, area)
    return self:list(area):onSwipe(ges)
end

function Content:onTap(pos, area)
    return self:list(area):onTap(pos)
end

function Content:freeWidgets()
    for _, widget in ipairs(self.widgets or {}) do widget:free(true) end
    self.widgets = nil
    if self.cover_box then self.cover_box.free() end
    self.cover_box = nil
    self.built_w = nil
end

function Content:free()
    self:freeWidgets()
    if self.cover_bb then self.cover_bb:free() end
    self.cover_bb = nil
end

--- The content for `facts` (from `gather` or `factsFrom`), with the cover `cover_bb`
-- (a BlitBuffer the content frees, or nil for the placeholder).
function BookInformationBox.content(facts, cover_bb)
    return setmetatable({ facts = facts, cover_bb = cover_bb }, Content)
end

--- The box for `facts`, not yet shown.
function BookInformationBox.box(facts, cover_bb)
    local ModalBox = require("ui/widget/modalbox")
    local content = BookInformationBox.content(facts, cover_bb)
    local box = ModalBox:new{
        name = "bookinformation",
        title = _("Information"),
        footer = false,
        design_top = D.box.top, design_bottom = D.box.bottom,
        content = content,
    }
    content.box = box
    return box
end

--[[--
Show a book's information as a box. `BookInfo:show` calls it with its own arguments.
Returns the box, or nil when the stock page should show the book (a deleted file).
]]
function BookInformationBox.show(bookinfo, doc_settings_or_file, book_props)
    if BookInformationBox.fail_for_test then error("failing for a test") end
    local facts = BookInformationBox.gather(bookinfo, doc_settings_or_file, book_props)
    if not facts then return nil end
    local cover_bb = require("apps/filemanager/librarybooks").cover(facts.file)
    local box = BookInformationBox.box(facts, cover_bb)
    require("ui/uimanager"):show(box)
    return box
end

return BookInformationBox
