-- Windowless renders of the new interface's main screens at another scale: run by
-- tools/dpi-render.sh (through tools/library-render.sh dpi) as a user patch, once for each
-- Screen DPI and screen size. Do not load it on a device.
--
-- Every tap goes to a place a widget reports, never to a fixed point, so the same scenes
-- run at any scale. Each frame says, in checks.txt, whether anything the fork draws runs
-- off the screen: the screens' own rects must lie inside it.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local time = require("ui/time")
local Screen = Device.screen

local out = assert(os.getenv("LIBRARY_RENDER_DIR"), "LIBRARY_RENDER_DIR not set")
local log = io.open(out .. "/checks.txt", "w")
local function say(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    log:write(table.concat(parts, " "), "\n")
    log:flush()
end

-- Render stand-ins, as in tools/library-render.lua.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
require("ui/widget/menu").is_enable_shortcut = false
-- The house keyboard is the one a Kobo shows: no hardware keyboard.
Device.hasKeyboard = function() return false end

local W, H = Screen:getWidth(), Screen:getHeight()
say(string.format("screen %d x %d, Screen DPI %s, scaleBySize(1000) = %d, px(1) = %s",
    W, H, tostring(G_reader_settings:readSetting("screen_dpi") or "default"), Screen:scaleBySize(1000),
    tostring(require("ui/designtokens").px(100) / 100)))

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

local function shoot(name)
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    bb:writePNG(out .. "/" .. name .. ".png")
    bb:free()
end

-- Whether a rect a screen reports lies on the screen.
local function inside(name, rect)
    if not rect then return end
    local ok = rect.x >= 0 and rect.y >= 0 and rect.x + rect.w <= W and rect.y + rect.h <= H
    if not ok then
        say(string.format("OFF THE SCREEN: %s at x %d..%d, y %d..%d", name, rect.x, rect.x + rect.w - 1,
            rect.y, rect.y + rect.h - 1))
    end
    return ok
end

local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end

local function menuRow(menu, text)
    local layer = menu.layers[#menu.layers]
    for i, item in ipairs(layer.item_table) do
        local label = item.text_func and item.text_func() or item.text or ""
        if label:find(text, 1, true) == 1 then return layer:rowRect(i) end
    end
    error("no menu row " .. text)
end

local function rowOf(id)
    for i, row in ipairs(require("ui/widget/libraryhomescreen").ROWS) do
        if row.id == id then return i end
    end
end

-- Turn Home to the page that holds row `id`, so its rect is on the screen.
local function homeToRow(id)
    local s = homeScreen()
    for k = 1, s:pageCount() do
        s.list.first = k
        if s:rowRect(rowOf(id)) then break end
    end
    s:refresh(s.body_rect)
end

local steps = {
    function()
        shoot("01-home")
        local s = homeScreen()
        say("Home's pages:", s:pageCount())
        for name, cell in pairs(s.top_bar.cells or {}) do inside("Home's bar cell " .. name, cell) end
        for name, rect in pairs(s:targets()) do inside("Home's target " .. name, rect) end
        tapIn(s.top_bar.cells.dots)
    end,
    function()
        shoot("02-home-dots-menu")
        local layer = home().layered_menu and home().layered_menu.layers[1]
        if layer then inside("Home's dots menu", layer:outerRegion()) end
        home().layered_menu:closeAll()
    end,
    function() tapIn(homeScreen():rowRect(rowOf("all_books"))) end,
    function()
        tapIn(list():filterRect(1)) -- All
    end,
    function()
        shoot("03-all-books")
        for slot = 1, list().list.per_page do
            if list().shown[list().list.first + slot - 1] then
                inside("a row's dots", list():dotsRect(slot))
            end
        end
        tapIn(list():dotsRect(2))
    end,
    function()
        shoot("04-book-actions")
        inside("the book's actions", home().layered_menu.layers[1]:outerRegion())
        home().layered_menu:closeAll()
        list():setLayout("grid")
    end,
    function()
        shoot("05-grid")
        for slot = 1, list().list.per_page do
            if list().shown[list().list.first + slot - 1] then inside("a grid cell", list():cellRect(slot)) end
        end
        list():setLayout("list")
        tapIn(list():dotsRect(1))
    end,
    function() tapIn(menuRow(home().layered_menu, "Information")) end,
    function()
        shoot("06-information")
        local box = topWidget()
        if box.dimen then inside("Information", box.dimen) end
        UIManager:close(box)
    end,
    function()
        list().actions.back()
    end,
    function() homeToRow("settings") end,
    function() tapIn(homeScreen():rowRect(rowOf("settings"))) end,
    function()
        shoot("07-settings-page")
        home().settings_page.page:goBack()
    end,
    function() homeToRow("folders") end,
    function() tapIn(homeScreen():rowRect(rowOf("folders"))) end,
    function()
        shoot("08-files-page")
        home().files.screen:goBack()
    end,
    function() tapIn(homeScreen().top_bar.cells.search) end,
    function()
        shoot("09-search-and-keyboard")
        local page = FM().filesearcher.search_page
        if page and page.screen then page.screen:goBack() end
    end,
    function()
        UIManager:show(require("ui/widget/spinwidget"):new{ title_text = "Items per page", value = 14,
            value_min = 6, value_max = 30, default_value = 14, callback = function() end })
    end,
    function()
        shoot("10-a-number-box")
        local box = topWidget()
        if box.dimen then inside("the number box", box.dimen) end
        UIManager:close(box)
        UIManager:show(require("ui/widget/confirmbox"):new{ text = "Remove this book from history?",
            ok_text = "Remove", ok_callback = function() end })
    end,
    function()
        shoot("11-a-question")
        UIManager:close(topWidget())
        tapIn(homeScreen():nowRegion())
    end,
    function() end,
    function()
        G_reader_settings:saveSetting("reading_bars_on_tap", nil)
        RD().readingbars:show()
    end,
    function()
        shoot("12-reading-bars")
        for name, cell in pairs(RD().readingbars.bars.cells or {}) do inside("a reading bar's cell " .. name, cell) end
        tapIn(RD().readingbars.bars.cells.menu)
    end,
    function()
        shoot("13-reader-menu")
        local menu = RD().readingbars.layered_menu
        if menu then inside("the reader's menu", menu.layers[1]:outerRegion()) end
        RD().readingbars:closeLayeredMenu()
        RD().readingbars:show()
    end,
    function()
        local cells = RD().readingbars.bars.cells
        if cells.contents then tapIn(cells.contents) end
    end,
    function()
        shoot("14-contents")
    end,
}

local function run(i)
    local step = steps[i]
    if not step then
        log:close()
        UIManager:quit()
        return
    end
    local ok, err = pcall(step)
    if not ok then say("step", i, "FAILED", err) end
    UIManager:scheduleIn(1.5, function() run(i + 1) end)
end

--[[
Sheets: with DPI_RENDER_SHEETS set to a list of folders (`name=path;name=path;...`), no
scenes run. For each scene, the frames of those folders are put side by side at half size,
each under its name, into `<scene>.png` in LIBRARY_RENDER_DIR.
]]
local function makeSheets(spec)
    local RenderImage = require("ui/renderimage")
    local DesignTokens = require("ui/designtokens")
    local LibraryPieces = require("ui/widget/librarypieces")
    local columns = {}
    for name, path in spec:gmatch("([^=;]+)=([^;]+)") do table.insert(columns, { name = name, path = path }) end
    local scenes = {}
    local f = io.popen('ls "' .. columns[1].path .. '"')
    for file in f:lines() do
        if file:match("%.png$") then table.insert(scenes, file) end
    end
    f:close()
    local label_face = DesignTokens.face(DesignTokens.font.bold, 10)
    for _, scene in ipairs(scenes) do
        local frames, w, h = {}, 0, 0
        for i, col in ipairs(columns) do
            local full = RenderImage:renderImageFile(col.path .. "/" .. scene, false)
            if full then
                local half = full:scale(math.floor(full:getWidth() / 2), math.floor(full:getHeight() / 2))
                full:free()
                frames[i] = half
                h = math.max(h, half:getHeight())
            end
        end
        local gap, head = 24, 44
        for i in ipairs(columns) do w = w + (frames[i] and frames[i]:getWidth() or 0) + gap end
        local sheet = Blitbuffer.new(w, h + head, Blitbuffer.TYPE_BB8)
        sheet:fill(Blitbuffer.COLOR_WHITE)
        local x = 0
        for i, col in ipairs(columns) do
            local frame = frames[i]
            if frame then
                local label = LibraryPieces.text(col.name, label_face)
                LibraryPieces.paintAtBaseline(sheet, label, x, 30)
                label:free()
                sheet:blitFrom(frame, x, head, 0, 0, frame:getWidth(), frame:getHeight())
                sheet:paintBorder(x, head, frame:getWidth(), frame:getHeight(), 1, Blitbuffer.COLOR_BLACK)
                x = x + frame:getWidth() + gap
                frame:free()
            end
        end
        sheet:writePNG(out .. "/" .. scene)
        sheet:free()
    end
    say("sheets:", #scenes)
end

local sheets = os.getenv("DPI_RENDER_SHEETS")
if sheets and sheets ~= "" then
    UIManager:scheduleIn(1, function()
        local ok, err = pcall(makeSheets, sheets)
        if not ok then say("sheets FAILED", err) end
        log:close()
        UIManager:quit()
    end)
    return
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
