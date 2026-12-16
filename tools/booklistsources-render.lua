-- Windowless renders of History and a collection's books as the house book list, and of
-- Home's Files row. Run by `tools/library-render.sh book-sources <library template>` as a
-- user patch; do not load it on a device.
--
-- First the stock screens with the new interface off (History, a book held down in it,
-- the Gothic collection), and Home as it was drawn before its Folders row was renamed.
-- Then, with the new interface on: Home, History in the list and the grid, the strip's
-- dots, a book's actions, a book whose file is gone and its actions, Remove from history,
-- Clear history… and its question, the way back; the Gothic collection from the list of
-- collections, Reading chosen in it through the funnel's menu and cleared, a book taken
-- out of it, and the way back. Saves PNGs in 16 greys like the Clara BW's screen, each
-- stock screen beside the house one (`30-` to `33-`), and writes checks to checks.txt.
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
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
require("ui/widget/menu").is_enable_shortcut = false

local UnifiedInterface = require("ui/unifiedinterface")
local ReadHistory = require("readhistory")
local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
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

-- Pixels that changed between two grabs, outside the rects in `skip`.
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

-- Two grabs side by side at half size, with a gap: `left` and `right`.
local function sideBySide(name, left, right)
    local gap = 24
    local c = Blitbuffer.new(W + gap, math.floor(H / 2), Blitbuffer.TYPE_BB8)
    c:fill(Blitbuffer.COLOR_WHITE)
    for k, bb in ipairs({ left, right }) do
        local x0 = (k - 1) * (math.floor(W / 2) + gap)
        for y = 0, math.floor(H / 2) - 1 do
            for x = 0, math.floor(W / 2) - 1 do
                local sum = 0
                for dy = 0, 1 do
                    for dx = 0, 1 do sum = sum + bb:getPixel(2 * x + dx, 2 * y + dy):getColor8().a end
                end
                c:setPixel(x0 + x, y, Blitbuffer.Color8(math.floor(sum / 4 + 0.5)))
            end
        end
    end
    c:writePNG(out .. "/" .. name .. ".png")
    c:free()
end

local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end

-- A row of the open layered menu's deepest layer, by the start of its label.
local function menuRow(text)
    local menu = home().layered_menu
    local layer = menu.layers[#menu.layers]
    for i, item in ipairs(layer.item_table) do
        local label = item.text_func and item.text_func() or item.text or ""
        if label:find(text, 1, true) == 1 then return layer:rowRect(i) end
    end
    error("no menu row " .. text)
end
local function menuTexts()
    local menu = home().layered_menu
    local texts = {}
    for i, item in ipairs(menu.layers[#menu.layers].item_table) do texts[i] = item.text end
    return table.concat(texts, ", ")
end
-- A tap outside the open menu, at the foot of the screen's left edge: it closes the menu.
local function tapOutside() tap(px(4), H - px(4)) end

-- The slot of the book on the list's page whose title starts with `start`.
local function slotTitled(start)
    for slot, book in ipairs(list():pageBooks()) do
        if book.title:find(start, 1, true) == 1 then return slot end
    end
    error("no book " .. start)
end
local function shownTitles()
    local t = {}
    for i, book in ipairs(list().shown) do t[i] = book.title end
    return table.concat(t, " | ")
end

-- A cell of a house box (ui/widget/messagebox), by its word.
local function cellRect(box, text)
    for _, button in ipairs(box.buttons) do
        if button.cell and button.text == text then return button.rect end
    end
    error("no cell " .. text)
end

-- A book that was opened and is gone since: a copy of a public-domain book, named
-- for another public-domain book, put in the history and then deleted.
local gone_file
local function addGoneBook()
    local books = G_reader_settings:readSetting("home_dir")
    gone_file = books .. "/Kidnapped.epub"
    local from = assert(io.open(books .. "/Treasure Island.epub", "rb"))
    local to = assert(io.open(gone_file, "wb"))
    to:write(from:read("*a"))
    from:close()
    to:close()
    -- Between the third and fourth books of the history.
    local ts = math.floor((ReadHistory.hist[3].time + ReadHistory.hist[4].time) / 2)
    ReadHistory:addItem(gone_file, ts)
    os.remove(gone_file)
    gone_file = require("ffi/util").realpath(books) .. "/Kidnapped.epub"
end

local steps = {
    -- The stock screens, with the new interface off.
    function()
        addGoneBook()
        shoot("01-home")
        -- Home as it was before this change, for the pull request: the same screen with
        -- the third row's old word.
        local LibraryHomeScreen = require("ui/widget/libraryhomescreen")
        LibraryHomeScreen.ROWS[3].text = "Folders"
        UIManager:setDirty(homeScreen(), "ui")
    end,
    function()
        shoot("21-stock-home-before-the-rename")
        require("ui/widget/libraryhomescreen").ROWS[3].text = require("gettext")("Files")
        say("the rename changes only the third row's word (pixels changed outside it, want 0):",
            diff(grabs["01-home"], grabs["21-stock-home-before-the-rename"], { homeScreen():rowRect(3) }))
        UnifiedInterface.setEnabled(false)
        home():close()
    end,
    function() FM().history:onShowHist() end,
    function()
        say("the new interface off: History is stock (want true):", home().list == nil and FM().history.booklist_menu ~= nil)
        shoot("20-stock-history")
        local menu = FM().history.booklist_menu
        menu:onMenuHold(menu.item_table[2])
    end,
    function()
        shoot("22-stock-history-hold")
        UIManager:close(FM().history.booklist_menu.file_dialog)
        FM().history.booklist_menu.close_callback()
        FM().collections:onShowColl("Gothic")
    end,
    function()
        say("the new interface off: a collection is stock (want true):", home().list == nil and FM().collections.booklist_menu ~= nil)
        shoot("23-stock-collection-gothic")
        FM().collections.booklist_menu.close_callback()
        UnifiedInterface.setEnabled(true)
        home():show()
    end,
    -- History.
    function() tapIn(homeScreen():rowRect(4)) end, -- History
    function()
        shoot("02-history")
        say("History is the book list (want true):", list() ~= nil and topWidget() == list())
        say("...titled (want History):", list().top_bar.title, "; on the filter (want all):", list().filter)
        say("...in the order last opened:", shownTitles())
        local _, count = list():funnelWords()
        say("...the funnel's strip (want funnel):", list().strip, "; it says (the gone book counted):", count,
            "of", #list().shown, "shown")
        tapIn(list():viewDotsRect())
    end,
    function()
        shoot("03-history-strip-dots")
        say("the strip's dots in History (want Layout, Clear history…):", menuTexts())
        local layer = home().layered_menu.layers[1]
        local rect, cell = layer:rowRect(1), layer.rows[1]:cellRect(2)
        tap(rect.x + cell.x + math.floor(cell.w / 2), rect.y + cell.y + math.floor(cell.h / 2))
    end,
    function() tapOutside() end,
    function()
        shoot("04-history-grid")
        say("the grid (want grid):", list().layout)
        tapIn(list():dotsRect(1))
    end,
    function()
        shoot("05-history-grid-book-actions")
        tapOutside()
    end,
    function() tapIn(list():viewDotsRect()) end,
    function()
        local layer = home().layered_menu.layers[1]
        local rect, cell = layer:rowRect(1), layer.rows[1]:cellRect(1)
        tap(rect.x + cell.x + math.floor(cell.w / 2), rect.y + cell.y + math.floor(cell.h / 2))
    end,
    function() tapOutside() end,
    function()
        shoot("06-history-list-again", false)
        say("back to the list, as it was (pixels changed, want 0):", diff(grabs["02-history"], grabs["06-history-list-again"]))
        tapIn(list():dotsRect(1))
    end,
    function()
        shoot("07-history-book-actions")
        say("a book's actions in History:", menuTexts())
        tapOutside()
    end,
    function()
        local slot = slotTitled("Kidnapped")
        say("the book whose file is gone says (want Not on device):",
            require("ui/widget/librarybooklistscreen").progressText(list():pageBooks()[slot]))
        tapIn(list():bookRect(slot)) -- a tap on the row, not its dots
    end,
    function()
        shoot("08-gone-book-tapped-shows-its-actions")
        say("a tap on the book whose file is gone opens (want Remove from history):", menuTexts())
        tapIn(menuRow("Remove from history"))
    end,
    function()
        shoot("09-gone-book-removed-from-history")
        say("after Remove from history:", shownTitles())
        local gone = false
        for _, entry in ipairs(ReadHistory.hist) do gone = gone or entry.file == gone_file end
        say("...and it has left the history (want false):", gone)
        tapIn(list():viewDotsRect())
    end,
    function() tapIn(menuRow("Clear history")) end,
    function()
        shoot("10-clear-history-question")
        tapIn(cellRect(topWidget(), "Clear"))
    end,
    function()
        shoot("11-history-cleared")
        say("after Clear history the history holds (want 0):", #ReadHistory.hist, "and the list shows", #list().shown)
        tapIn(list().top_bar.cells.back)
    end,
    function()
        say("History's way back goes to Home (want true):", list() == nil and topWidget() == homeScreen())
        -- A collection, from the list of collections.
        tapIn(homeScreen():rowRect(2)) -- Collections
    end,
    function()
        local menu = FM().collections.coll_list
        shoot("12-collections")
        for _, item in ipairs(menu.item_table) do
            if item.name == "Gothic" then menu:onMenuSelect(item) end -- as a tap on its row
        end
    end,
    function()
        shoot("13-collection-gothic")
        say("Gothic is the book list (want true):", list() ~= nil and topWidget() == list())
        say("...titled (want Gothic):", list().top_bar.title, "; no chevron (want true):", list().chevron == nil)
        say("...in the collection's order:", shownTitles())
        -- A collection's strip has the funnel: Reading is chosen in its menu.
        tapIn(list():funnelCell())
    end,
    function() tapIn(menuRow("Status")) end,
    function() tapIn(menuRow("Reading")) end,
    function() tapOutside() end,
    function()
        shoot("14-collection-gothic-reading")
        say("Reading in Gothic (want reading):", list().filter, ";", shownTitles())
        tapIn(list():funnelCell())
    end,
    function() tapIn(menuRow("Clear filter")) end, -- All
    function()
        say("Clear filter sets All (want all, and the menu closed):", list().filter, home().layered_menu == nil)
    end,
    function() tapIn(list():dotsRect(1)) end,
    function() tapIn(menuRow("Collections")) end,
    function()
        shoot("15-collection-book-collections")
        tapIn(menuRow("Gothic"))
    end,
    function() tapOutside() end,
    function()
        shoot("16-collection-gothic-book-taken-out")
        say("after taking the first book out of Gothic:", shownTitles())
        tapIn(list().top_bar.cells.back)
    end,
    function()
        shoot("17-back-to-collections")
        say("a collection's way back goes to the list of collections (want true):",
            list() == nil and FM().collections.coll_list ~= nil and topWidget() == FM().collections.coll_list)
    end,
    function()
        -- For the pull request: each stock screen beside the house one, at half size.
        for _, pair in ipairs({
            { "30-home-before-and-after", "21-stock-home-before-the-rename", "01-home" },
            { "31-history-stock-and-house", "20-stock-history", "02-history" },
            { "32-history-book-actions-stock-and-house", "22-stock-history-hold", "07-history-book-actions" },
            { "33-collection-stock-and-house", "23-stock-collection-gothic", "13-collection-gothic" },
        }) do
            sideBySide(pair[1], grabs[pair[2]], grabs[pair[3]])
        end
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
