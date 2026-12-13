--[[--
The designed wait while a book opens, or closes and saves its cache.

When the new interface is on (see @{ui.unifiedinterface}):

1. At once, the tapped book's row (or the home's "reading now" block) turns grey and
   says "Opening"; nothing else on the screen changes. The screens that show books do
   that part themselves.
2. If the wait passes `THRESHOLD_SECONDS`, the reading bars come up with the book's
   cover and title, and an "Opening" meter sits in the page area, driven by the
   engine's progress reports (`readerrolling.lua` calls `BookWait.progress`).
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

local px, face, baselineOf = DesignTokens.px, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour

local BookWait = {
    -- Open choice: how long a wait may be before the bars and the meter come up.
    THRESHOLD_SECONDS = 1,
    -- How often the meter may be redrawn while it moves.
    UPDATE_SECONDS = 0.5,
    -- For renders: called with the kind ("opening" or "closing") right after the
    -- wait screen is painted, while the engine still holds the event loop.
    on_painted = nil,
}

-- The meter in the page area, as drawn (design units).
local D = { meter = { y = 362, w = 200 }, label = { size = 12, baseline = baselineOf(378, 12) } }

local LABELS = { opening = _("Opening"), closing = _("Closing") }
local BAR_LABELS = { opening = _("Opening…"), closing = _("Closing…") }

local current -- the wait in progress: { kind, file, title, authors, start, shown, next_update }

--- Is a wait in progress?
function BookWait.isActive()
    return current ~= nil
end

--[[--
Start a wait for `book` ({ file, title, authors }; title and authors are looked up
if missing). `kind` is "opening" or "closing". Does nothing unless the new interface
is on. A second call for the same book keeps the first one's start time.
]]
function BookWait.begin(kind, book)
    if not UnifiedInterface.isEnabled() then return end
    if current and current.file == book.file and current.kind == kind then return end
    BookWait.finish()
    current = { kind = kind, file = book.file, title = book.title, authors = book.authors, start = time.now() }
    if not current.title and book.file then
        local ok, LibraryBooks = pcall(require, "apps/filemanager/librarybooks")
        if ok then
            local described = LibraryBooks.describe(book.file)
            current.title, current.authors = described.title, described.authors
        end
    end
end

-- Paint the whole wait screen: the reading bars over a blank page, and the meter.
local function paintScreen(fraction)
    local ReadingBarsWidget = require("ui/widget/readingbarswidget")
    local cover_bb
    local ok_cover, LibraryBooks = pcall(require, "apps/filemanager/librarybooks")
    if ok_cover and current.file then cover_bb = LibraryBooks.cover(current.file) end
    local bars = ReadingBarsWidget:new{
        ui = { doc_props = { display_title = current.title or "", authors = current.authors } },
        icons_dir = "resources/icons/readingbars",
        cover_bb = cover_bb,
        waiting = BAR_LABELS[current.kind],
        actions = {},
    }
    local bb = Screen.bb
    bb:paintRect(0, 0, Screen:getWidth(), Screen:getHeight(), colour.paper)
    bars:paintTo(bb, 0, 0)
    bars:onCloseWidget()
    if cover_bb then cover_bb:free() end
    BookWait.paintMeter(fraction)
    Screen:refreshUI(0, 0, Screen:getWidth(), Screen:getHeight())
end

-- Where the meter and its word are.
function BookWait.meterRegion()
    local w = px(D.meter.w)
    local x = math.floor((Screen:getWidth() - w) / 2)
    local top = px(D.meter.y) - px(6)
    return Geom:new{ x = x - px(20), y = top, w = w + px(40), h = px(D.label.baseline) + px(6) - top }
end

function BookWait.paintMeter(fraction)
    local region = BookWait.meterRegion()
    local bb = Screen.bb
    bb:paintRect(region.x, region.y, region.w, region.h, colour.paper)
    local w = px(D.meter.w)
    local x = math.floor((Screen:getWidth() - w) / 2)
    LibraryPieces.paintMeter(bb, x, px(D.meter.y), w, fraction)
    local label = LibraryPieces.text(LABELS[current.kind], face(DesignTokens.font.regular, D.label.size), colour.value)
    LibraryPieces.paintAtBaseline(bb, label, math.floor((Screen:getWidth() - label:getWidth()) / 2), px(D.label.baseline))
    label:free()
    return region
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
        local region = BookWait.paintMeter(fraction)
        Screen:refreshUI(region.x, region.y, region.w, region.h)
        current.next_update = now + time.s(BookWait.UPDATE_SECONDS)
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
