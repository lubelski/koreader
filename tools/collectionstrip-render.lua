-- Windowless renders of a collection's strip: the funnel with Status and Sort
-- (ui/widget/librarybooklistscreen.lua, the funnel's menu in
-- apps/filemanager/filemanagerlibraryhome.lua). Run by
-- `tools/library-render.sh collection-strip <library template>` as a user patch; do not
-- load it on a device.
--
-- The Gothic collection's strip as it was (the status words, for the pull request), then
-- the strip at rest, the funnel's menu, Status open, Sort open, a status chosen with the
-- menu open and closed, Clear filter, each sort's order, the grid with the funnel's
-- strip, and the View menu from the strip's dots. The books' last read and modified
-- times are set in memory so that each sort gives its own order. Saves PNGs in 16 greys
-- like the Clara BW's screen, writes checks to checks.txt, and puts the strip before
-- beside the strip now (`30-`).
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
-- battery and clock.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
G_reader_settings:delSetting("library_book_list_layout")
G_reader_settings:delSetting("library_collection_filters")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function home() return FM() and FM().libraryhome end
local function homeScreen() return home() and home().screen end
local function list() return home() and home().list end
local function menu() return home() and home().layered_menu end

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

-- A piece of a grab, scaled up `scale` times pixel for pixel.
local function saveCrop(name, bb, rect, scale)
    local c = Blitbuffer.new(rect.w * scale, rect.h * scale, bb:getType())
    for y = 0, rect.h * scale - 1 do
        for x = 0, rect.w * scale - 1 do
            c:setPixel(x, y, bb:getPixel(rect.x + math.floor(x / scale), rect.y + math.floor(y / scale)))
        end
    end
    c:writePNG(out .. "/" .. name .. ".png")
    c:free()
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

-- A row of layer `k` of the open menu (the top layer when not given), by its label: a
-- point on its label, at the left, which shows past any layer above it.
local function menuRowAt(text, k)
    local m = menu()
    local layer = m.layers[k or #m.layers]
    for i, item in ipairs(layer.item_table) do
        if item.text == text then
            local rect = layer:rowRect(i)
            return rect.x + px(20), rect.y + math.floor(rect.h / 2)
        end
    end
    error("no menu row " .. text)
end
local function tapRow(text, k) tap(menuRowAt(text, k)) end
local function layerTexts(k)
    local m, texts = menu(), {}
    for i, item in ipairs(m.layers[k or #m.layers].item_table) do
        local value = item.value_func and (" (" .. item.value_func() .. ")") or ""
        local mark = item.checked_func and item.checked_func() and " [chosen]" or ""
        texts[i] = item.text .. value .. mark
    end
    return table.concat(texts, ", ")
end
local function menuRegion()
    local m = menu()
    local region
    for _, layer in ipairs(m.layers) do
        region = region and region:combine(layer:outerRegion()) or layer:outerRegion()
    end
    return region
end
local function shown()
    local titles = {}
    for i, book in ipairs(list().shown) do titles[i] = book.title end
    return table.concat(titles, ", ")
end
local function stripWords()
    local status, count = list():funnelWords()
    return (status and (status .. "  ") or "") .. count
end
-- A tap outside the open menu, at the foot of the screen's left edge: it closes the menu.
local function tapOutside() tap(px(4), H - px(4)) end

local ReadCollection = require("readcollection")
local LibraryBookSources = require("apps/filemanager/librarybooksources")
local GOTHIC = "Gothic"
local D = require("ui/widget/librarybooklistscreen").D
local function sortStep(name, text)
    return {
        function()
            if not menu() then tapIn(list():funnelCell()) end
        end,
        function() tapRow("Sort", 1) end,
        function() tapRow(text) end,
        function()
            say(name .. ": the Sort layer:", layerTexts(), "; Sort says:", layerTexts(1))
            say("... the list:", shown())
            local settings = ReadCollection.coll_settings[GOTHIC]
            say("... saved as the stock screen reads it: collate =", tostring(settings.collate),
                "collate_reverse =", tostring(settings.collate_reverse))
            if text == "Title" then shoot("13-title-chosen-the-sort-layer-open") end
            tapOutside()
        end,
        function()
            shoot(name)
            say("... a sort changes nothing above the list (pixels changed, want 0):",
                diff(grabs["01-the-strip-at-rest"], grabs[name], { Geom:new{ x = 0, y = px(D.rule_y) + 1, w = W, h = H } }))
        end,
    }
end

local steps = {
    function()
        -- The strip as it was: the status words (the source without its funnel).
        local collection = LibraryBookSources.collection
        LibraryBookSources.collection = function(name)
            local source = collection(name)
            source.strip = nil
            return source
        end
        FM().collections:onShowColl(GOTHIC)
        LibraryBookSources.collection = collection
    end,
    function()
        shoot("20-the-strip-before")
        UIManager:close(list())
        -- Last read and modified, in memory, so each sort gives its own order.
        local times = {
            ["Frankenstein.epub"] = { access = 300, modification = 200 },
            ["Dracula.epub"] = { access = 100, modification = 100 },
            ["Wuthering Heights.epub"] = { access = 200, modification = 300 },
        }
        for _, item in pairs(ReadCollection.coll[GOTHIC]) do
            local t = times[item.file:match("[^/]+$")]
            if t then item.attr.access, item.attr.modification = t.access, t.modification end
        end
    end,
    function() FM().collections:onShowColl(GOTHIC) end,
    function()
        shoot("01-the-strip-at-rest")
        saveCrop("01b-the-strip-2x", grabs["01-the-strip-at-rest"], Geom:new{ x = 0, y = px(62), w = px(300), h = px(60) }, 2)
        say("the strip says:", stripWords(), "; strip:", list().strip, "; status words:", #list().filter_words)
        say("the strip's right end is the same as before (pixels changed, want 0):",
            diff(grabs["20-the-strip-before"], grabs["01-the-strip-at-rest"],
                { Geom:new{ x = 0, y = 0, w = px(D.strip.line_x), h = H } }))
        say("nothing above the strip changed (pixels changed, want 0):",
            diff(grabs["20-the-strip-before"], grabs["01-the-strip-at-rest"],
                { Geom:new{ x = 0, y = px(D.filters.top), w = W, h = H } }))
        local cell = list():funnelCell()
        say("the funnel's cell (px):", cell.x, cell.y, cell.w, cell.h, "; its tap target:", tostring(list():funnelRect()))
        tapIn(cell)
    end,
    function()
        shoot("02-the-funnels-menu")
        say("the funnel's menu:", menu() and menu().title, "; rows:", layerTexts(1))
        say("opening it changes nothing outside the menu and the funnel's open control (pixels changed, want 0):",
            diff(grabs["01-the-strip-at-rest"], grabs["02-the-funnels-menu"],
                { menuRegion(), DesignTokens.openControlRect(list():funnelCell()) }))
        tapRow("Status")
    end,
    function()
        shoot("03-status-open")
        say("Status:", layerTexts())
        say("... the layer steps right of the first by (px):", menu().layers[2].x - menu().layers[1].x)
        tapRow("Sort", 1) -- on the first layer, beside the one above: closes it
    end,
    function() tapRow("Sort", 1) end,
    function()
        shoot("04-sort-open")
        say("Sort:", layerTexts())
        tapRow("Status", 1)
    end,
    function() tapRow("Status", 1) end,
    function() tapRow("Reading") end,
    function()
        shoot("05-a-status-chosen-the-menu-open")
        say("Reading chosen: the menu's layers:", #menu().layers, "; rows:", layerTexts(1))
        say("... the strip says:", stripWords(), "; the list:", shown())
        say("... nothing above the strip changed (pixels changed, want 0):",
            diff(grabs["02-the-funnels-menu"], grabs["05-a-status-chosen-the-menu-open"],
                { Geom:new{ x = 0, y = px(D.filters.top), w = W, h = H } }))
        tapOutside()
    end,
    function()
        shoot("06-a-status-chosen")
        say("Reading chosen, the menu closed: the strip's right end is the same (pixels changed, want 0):",
            diff(grabs["01-the-strip-at-rest"], grabs["06-a-status-chosen"], { Geom:new{ x = 0, y = 0, w = px(D.strip.line_x), h = H },
                Geom:new{ x = 0, y = px(D.rule_y) + 1, w = W, h = H } }))
        saveCrop("06b-the-strip-with-a-status-2x", grabs["06-a-status-chosen"], Geom:new{ x = 0, y = px(62), w = px(300), h = px(60) }, 2)
        tapIn(list():funnelCell())
    end,
    function() tapRow("Clear filter", 1) end,
    function()
        shoot("07-clear-filter")
        say("Clear filter: the filter is", list().filter, "; the menu is", menu() and "open" or "closed",
            "; the strip says:", stripWords())
        say("... the screen is the strip at rest again (pixels changed, want 0):",
            diff(grabs["01-the-strip-at-rest"], grabs["07-clear-filter"]))
    end,
}
for _, s in ipairs({
    { "09-sorted-by-title", "Title" },
    { "10-sorted-by-author", "Author" },
    { "11-sorted-recently-read", "Recently read" },
    { "12-sorted-by-date-added", "Date added" },
    { "08-arranged", "Arranged" },
}) do
    for _, step in ipairs(sortStep(s[1], s[2])) do table.insert(steps, step) end
end
for _, step in ipairs({
    function()
        say("Arranged again is the strip at rest (pixels changed, want 0):",
            diff(grabs["01-the-strip-at-rest"], grabs["08-arranged"]))
        list():setLayout("grid")
        G_reader_settings:saveSetting("library_book_list_layout", "grid")
    end,
    function()
        shoot("14-the-grid")
        say("the grid keeps the funnel's strip (pixels changed above the list, want 0):",
            diff(grabs["01-the-strip-at-rest"], grabs["14-the-grid"], { Geom:new{ x = 0, y = px(D.rule_y) + 1, w = W, h = H } }))
        tapIn(list():funnelCell())
    end,
    function() tapRow("Status", 1) end,
    function() tapRow("New") end,
    function()
        shoot("15-the-grid-a-status-chosen-the-menu-open")
        say("the grid, New chosen:", stripWords(), "; the list:", shown())
        tapOutside()
    end,
    function()
        list():setLayout("list")
        G_reader_settings:delSetting("library_book_list_layout")
        tapIn(list():funnelCell())
    end,
    function() tapRow("Clear filter", 1) end,
    function() tapIn(list():viewDotsRect()) end,
    function()
        shoot("16-the-view-menu")
        say("the strip's dots open:", menu() and menu().title, "; rows:", layerTexts(1))
        tapOutside()
    end,
    function()
        shoot("16b-the-view-menu-closed", false)
        say("closing the View menu restores the list (pixels changed, want 0):",
            diff(grabs["01-the-strip-at-rest"], grabs["16b-the-view-menu-closed"]))
        sideBySide("30-the-strip-before-and-now", grabs["20-the-strip-before"], grabs["01-the-strip-at-rest"])
        sideBySide("31-the-funnels-menu-and-sort-open", grabs["02-the-funnels-menu"], grabs["04-sort-open"])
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
