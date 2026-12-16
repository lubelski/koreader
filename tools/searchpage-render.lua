-- Windowless renders of Search, the page for the library's file search
-- (apps/filemanager/searchpage.lua). Run by `tools/library-render.sh search-page <library
-- template>` as a user patch; do not load it on a device.
--
-- Stock's box and its list of results first (the page made to fail), then the page from
-- Home's spyglass as it opens, the options open with the keyboard up, the words typed, the
-- search running, results of the three kinds, the second page, a book's dots open, nothing
-- found, and the page opened again with the last words. A folder and a plain file are
-- made in the template's copy only, and files KOReader cannot open are shown, so the
-- results hold all three kinds. The emulator has a hardware keyboard; this patch says the
-- device has none, as a Kobo has none, so the house keyboard shows. Saves PNGs in 16 greys
-- like the Clara BW's screen, writes checks to checks.txt, and puts stock's list beside
-- the page's results (`30-`).
local Blitbuffer = require("ffi/blitbuffer")
local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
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

-- Render stand-ins, as in tools/library-render.lua, and no hardware keyboard.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
G_reader_settings:delSetting("keyboard_keys_show")
G_reader_settings:saveSetting("keyboard_layout", "en")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
require("ui/widget/menu").is_enable_shortcut = false
Device.hasKeyboard = function() return false end

local FileChooser = require("ui/widget/filechooser")
local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
local SearchPage = require("apps/filemanager/searchpage")
local Trapper = require("ui/trapper")
local home_dir = G_reader_settings:readSetting("home_dir")

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function home() return FM() and FM().libraryhome end
local function homeScreen() return home() and home().screen end
local function page() return FM() and FM().filesearcher.search_page end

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

-- Pixels that changed between two grabs, inside `only` (all the screen when nil).
local function diff(a, b, only)
    local n = 0
    local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    local r = only or { x = 0, y = 0, w = W, h = H }
    for y = r.y, r.y + r.h - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = r.x, r.x + r.w - 1 do
            if ra[x] ~= rb[x] then
                n = n + 1
                x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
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

-- A tap outside the open menu, beside the field: it closes the menu.
local function tapOutside() tap(px(6), px(160)) end
local function spyglass() tapIn(homeScreen().top_bar.cells.search) end
local function typeWords(words)
    page().input:delAll()
    page().input:addChars(words)
end
local function shownNames()
    local p, names = page(), {}
    local list = p.list
    for i = list.first, math.min(#list.rows, list.first + list.per_page - 1) do
        p:fill(p.entries[i])
        table.insert(names, p.entries[i].kind .. " " .. p.entries[i].name)
    end
    return table.concat(names, ", ")
end
local function menuTexts(menu)
    local texts = {}
    for i, item in ipairs(menu.layers[#menu.layers].item_table) do texts[i] = item.text end
    return table.concat(texts, ", ")
end

-- A frame of the search while it runs: grabbed as stock's message is up.
local runInSubprocess = Trapper.dismissableRunInSubprocess
Trapper.dismissableRunInSubprocess = function(this, ...)
    if not grabs["04-searching"] then
        UIManager:forceRePaint()
        shoot("04-searching")
    end
    return runInSubprocess(this, ...)
end

-- In the template's copy only: a folder and a file KOReader cannot open, both "the".
lfs.mkdir(home_dir .. "/The Gothic shelf")
local f = io.open(home_dir .. "/the-reading-list.csv", "w")
f:write("title,author\nDracula,Bram Stoker\n")
f:close()
FileChooser.show_unsupported = true

local steps = {
    function()
        -- Stock's box, as the spyglass opened it before: the page made to fail.
        SearchPage.fail_for_test = true
        spyglass()
    end,
    function()
        shoot("20-stock-box")
        local InputDialog = require("ui/widget/inputdialog")
        local box
        for _, window in ipairs(UIManager._window_stack) do
            if getmetatable(window.widget) == InputDialog then box = window.widget end
        end
        say("made to fail, stock's box opens (want true):", box ~= nil and page() == nil)
        -- Its search, from the Home folder, with the same words the page will search for.
        if box then UIManager:close(box) end
        local searcher = FM().filesearcher
        FileSearcher.search_string, FileSearcher.search_path = "the", home_dir
        searcher.include_metadata = true
        Trapper:wrap(function() searcher:doSearch() end)
    end,
    function()
        shoot("21-stock-results")
        local searcher = FM().filesearcher
        if searcher.booklist_menu then searcher.booklist_menu.close_callback() end
        SearchPage.fail_for_test = nil
        FileSearcher.search_string, FileSearcher.search_results, FileSearcher.search_hash = nil, nil, nil
        grabs["04-searching"] = nil
    end,
    function() spyglass() end,
    function()
        shoot("01-search-opens")
        local p = page()
        say("the page is up (want true):", p ~= nil and p:isShown())
        say("the keyboard is up (want true):", p and p.input:isKeyboardVisible())
        tapIn(p.screen:barControlCell())
    end,
    function()
        shoot("02-the-options-open")
        local p = page()
        say("the options hold:", p.menu and menuTexts(p.menu))
        say("the keyboard stays up (want true):", p.input:isKeyboardVisible())
        tapOutside()
    end,
    function()
        shoot("02b-closed", false)
        say("closing the options restores the page (pixels changed, want 0):",
            diff(grabs["01-search-opens"], grabs["02b-closed"]))
        typeWords("the")
    end,
    function()
        shoot("03-words-typed")
        page():runSearch()
    end,
    function()
        shoot("05-results")
        local p = page()
        say("results:", #p.entries, "; pages:", p.list:pageCount(), "; the first page:", shownNames())
        local rect = p.list_rect
        local x, y = math.floor(W / 2), rect.y + math.floor(rect.h / 2)
        UIManager:sendEvent(Event:new("Gesture", {
            ges = "swipe", direction = "north", distance = px(120), time = time.now(),
            pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, end_pos = Geom:new{ x = x, y = y - px(120), w = 0, h = 0 },
        }))
    end,
    function()
        shoot("06-the-second-page")
        say("the second page:", shownNames())
        say("a page down changes nothing above the results (want 0):",
            diff(grabs["05-results"], grabs["06-the-second-page"], Geom:new{ x = 0, y = 0, w = W, h = page().list_rect.y }))
        page().list:turn(-1)
    end,
    function()
        local p = page()
        for i = p.list.first, p.list.first + p.list.per_page - 1 do
            local entry = p.entries[i]
            if entry and entry.kind == "book" then
                tapIn(SearchPage.dotsRect(p.list:rowRect(i)))
                break
            end
        end
    end,
    function()
        shoot("07-a-books-dots-open")
        local p = page()
        say("a book's dots hold:", p.menu and menuTexts(p.menu))
        tapOutside()
    end,
    function()
        shoot("07b-closed", false)
        -- The first page, as before the dots: the same pixels.
        say("closing a row's dots restores the results (pixels changed, want 0):",
            diff(grabs["05-results"], grabs["07b-closed"]))
        tapIn(page().field_rect)
    end,
    function()
        typeWords("zzqx")
        page():runSearch()
    end,
    function()
        shoot("08-nothing-found")
        say("nothing found (want 0):", #page().entries)
        page().screen:goBack()
    end,
    function()
        shoot("09-back-home", false)
        say("the way back goes Home (want true):", homeScreen() ~= nil and topWidget() == homeScreen())
        spyglass()
    end,
    function()
        shoot("10-opened-again")
        say("opened again with the last words (want zzqx):", page() and page().input:getText())
    end,
    function()
        sideBySide("30-stock-results-and-search", grabs["21-stock-results"], grabs["05-results"])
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
    UIManager:scheduleIn(2, function() run(i + 1) end)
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
