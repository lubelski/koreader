-- Windowless renders of the Collections page (apps/filemanager/collectionspage.lua): rows
-- as tall as a book's, the name, "N books" and a pile of up to three covers. Run by
-- `tools/library-render.sh collections-page <library template>` as a user patch; do not
-- load it on a device.
--
-- Today's generic page first (the page with its generic rows, for the pull request), then
-- the page from Home's Collections row with the template's three collections, a row's
-- dots open, the page's dots open, a collection's books and back (no row marked), a page
-- with a one-book, a two-book and an empty collection, and more collections than a page
-- with the scroll control. Collections are added in memory only. Saves PNGs in 16 greys
-- like the Clara BW's screen, writes checks to checks.txt, and puts the generic page
-- beside the new one (`30-`).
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

local ReadCollection = require("readcollection")
local CollectionsPage = require("apps/filemanager/collectionspage")
local function manager() return FM().collections end
local function page() local m = manager().coll_list return m and m._list_page end
local function rowNamed(name)
    local p = page()
    for i, row in ipairs(p.list.rows) do
        if row.item.name == name then return i, p.list:rowRect(i) end
    end
    error("no row " .. name)
end
local function pageRows()
    local p, names = page(), {}
    for i = p.list.first, math.min(#p.list.rows, p.list.first + p.list.per_page - 1) do
        table.insert(names, p.list.rows[i].item.name)
    end
    return table.concat(names, ", ")
end
local function books()
    local dir = G_reader_settings:readSetting("home_dir")
    return {
        leaves = dir .. "/Leaves.epub", treasure = dir .. "/Treasure Island.epub",
        sawyer = dir .. "/The Adventures of Tom Sawyer.epub", moby = dir .. "/Moby Dick.epub",
        dracula = dir .. "/Dracula.epub", alice = dir .. "/Alice's Adventures in Wonderland.epub",
    }
end
local function addCollection(name, files)
    ReadCollection:addCollection(name)
    for _, file in ipairs(files) do ReadCollection:addItem(file, name) end
end
-- Read the list of collections again, as the stock list does after a change.
local function relist() manager():updateCollListItemTable(true) end

local steps = {
    function()
        -- Today's generic page: the same list with no style of its own.
        local styleFor = CollectionsPage.styleFor
        CollectionsPage.styleFor = function() return nil end
        tapIn(homeScreen():rowRect(2)) -- Collections
        CollectionsPage.styleFor = styleFor
    end,
    function()
        shoot("20-generic-page")
        say("the generic page has no style (want true):", page() ~= nil and page().style == nil)
        manager().coll_list.close_callback()
    end,
    function() tapIn(homeScreen():rowRect(2)) end, -- Collections
    function()
        shoot("01-collections")
        local p = page()
        say("the Collections page has its style (want true):", p ~= nil and p.style ~= nil)
        say("rows:", pageRows(), "; row height (px):", p.list.row_h, "; rows a page:", p.list.per_page)
        for _, row in ipairs(p.list.rows) do
            say("...", row.item.name, "pile:", #CollectionsPage.pileFiles(row.item.name, FM()))
        end
        local _, rect = rowNamed("Gothic")
        tapIn(p:dotsRect(rect))
    end,
    function()
        shoot("02-row-dots-open")
        say("the row's dots open (want not the page):", tostring(topWidget() ~= manager().coll_list))
        UIManager:close(topWidget())
    end,
    function()
        shoot("02b-row-dots-closed", false)
        say("closing the row's actions restores the page (pixels changed, want 0):",
            diff(grabs["01-collections"], grabs["02b-row-dots-closed"]))
        tapIn(page().dots_cell)
    end,
    function()
        shoot("03-page-dots-open")
        local menu = page().page.dots_menu
        local texts = {}
        for i, item in ipairs(menu.layers[1].item_table) do texts[i] = item.text end
        say("the page's dots hold:", table.concat(texts, ", "))
        tapOutside()
    end,
    function()
        shoot("03b-page-dots-closed", false)
        say("closing the page's dots restores the page (pixels changed, want 0):",
            diff(grabs["01-collections"], grabs["03b-page-dots-closed"]))
        local _, rect = rowNamed("Gothic")
        tapIn(Geom:new{ x = px(20), y = rect.y, w = px(200), h = rect.h })
    end,
    function()
        shoot("04-gothic-books")
        say("a tap on Gothic opens its books (want Gothic):", list() and list().top_bar.title)
        tapIn(list().top_bar.cells.back)
    end,
    function()
        shoot("05-back-from-gothic")
        say("back from Gothic's books is the page (want true):", page() ~= nil and topWidget() == manager().coll_list)
        say("...with no row marked: the page as it first was (pixels changed, want 0):",
            diff(grabs["01-collections"], grabs["05-back-from-gothic"]))
        local b = books()
        addCollection("Poetry", { b.leaves })
        addCollection("Sea stories", { b.treasure, b.moby })
        addCollection("To sort", {})
        relist()
    end,
    function()
        shoot("06-one-two-and-no-books")
        say("rows:", pageRows())
        for _, name in ipairs({ "Poetry", "Sea stories", "To sort" }) do
            say("...", name, "pile:", #CollectionsPage.pileFiles(name, FM()), "says",
                CollectionsPage.countText(#CollectionsPage.pileFiles(name, FM()) == 0 and 0 or
                    require("util").tableSize(ReadCollection.coll[name])))
        end
        local b = books()
        for k, name in ipairs({ "Shelf A", "Shelf B", "Shelf C", "Shelf D", "Shelf E" }) do
            addCollection(name, k % 2 == 0 and { b.dracula, b.alice, b.sawyer } or { b.alice })
        end
        relist()
    end,
    function()
        shoot("07-more-than-a-page")
        local p = page()
        say("collections:", #p.list.rows, "; pages:", p.list:pageCount())
        local rect = p.list.rect
        tap(rect.x + rect.w - px(6), rect.y + math.floor(rect.h / 2)) -- the bar at the right edge
    end,
    function()
        shoot("08-the-scroll-control")
        say("the control shows (want true):", page().list.control_shown)
        page().list:showControl(false)
    end,
    function()
        local p = page()
        local rect = p.list:rowRect(p.list.first + 3)
        local x, y = math.floor(W / 2), rect.y
        UIManager:sendEvent(Event:new("Gesture", {
            ges = "swipe", direction = "north", distance = px(120), time = time.now(),
            pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, end_pos = Geom:new{ x = x, y = y - px(120), w = 0, h = 0 },
        }))
    end,
    function()
        shoot("09-second-page")
        say("the second page's rows:", pageRows())
    end,
    function()
        sideBySide("30-generic-page-and-collections-page", grabs["20-generic-page"], grabs["01-collections"])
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
