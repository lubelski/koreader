-- Windowless renders of the stock full-screen lists (`Menu`) as the page with the scroll
-- list (ui/widget/listtakeovers.lua), and the same lists with the new interface off.
-- Run by `tools/library-render.sh lists <library template>` as a user patch; do not load
-- it on a device.
--
-- From the home: the collections list (a row's dots and what they open), Advanced
-- settings (a page down), the OPDS catalog's first list (a row's dots), and a list made
-- here with a deeper level (going down and back). In the "reading now" book: the results
-- of a search in the book, a page down, and the page's dots. Then each real list again
-- with the new interface off. Saves PNGs in 16 greys like the Clara BW's screen, and
-- writes checks to checks.txt.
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
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
require("ui/widget/menu").is_enable_shortcut = false
-- No network in a render: the OPDS catalog's first list needs none.
require("ui/network/manager").runWhenConnected = function() end

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function RD() return require("apps/reader/readerui").instance end
local function homeScreen() return FM() and FM().libraryhome and FM().libraryhome.screen end

local function tap(x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end
local function tapIn(rect) tap(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
local function swipe(direction, from, to)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "swipe", direction = direction, pos = from, end_pos = to, time = time.now(),
    }))
end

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

local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end
local function closeTop() UIManager:close(topWidget()) end

-- The adopted menu on top (itself, or inside the caller's container), or nil.
local function topList()
    local function find(w, depth)
        if type(w) ~= "table" then return nil end
        if w._list_page then return w end
        if depth == 0 then return nil end
        for _, child in ipairs(w) do
            local found = find(child, depth - 1)
            if found then return found end
        end
    end
    return find(topWidget(), 3)
end
local function rowCentre(menu, i)
    local rect = menu._list_page.list:rowRect(i)
    return Geom:new{ x = rect.x + math.floor(rect.w / 3), y = rect.y + math.floor(rect.h / 2), w = 0, h = 0 }
end
local function rowDots(menu, i)
    local page = menu._list_page
    return page:dotsRect(page.list:rowRect(i))
end
local function closeList()
    local menu = topList()
    if menu then menu:onClose() end
end
local function stockList(name)
    local stack = UIManager._window_stack
    say("with the new interface off,", name, "is the stock list (want true):", topList() == nil and #stack > 0)
end

local Menu = require("ui/widget/menu")
local function madeUpList()
    local function shelf(prefix, n)
        local t = {}
        for i = 1, n do t[i] = { text = prefix .. " " .. i, mandatory = tostring(i * 12) } end
        return t
    end
    local t = {
        { text = "Novels", sub_item_table = shelf("Novel", 9), mandatory = "9" },
        { text = "Poetry", sub_item_table = shelf("Poem", 4), mandatory = "4" },
        { text = "Plays", sub_item_table = shelf("Play", 3), mandatory = "3" },
        { text = "Letters", mandatory = "0", dim = true },
    }
    return Menu:new{ title = "Shelves", item_table = t, is_borderless = true, is_popout = false, covers_fullscreen = true }
end

local SetDefaults = require("apps/filemanager/filemanagersetdefaults")
local steps = {
    -- First, the stock lists, with the new interface off (the same steps on master's code
    -- give the renders in lists-before-this-change).
    function()
        G_reader_settings:saveSetting("unified_interface", false)
        G_reader_settings:saveSetting("reading_bars_on_tap", false)
        FM().collections:onShowCollList()
    end,
    function()
        stockList("the collections list")
        shoot("21-stock-collections")
        closeTop()
    end,
    function()
        SetDefaults.EditConfirmed = true
        SetDefaults:ConfirmEdit()
    end,
    function()
        stockList("Advanced settings")
        shoot("22-stock-advanced-settings")
        closeTop()
    end,
    function()
        FM().opds:onShowOPDSCatalog()
    end,
    function()
        stockList("the OPDS catalog")
        shoot("23-stock-opds-catalog")
        closeTop()
    end,
    function() tapIn(homeScreen():nowRegion()) end,
    function() end,
    function()
        local search = RD().search
        search.last_search_text = "monster"
        search:findAllText("monster")
    end,
    function()
        stockList("the search results")
        shoot("20-stock-search-results")
        closeTop()
    end,
    -- Then the same lists with the new interface on: in the book, the results of a search.
    function()
        G_reader_settings:saveSetting("unified_interface", true)
        RD().search:onShowFindAllResults()
    end,
    function()
        local menu = topList()
        say("the search results are the page (want true):", menu ~= nil)
        say("...its back names the book:", menu and menu[1].back_text)
        shoot("12-search-results-in-a-book")
        swipe("north", Geom:new{ x = px(200), y = px(500), w = 0, h = 0 }, Geom:new{ x = px(200), y = px(300), w = 0, h = 0 })
    end,
    function()
        local menu = topList()
        shoot("13-search-results-a-page-down")
        say("a page down changes nothing above the list (pixels changed, want 0):",
            diff(grabs["12-search-results-in-a-book"], grabs["13-search-results-a-page-down"], { menu[1].body_rect }))
        tapIn(menu[1].dots_cell)
    end,
    function()
        shoot("14-search-results-the-pages-dots")
        closeTop()
    end,
    function()
        local menu = topList()
        tap(rowCentre(menu, menu._list_page.list.first).x, rowCentre(menu, menu._list_page.list.first).y)
    end,
    function()
        shoot("15-a-result-tapped-back-in-the-book")
        say("a tapped result closed the list (want true):", topList() == nil)
    end,
    function() RD():onHome() end,
    function() end,
    function() end,
    -- Over the home: the collections list.
    function()
        shoot("00-home", false)
        FM().collections:onShowCollList()
    end,
    function()
        local menu = topList()
        say("the collections list is the page (want true):", menu ~= nil)
        say("...its back names the home (want Home):", menu and menu[1].back_text)
        shoot("01-collections")
        tapIn(rowDots(menu, 1))
    end,
    function()
        shoot("02-collections-a-rows-dots-open-its-actions")
        closeTop()
    end,
    function()
        closeList()
    end,
    -- Advanced settings, a page down.
    function()
        shoot("03-collections-closed", false)
        say("closing the collections restores the home (pixels changed, want 0):",
            diff(grabs["00-home"], grabs["03-collections-closed"]))
        SetDefaults.EditConfirmed = true
        SetDefaults:ConfirmEdit()
    end,
    function()
        local menu = topList()
        say("Advanced settings is the page (want true):", menu ~= nil)
        shoot("04-advanced-settings")
        local from = Geom:new{ x = px(200), y = px(500), w = 0, h = 0 }
        swipe("north", from, Geom:new{ x = px(200), y = px(300), w = 0, h = 0 })
    end,
    function()
        local menu = topList()
        shoot("05-advanced-settings-a-page-down")
        say("a page down changes nothing above the list (pixels changed, want 0):",
            diff(grabs["04-advanced-settings"], grabs["05-advanced-settings-a-page-down"], { menu[1].body_rect }))
        say("...and the menu's page follows (want 2):", menu.page)
        tapIn(menu[1].dots_cell)
    end,
    function()
        shoot("06-advanced-settings-the-pages-dots")
        closeTop()
    end,
    function() closeList() end,
    -- The OPDS catalog's first list.
    function()
        FM().opds:onShowOPDSCatalog()
    end,
    function()
        local menu = topList()
        say("the OPDS catalog is the page (want true):", menu ~= nil)
        shoot("07-opds-catalog")
        tapIn(rowDots(menu, 2))
    end,
    function()
        shoot("08-opds-a-catalogs-dots-open-its-actions")
        closeTop()
    end,
    function() closeList() end,
    -- A list made here, with a deeper level: down and back.
    function()
        UIManager:show(madeUpList())
    end,
    function()
        shoot("09-a-list-with-deeper-rows")
        local menu = topList()
        tap(rowCentre(menu, 1).x, rowCentre(menu, 1).y)
    end,
    function()
        local menu = topList()
        shoot("10-a-deeper-level-names-the-level-above")
        say("the deeper level is on the same page, back naming the level above (want Novels, Shelves):",
            menu[1].title, menu[1].back_text)
        tapIn(menu[1].back_cell)
    end,
    function()
        shoot("11-back-up-a-level")
        say("back up a level restores the list exactly (pixels changed, want 0):",
            diff(grabs["09-a-list-with-deeper-rows"], grabs["11-back-up-a-level"]))
        closeList()
    end,
    function()
        -- For the pull request: each stock list beside the page, at half size.
        for _, pair in ipairs({
            { "30-search-results-stock-and-page", "20-stock-search-results", "12-search-results-in-a-book" },
            { "31-collections-stock-and-page", "21-stock-collections", "01-collections" },
            { "32-advanced-settings-stock-and-page", "22-stock-advanced-settings", "04-advanced-settings" },
            { "33-opds-catalog-stock-and-page", "23-stock-opds-catalog", "07-opds-catalog" },
        }) do
            sideBySide(pair[1], grabs[pair[2]], grabs[pair[3]])
        end
        -- The stock lists against renders made before this change, kept beside this
        -- folder by hand (renders/lists-before-this-change), if present.
        local before_dir = out .. "/../lists-before-this-change/"
        for _, name in ipairs({ "20-stock-search-results", "21-stock-collections", "22-stock-advanced-settings",
                                "23-stock-opds-catalog" }) do
            local before = loadRender(before_dir .. name .. ".png")
            if before then
                say("unchanged against the render before this change:", name, "(pixels changed, want 0):",
                    diff(before, grabs[name]))
                before:free()
            end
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
