-- Windowless renders of the bars' right end (ui/widget/barrightend.lua) and what its dots
-- open (ui/widget/bardotsmenu.lua). Run by `tools/library-render.sh bar-right-end <library
-- template>` as a user patch; do not load it on a device.
--
-- Home, All books, a collection (Gothic), the Collections page, a list page (Advanced
-- settings) and a book's contents page, each at rest and with its dots open; Home's sun and
-- search, each lit at the tap and open; a long title beside the dots (a collection added in
-- memory only); developer mode's mark; a 24-hour clock. Saves PNGs in 16 greys like the
-- Clara BW's screen and writes checks to checks.txt: the right end is the same pixels on
-- every bar, a menu changes nothing outside itself and the open dots, and closing restores
-- the screen exactly.
--
-- Before and after: if renders/bar-right-end-before-this-change/ holds this set's
-- `01-home.png`, `04-all-books.png` and `16-contents-from-a-book.png` from a run on master
-- (copy them there by hand), it writes `pair-1-home.png`, `pair-2-all-books.png` and
-- `pair-3-contents-from-a-book.png`, master at the left.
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
local log = io.open(out .. "/checks.txt", "w")
local function say(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    log:write(table.concat(parts, " "), "\n")
    log:flush()
end

-- Render stand-ins, as in tools/library-render.lua: the new interface on, a fixed
-- battery and clock, no keyboard shortcut column in the stock lists.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
G_reader_settings:delSetting("library_book_list_layout")
G_reader_settings:delSetting("developer_mode")
G_reader_settings:delSetting("twelve_hour_clock")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "21:41" end
require("ui/widget/menu").is_enable_shortcut = false

local W, H = Screen:getWidth(), Screen:getHeight()
local BAR = px(64) + 1 -- the bar and its line
local function FM() return require("apps/filemanager/filemanager").instance end
local function RD() return require("apps/reader/readerui").instance end
local function home() return FM() and FM().libraryhome end
local function homeScreen() return home() and home().screen end
local function list() return home() and home().list end

local function tap(x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end
local function tapIn(rect) tap(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
local function tapOutside() tap(px(20), H - px(20)) end

local grabs = {}
local function keep(name, bb)
    if grabs[name] then grabs[name]:free() end
    grabs[name] = bb
end
local function shoot(name, save)
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    keep(name, bb)
    if save ~= false then bb:writePNG(out .. "/" .. name .. ".png") end
end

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

-- Pixels that differ between two grabs inside `box` (default: the whole screen), leaving
-- out the rects in `skip`.
local function diff(a, b, box, skip)
    box = box or Geom:new{ x = 0, y = 0, w = W, h = H }
    skip = skip or {}
    local n = 0
    local y0, y1 = math.huge, -1
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = box.y, box.y + box.h - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = box.x, box.x + box.w - 1 do
            if ra[x] ~= rb[x] then
                local skipped = false
                for _, r in ipairs(skip) do
                    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then
                        skipped = true
                        break
                    end
                end
                if not skipped then
                    n = n + 1
                    y0, y1 = math.min(y0, y), math.max(y1, y)
                end
            end
        end
    end
    if n == 0 then return 0 end
    return string.format("%d (rows %d..%d)", n, y0, y1)
end

-- The screen and its stand-in before, side by side, the before at the left.
local function pair(name, left, right)
    local gap = px(24)
    local bb = Blitbuffer.new(2 * W + gap, H, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    bb:blitFrom(left, 0, 0, 0, 0, W, H)
    bb:blitFrom(right, W + gap, 0, 0, 0, W, H)
    bb:paintRect(W + math.floor(gap / 2) - 1, 0, 2, H, Blitbuffer.COLOR_BLACK)
    bb:writePNG(out .. "/" .. name .. ".png")
    bb:free()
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

-- The list page in the window on top (a caller may wrap the menu in a container).
local function listPageOnTop(widget, depth)
    widget, depth = widget or topWidget(), depth or 0
    if type(widget) ~= "table" or depth > 3 then return end
    if widget._list_page then return widget._list_page end
    for _, child in ipairs(widget) do
        local found = listPageOnTop(child, depth + 1)
        if found then return found end
    end
end

-- The open dots' menu on top, and its first layer.
local function topMenu()
    local menu = topWidget()
    return menu, menu.layers and menu.layers[1]
end

-- What a menu's first layer holds: its head's words, then its rows.
local function describeMenu(label)
    local menu, layer = topMenu()
    if not layer then
        say(label, ": no menu on top")
        return
    end
    local head, rows = {}, {}
    for k, cell in ipairs(layer.head or {}) do head[k] = cell.text end
    for i, item in ipairs(layer.item_table) do rows[i] = item.text_func and item.text_func() or item.text end
    say(label, ": head", table.concat(head, ", "), "| rows", #rows > 0 and table.concat(rows, ", ") or "(none)",
        "| width", layer.w, "at x", layer.x, "y", layer.y)
end

-- What a menu may change: its layers, and the dots drawn open.
local function menuSkip(dots)
    local menu = topWidget()
    local skip = { DesignTokens.openControlRect(dots) }
    for _, layer in ipairs(menu.layers or {}) do table.insert(skip, layer:outerRegion()) end
    return skip
end

-- The right end of a grab: from the dots' open control to the screen's right edge, the bar.
local right_end_box
local twelve_hour_dots_x
local function sameRightEnd(a, b)
    return diff(grabs[a], grabs[b], right_end_box)
end

local ReadCollection = require("readcollection")
local LibraryBookSources = require("apps/filemanager/librarybooksources")
local LONG_NAME = "Holiday reading for the long winter evenings by the fire"
local function frankenstein() return G_reader_settings:readSetting("home_dir") .. "/Frankenstein.epub" end

local steps = {
    -- Home.
    function()
        shoot("01-home")
        local dots = homeScreen().top_bar.cells.dots
        twelve_hour_dots_x = dots.x
        right_end_box = Geom:new{ x = DesignTokens.openControlRect(dots).x, y = 0, w = W - DesignTokens.openControlRect(dots).x, h = BAR }
        local cells = homeScreen().top_bar.cells
        say("Home's cells (screen px x): search", cells.search.x, "light", cells.light.x, "dots", dots.x,
            "; battery", homeScreen().top_bar.right_end.battery.x, "; the clock ends at", px(516))
        tapIn(dots)
    end,
    function()
        shoot("02-home-dots-open")
        describeMenu("Home's dots")
        say("the menu changes nothing outside itself and the open dots (pixels changed, want 0):",
            diff(grabs["01-home"], grabs["02-home-dots-open"], nil, menuSkip(homeScreen().top_bar.cells.dots)))
        tapOutside()
    end,
    function()
        shoot("02b-home-dots-closed", false)
        say("closing it restores Home (pixels changed, want 0):", diff(grabs["01-home"], grabs["02b-home-dots-closed"]))
        -- The sun, lit at the tap: grabbed as the screen is sent, before the popover is built.
        local forceRePaint = UIManager.forceRePaint
        UIManager.forceRePaint = function(this, ...)
            forceRePaint(this, ...)
            UIManager.forceRePaint = forceRePaint
            shoot("02c-home-sun-lit-at-the-tap")
        end
        tapIn(homeScreen().top_bar.cells.light)
    end,
    function()
        shoot("03-home-sun-opens-the-light-popover")
        local popover = topWidget()
        say("the sun opens the light popover (want Screen appearance):", popover.title)
        say("...hung from the sun, which stays open (want true):", homeScreen().top_bar.active.light == true)
        tapOutside()
    end,
    function()
        shoot("03b-light-closed", false)
        say("closing it restores Home (pixels changed, want 0):", diff(grabs["01-home"], grabs["03b-light-closed"]))
        local forceRePaint = UIManager.forceRePaint
        UIManager.forceRePaint = function(this, ...)
            forceRePaint(this, ...)
            UIManager.forceRePaint = forceRePaint
            shoot("03c-home-search-lit-at-the-tap")
        end
        tapIn(homeScreen().top_bar.cells.search)
    end,
    function()
        shoot("03d-home-search-opens-the-book-search")
        closeSearch()
    end,
    function()
        shoot("03e-search-closed", false)
        say("closing the search restores Home (pixels changed, want 0):", diff(grabs["01-home"], grabs["03e-search-closed"]))
        tapIn(homeScreen():rowRect(1)) -- All books
    end,
    -- All books.
    function()
        shoot("04-all-books")
        local re = list().top_bar.right_end
        say("All books: the dots, then the battery, then the clock (want true):",
            re.cells.dots.x + re.cells.dots.w <= re.battery.x and re.battery.x < re.clock_right - re.clock_room)
        say("All books' right end is Home's (pixels changed, want 0):", sameRightEnd("01-home", "04-all-books"))
        tapIn(list().top_bar.cells.dots)
    end,
    function()
        shoot("05-all-books-dots-open")
        describeMenu("All books' dots")
        say("the menu changes nothing outside itself and the open dots (pixels changed, want 0):",
            diff(grabs["04-all-books"], grabs["05-all-books-dots-open"], nil, menuSkip(list().top_bar.cells.dots)))
        tapOutside()
    end,
    function()
        shoot("05b-all-books-dots-closed", false)
        say("closing it restores All books (pixels changed, want 0):",
            diff(grabs["04-all-books"], grabs["05b-all-books-dots-closed"]))
        closeTop()
    end,
    -- The Collections page, then Gothic from it.
    function() tapIn(homeScreen():rowRect(2)) end,
    function()
        shoot("06-collections-page")
        say("the Collections page's right end is Home's (pixels changed, want 0):",
            sameRightEnd("01-home", "06-collections-page"))
        tapIn(FM().collections.coll_list._list_page.page.dots_cell)
    end,
    function()
        shoot("07-collections-page-dots-open")
        describeMenu("The Collections page's dots")
        tapOutside()
    end,
    function()
        shoot("07b-collections-page-dots-closed", false)
        say("closing it restores the page (pixels changed, want 0):",
            diff(grabs["06-collections-page"], grabs["07b-collections-page-dots-closed"]))
        local p = FM().collections.coll_list._list_page
        for i, row in ipairs(p.list.rows) do
            if row.item.name == "Gothic" then
                local rect = p.list:rowRect(i)
                tapIn(Geom:new{ x = px(20), y = rect.y, w = px(200), h = rect.h })
            end
        end
    end,
    function()
        shoot("08-a-collection")
        say("Gothic's right end is Home's (pixels changed, want 0):", sameRightEnd("01-home", "08-a-collection"))
        tapIn(list().top_bar.cells.dots)
    end,
    function()
        shoot("09-a-collection-dots-open")
        describeMenu("Gothic's dots")
        tapOutside()
    end,
    function()
        closeTop()
        local coll_list = FM().collections.coll_list
        if coll_list then coll_list.close_callback() end
        -- A list page: Advanced settings.
        local SetDefaults = require("apps/filemanager/filemanagersetdefaults")
        SetDefaults.EditConfirmed = true
        SetDefaults:ConfirmEdit()
    end,
    function()
        shoot("10-a-list-page")
        say("the list page's right end is Home's (pixels changed, want 0):", sameRightEnd("01-home", "10-a-list-page"))
        tapIn(listPageOnTop().page.dots_cell)
    end,
    function()
        shoot("11-a-list-page-dots-open")
        describeMenu("Advanced settings' dots")
        tapOutside()
    end,
    function()
        shoot("11b-a-list-page-dots-closed", false)
        say("closing it restores the page (pixels changed, want 0):",
            diff(grabs["10-a-list-page"], grabs["11b-a-list-page-dots-closed"]))
        closeTop()
        -- A long title beside the dots: a collection added in memory only.
        ReadCollection:addCollection(LONG_NAME)
        local dir = G_reader_settings:readSetting("home_dir")
        for _, name in ipairs({ "Treasure Island.epub", "Moby Dick.epub" }) do
            ReadCollection:addItem(dir .. "/" .. name, LONG_NAME)
        end
        home():showSource(LibraryBookSources.collection(LONG_NAME))
    end,
    function()
        shoot("12-a-long-title-beside-the-dots")
        local bar = list().top_bar
        say("the long title is cut short of the dots (title's end, dots' cell, want the first less 8 units or more):",
            bar.header.x + bar.header.title_widget:getWidth(), bar.cells.dots.x)
        closeTop()
        ReadCollection:removeCollection(LONG_NAME)
        -- Developer mode's mark.
        require("ui/developermode").setEnabled(true)
        UIManager:setDirty(homeScreen(), "ui")
    end,
    function()
        shoot("13-developer-mark")
        say("the mark changes nothing right of it (pixels changed in the right end, want 0):",
            sameRightEnd("01-home", "13-developer-mark"))
        tapIn(homeScreen().top_bar.cells.dots)
    end,
    function()
        shoot("14-developer-mark-dots-open")
        tapOutside()
    end,
    function()
        require("ui/developermode").setEnabled(false)
        -- A 24-hour clock: Home made again with the setting changed.
        G_reader_settings:saveSetting("twelve_hour_clock", false)
        home():close()
        home():show()
    end,
    function()
        shoot("15-a-24-hour-clock")
        local bar = homeScreen().top_bar
        say("with a 24-hour clock the dots' cell is at x", bar.cells.dots.x, "(with a 12-hour clock, x",
            twelve_hour_dots_x, ")")
        G_reader_settings:delSetting("twelve_hour_clock")
        home():close()
        home():show()
    end,
    -- A page opened in a book: its contents.
    function()
        shoot("15b-home-again", false)
        say("Home made again with a 12-hour clock is as it was (pixels changed, want 0):",
            diff(grabs["01-home"], grabs["15b-home-again"]))
        require("apps/reader/readerui"):showReader(frankenstein())
    end,
    function() end,
    function() RD().readingbars:show() end,
    function() tapIn(RD().readingbars.bars.cells.contents) end,
    function()
        shoot("16-contents-from-a-book")
        say("the contents page's right end is Home's (pixels changed, want 0):",
            sameRightEnd("01-home", "16-contents-from-a-book"))
        tapIn(topWidget().dots_cell)
    end,
    function()
        shoot("17-contents-dots-open")
        describeMenu("The contents page's dots, in a book")
        tapOutside()
    end,
    function()
        shoot("17b-contents-dots-closed", false)
        say("closing it restores the page (pixels changed, want 0):",
            diff(grabs["16-contents-from-a-book"], grabs["17b-contents-dots-closed"]))
        -- Before and after, if master's frames are there.
        local before_dir = out:gsub("/library%-bar%-right%-end$", "") .. "/bar-right-end-before-this-change/"
        local pairs_made = 0
        for k, p in ipairs({ { "home", "01-home.png", "01-home" }, { "all-books", "04-all-books.png", "04-all-books" },
                             { "contents-from-a-book", "16-contents-from-a-book.png", "16-contents-from-a-book" } }) do
            local before = loadRender(before_dir .. p[2])
            if before then
                pair("pair-" .. k .. "-" .. p[1], before, grabs[p[3]])
                say("before and after,", p[1], ": pixels changed outside the bar (want 0):",
                    diff(before, grabs[p[3]], Geom:new{ x = 0, y = BAR, w = W, h = H - BAR }))
                before:free()
                pairs_made = pairs_made + 1
            end
        end
        say("before-and-after pairs made:", pairs_made)
        closeTop()
    end,
}

local function run(i)
    local step = steps[i]
    if not step then
        for _, bb in pairs(grabs) do bb:free() end
        log:close()
        UIManager:quit()
        return
    end
    local ok, err = pcall(step)
    if not ok then say("step", i, "FAILED", err) end
    UIManager:scheduleIn(1.5, function() run(i + 1) end)
end

local tries = 0
local function waitForHome()
    tries = tries + 1
    if homeScreen() then
        UIManager:scheduleIn(2, function() run(1) end)
    elseif tries > 60 then
        say("the library home never appeared")
        log:close()
        UIManager:quit()
    else
        UIManager:scheduleIn(0.5, waitForHome)
    end
end
UIManager:scheduleIn(1, waitForHome)
