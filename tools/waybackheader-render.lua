-- Windowless renders of the header on every bar with a way back (ui/widget/waybackheader.lua):
-- the name of the place the way back goes to small above the title. Run by
-- `tools/library-render.sh way-back-header <library template>` as a user patch; do not load
-- it on a device.
--
-- Home (no way back), All books, History, the Collections page, a collection, a collection
-- with a long name (added in memory only), a generic list page (Advanced settings), a long
-- text page, then a book with a long title (Frankenstein) and its contents; then, with
-- developer mode on, the five sizes of the small line on the contents page, stacked into
-- one picture, and the small line in capitals. Saves PNGs in 16 greys like the Clara BW's
-- screen and writes checks to checks.txt: each way back goes where it says, the title
-- stands in the same place on every page, and the developer size moves only the small
-- line's top.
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
G_reader_settings:delSetting("developer_header_small_line_size")
G_reader_settings:delSetting("developer_header_small_line_capitals")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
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

local grabs = {}
local function shoot(name, save)
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    if grabs[name] then grabs[name]:free() end
    grabs[name] = bb
    if save ~= false then bb:writePNG(out .. "/" .. name .. ".png") end
end

-- Pixels that differ between two grabs inside `box` (default: the whole screen).
local function diff(a, b, box)
    box = box or Geom:new{ x = 0, y = 0, w = W, h = H }
    local n = 0
    local y0, y1 = math.huge, -1
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = box.y, box.y + box.h - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = box.x, box.x + box.w - 1 do
            if ra[x] ~= rb[x] then
                n = n + 1
                y0, y1 = math.min(y0, y), math.max(y1, y)
            end
        end
    end
    if n == 0 then return 0 end
    return string.format("%d (rows %d..%d)", n, y0, y1)
end

-- The first and last rows with ink in `box` of a grab.
local function inkRows(bb, box)
    local first, last
    local data = ffi.cast("uint8_t*", bb.data)
    for y = box.y, box.y + box.h - 1 do
        local row = data + y * bb.stride
        for x = box.x, box.x + box.w - 1 do
            if row[x] < 0x80 then
                first = first or y
                last = y
                break
            end
        end
    end
    return first, last
end

-- The bars of several grabs, one under another, each with a gap: what only the small line
-- changes between them.
local function stackBars(name, names)
    local gap = 12
    local c = Blitbuffer.new(W, #names * (BAR + gap), Blitbuffer.TYPE_BB8)
    c:fill(Blitbuffer.COLOR_WHITE)
    for k, n in ipairs(names) do
        c:blitFrom(grabs[n], 0, (k - 1) * (BAR + gap), 0, 0, W, BAR)
    end
    c:writePNG(out .. "/" .. name .. ".png")
    c:free()
end

local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end
local function closeTop() UIManager:close(topWidget()) end

-- The header a screen draws, and its way back.
local function headerOf(widget, depth)
    depth = depth or 0
    if type(widget) ~= "table" or depth > 3 then return end
    if widget.top_bar then return widget.top_bar.header, widget.top_bar.cells.back end
    if widget.header and widget.back_cell then return widget.header, widget.back_cell end
    if widget._list_page then return headerOf(widget._list_page.page, depth + 1) end
    for _, child in ipairs(widget) do
        local header, back = headerOf(child, depth + 1)
        if header then return header, back end
    end
end
local function describe(label)
    local header, back = headerOf(topWidget())
    if not header then
        say(label, ": no way back")
        return
    end
    say(label, ": small line", header.back_widget.text, "; title", header.title_widget.text,
        "; both at x", header.x, "; way back x 0 to", back.w, "y 0 to", back.h)
end
-- The title's first letter on every page with a way back, from its top to the bar's line:
-- its last row with ink is the title's baseline (the titles compared have no descenders).
local TITLE_BAND = Geom:new{ x = px(44), y = px(27), w = px(10), h = px(64) - px(27) }
local function baselineRow(name) return select(2, inkRows(grabs[name], TITLE_BAND)) end

local ReadCollection = require("readcollection")
local LibraryBookSources = require("apps/filemanager/librarybooksources")
local LONG_NAME = "Holiday reading for the long winter evenings"
local function books()
    local dir = G_reader_settings:readSetting("home_dir")
    return {
        treasure = dir .. "/Treasure Island.epub", moby = dir .. "/Moby Dick.epub",
        alice = dir .. "/Alice's Adventures in Wonderland.epub",
        frankenstein = dir .. "/Frankenstein.epub",
    }
end

local LETTER = table.concat({
    "To Mrs. Saville, England.\n\nSt. Petersburgh, Dec. 11th, 17—.\n\n",
    "You will rejoice to hear that no disaster has accompanied the commencement of an ",
    "enterprise which you have regarded with such evil forebodings. I arrived here yesterday, ",
    "and my first task is to assure my dear sister of my welfare and increasing confidence in ",
    "the success of my undertaking.\n\n",
    "I am already far north of London, and as I walk in the streets of Petersburgh, I feel a ",
    "cold northern breeze play upon my cheeks, which braces my nerves and fills me with delight.",
})

local SIZES = { 12, 11, 10, 9, 8 }
local size_steps = {}
for _, size in ipairs(SIZES) do
    table.insert(size_steps, function()
        G_reader_settings:saveSetting("developer_header_small_line_size", size)
        require("ui/contentspage").show(RD())
    end)
    table.insert(size_steps, function()
        shoot("12-small-line-" .. size, false)
        describe("the small line at " .. size)
        -- "Frank": no descenders, so its last row with ink is the baseline.
        local top, bottom = inkRows(grabs["12-small-line-" .. size], Geom:new{ x = px(44), y = 0, w = px(24), h = px(27) })
        say("...its ink from row", top, "to", bottom, "(the last row stays put; the first comes down as it shrinks)")
        say("...nothing but the small line changed from 12 (pixels changed under it, want 0):",
            diff(grabs["12-small-line-12"], grabs["12-small-line-" .. size], Geom:new{ x = 0, y = px(27), w = W, h = H - px(27) }))
        closeTop()
    end)
end

local steps = {
    function()
        shoot("01-home")
        describe("Home")
        tapIn(homeScreen():rowRect(1)) -- All books
    end,
    function()
        shoot("02-all-books")
        describe("All books")
        tap(2, 2) -- the way back, at its very corner
    end,
    function()
        shoot("02b-back-from-all-books", false)
        say("the way back from All books is Home, as it was (pixels changed, want 0):",
            diff(grabs["01-home"], grabs["02b-back-from-all-books"]))
        tapIn(homeScreen():rowRect(4)) -- History
    end,
    function()
        shoot("03-history")
        describe("History")
        say("the chevron is All books' (pixels changed left of x 44 in the bar, want 0):",
            diff(grabs["02-all-books"], grabs["03-history"], Geom:new{ x = 0, y = 0, w = px(44), h = BAR }))
        local back = list().top_bar.cells.back
        tap(back.x + back.w - 2, back.y + back.h - 2) -- the way back, under the name's end
    end,
    function()
        shoot("03b-back-from-history", false)
        say("the way back from History is Home (pixels changed, want 0):",
            diff(grabs["01-home"], grabs["03b-back-from-history"]))
        tapIn(homeScreen():rowRect(2)) -- Collections
    end,
    function()
        shoot("04-collections-page")
        describe("The Collections page")
        local coll_list = FM().collections.coll_list
        local p = coll_list._list_page
        local rect
        for i, row in ipairs(p.list.rows) do
            if row.item.name == "Gothic" then rect = p.list:rowRect(i) end
        end
        tapIn(Geom:new{ x = px(20), y = rect.y, w = px(200), h = rect.h })
    end,
    function()
        shoot("05-a-collection")
        describe("Gothic")
        say("the title stands on the Collections page's baseline (last ink rows of their first letters, want the same):",
            baselineRow("04-collections-page"), baselineRow("05-a-collection"), baselineRow("02-all-books"))
        tapIn(list().top_bar.cells.back)
    end,
    function()
        say("the way back from Gothic is the Collections page (want true):",
            FM().collections.coll_list ~= nil and topWidget() == FM().collections.coll_list)
        FM().collections.coll_list.close_callback()
        local b = books()
        ReadCollection:addCollection(LONG_NAME)
        for _, file in ipairs({ b.treasure, b.moby, b.alice }) do ReadCollection:addItem(file, LONG_NAME) end
        home():showSource(LibraryBookSources.collection(LONG_NAME))
    end,
    function()
        shoot("06-a-collection-with-a-long-name")
        describe("A collection with a long name")
        closeTop()
        ReadCollection:removeCollection(LONG_NAME)
        local SetDefaults = require("apps/filemanager/filemanagersetdefaults")
        SetDefaults.EditConfirmed = true
        SetDefaults:ConfirmEdit()
    end,
    function()
        shoot("07-a-generic-list-page")
        describe("Advanced settings")
        closeTop()
        local TextViewer = require("ui/widget/textviewer")
        UIManager:show(TextViewer:new{ title = "Letter 1", text = LETTER })
    end,
    function()
        shoot("08-a-long-text-page")
        describe("A long text page")
        closeTop()
        require("apps/reader/readerui"):showReader(books().frankenstein)
    end,
    function() end,
    function()
        RD().readingbars:show()
    end,
    function() tapIn(RD().readingbars.bars.cells.contents) end,
    function()
        shoot("09-contents-of-a-book-with-a-long-title")
        describe("Contents")
        say("the title stands on the Collections page's baseline (last ink rows of their first letters, want the same):",
            baselineRow("04-collections-page"), baselineRow("09-contents-of-a-book-with-a-long-title"),
            baselineRow("08-a-long-text-page"))
        closeTop()
        G_reader_settings:makeTrue("developer_mode")
    end,
}
for _, step in ipairs(size_steps) do table.insert(steps, step) end
for _, step in ipairs({
    function()
        local names = {}
        for k, size in ipairs(SIZES) do names[k] = "12-small-line-" .. size end
        stackBars("10-the-small-line-at-12-11-10-9-and-8", names)
        grabs["12-small-line-12"]:writePNG(out .. "/10b-the-small-line-at-12.png")
        grabs["12-small-line-8"]:writePNG(out .. "/10c-the-small-line-at-8.png")
        G_reader_settings:saveSetting("developer_header_small_line_size", 12)
        G_reader_settings:makeTrue("developer_header_small_line_capitals")
        require("ui/contentspage").show(RD())
    end,
    function()
        shoot("11-the-small-line-in-capitals")
        describe("Capitals")
        say("capitals change nothing under the small line (pixels changed, want 0):",
            diff(grabs["12-small-line-12"], grabs["11-the-small-line-in-capitals"],
                Geom:new{ x = 0, y = px(27), w = W, h = H - px(27) }))
        closeTop()
        G_reader_settings:delSetting("developer_header_small_line_capitals")
        G_reader_settings:delSetting("developer_header_small_line_size")
        G_reader_settings:delSetting("developer_mode")
    end,
}) do table.insert(steps, step) end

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
