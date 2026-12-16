-- Windowless renders of the Settings page (ui/settingspage.lua): Home's dots' menu with its
-- Settings row, the page of sections and its second screen, each of the ten sections'
-- pages, a select at rest and opened, a deeper page (the sleep screen) and one two levels
-- down, a box opened from a row, a section with the foot row chosen for lists, a made-up
-- page with a long label and a long value, and the stock nested menu beside the page for
-- the same setting; then the Tools page (big rows) and its second screen, a row lit at
-- the tap, Reading statistics' page and one two levels down, More tools' page, a tool
-- with no line, and the stock nested Tools layer beside the page. Run by
-- `tools/library-render.sh settings-page <library template>` as a user patch; do not load
-- it on a device.
--
-- The emulator is made to report what a Kobo Clara BW reports where the menus ask (no
-- keys, no keyboard, a grey screen, a front light with warmth, Wi-Fi, USB storage), so
-- the sections hold what they hold there; the made-up page is in memory only. Saves PNGs
-- in 16 greys like the Clara BW's screen and writes checks to checks.txt.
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
G_reader_settings:delSetting("color_rendering")
G_reader_settings:delSetting("list_paging")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
require("ui/widget/menu").is_enable_shortcut = false

-- What a Clara BW reports, where the menus ask.
local yes, no = function() return true end, function() return false end
for k, v in pairs({ hasKeys = no, hasKeyboard = no, hasDPad = no, hasColorScreen = no, hasWifiToggle = yes,
                    canToggleMassStorage = yes, canToggleChargingLED = yes, isAlwaysFullscreen = yes }) do
    Device[k] = v
end

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function home() return FM() and FM().libraryhome end
local function homeScreen() return home() and home().screen end
local function settings() return home() and home().settings_page end

local function tap(x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end
local function tapIn(rect) tap(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
local function swipeUp(y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "swipe", direction = "north", distance = px(300),
        pos = Geom:new{ x = math.floor(W / 2), y = y + px(300), w = 0, h = 0 },
        end_pos = Geom:new{ x = math.floor(W / 2), y = y, w = 0, h = 0 }, time = time.now(),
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

-- Two grabs side by side at half size, with a gap.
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

local SettingsRow = require("ui/widget/settingsrow")

-- The page of rows on top (a section's or a deeper one).
local function rowsPage()
    local s = settings()
    local page = s and s.section_page
    while page and page.child and not page.child.closed do page = page.child end
    return page
end
local function rowOf(page, address_or_label)
    for i, row in ipairs(page.rows) do
        if row.node.address == address_or_label or row.label == address_or_label then return i end
    end
    error("no row " .. address_or_label)
end
local function tapRow(page, i)
    local rect = page.list:rowRect(i)
    tap(rect.x + math.floor(rect.w / 3), rect.y + math.floor(rect.h / 2))
end
local function describeSection(entry)
    local rows = {}
    for i, node in ipairs(entry.section.rows) do
        local d = require("ui/settingsmodel").describe(node.item)
        rows[i] = d.label .. " (" .. d.kind .. ")"
    end
    say(string.format("%s: %d settings, %d changed, %d with a default known; rows: %s", entry.section.title,
        entry.count.settings, entry.count.changed, entry.count.known, table.concat(rows, ", ")))
end

local section_steps = {}
for k, id in ipairs({ "general", "display", "light", "library", "reading", "lookup", "typing", "touch", "network", "device" }) do
    table.insert(section_steps, function()
        settings():openSection(k)
    end)
    table.insert(section_steps, function()
        shoot(string.format("%02d-section-%s", 3 + k, id))
        local page = rowsPage()
        say(id, "page: rows a page", page.list.per_page, "of", #page.rows, "title", page.page.title,
            "back", page.page.back_text)
        page.page:goBack()
    end)
end

local steps = {
    function()
        tapIn(homeScreen().top_bar.cells.dots)
    end,
    function()
        shoot("01-homes-menu")
        local items = home().layered_menu.layers[1].item_table
        local names = {}
        for i, item in ipairs(items) do names[i] = item.text .. (item.separator and " (thick line)" or "") end
        say("Home's menu:", table.concat(names, ", "))
        -- Settings is a row on Home itself: it opens the page (and closes the menu).
        home():openRow("settings")
    end,
    function()
        shoot("02-settings-page")
        say("the Settings page is on top (want true):", settings() ~= nil and topWidget() == settings().page)
        for _, entry in ipairs(settings().entries) do describeSection(entry) end
        swipeUp(px(300))
    end,
    function()
        shoot("03-settings-page-second-screen")
    end,
    function()
        settings().list:goToRow(1)
        settings().list:refreshAll()
    end,
}
for _, step in ipairs(section_steps) do table.insert(steps, step) end
for _, step in ipairs({
    -- A select, at rest and opened, then a choice.
    function() settings():openSection(5) end,
    function()
        local page = rowsPage()
        local i = rowOf(page, "back_to_exit")
        shoot("14-select-at-rest")
        page.page_i = i
        tapRow(page, i)
    end,
    function()
        shoot("15-select-opened")
        local page = rowsPage()
        local control = SettingsRow.selectRect(page.rows[page.page_i], page.list:rowRect(page.page_i))
        local menu = page.select_menu
        local skip = { control }
        if menu then
            for _, layer in ipairs(menu.layers) do table.insert(skip, layer:outerRegion()) end
        end
        say("opening the select changes nothing outside its control and its menu (pixels, want 0):",
            diff(grabs["14-select-at-rest"], grabs["15-select-opened"], skip))
        menu:closeAll()
    end,
    function()
        shoot("15b-select-closed", false)
        say("closing the select restores the page (pixels, want 0):",
            diff(grabs["14-select-at-rest"], grabs["15b-select-closed"]))
        rowsPage().page:goBack()
    end,
    -- A deeper page: the sleep screen, then a page two levels down.
    function() settings():openSection(2) end,
    function()
        local page = rowsPage()
        tapRow(page, rowOf(page, "screensaver"))
    end,
    function()
        shoot("16-deeper-sleep-screen")
        local page = rowsPage()
        say("the sleep screen's page:", page.page.title, "back to", page.page.back_text)
        tapRow(page, 1)
    end,
    function()
        shoot("17-two-levels-down")
        local page = rowsPage()
        say("two levels down:", page.page.title, "back to", page.page.back_text)
        page.page:goBack()
    end,
    function()
        rowsPage().page:goBack()
    end,
    function()
        rowsPage().page:goBack()
    end,
    -- A box opened from a row.
    function() settings():openSection(1) end,
    function()
        local page = rowsPage()
        tapRow(page, rowOf(page, "filebrowser_settings > Info lists items per page: %1"))
    end,
    function()
        shoot("18-a-box-from-a-row")
        say("the box is on top (want true):", topWidget() ~= rowsPage().page)
        UIManager:close(topWidget())
    end,
    function()
        rowsPage().page:goBack()
    end,
    -- The Light section's first row opens the house's light box.
    function() settings():openSection(3) end,
    function()
        local page = rowsPage()
        local ok, i = pcall(rowOf, page, "frontlight")
        if ok then tapRow(page, i) else say("no Frontlight row in this build") end
    end,
    function()
        shoot("22-light-box-from-the-row")
        local page = rowsPage()
        say("the light box is open (want true):", page.light_popover ~= nil)
        if page.light_popover then page.light_popover:closeAll() end
    end,
    function()
        rowsPage().page:goBack()
    end,
    -- A section with the foot row chosen for lists.
    function()
        G_reader_settings:saveSetting("list_paging", "foot_row")
        settings().page:goBack()
        tapIn(homeScreen().top_bar.cells.dots)
    end,
    function() home():openRow("settings") end,
    function() settings():openSection(4) end,
    function()
        shoot("19-section-with-the-foot-row")
        local page = rowsPage()
        say("Library with the foot row: rows a page", page.list.per_page, "of", #page.rows, "foot row",
            page.list.foot ~= nil)
        page.page:goBack()
        settings().page:goBack()
        G_reader_settings:delSetting("list_paging")
    end,
    -- A made-up page with a long label and a long value (in memory only).
    function()
        tapIn(homeScreen().top_bar.cells.dots)
    end,
    function() home():openRow("settings") end,
    function()
        local s = settings()
        local long = {
            { text = "A setting whose label runs on well past the room the row has for it", checked = true,
              callback = function() end },
            { text = "Short label: a value that runs on and on past half the row", callback = function() end },
            { text = "A long label beside a select that also has a long value", sub_item_table = {
                { text = "The first of the choices, with a long name", radio = true, checked = true, callback = function() end },
                { text = "Another", radio = true, checked = false, callback = function() end },
            } },
            { text = "Wrap long lines in the reader's dictionary popup: by word", sub_item_table = {
                { text = "a", radio = true, checked = true }, { text = "b", radio = true }, { text = "c", radio = true },
                { text = "d", radio = true }, { text = "e", radio = true }, { text = "f", radio = true },
                { text = "g", radio = true }, { text = "h", radio = true }, { text = "i", radio = true } } },
        }
        local nodes = {}
        for i, item in ipairs(long) do nodes[i] = { item = item } end
        local page = require("ui/settingspage").RowsPage.new{
            settings = s, title = "Long labels", back_text = "Settings", nodes = function() return nodes end,
        }
        s.section_page = page
        page:show()
    end,
    function()
        shoot("20-long-label-and-long-value")
        rowsPage().page:goBack()
        settings().page:goBack()
    end,
    -- The stock nested menu for the same setting: Home's dots as they were before the page.
    function()
        require("ui/settingspage").fail_for_test = true
        tapIn(homeScreen().top_bar.cells.dots)
    end,
    function() tapIn(menuRow("Settings")) end,
    function() tapIn(menuRow("Navigation")) end,
    function() tapIn(menuRow("Back to exit")) end,
    function()
        shoot("21-stock-nested-back-to-exit")
        home().layered_menu:closeAll()
        require("ui/settingspage").fail_for_test = nil
    end,
    function()
        sideBySide("30-stock-nested-and-the-page", grabs["21-stock-nested-back-to-exit"], grabs["15-select-opened"])
        sideBySide("31-the-sections-both-screens", grabs["02-settings-page"], grabs["03-settings-page-second-screen"])
    end,
}) do table.insert(steps, step) end

-- The Tools page (the file browser menu's Tools tab as one page, ui/settingspage.lua
-- `showPlace`): the page, Reading statistics' page and one two levels down, More tools'
-- page, and the stock nested Tools layer beside the page.
local function toolsPage()
    local tools = home().tools_page
    local page = tools and tools.rows_page
    while page and page.child and not page.child.closed do page = page.child end
    return page
end
local function toolsRow(page, label)
    for i, row in ipairs(page.rows) do
        if row.label == label then return i end
    end
    error("no Tools row " .. label)
end
for _, step in ipairs({
    -- Home's Tools row opens the page.
    function() home():openRow("tools") end,
    function()
        shoot("40-tools-page")
        local page = toolsPage()
        local labels = {}
        for i, row in ipairs(page.rows) do labels[i] = row.label .. " (" .. row.kind .. (row.separator and ", thick line" or "") .. ")" end
        say("the Tools page: title", page.page.title, "bare chevron", page.page.back_home, "rows:", table.concat(labels, ", "))
        tapRow(page, toolsRow(page, "Reading statistics"))
    end,
    function()
        shoot("41-tools-reading-statistics")
        local page = toolsPage()
        say("Reading statistics' page:", page.page.title, "back to", page.page.back_text)
        local deeper
        for i, row in ipairs(page.rows) do
            if not deeper and row.kind == "deeper" and row.enabled then deeper = i end
        end
        tapRow(page, deeper)
    end,
    function()
        shoot("42-tools-two-levels-down")
        local page = toolsPage()
        say("two levels down:", page.page.title, "back to", page.page.back_text)
        page.page:goBack()
    end,
    function() toolsPage().page:goBack() end,
    function()
        local page = toolsPage()
        local i = toolsRow(page, "More tools")
        page.list:goToRow(i)
        page.list:refreshAll()
    end,
    function()
        shoot("46-tools-page-second-screen")
        local page = toolsPage()
        say("the Tools page's second screen: rows", page.list.first, "to", #page.rows, "of", #page.rows,
            "row", page.list.row_h, "px,", page.list.per_page, "a screen")
        -- More tools, grabbing the frame the tap lights before its page is built.
        local force = UIManager.forceRePaint
        UIManager.forceRePaint = function(...)
            force(...)
            shoot("47-tools-row-lit-at-the-tap")
            UIManager.forceRePaint = force
        end
        tapRow(page, toolsRow(page, "More tools"))
        UIManager.forceRePaint = force
    end,
    function()
        shoot("43-tools-more-tools")
        local page = toolsPage()
        local labels = {}
        for i, row in ipairs(page.rows) do labels[i] = row.label end
        say("More tools' page:", page.page.title, "back to", page.page.back_text, "rows:", table.concat(labels, ", "))
        page.page:goBack()
    end,
    function()
        toolsPage().page:goBack()
    end,
    -- A tool with no line (a plug-in's own, made in memory only): its name alone.
    function()
        local tab
        for _, t in ipairs(FM().menu.tab_item_table) do
            if t.id == "tools" then tab = t end
        end
        table.insert(tab, 1, { text = "A plug-in's own tool", callback = function() end })
        home():openRow("tools")
    end,
    function()
        shoot("48-tools-a-tool-with-no-line")
        toolsPage().page:goBack()
        for _, t in ipairs(FM().menu.tab_item_table) do
            if t.id == "tools" then table.remove(t, 1) end
        end
    end,
    -- The stock nested Tools layer: Home's dots as they are when the page cannot be built.
    function()
        require("ui/settingspage").fail_place_for_test = true
        tapIn(homeScreen().top_bar.cells.dots)
    end,
    function() tapIn(menuRow("Tools")) end,
    function()
        shoot("44-stock-nested-tools")
        home().layered_menu:closeAll()
        require("ui/settingspage").fail_place_for_test = nil
    end,
    function()
        sideBySide("45-stock-nested-tools-and-the-page", grabs["44-stock-nested-tools"], grabs["40-tools-page"])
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
