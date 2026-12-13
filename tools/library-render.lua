-- Windowless renders of the new interface's library screens, for review and pull requests.
-- Run by tools/library-render.sh as a user patch; do not load it on a device.
--
-- Turns the new interface on, drives KOReader with synthetic taps, saves PNGs in 16
-- greys like the Clara BW's screen, writes checks to checks.txt, and quits.
local Blitbuffer = require("ffi/blitbuffer")
local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local time = require("ui/time")
local Screen = Device.screen
local px = DesignTokens.px

local out = assert(os.getenv("LIBRARY_RENDER_DIR"), "LIBRARY_RENDER_DIR not set")
local set_name = os.getenv("LIBRARY_RENDER_SET") or "home"
local log = io.open(out .. "/checks.txt", "w")
local function say(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    log:write(table.concat(parts, " "), "\n")
    log:flush()
end

-- Render stand-ins: the new interface on, a fixed battery level and clock (so frames
-- compare), the Home folder shown as "Home", no keyboard shortcut column in lists.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function() return "9:41" end
require("ui/widget/menu").is_enable_shortcut = false

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function RD() return require("apps/reader/readerui").instance end
local function home() return FM() and FM().libraryhome end
local function homeScreen() return home() and home().screen end

local function tap(x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end
local function tapIn(rect) tap(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end

local function grab()
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    return bb
end

local function diff(a, b, skip)
    local n = 0
    local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = 0, H - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = 0, W - 1 do
            if ra[x] ~= rb[x] then
                local skipped = false
                for _, r in ipairs(skip or {}) do
                    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then skipped = true break end
                end
                if not skipped then
                    n = n + 1
                    x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
                end
            end
        end
    end
    if n == 0 then return 0 end
    return string.format("%d (in x %d..%d, y %d..%d)", n, x0, x1, y0, y1)
end

local grabs = {}
local function shoot(name, save)
    local bb = grab()
    if grabs[name] then grabs[name]:free() end
    grabs[name] = bb
    if save ~= false then bb:writePNG(out .. "/" .. name .. ".png") end
end

local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end
local function closeTop() UIManager:close(topWidget()) end

-- The rows of the first layer of an open layered menu, by label.
local function menuRow(menu, text)
    local layer = menu.layers[#menu.layers]
    for i, item in ipairs(layer.item_table) do
        local label = item.text_func and item.text_func() or item.text or ""
        if label:find(text, 1, true) == 1 then return layer:rowRect(i) end
    end
    error("no menu row " .. text)
end

local sets = {}

sets.home = {
    function() shoot("01-home") end,
    function()
        local screen = homeScreen()
        tapIn(screen.top_bar.cells.dots)
    end,
    function() shoot("02-home-dots-ways-out"); tap(px(20), H - px(40)) end,
    function()
        shoot("03-menu-closed", false)
        say("closing the dots menu restores the home (pixels changed, want 0):", diff(grabs["01-home"], grabs["03-menu-closed"]))
        tapIn(homeScreen():rowRect(4)) -- History
    end,
    function() shoot("04-history-over-home"); closeTop() end,
    function()
        shoot("05-history-closed", false)
        say("closing History returns to the home (want true):", homeScreen() ~= nil and topWidget() == homeScreen())
        say("...and the home is as it was (pixels changed, want 0):", diff(grabs["01-home"], grabs["05-history-closed"]))
        tapIn(homeScreen():rowRect(3)) -- Folders
    end,
    function()
        say("Folders shows the file browser (want true):", homeScreen() == nil and topWidget() == FM())
        FM():onHome() -- the house icon
    end,
    function()
        say("the house icon goes back to the home (want true):", homeScreen() ~= nil)
        tapIn(homeScreen().top_bar.cells.search)
    end,
    function() shoot("06-search-from-home"); closeTop() end,
    function()
        tapIn(homeScreen():nowRegion()) -- continue the book being read
    end,
    function()
        say("the reading now block opened the book (want true):", RD() ~= nil)
    end,
    function()
        -- Reading bars, then their dots: the reader's menu with the same ways out.
        G_reader_settings:saveSetting("reading_bars_on_tap", nil)
        tap(math.floor(W / 2), math.floor(H / 16))
    end,
    function() tapIn(RD().readingbars.bars.cells.menu) end,
    function() shoot("07-reader-dots-ways-out"); RD().readingbars:closeLayeredMenu() end,
    function() tapIn(RD().readingbars.bars.cells.back) end, -- the chevron
    function() end,
    function()
        say("the chevron goes to the home (want true):", RD() == nil and homeScreen() ~= nil)
        shoot("08-home-after-leaving-a-book")
    end,
}

local function list() return home() and home().list end
local function listRowDots(slot) return list():dotsRect(slot) end

sets.list = {
    function() tapIn(homeScreen():rowRect(1)) end, -- All books
    function()
        local load = home().last_load
        say(string.format("book list: %d books in %d folders, %.3f s to find, %.3f s to describe",
            load.books, load.folders, load.scan_s, load.describe_s))
        local per_book = (load.scan_s + load.describe_s) / math.max(1, load.books)
        say(string.format("...about %.1f ms a book here, so about %.2f s for 500 books on this machine",
            per_book * 1000, per_book * 500))
        shoot("01-book-list-reading")
        tapIn(list():filterRect(4)) -- All
    end,
    function() shoot("02-book-list-all"); list():turnPage(1) end,
    function()
        shoot("03-book-list-all-page-two", false)
        say("turning the page changes only the rows and the footer (pixels changed above the rows, want 0):",
            diff(grabs["02-book-list-all"], grabs["03-book-list-all-page-two"],
                { Geom:new{ x = 0, y = list():rowRect(1).y, w = W, h = H - list():rowRect(1).y } }))
        list():turnPage(-1)
    end,
    function() tapIn(listRowDots(2)) end,
    function() shoot("04-book-actions") ; tapIn(menuRow(home().layered_menu, "Status")) end,
    function() shoot("05-book-status-layer"); home().layered_menu:closeAll() end,
    function()
        shoot("06-actions-closed", false)
        say("closing the actions restores the list (pixels changed, want 0):",
            diff(grabs["02-book-list-all"], grabs["06-actions-closed"]))
        tapIn(listRowDots(3))
    end,
    function() tapIn(menuRow(home().layered_menu, "Remove from device")) end,
    function() shoot("07-remove-asks-first"); closeTop() end,
    function()
        say("the book is still there after Cancel (want true):", list() ~= nil and #list().shown > 0)
        tapIn(list():filterRect(2)) -- New
    end,
    function() shoot("08-book-list-new") end,
    function()
        list().actions.back()
    end,
    function()
        say("the list's chevron goes back to the home (want true):", list() == nil and topWidget() == homeScreen())
    end,
}

-- Opening a book. The emulator opens books in a tenth of a second, so the render
-- forces the slow path (a threshold of 0) and grabs the wait screen from inside the
-- engine's progress report, while the event loop is held.
local BookWait = require("ui/bookwait")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local open_file = filemanagerutil.openFile
local notices = 0
local show = UIManager.show
UIManager.show = function(this, widget, ...)
    if widget and not widget.invisible and widget.text and tostring(widget.text):find("Opening file", 1, true) then
        notices = notices + 1
    end
    return show(this, widget, ...)
end
local function grabBeforeOpening(name)
    filemanagerutil.openFile = function(...)
        filemanagerutil.openFile = open_file
        shoot(name)
        return open_file(...)
    end
end
local function forceSlowPath(name)
    BookWait.THRESHOLD_SECONDS = 0
    BookWait.on_painted = function()
        BookWait.on_painted = nil
        shoot(name)
    end
end
local function bookFile(name)
    return home().ui.file_chooser.path .. "/" .. name
end

sets.opening = {
    function()
        shoot("00-home", false)
        grabBeforeOpening("01-opening-from-home")
        forceSlowPath("02-wait-screen-after-a-second")
        tapIn(homeScreen():nowRegion())
    end,
    function() end,
    function()
        say("what changed on the home at the tap is only the reading now block (pixels changed elsewhere, want 0):",
            diff(grabs["00-home"], grabs["01-opening-from-home"], { homeScreen and grabs and require("ui/geometry"):new{
                x = 0, y = 140, w = W, h = 456 } }))
        say("the old notice box appeared (want 0 times):", notices)
        say("the book opened with the reading bars up (want true):", RD() ~= nil and RD().readingbars.bars ~= nil)
        shoot("03-the-page-fills-in")
        local bars = RD().readingbars.bars
        local top = bars.top_region
        say("the top bar changed when the page filled in (pixels changed, want few):",
            diff(grabs["02-wait-screen-after-a-second"], grabs["03-the-page-fills-in"],
                { Geom:new{ x = 0, y = top.y + top.h, w = W, h = H - top.y - top.h } }))
        -- Leave, then open a book never opened before: closing it saves its cache.
        tapIn(bars.cells.back)
    end,
    function() end,
    function()
        tapIn(homeScreen():rowRect(1)) -- All books
    end,
    function() tapIn(list():filterRect(2)) end, -- New
    function()
        local slot = 1
        grabBeforeOpening("04-opening-from-the-list")
        BookWait.THRESHOLD_SECONDS = 99 -- the quick path this time
        tapIn(list():rowRect(slot))
    end,
    function() end,
    function()
        say("a new book opened from the list (want true):", RD() ~= nil)
        forceSlowPath("05-closing-wait")
        BookWait.THRESHOLD_SECONDS = 0
        RD().readingbars:show()
    end,
    function() tapIn(RD().readingbars.bars.cells.back) end,
    function() end,
    function()
        say("closing showed the wait while the cache saved (want true):", grabs["05-closing-wait"] ~= nil)
        say("...and landed on the home (want true):", homeScreen() ~= nil)
        say("the old notice box appeared (want 0 times):", notices)
    end,
}

local function run(steps, i)
    local step = steps[i]
    if not step then
        for _, bb in pairs(grabs) do bb:free() end
        log:close()
        UIManager:quit()
        return
    end
    local ok, err = pcall(step)
    if not ok then say("step", i, "FAILED", err) end
    UIManager:scheduleIn(1.5, function() run(steps, i + 1) end)
end

local tries = 0
local function waitForHome()
    tries = tries + 1
    if homeScreen() then
        UIManager:scheduleIn(2, function() run(sets[set_name], 1) end)
    elseif tries > 60 then
        say("the library home never appeared")
        log:close()
        UIManager:quit()
    else
        UIManager:scheduleIn(0.5, waitForHome)
    end
end
UIManager:scheduleIn(1, waitForHome)
