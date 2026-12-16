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
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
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

-- Pixels that changed outside `skip`, other than dots of the shade (DesignTokens.paintShade)
-- that came: a box brings the shade over the whole screen.
local function shadeOnly(a, b, skip)
    local n = 0
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = 0, H - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = 0, W - 1 do
            if ra[x] ~= rb[x] and not (rb[x] == 0 and (x + 2 * y) % 8 == 0) then
                local skipped = false
                for _, r in ipairs(skip or {}) do
                    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then skipped = true break end
                end
                if not skipped then n = n + 1 end
            end
        end
    end
    return n
end

local grabs = {}
local function shoot(name, save)
    local bb = grab()
    if grabs[name] then grabs[name]:free() end
    grabs[name] = bb
    if save ~= false then bb:writePNG(out .. "/" .. name .. ".png") end
end

-- A render saved earlier, as a grab, or nil if there is none at `path`.
local function loadRender(path)
    local f = io.open(path, "r")
    if not f then return nil end
    f:close()
    local img = require("ui/renderimage"):renderImageFile(path, false)
    if not img then return nil end
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(img)
    img:free()
    return bb
end

-- A piece of a grab, scaled up `scale` times pixel for pixel.
local function saveCrop(name, bb, rect, scale)
    local c = require("ffi/blitbuffer").new(rect.w * scale, rect.h * scale, bb:getType())
    for y = 0, rect.h * scale - 1 do
        for x = 0, rect.w * scale - 1 do
            c:setPixel(x, y, bb:getPixel(rect.x + math.floor(x / scale), rect.y + math.floor(y / scale)))
        end
    end
    c:writePNG(out .. "/" .. name .. ".png")
    c:free()
end

local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end
local function closeTop() UIManager:close(topWidget()) end
-- Leave the Search page by its way back: it puts its keyboard away too (closeTop would
-- close only the keyboard, the window on top).
local function closeSearch()
    local page = FM() and FM().filesearcher.search_page
    if page and page.screen then return page.screen:goBack() end
    closeTop()
end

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

-- Grab the screen as a lit control is sent, at the tap, before what it opens is built.
local function shootAtTheTap(name)
    local forceRePaint = UIManager.forceRePaint
    UIManager.forceRePaint = function(this, ...)
        forceRePaint(this, ...)
        UIManager.forceRePaint = forceRePaint
        shoot(name)
    end
end

-- Before and after: Home's frames from a run of this set on master, if copied by hand
-- to renders/home-before-this-change/.
local function pairWithBefore(name, after)
    local before = loadRender(out .. "/../home-before-this-change/" .. after .. ".png")
    if not before then return end
    local gap = px(24)
    local bb = Blitbuffer.new(2 * W + gap, H, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    bb:blitFrom(before, 0, 0, 0, 0, W, H)
    bb:blitFrom(grabs[after], W + gap, 0, 0, 0, W, H)
    bb:paintRect(W + math.floor(gap / 2) - 1, 0, 2, H, Blitbuffer.COLOR_BLACK)
    bb:writePNG(out .. "/" .. name .. ".png")
    bb:free()
    say("before and after,", after, "(pixels changed, master's against this):", diff(before, grabs[after]))
    before:free()
end

sets.home = {
    function()
        shoot("01-home")
        say("Home's pages:", homeScreen():pageCount(), "; the first holds blocks", homeScreen().pages[1].first, "to",
            homeScreen().pages[1].last)
        local body = homeScreen().body_rect
        -- A swipe up: Home's second page.
        UIManager:sendEvent(Event:new("Gesture", { ges = "swipe", direction = "north",
            pos = Geom:new{ x = px(200), y = body.y + px(400), w = 0, h = 0 },
            end_pos = Geom:new{ x = px(200), y = body.y + px(200), w = 0, h = 0 }, time = time.now() }))
    end,
    function()
        shoot("01b-home-second-page")
        local body = homeScreen().body_rect
        say("a swipe turned to the second page (want 2):", homeScreen():pageIndex())
        say("...and the bar did not change (pixels changed above the body, want 0):",
            diff(grabs["01-home"], grabs["01b-home-second-page"], { Geom:new{ x = 0, y = body.y, w = W, h = body.h } }))
        local rail = homeScreen().list:restRail()
        tap(rail.x + 1, rail.y + math.floor(rail.h / 2)) -- the bar at the right edge: the wider control
    end,
    function()
        shoot("01c-home-the-scroll-control")
        tap(px(200), homeScreen().body_rect.y + px(300)) -- on the list: the control goes
    end,
    function()
        shoot("01d-control-hidden", false)
        say("a tap on the list hides the control (pixels changed from the second page, want 0):",
            diff(grabs["01b-home-second-page"], grabs["01d-control-hidden"]))
        shootAtTheTap("01e-home-settings-lit-at-the-tap")
        tapIn(homeScreen():rowRect(#require("ui/widget/libraryhomescreen").ROWS)) -- Settings
    end,
    function()
        shoot("01f-the-settings-page")
        say("Settings opens the Settings page (want true):", home().settings_page ~= nil)
        home().settings_page.page:goBack()
    end,
    function()
        shoot("01g-back-from-settings", false)
        say("back from Settings, Home is on its first page (want 1):", homeScreen():pageIndex())
        say("...as it first was (pixels changed, want 0):", diff(grabs["01-home"], grabs["01g-back-from-settings"]))
        pairWithBefore("30-home-before-and-after", "01-home")
        -- To the second page again, for Tools.
        homeScreen().list.first = 2
        homeScreen():refresh(homeScreen().body_rect)
    end,
    function()
        local screen = homeScreen()
        local pages = {}
        for k, page in ipairs(screen.pages) do
            local names = {}
            for i = page.first, page.last do
                local block = screen.blocks[i]
                table.insert(names, block.kind == "row" and block.row.text or block.kind)
            end
            pages[k] = "page " .. k .. ": " .. table.concat(names, ", ")
        end
        say("Home's pages hold:", table.concat(pages, "; "))
        shootAtTheTap("01h-home-tools-lit-at-the-tap")
        local tools
        for i, row in ipairs(require("ui/widget/libraryhomescreen").ROWS) do
            if row.id == "tools" then tools = i end
        end
        tapIn(screen:rowRect(tools))
    end,
    function()
        shoot("01i-the-tools-page")
        say("Tools opens the Tools page (want true):", home().tools_page ~= nil)
        home().tools_page.page:goBack()
    end,
    function()
        shoot("01j-back-from-tools", false)
        say("back from Tools, Home is on its first page (want 1):", homeScreen():pageIndex())
        local screen = homeScreen()
        tapIn(screen.top_bar.cells.dots)
    end,
    function()
        shoot("02-home-dots-ways-out")
        pairWithBefore("31-home-dots-before-and-after", "02-home-dots-ways-out")
        tapIn(menuRow(home().layered_menu, "System"))
    end,
    function()
        shoot("02b-home-system-layer")
        local layer = home().layered_menu.layers[2]
        local texts = {}
        for i, item in ipairs(layer and layer.item_table or {}) do texts[i] = item.text end
        say("System holds:", table.concat(texts, ", "))
        tap(px(20), H - px(40))
    end,
    function()
        shoot("03-menu-closed", false)
        say("closing the dots menu restores the home (pixels changed, want 0):", diff(grabs["01-home"], grabs["03-menu-closed"]))
        tapIn(homeScreen().top_bar.cells.light)
    end,
    function() shoot("03b-home-sun-opens-the-light-menu"); tap(px(20), H - px(40)) end,
    function()
        shoot("03c-light-menu-closed", false)
        say("closing the light menu restores the home (pixels changed, want 0):", diff(grabs["01-home"], grabs["03c-light-menu-closed"]))
        shootAtTheTap("03d-home-history-lit-at-the-tap")
        tapIn(homeScreen():rowRect(4)) -- History
    end,
    function() shoot("04-history-over-home"); closeTop() end,
    function()
        shoot("05-history-closed", false)
        say("closing History returns to the home (want true):", homeScreen() ~= nil and topWidget() == homeScreen())
        say("...and the home is as it was (pixels changed, want 0):", diff(grabs["01-home"], grabs["05-history-closed"]))
        tapIn(homeScreen():rowRect(3)) -- Files
    end,
    function()
        local files = home().files
        say("Files shows the Files page (want true):", files ~= nil and files:isShown() and topWidget() == files.screen)
        files.screen:goBack() -- its way back: always Home
    end,
    function()
        say("the Files page's way back goes to the home (want true):", homeScreen() ~= nil and topWidget() == homeScreen())
        tapIn(homeScreen().top_bar.cells.search)
    end,
    function()
        shoot("06-search-from-home")
        say("search opens the Search page (want true):", FM().filesearcher.search_page ~= nil)
        closeSearch()
    end,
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

-- A book on the list, by the start of its title.
local function bookTitled(start)
    for _, book in ipairs(list().shown) do
        if book.title:find(start, 1, true) == 1 then return book end
    end
    error("no book " .. start)
end
local info_book
-- Whether the Information box drew `book`'s whole title: the title's text is the book's
-- own, and nothing in it was cut.
local function sayTitleWhole(box, book)
    local widget = box.content.widgets[1]
    local text = widget.text:gsub("\u{2068}", ""):gsub("\u{2069}", "")
    say("...the title drawn is the whole title (want true):", text == book.title and widget.line_with_ellipsis == nil,
        "(" .. #widget.vertical_string_list .. " lines)")
end
local function listRowDots(slot) return list():dotsRect(slot) end
-- A swipe on the book list, from the middle of its fourth row, as the gesture detector
-- sends it: `pos` where the finger came down, `end_pos` where it lifted.
local function swipeList(direction)
    local row = list():rowRect(4)
    local x, y = math.floor(W / 2), row.y + math.floor(row.h / 2)
    local d = px(120)
    local dx = direction == "west" and -d or direction == "east" and d or 0
    local dy = direction == "north" and -d or direction == "south" and d or 0
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "swipe", direction = direction, distance = d, time = time.now(),
        pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, end_pos = Geom:new{ x = x + dx, y = y + dy, w = 0, h = 0 },
    }))
end
-- Everything under the filters' rule: the list and its scroll bar.
local function listRegion() return list().list.rect end
-- A tap on cell `k` of the View menu's Layout row: 1 the list, 2 the grid.
local function tapLayoutCell(k)
    local layer = home().layered_menu.layers[1]
    local rect, cell = layer:rowRect(1), layer.rows[1]:cellRect(k)
    tap(rect.x + cell.x + math.floor(cell.w / 2), rect.y + cell.y + math.floor(cell.h / 2))
end
local FILTER_ALL, FILTER_READING, FILTER_NEW, FILTER_ON_HOLD = 1, 2, 3, 4
-- Pixels changed in the filters' strip (from its band's top down to the list) between
-- two frames, outside the bars of filters `i` and `j`: a change of filter moves no word.
local function stripChangedOutsideBars(a, b, i, j)
    local strip_top = px(70)
    return diff(a, b, {
        Geom:new{ x = 0, y = 0, w = W, h = strip_top }, listRegion(),
        list():barRect(i), list():barRect(j),
    })
end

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
        say("the list opens on (want reading):", list().filter)
        tapIn(list():filterRect(FILTER_ALL))
    end,
    function()
        shoot("02-book-list-all")
        say("changing the filter moves no word (pixels changed in the strip outside the two bars, want 0):",
            stripChangedOutsideBars(grabs["01-book-list-reading"], grabs["02-book-list-all"], FILTER_READING, FILTER_ALL))
        local bar = list():barRect(FILTER_ALL)
        say(string.format("the bar under All: x %d..%d, y %d..%d (pixels)", bar.x, bar.x + bar.w - 1, bar.y, bar.y + bar.h - 1))
        local words = {}
        for i, word in ipairs(list().filter_words) do
            words[i] = string.format("%s at x %d", list().FILTERS[i].text, word.x)
        end
        say("the words:", table.concat(words, ", "))
        saveCrop("02b-the-strip-2x", grabs["02-book-list-all"], Geom:new{ x = 0, y = px(62), w = px(400), h = px(60) }, 2)
        say("the list has", #list().shown, "books,", list().list.per_page, "rows a page,",
            list().list:pageCount(), "pages")
        swipeList("north")
    end,
    function()
        shoot("03-book-list-all-page-two")
        say("a swipe up shows the next page (want 8):", list().list.first)
        say("turning the page changes nothing above the list (pixels changed, want 0):",
            diff(grabs["02-book-list-all"], grabs["03-book-list-all-page-two"], { listRegion() }))
        swipeList("west")
    end,
    function()
        shoot("03b-after-a-swipe-left", false)
        say("a swipe left does nothing (pixels changed, want 0):",
            diff(grabs["03-book-list-all-page-two"], grabs["03b-after-a-swipe-left"]))
        local row = list():rowRect(4)
        tap(W - 3, row.y + math.floor(row.h / 2)) -- the bar at the right edge
    end,
    function()
        shoot("04-the-scroll-control-over-the-list")
        say("showing the control changes nothing outside it and its shadow (pixels changed, want 0):",
            diff(grabs["03-book-list-all-page-two"], grabs["04-the-scroll-control-over-the-list"],
                { list().list:controlRegion() }))
        say("the control abuts the filters' rule (want true):", list().list:controlBox().y == list().list.rect.y)
        local box = list().list:controlBox()
        tap(box.x + math.floor(box.w / 2), box.y + box.h - px(10)) -- the down arrow
    end,
    function()
        shoot("05-the-down-arrow-goes-to-the-last-page")
        say("the down arrow shows the last page (want 15):", list().list.first)
        -- Under the last page's rows: the list, with no book there.
        tap(px(100), list():rowRect(7).y + math.floor(list():rowRect(7).h / 2))
    end,
    function()
        shoot("06-the-last-page-part-empty")
        say("a tap on the list hides the control (want false):", list().list.control_shown)
        swipeList("north")
    end,
    function()
        shoot("06b-a-swipe-up-on-the-last-page", false)
        say("no wrap at the end: a swipe up on the last page changes nothing (pixels changed, want 0):",
            diff(grabs["06-the-last-page-part-empty"], grabs["06b-a-swipe-up-on-the-last-page"]))
        swipeList("south")
    end,
    function() swipeList("south") end, -- to the first page
    function() swipeList("south") end, -- and once more, at the start
    function()
        shoot("06c-back-on-the-first-page", false)
        say("no wrap at the start, and back on the first page the list is as it was (pixels changed, want 0):",
            diff(grabs["02-book-list-all"], grabs["06c-back-on-the-first-page"]))
        -- Mark row 2's dots open with no menu over them, to see all that changes.
        list():setActive(list():pageBooks()[2].file, 2)
    end,
    function()
        shoot("06d-dots-marked-open", false)
        say("marking a book's dots open changes nothing outside the dots' open control (pixels changed, want 0):",
            diff(grabs["02-book-list-all"], grabs["06d-dots-marked-open"], { list():openDotsRect(2) }))
        say("...and changes something inside it (want true):",
            diff(grabs["02-book-list-all"], grabs["06d-dots-marked-open"]) ~= 0)
        list():setActive(nil, 2)
    end,
    function()
        shoot("06e-dots-cleared", false)
        say("clearing the mark restores the list (pixels changed, want 0):",
            diff(grabs["02-book-list-all"], grabs["06e-dots-cleared"]))
        tapIn(listRowDots(2))
    end,
    function()
        shoot("07-book-actions")
        say("opening a book's actions changes nothing on the screen outside the dots' cell and the menu (pixels changed, want 0):",
            diff(grabs["02-book-list-all"], grabs["07-book-actions"],
                { list():openDotsRect(2), home().layered_menu.layers[1]:outerRegion() }))
        local row = list():rowRect(2)
        saveCrop("07b-the-open-dots-2x", grabs["07-book-actions"],
            Geom:new{ x = px(380), y = row.y, w = W - px(380), h = row.h }, 2)
        tapIn(menuRow(home().layered_menu, "Status"))
    end,
    function() shoot("08-book-status-layer"); home().layered_menu:closeAll() end,
    function()
        shoot("09-actions-closed", false)
        say("closing the actions restores the list (pixels changed, want 0):",
            diff(grabs["02-book-list-all"], grabs["09-actions-closed"]))
        tapIn(listRowDots(3))
    end,
    function() tapIn(menuRow(home().layered_menu, "Remove from device")) end,
    function() shoot("10-remove-asks-first"); closeTop() end,
    function()
        say("the book is still there after Cancel (want true):", list() ~= nil and #list().shown > 0)
        tapIn(list():filterRect(FILTER_ON_HOLD))
    end,
    function()
        shoot("10b-book-list-on-hold")
        local held = {}
        for _, book in ipairs(list().shown) do
            if book.status == "abandoned" then table.insert(held, book.title) end
        end
        say("On hold shows only books on hold (want true):", #held > 0 and #held == #list().shown)
        say("changing the filter moves no word, All to On hold (pixels changed in the strip outside the two bars, want 0):",
            stripChangedOutsideBars(grabs["09-actions-closed"], grabs["10b-book-list-on-hold"], FILTER_ALL, FILTER_ON_HOLD))
        tapIn(list():filterRect(FILTER_NEW))
    end,
    function()
        shoot("11-book-list-new")
        say("changing the filter moves no word, On hold to New (pixels changed in the strip outside the two bars, want 0):",
            stripChangedOutsideBars(grabs["10b-book-list-on-hold"], grabs["11-book-list-new"], FILTER_ON_HOLD, FILTER_NEW))
        tapIn(listRowDots(1))
    end,
    -- A book never opened: Status has New checked; Collections ends with New…, which
    -- asks for a name and makes a collection holding the book.
    function() tapIn(menuRow(home().layered_menu, "Status")) end,
    function()
        shoot("12-status-of-a-book-never-opened")
        local layer = home().layered_menu.layers[2]
        local checked = {}
        for _, item in ipairs(layer.item_table) do
            if item.checked_func() then table.insert(checked, item.text) end
        end
        say("a book never opened has four statuses, New checked (want New of 4):",
            table.concat(checked, ", ") .. " of " .. #layer.item_table)
        home().layered_menu:closeLayersAbove(home().layered_menu.layers[1])
    end,
    function() tapIn(menuRow(home().layered_menu, "Collections")) end,
    function() shoot("13-collections-with-new"); tapIn(menuRow(home().layered_menu, "New")) end,
    function()
        shoot("14-new-collection-prompt")
        local prompt
        for _, window in ipairs(UIManager._window_stack) do
            if window.widget.title == "Enter collection name" then prompt = window.widget end
        end
        say("New… opens the name prompt over the menu (want true):", prompt ~= nil and home().layered_menu ~= nil)
        prompt:setInputText("Plays in verse")
        for _, row in ipairs(prompt.buttons) do
            for _, button in ipairs(row) do
                if button.text == "Create" then button.callback() end
            end
        end
    end,
    function()
        shoot("15-new-collection-made")
        local menu = home().layered_menu
        local layer = menu.layers[#menu.layers]
        local on
        for _, item in ipairs(layer.item_table) do
            if item.text == "Plays in verse" then on = item.checked_func() end
        end
        say("the layer shows the new collection, switched on (want true):", on)
        say("...and the Collections row names it (want true):",
            (menu.layers[1].item_table[3].value_func() or ""):find("Plays in verse", 1, true) ~= nil)
        menu:closeAll()
    end,
    -- A book's Information, as a box: on a book that fits one screen, then on the book
    -- with the longest title.
    function() tapIn(list():filterRect(FILTER_ALL)) end, -- All, from the first page
    function()
        shoot("16-all-before-information", false)
        -- The first book on the page, with an author, whose information fits one screen.
        local BookInformationBox = require("apps/filemanager/bookinformationbox")
        info_book = nil
        for _, book in ipairs(list():pageBooks()) do
            local facts = not info_book and book.authors and BookInformationBox.gather(FM().bookinfo, book.file)
            if facts then
                local box = BookInformationBox.box(facts)
                say("...", book.title, "takes", #box.content.pages, "pages")
                if #box.content.pages == 1 then info_book = book end
                box:onCloseWidget()
            end
        end
        info_book = info_book or bookTitled("Frankenstein")
        say("a book whose information fits one screen:", info_book.title)
        tapIn(listRowDots(list():slotOf(info_book.file)))
    end,
    function()
        shoot("16a-actions-before-information")
        tapIn(menuRow(home().layered_menu, "Information"))
    end,
    function()
        shoot("16-information")
        local box = topWidget()
        say("Information opens the box (want bookinformation):", box.name)
        say("...with no footer and no Done (cells, want 0):", #box.buttons)
        say("...28 in from each side, its top at 40 and its foot at 652 (want true):",
            box.x == px(28) and box.w == W - 2 * px(28) and box.y == px(40) and box.y + box.h == px(652))
        say("...on one page, with no scroll bar (pages, want 1):", #box.content.pages)
        sayTitleWhole(box, info_book)
        tapIn(box.close_rect)
    end,
    function()
        shoot("17-information-closed", false)
        say("Information closed the book's actions as it opened (want true):", home().layered_menu == nil)
        say("closing the box restores the list (pixels changed, want 0):",
            diff(grabs["16-all-before-information"], grabs["17-information-closed"]))
        info_book = nil
        for _, book in ipairs(list().shown) do
            if not info_book or #book.title > #info_book.title then info_book = book end
        end
        local slot = list():slotOf(info_book.file)
        if not slot then -- on another page: go there
            for i, book in ipairs(list().shown) do
                if book == info_book then list().list:goToRow(i) end
            end
            list().list:refreshAll()
            slot = list():slotOf(info_book.file)
        end
        tapIn(listRowDots(slot))
    end,
    function() tapIn(menuRow(home().layered_menu, "Information")) end,
    function()
        shoot("18-information-longest-title")
        local box = topWidget()
        say("the book with the longest title has", #info_book.title, "characters in it")
        sayTitleWhole(box, info_book)
        say("...pages of information:", #box.content.pages)
        if #box.content.pages > 1 then
            local area = box:contentArea()
            local x, y = area.x + math.floor(area.w / 2), area.y + math.floor(area.h / 2)
            UIManager:sendEvent(Event:new("Gesture", {
                ges = "swipe", direction = "north", distance = px(120), time = time.now(),
                pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, end_pos = Geom:new{ x = x, y = y - px(120), w = 0, h = 0 },
            }))
        end
    end,
    function()
        local box = topWidget()
        if box.name == "bookinformation" and #box.content.pages > 1 then
            shoot("19-information-second-page")
            say("a swipe up shows the box's second page (want 2):", box.content.scroll.first)
        end
        box:onClose()
        -- None of the books here has a description, so draw one: the longest title's
        -- facts, with a description, a rating and two collections added.
        local BookInformationBox = require("apps/filemanager/bookinformationbox")
        local facts = BookInformationBox.gather(FM().bookinfo, info_book.file)
        facts.description = "A miser is visited on Christmas Eve by the ghost of his old partner and by three "
            .. "spirits, who show him his past, his present and the Christmas yet to come."
        local reading = facts.groups[2]
        table.insert(reading.facts, reading.facts[2].name == "Place" and 3 or 2, { name = "Rating", value = "★★★★☆" })
        reading.facts[#reading.facts].value = "Favorites, Short reads"
        UIManager:show(BookInformationBox.box(facts, require("apps/filemanager/librarybooks").cover(info_book.file)))
    end,
    function()
        shoot("19b-information-with-a-description")
        topWidget():onClose()
    end,
    -- The View menu behind the strip's dots, and the grid of covers.
    function()
        tapIn(list():filterRect(FILTER_ALL))
        local scroll = list().list
        if scroll.first ~= 1 then scroll:showFrom(1) end -- the first page, its covers loaded
    end,
    function()
        shoot("22-the-strip-at-rest")
        saveCrop("22b-the-strip-right-end-2x", grabs["22-the-strip-at-rest"],
            Geom:new{ x = px(380), y = px(60), w = W - px(380), h = px(62) }, 2)
        tapIn(list():viewDotsRect())
    end,
    function()
        shoot("23-the-view-menu")
        local menu = home().layered_menu
        say("the strip's dots open the View menu, the dots marked open (want true):",
            menu ~= nil and list().view_open == true)
        say("opening it changes nothing outside the dots' open control and the menu (pixels changed, want 0):",
            diff(grabs["22-the-strip-at-rest"], grabs["23-the-view-menu"],
                { DesignTokens.openControlRect(list():viewDotsCell()), menu.layers[1]:outerRegion() }))
        tapLayoutCell(2) -- the grid
    end,
    function()
        shoot("24-the-grid-behind-the-menu")
        local menu = home().layered_menu
        say("a tap on the grid's cell sets it at once, and the menu stays open (want grid true):",
            list().layout, menu ~= nil and not menu.closed)
        say("switching to the grid changes nothing above the rows outside the menu (pixels changed, want 0):",
            diff(grabs["23-the-view-menu"], grabs["24-the-grid-behind-the-menu"],
                { listRegion(), menu.layers[1]:outerRegion() }))
        tapLayoutCell(2) -- the cell in force: nothing
    end,
    function()
        shoot("24b-the-cell-in-force-tapped", false)
        say("a tap on the cell in force does nothing (pixels changed, want 0):",
            diff(grabs["24-the-grid-behind-the-menu"], grabs["24b-the-cell-in-force-tapped"]))
        home().layered_menu:closeAll()
    end,
    function()
        shoot("25-the-grid")
        say("the grid has", list().list.per_page, "books a page (want 8),", list().list:pageCount(), "pages")
        say("closing the View menu changes nothing above the rows (pixels changed, want 0):",
            diff(grabs["22-the-strip-at-rest"], grabs["25-the-grid"], { listRegion() }))
        swipeList("north")
    end,
    function()
        shoot("26-the-grid-page-two")
        say("a swipe up shows the grid's next page (want 9):", list().list.first)
        say("turning the grid's page changes nothing above the books (pixels changed, want 0):",
            diff(grabs["25-the-grid"], grabs["26-the-grid-page-two"], { listRegion() }))
        swipeList("south")
    end,
    function()
        shoot("26b-the-grid-back-on-page-one", false)
        say("back on the first page the grid is as it was (pixels changed, want 0):",
            diff(grabs["25-the-grid"], grabs["26b-the-grid-back-on-page-one"]))
        list():setActive(list():pageBooks()[3].file, 3)
    end,
    function()
        shoot("26c-grid-dots-marked-open", false)
        say("marking a book's dots open in the grid changes nothing outside the open control (pixels changed, want 0):",
            diff(grabs["25-the-grid"], grabs["26c-grid-dots-marked-open"], { list():openDotsRect(3) }))
        say("...and changes something inside it (want true):",
            diff(grabs["25-the-grid"], grabs["26c-grid-dots-marked-open"]) ~= 0)
        list():setActive(nil, 3)
        tapIn(list():dotsRect(3))
    end,
    function()
        shoot("27-the-grid-book-actions")
        say("opening a book's actions in the grid changes nothing outside its dots' open control and the menu (pixels changed, want 0):",
            diff(grabs["25-the-grid"], grabs["27-the-grid-book-actions"],
                { list():openDotsRect(3), home().layered_menu.layers[1]:outerRegion() }))
        home().layered_menu:closeAll()
    end,
    function()
        shoot("27b-the-grid-actions-closed", false)
        say("closing the actions restores the grid (pixels changed, want 0):",
            diff(grabs["25-the-grid"], grabs["27b-the-grid-actions-closed"]))
        tapIn(list():dotsRect(3))
    end,
    -- A grid book's Information opens the box, as from the list.
    function() tapIn(menuRow(home().layered_menu, "Information")) end,
    function()
        shoot("27c-information-from-the-grid")
        local box = topWidget()
        say("Information from a grid book opens the box (want bookinformation):", box.name)
        say("...and closes the book's actions as it opens (want true):", home().layered_menu == nil)
        tapIn(box.close_rect)
    end,
    function()
        shoot("27d-grid-information-closed", false)
        say("closing the box restores the grid (pixels changed, want 0):",
            diff(grabs["25-the-grid"], grabs["27d-grid-information-closed"]))
        tapIn(list():viewDotsRect())
    end,
    function() tapLayoutCell(1) end, -- the list
    function() home().layered_menu:closeAll() end,
    function()
        shoot("28-the-list-again")
        say("switching back restores the list (pixels changed, want 0):",
            diff(grabs["22-the-strip-at-rest"], grabs["28-the-list-again"]))
        say("...and the layout is saved (want list):", G_reader_settings:readSetting("library_book_list_layout"))
    end,
    -- Collections behind the chevron at the strip's end.
    function() tapIn(list():filterRect(FILTER_ALL)) end,
    function()
        shoot("29-the-strip-with-its-chevron")
        local mark = list():chevronMark()
        say("the chevron shows, with collections off the strip (want true):", mark ~= nil)
        say("the chevron and its tap target end before the thin line (want true):",
            mark.x + mark.w <= px(484) and list():chevronRect().x + list():chevronRect().w <= list():viewDotsRect().x)
        saveCrop("29b-the-chevron-2x", grabs["29-the-strip-with-its-chevron"],
            Geom:new{ x = px(180), y = px(62), w = px(356), h = px(60) }, 2)
        tapIn(list():chevronRect())
    end,
    function()
        shoot("30-more-filters-open")
        local menu = list().collection_menu
        say("the chevron opens the collections' menu (want true):", menu ~= nil)
        say("opening the menu changes nothing outside it and its shadow (pixels changed, want 0):",
            diff(grabs["29-the-strip-with-its-chevron"], grabs["30-more-filters-open"], { menu:outerRegion() }))
        local mark = list():chevronMark()
        say("the chevron's pixels do not change when the menu opens (pixels changed, want 0):",
            diff(grabs["29-the-strip-with-its-chevron"], grabs["30-more-filters-open"], {
                Geom:new{ x = 0, y = 0, w = W, h = mark.y }, Geom:new{ x = 0, y = mark.y + mark.h, w = W, h = H - mark.y - mark.h },
                Geom:new{ x = 0, y = mark.y, w = mark.x, h = mark.h }, Geom:new{ x = mark.x + mark.w, y = mark.y, w = W - mark.x - mark.w, h = mark.h },
            }))
        local dots = list():viewDotsRect()
        say("the menu leaves the strip's dots alone (want true):", not menu:outerRegion():intersectWith(dots))
        say(string.format("the menu's box: x %d..%d, top %d (pixels); the chevron x %d..%d; the dots from x %d",
            menu.box.x, menu.box.x + menu.box.w - 1, menu.box.y, mark.x, mark.x + mark.w - 1, dots.x))
        local names = {}
        for i, entry in ipairs(menu.names) do names[i] = entry.text end
        say("the menu lists:", table.concat(names, ", "))
        local row = list():rowRect(5)
        tap(px(100), row.y + math.floor(row.h / 2)) -- outside the menu
    end,
    function()
        shoot("30b-the-menu-closed", false)
        say("a tap outside closes the menu (want true):", list().collection_menu == nil)
        say("closing it restores the list (pixels changed, want 0):",
            diff(grabs["29-the-strip-with-its-chevron"], grabs["30b-the-menu-closed"]))
        tapIn(list():chevronRect())
    end,
    function()
        local menu = list().collection_menu
        for k = 1, #menu.names do
            if menu.names[k].text == "Gothic" then tapIn(menu:rowRect(k)) end
        end
    end,
    function()
        shoot("31-book-list-on-a-collection")
        local titles = {}
        for _, book in ipairs(list().shown) do table.insert(titles, book.title) end
        say("the list on Gothic shows:", table.concat(titles, "; "))
        say("the filter is saved (want collection:Gothic):", G_reader_settings:readSetting("library_book_list_filter"))
        say("choosing a collection moves no status word (pixels changed in the strip outside the two bars and the name's place, want 0):",
            diff(grabs["29-the-strip-with-its-chevron"], grabs["31-book-list-on-a-collection"], {
                Geom:new{ x = 0, y = 0, w = W, h = px(70) }, listRegion(),
                list():barRect(FILTER_ALL), Geom:new{ x = list().filter_words[6].x - px(15), y = px(70), w = px(484) - list().filter_words[6].x + px(15), h = px(50) },
            }))
        tapIn(list():filterRect(6)) -- the name
    end,
    function()
        shoot("32-the-menu-from-the-name")
        local names = {}
        for i, entry in ipairs(list().collection_menu.names) do names[i] = entry.text end
        say("the name opens the menu with the others (want no Gothic):", table.concat(names, ", "))
        list().collection_menu:close()
        tapIn(list():viewDotsRect())
    end,
    -- A collection in the grid: the same books, and the name and its bar stay on the strip.
    function() tapLayoutCell(2) end, -- the grid
    function() home().layered_menu:closeAll() end,
    function()
        shoot("33-a-collection-in-the-grid")
        local titles = {}
        for _, book in ipairs(list().shown) do table.insert(titles, book.title) end
        say("the grid on Gothic shows (want the same three):", list().layout, table.concat(titles, "; "))
        say("the grid keeps the strip, the name and its bar as they were (pixels changed above the books, want 0):",
            diff(grabs["31-book-list-on-a-collection"], grabs["33-a-collection-in-the-grid"], { listRegion() }))
        tapIn(list():viewDotsRect())
    end,
    function() tapLayoutCell(1) end, -- the list
    function()
        home().layered_menu:closeAll()
        -- More collections than a page holds, in memory only.
        local ReadCollection = require("readcollection")
        for _, name in ipairs({ "Poetry", "Read aloud", "Science fiction", "Sea stories", "Short reads", "Travel" }) do
            ReadCollection:addCollection(name)
        end
        list():setCollections(require("apps/filemanager/filemanagerlibraryhome").listCollections())
        UIManager:setDirty(list(), "ui")
    end,
    function() tapIn(list():chevronRect()) end,
    function()
        shoot("34-the-menu-first-page")
        local menu = list().collection_menu
        say("the menu has pages (want 2):", #menu.pages)
        tapIn(menu:footStrip())
    end,
    function()
        shoot("35-the-menu-second-page")
        local menu = list().collection_menu
        say("the foot strip turns to the next page (want 2):", menu.page)
        say("the menu keeps its size (pixels changed outside the box, want 0):",
            diff(grabs["34-the-menu-first-page"], grabs["35-the-menu-second-page"], { menu.box }))
        menu:close()
        tapIn(list():filterRect(FILTER_ALL))
    end,
    function()
        shoot("35b-back-on-all", false)
        say("a status tap takes the name off the strip (want true):", list().filter == "all" and list().filter_words[6] == nil)
    end,
    function()
        list().actions.back()
    end,
    function()
        say("the list's chevron goes back to the home (want true):", list() == nil and topWidget() == homeScreen())
        tapIn(homeScreen():nowRegion()) -- continue the book being read
    end,
    -- Information from the reader's menu: the bars, their dots, More, Book information.
    function() tap(math.floor(W / 2), math.floor(H / 16)) end,
    function()
        shoot("20-reader-bars", false)
        tapIn(RD().readingbars.bars.cells.menu)
    end,
    function() tapIn(menuRow(RD().readingbars.layered_menu, "More")) end,
    function() tapIn(menuRow(RD().readingbars.layered_menu, "Book information")) end,
    function()
        shoot("20-information-from-the-reader")
        local box = topWidget()
        say("the reader's menu opens the box too (want bookinformation):", box.name)
        tapIn(box.close_rect)
    end,
    function()
        shoot("21-reader-information-closed", false)
        say("closing it restores the bars and the page (pixels changed, want 0):",
            diff(grabs["20-reader-bars"], grabs["21-reader-information-closed"]))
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
-- The wait screen at three moments of filling: painted by the wait itself, while the
-- engine still holds the event loop, and checked to change only inside its mark.
local function forceSlowPathWithMoments(name)
    BookWait.THRESHOLD_SECONDS = 0
    BookWait.on_painted = function()
        BookWait.on_painted = nil
        shoot(name)
        local before
        for i, fraction in ipairs({ 0.1, 0.5, 0.9 }) do
            BookWait.paintMark(fraction)
            local moment = string.format("02%s-wait-filled-%d", string.char(96 + i), fraction * 100)
            shoot(moment)
            if before then
                say("the wait's fill changes only its rectangle (pixels changed outside it, want 0):",
                    diff(grabs[before], grabs[moment], { BookWait.markRegion() }))
            end
            before = moment
        end
    end
end
local function bookFile(name)
    return home().ui.file_chooser.path .. "/" .. name
end

sets.opening = {
    function()
        shoot("00-home", false)
        grabBeforeOpening("01-opening-from-home")
        forceSlowPathWithMoments("02-wait-screen-after-a-second")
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
    function() tapIn(list():filterRect(FILTER_NEW)) end, -- New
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

-- Taps in the reader: rails on a page of links, a link's jump and the way back.
local function readingBars() return RD().readingbars end
local function settle()
    local link = RD().link
    readingBars().stack_seen, readingBars().page_seen = #link.location_stack, RD():getCurrentPage()
end
local links_page, link_y
local function findPageOfLinks()
    local best, most = nil, 0
    for page = 1, 30 do
        RD().rolling:onGotoPage(page)
        local n = #(RD().document:getPageLinks(true) or {})
        if n > most then best, most = page, n end
    end
    RD().rolling:onGotoPage(best)
    local first = RD().document:getPageLinks(true)[1]
    return best, math.floor((first.start_y + first.end_y) / 2), most
end
local function linkAt(x, y)
    return RD().link:getLinkFromGes({ pos = Geom:new{ x = x, y = y, w = 0, h = 0 } }) ~= nil
end

-- The rails drawn over a grab, as a diagram for the pull request (not on the device).
local function railsDiagram(name, bb)
    local Blitbuffer = require("ffi/blitbuffer")
    local LibraryPieces = require("ui/widget/librarypieces")
    local d = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    d:blitFrom(bb)
    local rail = px(readingBars().RAIL_W)
    d:darkenRect(0, 0, rail, H, 0.18)
    d:darkenRect(W - rail, 0, rail, H, 0.18)
    d:paintRect(rail, 0, px(1), H, Blitbuffer.COLOR_BLACK)
    d:paintRect(W - rail - px(1), 0, px(1), H, Blitbuffer.COLOR_BLACK)
    local function label(text, size, cx, baseline)
        local t = LibraryPieces.text(text, DesignTokens.face(DesignTokens.font.bold, size))
        LibraryPieces.paintAtBaseline(d, t, cx - math.floor(t:getWidth() / 2), baseline)
        t:free()
    end
    local mid = math.floor(H / 2)
    label("‹", 40, math.floor(rail / 2), mid)
    label("Back", 13, math.floor(rail / 2), mid + px(24))
    label("›", 40, W - math.floor(rail / 2), mid)
    label("Forward", 13, W - math.floor(rail / 2), mid + px(24))
    local box = Geom:new{ x = math.floor(W / 2) - px(118), y = mid - px(44), w = px(236), h = px(88) }
    d:paintRoundedRect(box.x, box.y, box.w, box.h, Blitbuffer.COLOR_WHITE, px(6))
    d:paintBorder(box.x, box.y, box.w, box.h, px(1), Blitbuffer.COLOR_BLACK, px(6))
    label("Tap here", 15, math.floor(W / 2), box.y + px(30))
    label("shows or hides the bars", 13, math.floor(W / 2), box.y + px(52))
    label("a link here is followed", 13, math.floor(W / 2), box.y + px(72))
    d:writePNG(out .. "/" .. name .. ".png")
    d:free()
end

sets["reader-taps"] = {
    function() tapIn(homeScreen():nowRegion()) end,
    function() end,
    function()
        readingBars():dismiss(true)
        local n
        links_page, link_y, n = findPageOfLinks()
        say("a page of links found (page, links on it):", links_page, n)
        settle()
        UIManager:setDirty("all", "full")
    end,
    function()
        shoot("01-a-page-of-links")
        railsDiagram("02-the-rails-over-a-page-of-links", grabs["01-a-page-of-links"])
        local x = W - math.floor(px(readingBars().RAIL_W) / 2)
        -- This book's contents are centred, so no link reaches a rail here; the spec
        -- (readertaps_spec) puts links under the rails' taps.
        say("a link under the right rail's tap (this page: none; the spec covers it):", linkAt(x, link_y))
        tap(x, link_y)
    end,
    function()
        say("a tap in the right rail on a link turned forward (want true):", RD():getCurrentPage() == links_page + 1)
        say("...and followed nothing (history entries, want 0):", #RD().link.location_stack)
        RD().rolling:onGotoPage(links_page)
        settle()
        tap(math.floor(W / 2), link_y)
    end,
    function()
        local plugin = readingBars()
        say("a tap on a link in the middle followed it (history entries, want 1):", #RD().link.location_stack)
        say("...and brought the bars up with the way back (want true):",
            plugin.bars ~= nil and plugin.bars.way_back_rect ~= nil)
        say("...to the page of links (want " .. links_page .. "):", plugin.way_back and plugin.way_back.page)
        shoot("03-after-a-link-the-bars-and-the-way-back")
        -- Take the way back away and bring it back: only the chapter line may change.
        plugin.saved_way_back, plugin.way_back = plugin.way_back, nil
        plugin.bars:refreshChapterLine()
    end,
    function()
        shoot("04-the-chapter-line-without-the-way-back", false)
        local plugin = readingBars()
        plugin.way_back = plugin.saved_way_back
        plugin.bars:refreshChapterLine()
    end,
    function()
        local bars = readingBars().bars
        shoot("05-the-way-back-shown", false)
        say("showing the way back changes only the chapter line (pixels changed outside it, want 0):",
            diff(grabs["04-the-chapter-line-without-the-way-back"], grabs["05-the-way-back-shown"], { bars.chapter_region }))
        saveCrop("06-the-bottom-bar-with-the-way-back-2x", grabs["05-the-way-back-shown"],
            Geom:new{ x = 0, y = bars.bottom_region.y, w = W, h = H - bars.bottom_region.y }, 2)
        tapIn(bars.way_back_rect)
    end,
    function()
        say("the way back returned to the page of links (want true):", RD():getCurrentPage() == links_page)
        say("...and left the chapter line (want true):", readingBars().way_back == nil)
        shoot("07-back-on-the-page-of-links")
        readingBars():dismiss(true)
    end,
}

-- The contents as a page, with the scroll bar.
local function contentsPage() local top = topWidget() return top.name == "pagescreen" and top or nil end
sets.contents = {
    function() tapIn(homeScreen():nowRegion()) end,
    function() end,
    function()
        readingBars():show()
    end,
    function() tapIn(readingBars().bars.cells.contents) end,
    function()
        local page = contentsPage()
        say("the contents mark opened the contents page (want true):", page ~= nil)
        shoot("01-contents-opens-on-the-chapter-being-read")
        local list = page.body
        while list:turn(-1) do end
    end,
    function()
        shoot("02-contents-at-rest")
        tap(W - 3, math.floor(H / 2))
    end,
    function()
        local page = contentsPage()
        local list = page.body
        shoot("03-the-scroll-control-in-use")
        say("showing the control changes nothing outside it and its shadow (pixels changed, want 0):",
            diff(grabs["02-contents-at-rest"], grabs["03-the-scroll-control-in-use"], { list:controlRegion() }))
        local box = list:controlBox()
        tap(box.x + math.floor(box.w / 2), box.y + box.h - px(10)) -- the down arrow
    end,
    function()
        local page = contentsPage()
        local list = page.body
        shoot("04-a-page-down")
        say("a page down changes nothing above the list (pixels changed, want 0):",
            diff(grabs["03-the-scroll-control-in-use"], grabs["04-a-page-down"], { page.body_rect }))
        saveCrop("05-the-control-meets-the-bar-2x", grabs["04-a-page-down"],
            Geom:new{ x = W - px(90), y = page.bar_bottom - px(30), w = px(90), h = px(90) }, 2)
        local rect = list:rowRect(list.first)
        tap(px(100), rect.y + math.floor(rect.h / 2))
    end,
    function()
        shoot("06-back-in-the-book-at-that-entry")
        say("a tapped entry closed the page (want true):", contentsPage() == nil)
        -- Against renders made before a change, kept beside this folder by hand
        -- (renders/contents-before-this-change), if present.
        local before_dir = out .. "/../contents-before-this-change/"
        for _, name in ipairs({ "01-contents-opens-on-the-chapter-being-read", "02-contents-at-rest",
                                "03-the-scroll-control-in-use", "04-a-page-down", "06-back-in-the-book-at-that-entry" }) do
            local before = loadRender(before_dir .. name .. ".png")
            if before then
                say("unchanged against the render before this change:", name, "(pixels changed, want 0):",
                    diff(before, grabs[name]))
                before:free()
            end
        end
    end,
}

-- The Text menu behind "Aa", over a reflowable book.
local function textMenu() return readingBars().text_menu end
-- Pixels that differ inside `box`, leaving out `skip` (a rect, or a list of rects).
local function diffInside(a, b, box, skip)
    local n = 0
    local skips = skip and (skip.x and { skip } or skip) or {}
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = box.y, box.y + box.h - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = box.x, box.x + box.w - 1 do
            if ra[x] ~= rb[x] then
                local skipped = false
                for _, r in ipairs(skips) do
                    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then skipped = true break end
                end
                if not skipped then n = n + 1 end
            end
        end
    end
    return n
end
local function textRow(text)
    local menu = textMenu()
    local layer = menu.layers[#menu.layers]
    for i, item in ipairs(layer.item_table) do
        if item.text == text then return layer:rowRect(i), layer.rows[i], layer, i end
    end
    error("no row " .. text)
end
local function tapTextRow(text)
    local rect = textRow(text)
    tap(rect.x + px(40), rect.y + px(20))
end
-- Tap the door of slider row `text` in the top layer.
local function tapDoor(text)
    local rect, row = textRow(text)
    local door = row:doorRect()
    tap(rect.x + door.x + math.floor(door.w / 2), rect.y + door.y + math.floor(door.h / 2))
end
sets["text-menu"] = {
    function() tapIn(homeScreen():nowRegion()) end,
    function() end,
    function() readingBars():show() end,
    function() tapIn(readingBars().bars.cells.text) end,
    function()
        say("Aa opened the Text menu (want true):", textMenu() ~= nil)
        shoot("01-the-text-menu")
        local rect, row = textRow("Size")
        tap(rect.x + row.rail_x + math.floor(row.rail_w * 0.5 + 0.5), rect.y + px(57))
    end,
    function()
        shoot("02-size-set-from-the-rail")
        local menu = textMenu()
        local layer = menu.layers[1]
        local box = layer:box()
        local _, _, _, i = textRow("Size")
        say("the size changed (want 28):", RD().document.configurable.font_size)
        say("in the menu, only the Size row changed (pixels changed elsewhere in it, want 0):",
            diffInside(grabs["01-the-text-menu"], grabs["02-size-set-from-the-rail"], box, layer:rowRegion(i)))
        tapDoor("Size")
    end,
    function()
        local menu = textMenu()
        say("Size's door opened its layer, from the Size row (want 2, 2):", #menu.layers, menu.layers[1].opened_row)
        shoot("03-the-size-door")
        local rect, row = textRow("Size")
        tap(rect.x + row.plus_x + px(10), rect.y + px(20))
    end,
    function()
        say("plus moved the size by half a point (want 28.5):", RD().document.configurable.font_size)
        shoot("03b-size-plus-a-half")
        local menu = textMenu()
        local base, door = menu.layers[1], menu.layers[2]
        local i = 2 -- Size
        say("outside the door's layer, only the Size row changed in the menu (pixels changed elsewhere, want 0):",
            diffInside(grabs["03-the-size-door"], grabs["03b-size-plus-a-half"], base:box(),
                { door:outerRegion(), base:rowRegion(i) }))
        menu:closeLayersAbove(base)
    end,
    function() tapDoor("Margins") end,
    function()
        shoot("03c-the-margins-door")
        local menu = textMenu()
        local base, door = menu.layers[1], menu.layers[2]
        local i = 3 -- Margins
        local rect, row = base:rowRect(i), base.rows[i]
        local tip = rect.y + row:chevronTipY()
        say("Margins' door layer: its box's bottom edge, and the door chevron's tip (want equal):",
            door.y + door.h, tip)
        local d = row:doorRect()
        saveCrop("03c2-margins-door-bottom-on-the-chevron-tip-2x", grabs["03c-the-margins-door"],
            Geom:new{ x = rect.x + d.x - px(120), y = tip - px(40), w = px(120) + d.w + px(20), h = px(80) }, 2)
        menu:closeLayersAbove(base)
    end,
    function() tapDoor("Line spacing") end,
    function()
        shoot("03d-the-line-spacing-door")
        local menu = textMenu()
        menu:closeLayersAbove(menu.layers[1])
        tapTextRow("More font styling")
    end,
    function() tapDoor("Weight") end,
    function()
        shoot("03e-the-weight-door")
        local menu = textMenu()
        menu:closeLayersAbove(menu.layers[1])
        tapTextRow("More font styling")
    end,
    function()
        shoot("04-more-font-styling")
        tapTextRow("Rendering")
    end,
    function()
        shoot("05-rendering")
        local menu = textMenu()
        menu:closeLayersAbove(menu.layers[1])
    end,
    function() tapTextRow("Page layout") end,
    function()
        shoot("06-page-layout")
        tapTextRow("Paragraph indent")
    end,
    function()
        shoot("06b-paragraph-indent")
        local menu = textMenu()
        local layer = menu.layers[#menu.layers]
        local rect = layer:rowRect(4) -- Large
        tap(rect.x + px(40), rect.y + px(20))
    end,
    function()
        say("Large indent is the 2.4em tweak (want true):",
            (RD().styletweak:isTweakEnabled("paragraph_indent_large")))
        shoot("06c-paragraph-indent-large")
        local menu = textMenu()
        menu:closeLayersAbove(menu.layers[2])
    end,
    function() tapTextRow("Page") end,
    function()
        shoot("07-page")
        local menu = textMenu()
        menu:closeLayersAbove(menu.layers[1])
    end,
    function() tapTextRow("Font") end,
    function()
        shoot("08-fonts")
        local menu = textMenu()
        menu:closeAll()
    end,
}

-- Modals: each kind over a reading page, one over the home, and the stock screen
-- with the new interface off, for comparison.
local SpinWidget = require("ui/widget/spinwidget")
local SortWidget = require("ui/widget/sortwidget")
local function numberPicker()
    return SpinWidget:new{
        title_text = "Dictionary font size", info_text = "Applies to dictionary pop-ups",
        value = 20, value_min = 8, value_max = 32, default_value = 20,
        callback = function(spin) G_reader_settings:saveSetting("render_number", spin.value) end,
    }
end
local function arrangeList()
    return SortWidget:new{
        title = "Arrange collections",
        item_table = { { text = "Favorites" }, { text = "Gothic" }, { text = "Holiday reading" } },
        callback = function() end,
    }
end
local function valuesPage()
    local KeyValuePage = require("ui/widget/keyvaluepage")
    return KeyValuePage:new{
        title = "System statistics",
        kv_pairs = {
            { "KOReader version", "v2026.07.2-411" }, { "Up time", "2 h 14 min" },
            { "Time spent awake", "48 min" }, { "Battery", "77%" }, { "Memory in use", "41 MB" },
            { "Storage free", "11.7 GB of 12.5 GB" }, { "Wi-Fi", "Connected" },
        },
    }
end
local function languagePick()
    local menu = require("ui/translator"):genSettingsMenu()
    for _, item in ipairs(menu.sub_item_table) do
        if item.pick_setting == "translator_to_language" then return item end
    end
end
local current_modal
local function showModal(widget)
    current_modal = widget
    UIManager:show(widget)
end

sets.modals = {
    function()
        shoot("00-home", false)
        showModal(SpinWidget:new{ title_text = "Items per page", value = 14, value_min = 6, value_max = 30,
            default_value = 14, callback = function() end })
    end,
    function()
        shoot("01-number-over-the-home")
        say("opening the modal over the home adds only the shade outside it (other pixels changed, want 0):",
            shadeOnly(grabs["00-home"], grabs["01-number-over-the-home"], { current_modal:outerRegion() }))
        UIManager:close(current_modal)
    end,
    function() tapIn(homeScreen():nowRegion()) end,
    function() end,
    function()
        shoot("10-page", false)
        showModal(numberPicker())
    end,
    function()
        shoot("11-set-a-number")
        say("opening adds only the shade outside the modal and its shadow (other pixels changed, want 0):",
            shadeOnly(grabs["10-page"], grabs["11-set-a-number"], { current_modal:outerRegion() }))
        shoot("12-before-plus", false)
        local area = current_modal:contentArea()
        tapIn(Geom:new{ x = area.x + px(394), y = area.y + px(20), w = px(64), h = px(50) }) -- plus
    end,
    function()
        shoot("13-after-plus", false)
        local area = current_modal:contentArea()
        say("a stepper tap changes only the value (pixels changed elsewhere, want 0):",
            diff(grabs["12-before-plus"], grabs["13-after-plus"], { current_modal.content:valueRegion(1, area) }))
        say("the value went up by one (want 21):", current_modal.content.numbers[1].value)
        tapIn(current_modal.close_rect) -- the close mark: cancel
    end,
    function()
        shoot("14-closed", false)
        say("closing restores the page exactly (pixels changed, want 0):", diff(grabs["10-page"], grabs["14-closed"]))
        say("Cancel left the setting alone (want nil):", G_reader_settings:readSetting("render_number"))
        showModal(valuesPage())
    end,
    function()
        shoot("15-read-values")
        say("the values box only shows, so it has no footer (cells, want 0):", #current_modal.buttons)
        tapIn(current_modal.close_rect)
    end,
    function()
        shoot("15b-values-closed", false)
        say("...and its close mark closes it, restoring the page exactly (pixels changed, want 0):",
            diff(grabs["10-page"], grabs["15b-values-closed"]))
        showModal(arrangeList())
    end,
    function()
        shoot("16-arrange-items", false)
        local area = current_modal:contentArea()
        local rect = current_modal.content:rowRect(2, area)
        tap(area.x + px(376) + px(10), rect.y + math.floor(rect.h / 2)) -- Gothic up
    end,
    function()
        shoot("17-arrange-after-a-move")
        say("the move applied at once (want Gothic first):", current_modal.content.items[1].text)
        current_modal:onClose()
    end,
    function()
        local item = languagePick()
        item.callback(nil)
        current_modal = UIManager._window_stack[#UIManager._window_stack].widget
    end,
    function()
        shoot("18-pick-from-a-long-list")
        tapIn(current_modal.content:fieldRect(current_modal:contentArea()))
    end,
    function()
        local input = current_modal.content.input
        for c in ("fre"):gmatch(".") do input:addChars(c) end
    end,
    function()
        shoot("19-pick-searching-with-the-keyboard")
        if current_modal.content.input then current_modal.content.input:onCloseKeyboard() end
        current_modal:onClose()
    end,
    function()
        local DoubleSpinWidget = require("ui/widget/doublespinwidget")
        showModal(DoubleSpinWidget:new{
            title_text = "Read page duration limits",
            info_text = "Pages read faster or slower than these are not counted.",
            left_text = "Min", left_value = 5, left_min = 0, left_max = 120, left_default = 5,
            right_text = "Max", right_value = 90, right_min = 10, right_max = 7200, right_default = 90,
            unit = "s", callback = function() end,
        })
    end,
    function() shoot("20-set-two-numbers"); current_modal:onClose() end,
    -- The stock screens, with the new interface off.
    function()
        G_reader_settings:saveSetting("unified_interface", false)
        G_reader_settings:saveSetting("reading_bars_on_tap", false)
        showModal(numberPicker())
    end,
    function() shoot("21-stock-number-picker"); UIManager:close(current_modal) end,
    function() showModal(valuesPage()) end,
    function() shoot("22-stock-key-value-page"); UIManager:close(current_modal) end,
    function() showModal(arrangeList()) end,
    function() shoot("23-stock-sort-screen"); UIManager:close(current_modal) end,
    function()
        -- The stock language list: a level of the old top menu, ten to a page.
        RD().menu:onShowMenu(5) -- the search tab
        local function select(text)
            local menu = RD().menu.menu_container[1]
            for _, item in ipairs(menu.item_table) do
                local label = item.text or (item.text_func and item.text_func()) or ""
                if label:find(text, 1, true) == 1 then menu:onMenuSelect(item) return end
            end
            error("no menu item " .. text)
        end
        select("Settings")
        select("Translation settings")
        select("Translate to")
    end,
    function() shoot("24-stock-language-list"); RD().menu:onCloseReaderMenu() end,
    function()
        say("with the new interface off, the stock number picker is built (want true):",
            getmetatable(numberPicker()) == SpinWidget)
    end,
}

-- Long values and long arrange lists: a key-value page with tappable rows (and rows
-- with hold actions), one with long values, and a long sort list, as pages over the
-- home; then the stock screens with the new interface off. Placeholder values.
local KeyValuePage = require("ui/widget/keyvaluepage")
local BOOKS = { "Alice's Adventures in Wonderland", "Dracula", "Frankenstein; or, The Modern Prometheus",
    "Leaves of Grass", "Moby Dick; or, The Whale", "Romeo and Juliet", "The Adventures of Sherlock Holmes",
    "The Adventures of Tom Sawyer", "Treasure Island", "Pride and Prejudice", "Emma", "Persuasion",
    "Great Expectations", "Oliver Twist", "Bleak House", "Jane Eyre", "Wuthering Heights", "Agnes Grey",
    "The Tenant of Wildfell Hall", "A Tale of Two Cities", "Little Dorrit", "Sense and Sensibility" }
local opened_book, reset_book
local function booksByWeek()
    local kv = {}
    for i, title in ipairs(BOOKS) do
        table.insert(kv, { title, string.format("%d h %02d min (%d pages)", i % 5, (i * 7) % 60, 20 + i * 3),
            callback = function() opened_book = title end,
            hold_callback = function(page, item) reset_book = item.key; page:removeKeyValueItem(item) end })
        if i == 8 then kv[#kv].separator = true end
    end
    return KeyValuePage:new{ title = "Books by week", value_overflow_align = "right", kv_pairs = kv }
end
local function gestureOverview()
    local kv = {}
    local sections = {
        { "Tap corner", { { "Top left", "Toggle page flipping" }, { "Top right", "Toggle bookmark" },
            { "Bottom left", "Toggle frontlight, then show the reading bars, then a full screen refresh" } } },
        { "One-finger swipe", { { "Short diagonal swipe", "Full screen refresh" },
            { "Left edge down", "Decrease frontlight brightness: gesture distance" },
            { "Left edge up", "Increase frontlight brightness: gesture distance" },
            { "Right edge down", "Decrease frontlight warmth: gesture distance" },
            { "Right edge up", "Increase frontlight warmth: gesture distance" } } },
        { "Two-finger swipe", { { "⇒", "Table of contents" }, { "⇐", "Bookmarks" },
            { "⇓", "Decrease frontlight brightness: gesture distance" },
            { "⇑", "Increase frontlight brightness: gesture distance, then show the frontlight dialog" } } },
        { "Multiswipe", { { "⬅ ⬆", "Go to the previous chapter" }, { "⬅ ⬇", "Go to the next chapter" },
            { "⬆ ⬇", "Turn on or off the status bar, the reading bars, the page's progress and the clock" },
            { "⬇ ⬆ ⬇", string.rep("Toggle bookmark, then go to the next chapter, then ", 4) .. "a full screen refresh" } } },
    }
    for _, section in ipairs(sections) do
        table.insert(kv, { section[1], " " })
        for _, pair in ipairs(section[2]) do table.insert(kv, { pair[1], pair[2], key_bold = false }) end
        kv[#kv].separator = true
    end
    return KeyValuePage:new{ title = "Gestures in reader", value_overflow_align = "right", kv_pairs = kv }
end
local function longArrange()
    local item_table = {}
    for _, name in ipairs({ "Favorites", "Gothic", "Holiday reading", "To read", "Adventure", "Poetry",
        "Plays", "Austen", "Dickens", "Brontë sisters", "Whaling", "Detectives", "Childhood", "Letters",
        "Journeys", "Short stories", "Read aloud", "Finished in winter" }) do
        table.insert(item_table, { text = name })
    end
    return SortWidget:new{ title = "Arrange collections", item_table = item_table, callback = function() end }
end
local current_page
local function arrangeTap(which, row)
    local list = current_page.body.list
    local r = list:rowRect(row)
    local a = require("ui/widget/pagetakeovers").D.arrange
    tap(px(a[which]) + math.floor(px(a.arrow_w) / 2), r.y + math.floor(r.h / 2))
end

sets["long-values-and-arrange"] = {
    function()
        shoot("00-home", false)
        current_page = booksByWeek()
        UIManager:show(current_page)
    end,
    function()
        shoot("01-values-with-tappable-rows")
        say("a long page of values with tappable rows is a page (want true):",
            getmetatable(current_page) == require("ui/widget/pagescreen"))
        say("...going back to (want Home):", current_page.back_text)
        shoot("01b-before-a-turn", false)
        local r = current_page.body.list.rect
        UIManager:sendEvent(Event:new("Gesture", { ges = "swipe", direction = "north",
            pos = Geom:new{ x = px(200), y = r.y + px(400), w = 0, h = 0 },
            end_pos = Geom:new{ x = px(200), y = r.y + px(200), w = 0, h = 0 }, time = time.now() }))
    end,
    function()
        shoot("02-values-second-page")
        say("a swipe up turned to the second page (want 2):", current_page.body.list.first)
        say("...and changed nothing in the bar (pixels changed above the list, want 0):",
            diff(grabs["01b-before-a-turn"], grabs["02-values-second-page"],
                { Geom:new{ x = 0, y = current_page.bar_bottom, w = W, h = H - current_page.bar_bottom } }))
        -- The dots on the second page's first entry: its hold action (here it removes the row).
        local body = current_page.body
        tapIn(body:dotsRect(body.pages[2][1], body.list:rowRect(2)))
    end,
    function()
        shoot("03-a-row-removed-by-its-dots")
        say("the dots ran the row's hold action (want a title):", reset_book)
        local body = current_page.body
        body.list:goToRow(1)
        body.list:refreshAll()
    end,
    function()
        local body = current_page.body
        local r = body:entryRect(body.pages[1][3], body.list:rowRect(1))
        tap(r.x + px(60), r.y + math.floor(r.h / 2))
    end,
    function()
        say("a tap on a row ran its callback (want Frankenstein; or, The Modern Prometheus):", opened_book)
        UIManager:close(current_page)
    end,
    function()
        shoot("04-closed", false)
        say("closing restores the home exactly (pixels changed, want 0):", diff(grabs["00-home"], grabs["04-closed"]))
        current_page = gestureOverview()
        UIManager:show(current_page)
    end,
    function()
        shoot("05-long-values")
        local two = 0
        for _, entries in ipairs(current_page.body.pages) do
            for _, e in ipairs(entries) do if e.two_lines then two = two + 1 end end
        end
        say("values too wide beside their keys take a second line (entries of two lines, want 3 or more):", two)
        current_page.body.list:turn(1)
    end,
    function()
        shoot("05b-long-values-second-page")
        UIManager:close(current_page)
        current_page = longArrange()
        UIManager:show(current_page)
    end,
    function()
        shoot("06-long-arrange-list")
        say("a long sort list is a page (want true):", getmetatable(current_page) == require("ui/widget/pagescreen"))
        shoot("06b-before-a-move", false)
        arrangeTap("up_x", 3) -- Holiday reading up
    end,
    function()
        shoot("07-arrange-after-a-move")
        local list = current_page.body.list
        say("the move applied at once (want Holiday reading):", current_page.item_table[2].text)
        say("...and changed only the two rows (pixels changed elsewhere, want 0):",
            diff(grabs["06b-before-a-move"], grabs["07-arrange-after-a-move"], { list:rowRect(2):combine(list:rowRect(3)) }))
        arrangeTap("down_x", list.per_page) -- the page's last row, down
    end,
    function()
        shoot("08-a-move-off-the-page")
        say("a move off the page turns to the page it went to (want 2):", current_page.body.list:pageIndex())
        tapIn(current_page.back_cell)
    end,
    function()
        shoot("09-back", false)
        say("the way back leaves the page and restores the home exactly (pixels changed, want 0):",
            diff(grabs["00-home"], grabs["09-back"]))
    end,
    -- The stock screens, with the new interface off.
    function()
        G_reader_settings:saveSetting("unified_interface", false)
        current_page = booksByWeek()
        say("with the new interface off, the stock key-value page is built (want true):",
            getmetatable(current_page) == KeyValuePage)
        UIManager:show(current_page)
    end,
    function() shoot("21-stock-values-with-tappable-rows"); UIManager:close(current_page) end,
    function() current_page = gestureOverview(); UIManager:show(current_page) end,
    function() shoot("22-stock-long-values"); UIManager:close(current_page) end,
    function()
        current_page = longArrange()
        say("...and the stock sort screen (want true):", getmetatable(current_page) == SortWidget)
        UIManager:show(current_page)
    end,
    function() shoot("23-stock-long-arrange-list"); UIManager:close(current_page) end,
}

-- Messages and questions: the toast and the box in place of the stock message widgets,
-- over the home and a page, with the bars down and up, and the stock widgets with the
-- new interface off.
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local MultiConfirmBox = require("ui/widget/multiconfirmbox")
local Notification = require("ui/widget/notification")
local current_message
local answered = {}
local function showMessage(widget)
    current_message = widget
    UIManager:show(widget)
end
local function cellRect(box, text)
    for _, button in ipairs(box.buttons) do
        if button.cell and button.text == text then return button.rect end
    end
    error("no cell " .. text)
end
-- Pixels that changed inside `box` but outside each rect in `keep`.
local function changedOutside(a, b, box, keep)
    local n = 0
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = box.y, box.y + box.h - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = box.x, box.x + box.w - 1 do
            if ra[x] ~= rb[x] then
                local inside = false
                for _, r in ipairs(keep) do
                    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then inside = true break end
                end
                if not inside then n = n + 1 end
            end
        end
    end
    return n
end
-- Every pixel in a rect is black or white (want true): no grey.
local function noGrey(bb, rect)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = rect.y, rect.y + rect.h - 1 do
        local row = data + y * bb.stride
        for x = rect.x, rect.x + rect.w - 1 do
            if row[x] ~= 0 and row[x] ~= 255 then return false end
        end
    end
    return true
end
local function removeBook()
    return ConfirmBox:new{
        text = "Remove this book?\nTreasure Island",
        ok_text = "Remove from the library", ok_callback = function() table.insert(answered, "library") end,
        cancel_callback = function() table.insert(answered, "cancel") end,
        other_buttons = { {
            { text = "Remove, and delete its notes", callback = function() table.insert(answered, "notes") end },
            { text = "Mark as finished instead", callback = function() table.insert(answered, "finished") end },
        } },
    }
end
local function restartQuestion()
    require("ui/waysout").askToRestart()
    return topWidget()
end

sets.messages = {
    function()
        shoot("00-home", false)
        showMessage(Notification:new{ text = "Screenshot saved" })
    end,
    function()
        shoot("01-toast-over-the-home")
        local toast = current_message
        say("the toast took the notification's place (want true):", getmetatable(toast) == require("ui/widget/toast"))
        say("it floats 14 under the top bar's line (want true):",
            toast.region.y == require("ui/widget/librarytopbar").lineBottom() + px(14))
        say("a toast changes nothing outside its bar (pixels changed, want 0):",
            diff(grabs["00-home"], grabs["01-toast-over-the-home"], { toast.region }))
        say("...and its mark has no grey (want true):", noGrey(grabs["01-toast-over-the-home"],
            Geom:new{ x = toast.region.x + px(8), y = toast.region.y, w = px(38), h = toast.region.h }))
    end,
    function()
        shoot("02-toast-gone", false)
        say("the toast went by itself after 2 s (want false):", UIManager:isWidgetShown(current_message))
        say("its going restores the home exactly (pixels changed, want 0):", diff(grabs["00-home"], grabs["02-toast-gone"]))
        showMessage(InfoMessage:new{ text = "Wi-Fi is off. Turn it on to look up words in the online dictionary." })
    end,
    function()
        shoot("03-a-toast-that-stays")
        local wait = current_message
        say("a toast that stays changes nothing outside its bar (pixels changed, want 0):",
            diff(grabs["00-home"], grabs["03-a-toast-that-stays"], { wait.region }))
        showMessage(Notification:new{ text = "Bookmark added" })
        say("a new toast closed the one that stayed (want false):", UIManager:isWidgetShown(wait))
        say("...and took its place (same top, want true):", current_message.region.y == wait.region.y)
    end,
    function()
        shoot("04-a-new-toast-takes-its-place")
    end,
    function()
        shoot("05-both-gone", false)
        say("the toasts' going restores the home exactly (pixels changed, want 0):", diff(grabs["00-home"], grabs["05-both-gone"]))
        tapIn(homeScreen():nowRegion())
    end,
    function() end,
    function()
        shoot("10-page", false)
        current_message = restartQuestion()
    end,
    function()
        shoot("11-confirm-restart-over-a-page")
        local box = current_message
        say("Restart asks with the new box (want Confirm):", box.title)
        say("opening adds only the shade outside the box and its shadow (other pixels changed, want 0):",
            shadeOnly(grabs["10-page"], grabs["11-confirm-restart-over-a-page"], { box:outerRegion() }))
        say("...and the box has no grey in it but its words (want true):",
            noGrey(grabs["11-confirm-restart-over-a-page"], Geom:new{ x = box.x, y = box.y + px(31), w = box.w, h = px(10) }))
        tap(px(14), H - px(14)) -- the shade
    end,
    function()
        shoot("12-after-a-tap-on-the-shade", false)
        say("a tap on the shade cancelled (the box is gone, want false):", UIManager:isWidgetShown(current_message))
        say("closing restores the page exactly (pixels changed, want 0):", diff(grabs["10-page"], grabs["12-after-a-tap-on-the-shade"]))
        showMessage(InfoMessage:new{ text = "This book could not be opened\nThe file is damaged, or it is not a book.",
            icon = "notice-warning" })
    end,
    function()
        shoot("13-error")
        tapIn(cellRect(current_message, "OK"))
    end,
    function()
        shoot("14-error-closed", false)
        say("OK closes the error and restores the page (pixels changed, want 0):", diff(grabs["10-page"], grabs["14-error-closed"]))
        showMessage(InfoMessage:new{ text = "Highlights and notes are kept in a file beside the book, in a folder that ends in .sdr. If the book is moved with a computer, move that folder with it, or use the reader's own move, so both go together. A book copied to a new device starts without them." })
    end,
    function()
        shoot("15-note")
        say("a message too long for a toast is a Note (want Note):", current_message.title)
        current_message:onClose()
    end,
    function()
        showMessage(MultiConfirmBox:new{ text = "Go to the furthest page read?\nPage 214, read on another device.",
            choice1_text = "Stay here", choice1_callback = function() end,
            choice2_text = "Go to page 214", choice2_callback = function() end })
    end,
    function()
        shoot("16-choose-from-two")
        tapIn(current_message.close_rect)
    end,
    function() showMessage(removeBook()) end,
    function()
        shoot("17-choose-from-three")
        local box = current_message
        local row = box.content:rowRect(3, box:contentArea())
        tap(row.x + px(60), row.y + math.floor(row.h / 2))
    end,
    function()
        shoot("18-a-tap-moves-the-mark")
        local box = current_message
        local area = box:contentArea()
        say("a tap on a row moved the mark there (want 3):", box.content.marked)
        say("...and ran nothing (answers, want none):", #answered == 0 and "none" or table.concat(answered, ", "))
        say("...and changed only the two marks (pixels changed elsewhere in the box, want 0):",
            changedOutside(grabs["17-choose-from-three"], grabs["18-a-tap-moves-the-mark"], box:box(),
                { box.content:markRect(1, area), box.content:markRect(3, area) }))
        tapIn(cellRect(box, "OK"))
    end,
    function()
        shoot("19-answered", false)
        say("OK ran the marked answer (want finished):", table.concat(answered, ", "))
        say("...and closing restores the page exactly (pixels changed, want 0):", diff(grabs["10-page"], grabs["19-answered"]))
        readingBars():show()
    end,
    function()
        shoot("20-bars", false)
        current_message = restartQuestion()
    end,
    function()
        shoot("21-confirm-with-the-bars-up")
        local box = current_message
        say("with the bars up the box brings no shade of its own (pixels changed outside it, want 0):",
            diff(grabs["20-bars"], grabs["21-confirm-with-the-bars-up"], { box:outerRegion() }))
        tapIn(box.close_rect)
    end,
    function()
        shoot("22-closed-over-the-bars", false)
        say("the close mark restores the bars and the page exactly (pixels changed, want 0):",
            diff(grabs["20-bars"], grabs["22-closed-over-the-bars"]))
        showMessage(Notification:new{ text = "Bookmark added" })
    end,
    function()
        shoot("23-toast-under-the-bars")
        local toast = current_message
        say("under the bars, the toast floats 14 under the top bar's line (want true):",
            toast.region.y == readingBars().bars:toastTop() + px(14))
        say("...and changes nothing outside its bar (pixels changed, want 0):",
            diff(grabs["20-bars"], grabs["23-toast-under-the-bars"], { toast.region }))
    end,
    function()
        shoot("24-toast-gone-from-the-bars", false)
        say("...and its going restores the bars exactly (pixels changed, want 0):", diff(grabs["20-bars"], grabs["24-toast-gone-from-the-bars"]))
        readingBars():dismiss()
    end,
    -- The stock widgets, with the new interface off.
    function()
        G_reader_settings:saveSetting("unified_interface", false)
        G_reader_settings:saveSetting("reading_bars_on_tap", false)
        current_message = restartQuestion()
        say("with the new interface off, the stock question is built (want true):", getmetatable(current_message) == ConfirmBox)
    end,
    function() shoot("30-stock-confirm"); UIManager:close(current_message) end,
    function()
        showMessage(InfoMessage:new{ text = "Wi-Fi is off. Turn it on to look up words in the online dictionary." })
        say("...the stock info message (want true):", getmetatable(current_message) == InfoMessage)
    end,
    function() shoot("31-stock-info-message"); UIManager:close(current_message) end,
    function()
        showMessage(Notification:new{ text = "Bookmark added" })
        say("...and the stock notification (want true):", getmetatable(current_message) == Notification)
    end,
    function() shoot("32-stock-notification") end,
}

-- Dates and choices: the date and time picker and the radio-button dialog as boxes,
-- over a page, then the stock widgets with the new interface off, each made as its
-- caller makes it (placeholder values).
local DateTimeWidget = require("ui/widget/datetimewidget")
local RadioButtonWidget = require("ui/widget/radiobuttonwidget")
local CheckButton = require("ui/widget/checkbutton")
local function setTime()
    return DateTimeWidget:new{ hour = 9, min = 41, ok_text = "Set time", title_text = "Set time",
        info_text = "Time is in hours and minutes.", callback = function() end }
end
local function setDate()
    return DateTimeWidget:new{ year = 2026, month = 12, day = 15, ok_text = "Set date", title_text = "Set date",
        info_text = "The date format is year, month, day.", callback = function() end }
end
local function alarm()
    local picker = DateTimeWidget:new{ hour = 23, min = 8, ok_text = "Set alarm", title_text = "Alarm",
        info_text = "Enter a time in hours and minutes.", callback = function() end }
    for _, text in ipairs({ "Show timer in alt status bar", "Show timer in status bar" }) do
        picker:addWidget(CheckButton:new{ text = text, checked = false, parent = picker, callback = function() end })
    end
    return picker
end
local function autosuspend()
    local picker
    picker = DateTimeWidget:new{ hour = 0, min = 15, hour_max = 23, min_max = 59, hour_hold_step = 5, min_hold_step = 10,
        ok_text = "Set timeout", title_text = "Timeout for autosuspend", info_text = "Enter time in hours and minutes.",
        default_value = "15m", default_callback = function() picker:update(nil, nil, nil, 0, 15) end,
        extra_text = "Disable", extra_callback = function(this) this:onClose() end,
        keep_shown_on_apply = true, callback = function(this) this:onClose() end }
    return picker
end
local function dateAndTime()
    return DateTimeWidget:new{ year = 2026, month = 12, day = 15, hour = 9, min = 41, title_text = "Date and time",
        callback = function() end }
end
local chosen_provider
local function nightModeQuestion()
    local function provider(name) return name end
    return RadioButtonWidget:new{
        title_text = "Night mode changed", info_text = "The AutoWarmth plugin might change it again.",
        width_factor = 0.9,
        radio_buttons = {
            { { text = "Show this warning again", provider = provider("again") } },
            { { text = "Hide the warning until the next book is opened", provider = provider("book") } },
            { { text = "Hide this warning permanently", provider = provider("never") } },
            { { text = "Disable AutoWarmth's nightmode control", provider = provider("off") } },
        },
        callback = function(radio) chosen_provider = radio.provider end,
    }
end
local function partTap(box, i, direction)
    local value = box.content:valueRegion(i, box:contentArea())
    local x = value.x + math.floor(value.w / 2)
    tap(x, direction > 0 and value.y - px(20) or value.y + value.h + px(20))
end

sets["dates-and-choices"] = {
    function() tapIn(homeScreen():nowRegion()) end,
    function() end,
    function()
        shoot("00-page", false)
        showModal(setTime())
    end,
    function()
        shoot("01-set-time")
        say("Set time is the box (want true):", getmetatable(current_modal) == require("ui/widget/modalbox"))
        say("opening adds only the shade outside the box and its shadow (other pixels changed, want 0):",
            shadeOnly(grabs["00-page"], grabs["01-set-time"], { current_modal:outerRegion() }))
        shoot("01b-before-plus", false)
        partTap(current_modal, 2, 1)
    end,
    function()
        shoot("02-after-a-minute-up", false)
        say("a press on the minute's plus changes only that value (pixels changed elsewhere, want 0):",
            diff(grabs["01b-before-plus"], grabs["02-after-a-minute-up"],
                { current_modal.content:valueRegion(2, current_modal:contentArea()) }))
        say("...and the minute went up by one (want 42):", current_modal.content.parts[2].value)
        tapIn(current_modal.close_rect)
    end,
    function()
        shoot("03-closed", false)
        say("the close mark restores the page exactly (pixels changed, want 0):", diff(grabs["00-page"], grabs["03-closed"]))
        showModal(setDate())
    end,
    function()
        shoot("04-set-date")
        say("a date's three parts share one row (rows, want 1):", #current_modal.content.rows)
        partTap(current_modal, 2, 1) -- December to January
    end,
    function()
        shoot("05-a-month-wraps")
        say("December's plus wraps to January (want 1):", current_modal.content.parts[2].value)
        current_modal:onClose()
    end,
    function() showModal(alarm()) end,
    function()
        shoot("06-read-timer-alarm")
        say("the read timer's check buttons are switch rows (want 2):", #current_modal.content.checks)
        local rect = current_modal.content:checkRect(2, current_modal:contentArea())
        shoot("06b-before-switch", false)
        tap(rect.x + px(60), rect.y + math.floor(rect.h / 2))
    end,
    function()
        shoot("07-a-switch-turned-on")
        local rect = current_modal.content:checkRect(2, current_modal:contentArea())
        say("a tap on a switch row changes only that row (pixels changed elsewhere, want 0):",
            diff(grabs["06b-before-switch"], grabs["07-a-switch-turned-on"], { rect }))
        current_modal:onClose()
    end,
    function() showModal(autosuspend()) end,
    function()
        shoot("08-autosuspend-timeout")
        say("the default and Disable are rows above Set (extra rows, want 2):", #current_modal.extra_buttons)
        current_modal:onClose()
    end,
    function() showModal(dateAndTime()) end,
    function()
        shoot("09-five-parts-in-two-rows")
        say("five parts take two rows, the date's and the time's (rows, want 2):", #current_modal.content.rows)
        current_modal:onClose()
    end,
    function() showModal(nightModeQuestion()) end,
    function()
        shoot("10-choose-one")
        local box = current_modal
        say("the radio-button dialog is the short pick, with no search field (want true):", box.content.input == nil)
        shoot("10b-before-a-tap", false)
        local rect = box.content:rowRect(3, box:contentArea())
        tap(rect.x + px(60), rect.y + math.floor(rect.h / 2))
    end,
    function()
        shoot("11-a-tap-moves-the-mark")
        local box = current_modal
        local area = box:contentArea()
        say("a tap moved the mark and changed only the two rows (pixels changed elsewhere, want 0):",
            diff(grabs["10b-before-a-tap"], grabs["11-a-tap-moves-the-mark"],
                { box.content:rowRect(1, area), box.content:rowRect(3, area) }))
        tapIn(cellRect(box, "Set"))
    end,
    function()
        shoot("12-set", false)
        say("Set gave the caller the provider it chose (want never):", chosen_provider)
        say("...and closing restores the page exactly (pixels changed, want 0):", diff(grabs["00-page"], grabs["12-set"]))
    end,
    -- The stock widgets, with the new interface off.
    function()
        G_reader_settings:saveSetting("unified_interface", false)
        G_reader_settings:saveSetting("reading_bars_on_tap", false)
        showModal(setTime())
        say("with the new interface off, the stock picker is built (want true):", getmetatable(current_modal) == DateTimeWidget)
    end,
    function() shoot("21-stock-set-time"); UIManager:close(current_modal) end,
    function() showModal(setDate()) end,
    function() shoot("22-stock-set-date"); UIManager:close(current_modal) end,
    function() showModal(alarm()) end,
    function() shoot("23-stock-read-timer-alarm"); UIManager:close(current_modal) end,
    function() showModal(autosuspend()) end,
    function() shoot("24-stock-autosuspend-timeout"); UIManager:close(current_modal) end,
    function() showModal(dateAndTime()) end,
    function() shoot("25-stock-five-parts"); UIManager:close(current_modal) end,
    function()
        showModal(nightModeQuestion())
        say("...and the stock radio-button dialog (want true):", getmetatable(current_modal) == RadioButtonWidget)
    end,
    function() shoot("26-stock-choose-one"); UIManager:close(current_modal) end,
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
