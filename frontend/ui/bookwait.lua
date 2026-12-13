--[[--
The designed wait while a book opens, or closes and saves its cache.

When the new interface is on (see @{ui.unifiedinterface}):

1. At once, the tapped book's row (or the home's "reading now" block) turns grey and
   says "Opening"; nothing else on the screen changes. The screens that show books do
   that part themselves.
2. If the wait passes `THRESHOLD_SECONDS`, the reading bars come up with the book's
   cover and title, and the wait's own mark sits in the page area: an open rectangle
   that fills, with "Opening" under it, driven by the engine's progress reports
   (`readerrolling.lua` calls `BookWait.progress`). It is not the reading meter, which
   would read as "this far through the book". The bottom bar shows the book's place
   as last saved, held still, or an empty track and no numbers if that is not known.
3. When the book is ready, only the page area fills in; the bars stay up until the
   first tap, as they do after any tap (`BookWait.finish` says whether step 2 ran).

The same screen, saying "Closing", covers a book that saves its cache as it closes.
The old notice box ("Opening file …") and the hairline bar at the top left do not
appear while the new interface is on.

The engine blocks the event loop while it loads, so no timer can fire then: the wait
screen is painted straight to the screen from the progress reports, as the old bar
was. Formats without progress reports (PDF, DjVu) only get step 1.

@module ui.bookwait
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")
local UnifiedInterface = require("ui/unifiedinterface")
local logger = require("logger")
local time = require("ui/time")
local _ = require("gettext")
local Screen = Device.screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour

local BookWait = {
    -- Open choice: how long a wait may be before the bars and the meter come up.
    THRESHOLD_SECONDS = 1,
    -- How often the meter may be redrawn while it moves.
    UPDATE_SECONDS = 0.5,
    -- Open choice: the edge the wait's mark fills from, "left" or "right".
    FILL_FROM = "left",
    -- For renders: called with the kind ("opening" or "closing") right after the
    -- wait screen is painted (and after each later repaint of the mark), while the
    -- engine still holds the event loop.
    on_painted = nil,
    on_progress_painted = nil,
}

-- The wait's mark in the page area, as drawn (design units): an open rectangle with
-- a 1 px border and a solid fill inset 2 from its outer edge, and the word under it.
local D = {
    mark = { y = 352, w = 200, h = 14, border = 1, corner = 2, inset = 2 },
    label = { size = 12, baseline = baselineOf(376, 12) },
}

local LABELS = { opening = _("Opening"), closing = _("Closing") }

local current -- the wait in progress: { kind, file, title, authors, position, start, shown, next_update }

--- Is a wait in progress?
function BookWait.isActive()
    return current ~= nil
end

--[[--
Start a wait for `book` ({ file, title, authors }; title and authors are looked up
if missing). `kind` is "opening" or "closing". Does nothing unless the new interface
is on. A second call for the same book keeps the first one's start time.
`book.position` ({ page, total, chapter, ticks }) is the book's place for the bottom
bar; when opening, it is read from the book's saved settings if not given.
]]
function BookWait.begin(kind, book)
    if not UnifiedInterface.isEnabled() then return end
    if current and current.file == book.file and current.kind == kind then return end
    BookWait.finish()
    current = { kind = kind, file = book.file, title = book.title, authors = book.authors,
        position = book.position, start = time.now() }
    if not current.position and book.file then current.position = BookWait.savedPosition(book.file) end
    if not current.title and book.file then
        local ok, LibraryBooks = pcall(require, "apps/filemanager/librarybooks")
        if ok then
            local described = LibraryBooks.describe(book.file)
            current.title, current.authors = described.title, described.authors
        end
    end
end

--- Whether the designed wait would be used.
function BookWait.isEnabled()
    return UnifiedInterface.isEnabled()
end

--- The open book's place ({ page, total, chapter, ticks }), read before it closes.
function BookWait.positionOf(ui)
    local ok, position = pcall(function()
        local page = ui:getCurrentPage()
        return { page = page, total = ui.document:getPageCount(),
            chapter = ui.toc and ui.toc:getTocTitleByPage(page) or nil,
            ticks = ui.toc and ui.toc:getTocTicksFlattened() or nil }
    end)
    return ok and position or nil
end

--- The book's place as last saved ({ page, total }), or nil if it was never read.
function BookWait.savedPosition(file)
    local ok, info = pcall(function() return require("ui/widget/booklist").getBookInfo(file) end)
    if not ok or not info or not info.percent_finished or not info.pages then return nil end
    local total = tonumber(info.pages)
    if not total or total < 1 then return nil end
    return { page = math.max(1, math.min(total, math.floor(info.percent_finished * total + 0.5))), total = total }
end

-- Paint the whole wait screen: the reading bars over a blank page, and the mark.
local function paintScreen(fraction)
    local ReadingBarsWidget = require("ui/widget/readingbarswidget")
    local cover_bb
    local ok_cover, LibraryBooks = pcall(require, "apps/filemanager/librarybooks")
    if ok_cover and current.file then cover_bb = LibraryBooks.cover(current.file) end
    local bars = ReadingBarsWidget:new{
        ui = { doc_props = { display_title = current.title or "", authors = current.authors } },
        icons_dir = "resources/icons/readingbars",
        cover_bb = cover_bb,
        waiting = true,
        wait_position = current.position,
        actions = {},
    }
    local bb = Screen.bb
    bb:paintRect(0, 0, Screen:getWidth(), Screen:getHeight(), colour.paper)
    bars:paintTo(bb, 0, 0)
    bars:onCloseWidget()
    if cover_bb then cover_bb:free() end
    local label = LibraryPieces.text(LABELS[current.kind], face(DesignTokens.font.italic, D.label.size), colour.value)
    LibraryPieces.paintAtBaseline(bb, label, math.floor((Screen:getWidth() - label:getWidth()) / 2), px(D.label.baseline))
    label:free()
    BookWait.paintMark(fraction)
    Screen:refreshUI(0, 0, Screen:getWidth(), Screen:getHeight())
end

--- Where the wait's mark is: the open rectangle, and nothing else.
function BookWait.markRegion()
    local w = px(D.mark.w)
    return Geom:new{ x = math.floor((Screen:getWidth() - w) / 2), y = px(D.mark.y), w = w, h = px(D.mark.h) }
end

--- Paint the mark, filled to `fraction` (0 to 1) from the `FILL_FROM` edge. Returns its region.
function BookWait.paintMark(fraction, bb)
    bb = bb or Screen.bb
    local m = D.mark
    local r = BookWait.markRegion()
    local corner = px(m.corner)
    bb:paintRect(r.x, r.y, r.w, r.h, colour.paper)
    bb:paintBorder(r.x, r.y, r.w, r.h, line(m.border), colour.ink, corner)
    local inset = px(m.inset) -- from the outer edge, as drawn: the 1 px border, then 1 of paper
    local inner_w, inner_h = r.w - 2 * inset, r.h - 2 * inset
    local fill_w = math.floor(inner_w * math.max(0, math.min(1, fraction or 0)) + 0.5)
    if fill_w > 0 then
        local fill_x = BookWait.FILL_FROM == "right" and r.x + inset + inner_w - fill_w or r.x + inset
        bb:paintRect(fill_x, r.y + inset, fill_w, inner_h, colour.ink)
    end
    return r
end

--[[--
The engine's progress, 0 to 1 (nil when it is done). Returns true if the wait took
it, so the old progress bar is not drawn.
]]
function BookWait.progress(fraction)
    if not current then return false end
    if fraction == nil then return true end
    local now = time.now()
    if not current.shown then
        if time.to_s(now - current.start) < BookWait.THRESHOLD_SECONDS then return true end
        local ok, err = pcall(paintScreen, fraction)
        if not ok then
            logger.err("New interface: painting the book wait failed:", err)
            current = nil
            return false
        end
        current.shown = true
        current.next_update = now + time.s(BookWait.UPDATE_SECONDS)
        if BookWait.on_painted then BookWait.on_painted(current.kind) end
        return true
    end
    if now >= current.next_update then
        local region = BookWait.paintMark(fraction)
        Screen:refreshUI(region.x, region.y, region.w, region.h)
        current.next_update = now + time.s(BookWait.UPDATE_SECONDS)
        if BookWait.on_progress_painted then BookWait.on_progress_painted(current.kind, fraction) end
    end
    return true
end

--- End the wait. Returns true if the wait screen was on the screen.
function BookWait.finish()
    local shown = current ~= nil and current.shown == true
    current = nil
    return shown
end

return BookWait
