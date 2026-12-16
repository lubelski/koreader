-- Windowless renders of the foot row for turning a list's pages (a setting, "Lists" on the
-- Settings page's General section: Scroll bar or Foot row; ui/widget/scrolllist.lua) and of the cut of the
-- next row under a page. Run by `tools/library-render.sh foot-row <library template>` as
-- a user patch; do not load it on a device.
--
-- With Scroll bar chosen first: All books on its first, a middle and its last page, the
-- grid, the Collections page and a made-up generic list page (`01-` to `06-`). Then the
-- Lists row on the Settings page's General section, opened from the book list's own
-- dots, and Foot row chosen there
-- (`10-`, `11-`). Then with Foot row: All books on its first, a middle and its last page,
-- a button lit at the tap, the grid with the cut row above the foot row, the Collections
-- page and the generic page (`12-` to `19-`). `30-` and `31-` put the same page with each
-- choice side by side. Collections and the generic list are made in memory only. If
-- renders/foot-row-before-this-change/ holds master's `01-` to `06-` (the same scenes on
-- master's code), each is checked against them pixel for pixel. Saves PNGs in 16 greys
-- like the Clara BW's screen and writes checks to checks.txt.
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

local ScrollList = require("ui/widget/scrolllist")
local Menu = require("ui/widget/menu")
local ReadCollection = require("readcollection")
local function manager() return FM().collections end
local function collPage() local m = manager().coll_list return m and m._list_page end
local function filterIndex(id)
    for i, f in ipairs(list().FILTERS) do
        if f.id == id then return i end
    end
end
local function books()
    local dir = G_reader_settings:readSetting("home_dir")
    return { dir .. "/Leaves.epub", dir .. "/Treasure Island.epub", dir .. "/Moby Dick.epub",
        dir .. "/Dracula.epub", dir .. "/Alice's Adventures in Wonderland.epub" }
end
local function addShelves()
    local b = books()
    for k = 1, 9 do
        local name = "Shelf " .. string.char(64 + k)
        ReadCollection:addCollection(name)
        for j = 1, (k % 3) + 1 do ReadCollection:addItem(b[(k + j) % #b + 1], name) end
    end
end
local generic
local function showGeneric()
    local t = {}
    for i = 1, 40 do t[i] = { text = "Item " .. i, mandatory = tostring(i * 3) } end
    generic = Menu:new{ title = "A long list", item_table = t, is_borderless = true, is_popout = false,
        covers_fullscreen = true }
    UIManager:show(generic)
end
local function closeGeneric()
    if generic then UIManager:close(generic) end
    generic = nil
end
local function footButton(k) return list().list:footButtonRect(k) end
local function placeWords(l)
    local last = math.min(#l.rows, l.first + l.per_page - 1)
    return ScrollList.placeText(l.first, last, #l.rows)
end
local function describeList(name, l)
    local cut = l:cutItems()
    local room = l:lowerEdge() - (l:slotRect(l.per_page + 1).y)
    say(string.format("%s: %d rows a page, row %d px, foot row %s, words %q, cut row items %d (room under the last whole row: %d px, %.1f units)",
        name, l.per_page, l.row_h or 0, l.foot and "yes" or "no", l.foot and placeWords(l) or "-", #cut,
        room, room / px(1)))
end

-- Master's frames, when copied to renders/foot-row-before-this-change/.
local before = out:gsub("/library%-foot%-row$", "/foot-row-before-this-change")
local function checkBefore(name)
    local f = io.open(before .. "/" .. name .. ".png", "rb")
    if not f then return end
    f:close()
    local RenderImage = require("ui/renderimage")
    local old = RenderImage:renderImageFile(before .. "/" .. name .. ".png", false)
    if not old then return say("could not read", before .. "/" .. name .. ".png") end
    local cur = grabs[name]
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(old)
    say(name, "against master's (pixels changed, want 0 but for the cut row):", diff(bb, cur))
    bb:free()
    old:free()
end

local steps = {
    function()
        G_reader_settings:delSetting(ScrollList.PAGING_SETTING)
        tapIn(homeScreen():rowRect(1)) -- All books
    end,
    function() tapIn(list():filterRect(filterIndex("all"))) end,
    function()
        shoot("01-scroll-bar-first-page")
        describeList("All books, scroll bar", list().list)
        say("the list has", #list().shown, "books and", list().list:pageCount(), "pages")
        -- The same page without the cut row, to show it is all that changed with Scroll bar.
        local cutItems = ScrollList.cutItems
        ScrollList.cutItems = function() return {} end
        UIManager:setDirty(list(), "ui")
        UIManager:forceRePaint()
        shoot("01b-without-the-cut-row", false)
        ScrollList.cutItems = cutItems
        local l = list().list
        local room = Geom:new{ x = 0, y = l:slotRect(l.per_page + 1).y, w = W, h = l:lowerEdge() - l:slotRect(l.per_page + 1).y }
        say("with Scroll bar, the cut row is all that changes (pixels changed outside the room under the page, want 0):",
            diff(grabs["01-scroll-bar-first-page"], grabs["01b-without-the-cut-row"], { room }),
            "; inside it:", diff(grabs["01-scroll-bar-first-page"], grabs["01b-without-the-cut-row"]))
        list().list:turn(1)
    end,
    function()
        shoot("02-scroll-bar-middle-page")
        list().list:goToRow(#list().shown)
        list():loadCovers()
        list().list:refreshAll()
    end,
    function()
        shoot("03-scroll-bar-last-page")
        describeList("All books, scroll bar, last page", list().list)
        list():setLayout("grid")
        list().list:goToRow(1)
        list():loadCovers()
        list().list:refreshAll()
    end,
    function()
        shoot("04-scroll-bar-grid")
        describeList("the grid, scroll bar", list().list)
        list():setLayout("list")
        list().list:goToRow(8)
        list():loadCovers()
        list().list:refreshAll()
        tapIn(list().top_bar.cells.back)
    end,
    function()
        addShelves()
        tapIn(homeScreen():rowRect(2)) -- Collections
    end,
    function()
        shoot("05-scroll-bar-collections")
        describeList("the Collections page, scroll bar", collPage().list)
        manager().coll_list.close_callback()
        showGeneric()
    end,
    function()
        shoot("06-scroll-bar-generic-page")
        describeList("a generic list page, scroll bar", generic._list_page.list)
        closeGeneric()
        for _, name in ipairs({ "01-scroll-bar-first-page", "03-scroll-bar-last-page", "04-scroll-bar-grid",
                                "05-scroll-bar-collections", "06-scroll-bar-generic-page" }) do
            checkBefore(name)
        end
        tapIn(homeScreen():rowRect(1)) -- All books, on the second page again
    end,
    function()
        list().list:goToRow(8)
        list():loadCovers()
        list().list:refreshAll()
    end,
    function()
        shoot("02b-scroll-bar-middle-page-again", false)
        -- The book list's dots hold Light and Search alone now: the main menu is Home's.
        -- Hung from the same place over the list, so the list behind can be seen to follow.
        home():showMenu(list().top_bar.cells.dots)
    end,
    -- Lists is on the Settings page's General section (ui/settingssort.lua), which the
    -- dots' Settings row opens.
    function() tapIn(menuRow("Settings")) end,
    function() home().settings_page:openSection(1) end,
    function()
        shoot("10-display-with-lists")
        local page = home().settings_page.section_page
        local labels, lists = {}, nil
        for i, row in ipairs(page.rows) do
            labels[i] = row.label
            if row.node.address == "house > lists" then lists = i end
        end
        say("General holds:", table.concat(labels, ", "))
        tapIn(require("ui/widget/settingsrow").cellRect(page.rows[lists], page.list:rowRect(lists), 2))
    end,
    function()
        shoot("11-foot-row-chosen")
        say("Foot row chosen (want foot_row):", G_reader_settings:readSetting(ScrollList.PAGING_SETTING))
        say("the book list behind follows at once (want true):", list().list.foot ~= nil)
        home().settings_page.section_page.page:goBack()
        home().settings_page.page:goBack()
    end,
    function()
        list().list:goToRow(1)
        list():loadCovers()
        list().list:refreshAll()
    end,
    function()
        shoot("12-foot-row-first-page")
        describeList("All books, foot row", list().list)
        tapIn(footButton(1)) -- first: undrawn here, does nothing
    end,
    function()
        shoot("12b-after-a-tap-on-first", false)
        say("a tap on first on the first page does nothing (pixels changed, want 0):",
            diff(grabs["12-foot-row-first-page"], grabs["12b-after-a-tap-on-first"]))
        -- Forward, grabbing the frame the tap lights before the page turns.
        local force = UIManager.forceRePaint
        UIManager.forceRePaint = function(...)
            force(...)
            shoot("15-forward-lit-at-the-tap")
            UIManager.forceRePaint = force
        end
        tapIn(footButton(3))
        UIManager.forceRePaint = force
    end,
    function()
        shoot("13-foot-row-middle-page")
        say("forward shows the next page (want 8):", list().list.first, "; words:", placeWords(list().list))
        say("turning the page changes nothing above the list (pixels changed, want 0):",
            diff(grabs["12-foot-row-first-page"], grabs["13-foot-row-middle-page"], { list().list.rect }))
        say("lighting forward changed only its cell (pixels changed outside it, want 0):",
            diff(grabs["12-foot-row-first-page"], grabs["15-forward-lit-at-the-tap"], { footButton(3) }))
        tapIn(footButton(4))
    end,
    function()
        shoot("14-foot-row-last-page")
        describeList("All books, foot row, last page", list().list)
        tapIn(footButton(4)) -- last: undrawn here, does nothing
    end,
    function()
        shoot("14b-after-a-tap-on-last", false)
        say("a tap on last on the last page does nothing (pixels changed, want 0):",
            diff(grabs["14-foot-row-last-page"], grabs["14b-after-a-tap-on-last"]))
        tapIn(footButton(1))
    end,
    function()
        say("first goes back to the first page (want 1):", list().list.first)
        list().list:goToRow(8)
        list():loadCovers()
        list().list:refreshAll()
    end,
    function()
        shoot("13b-middle-page-again", false)
        local rail = list().list:footRail()
        tap(rail.x + rail.w - 2, rail.y + 1) -- the rail's end: the last page
    end,
    function()
        say("a tap at the rail's end goes to the last page (want true):", list().list:pageIndex() == list().list:pageCount())
        list():setLayout("grid")
        list().list:goToRow(1)
        list():loadCovers()
        list().list:refreshAll()
    end,
    function()
        shoot("16-foot-row-grid")
        describeList("the grid, foot row", list().list)
        local cut = list().list:cutItems()
        if #cut > 0 then tapIn(list().list:cutRect(cut[1])) end
    end,
    function()
        shoot("16b-grid-after-a-tap-on-the-cut-row")
        say("a tap on the cut row turns the page (want 9):", list().list.first)
        list():setLayout("list")
        tapIn(list().top_bar.cells.back)
    end,
    function() tapIn(homeScreen():rowRect(2)) end, -- Collections
    function()
        shoot("17-foot-row-collections")
        describeList("the Collections page, foot row", collPage().list)
        manager().coll_list.close_callback()
        showGeneric()
    end,
    function()
        shoot("18-foot-row-generic-page")
        describeList("a generic list page, foot row", generic._list_page.list)
        closeGeneric()
    end,
    function()
        sideBySide("30-middle-page-scroll-bar-and-foot-row", grabs["02-scroll-bar-middle-page"], grabs["13-foot-row-middle-page"])
        sideBySide("31-grid-scroll-bar-and-foot-row", grabs["04-scroll-bar-grid"], grabs["16-foot-row-grid"])
        G_reader_settings:delSetting(ScrollList.PAGING_SETTING)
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
