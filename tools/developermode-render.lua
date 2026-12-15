-- Windowless renders of developer mode's mark and its menu, on the library home and the
-- reading bars.
-- Run by `tools/library-render.sh developer-mode <library template>` as a user patch;
-- do not load it on a device.
--
-- Draws each screen with developer mode off, then on, then with the mark tapped: lit at
-- the tap, then its menu open (on the home, also with Menu drawing open on its six
-- rows), then closed. Saves PNGs in 16 greys like the Clara BW's screen, and checks
-- that only the mark's own pixels change, that the tap lights only the mark's cell, and
-- that closing the menu restores the frame.
local Blitbuffer = require("ffi/blitbuffer")
local DeveloperMode = require("ui/developermode")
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

-- Render stand-ins, as in tools/library-render.lua: the new interface on, a fixed
-- battery and clock. Developer mode starts off, with no SSH server, so turning it on
-- here changes only the mark.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
G_reader_settings:delSetting("developer_mode")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
DeveloperMode.hasSSHServer = function() return false end
DeveloperMode.REQUEST_DIR = out .. "/requests"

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

local grabs = {}
local function shoot(name)
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    bb:writePNG(out .. "/" .. name .. ".png")
    grabs[name] = bb
end

-- Where two frames differ, as a box, or "none".
local function changed(a, b)
    local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = 0, H - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = 0, W - 1 do
            if ra[x] ~= rb[x] then
                x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
            end
        end
    end
    if x1 < 0 then return "none" end
    return string.format("x %d..%d, y %d..%d (%d x %d px)", x0, x1, y0, y1, x1 - x0 + 1, y1 - y0 + 1)
end

-- Grab the screen at the moment the developer menu is asked for: the tapped mark is lit
-- by then, and the menu not yet drawn.
local DeveloperMenu = require("ui/developermenu")
local show_menu = DeveloperMenu.show
local lit_name
DeveloperMenu.show = function(...)
    if lit_name then shoot(lit_name) end
    lit_name = nil
    return show_menu(...)
end
local function tapMark(cell, name)
    lit_name = name
    tapIn(cell)
end

local function switch(on)
    DeveloperMode.setEnabled(on)
    UIManager:setDirty("all", "ui")
end

-- ONE-BIT TRIAL: scenes of the 1-bit developer menu (ui/onebit/onebitmenu), on the home.
-- Delete this block and its steps below with the trial.
local OneBitMenu = require("ui/onebit/onebitmenu")
local before_dir = out .. "/../developer-menu-before-this-change/"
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
-- A piece of a grab, scaled up `scale` times pixel for pixel.
local function saveCrop(name, rect, scale)
    local bb = grabs[name]
    local c = Blitbuffer.new(rect.w * scale, rect.h * scale, Blitbuffer.TYPE_BB8)
    for y = 0, rect.h * scale - 1 do
        for x = 0, rect.w * scale - 1 do
            c:setPixel(x, y, bb:getPixel(rect.x + math.floor(x / scale), rect.y + math.floor(y / scale)))
        end
    end
    c:writePNG(out .. "/" .. name .. "-" .. scale .. "x.png")
    c:free()
end
-- Pixels in `rect` of the screen as drawn (before a grab's 16 greys) that are not pure
-- black or pure white.
local function greysOnScreen(rect)
    local n = 0
    for y = rect.y, rect.y + rect.h - 1 do
        for x = rect.x, rect.x + rect.w - 1 do
            local v = Screen.bb:getPixel(x, y):getColor8().a
            if v ~= 0 and v ~= 0xFF then n = n + 1 end
        end
    end
    return n
end
local function onGrid(rect)
    local g = OneBitMenu.GRID
    return rect.x % g == 0 and rect.y % g == 0 and (rect.x + rect.w) % g == 0 and (rect.y + rect.h) % g == 0
end
-- The refreshes asked for, from the last `recordRefreshes()`.
local refreshes = {}
local set_dirty = UIManager.setDirty
UIManager.setDirty = function(this, widget, mode, region)
    if region then
        table.insert(refreshes, string.format("%s %d,%d %dx%d", tostring(mode), region.x, region.y, region.w, region.h))
    end
    return set_dirty(this, widget, mode, region)
end
local function recordRefreshes() refreshes = {} end
local function sayRefreshes(what)
    say(what, #refreshes > 0 and table.concat(refreshes, "; ") or "none")
end
-- Leave the trial's row out of the menu, to compare it with master's.
local items = DeveloperMenu.items
local without_trial_row = false
DeveloperMenu.items = function(...)
    local list = items(...)
    if without_trial_row then
        for i = #list, 1, -1 do
            if list[i].text == "1-bit menu" then table.remove(list, i) end
        end
    end
    return list
end
local function devMenu() return FM().libraryhome.developer_menu end
local function tapRowNamed(text)
    local layer = devMenu().layers[1]
    for i, item in ipairs(layer.item_table) do
        if item.text == text then
            local rect = layer:rowRect(i)
            return tap(rect.x + math.floor(rect.w / 3), rect.y + math.floor(rect.h / 2))
        end
    end
end
-- The menu's rectangle with 16 px round it, for crops.
local function cropRect(region)
    local m = 16
    local x, y = math.max(0, region.x - m), math.max(0, region.y - m)
    return Geom:new{ x = x, y = y, w = math.min(W, region.x + region.w + m) - x, h = math.min(H, region.y + region.h + m) - y }
end
local one_bit_region

local steps = {
    function() shoot("01-home-developer-mode-off") end,
    function() switch(true) end,
    function()
        shoot("02-home-developer-mode-on")
        say("home: what the mark changed (want one small box left of the search icon):",
            changed(grabs["01-home-developer-mode-off"], grabs["02-home-developer-mode-on"]))
        tapMark(homeScreen().top_bar.cells.dev, "03-home-mark-lit-at-the-tap")
    end,
    function()
        say("home: what the tap lit before the menu was drawn (want the mark's cell only):",
            changed(grabs["02-home-developer-mode-on"], grabs["03-home-mark-lit-at-the-tap"]))
        shoot("04-home-developer-menu")
        -- Open Menu drawing, the experiment's row, one layer deeper.
        local first = FM().libraryhome.developer_menu.layers[1]
        for i, item in ipairs(first.item_table) do
            if item.text == "Menu drawing" then tapIn(first:rowRect(i)) end
        end
    end,
    function()
        local menu = FM().libraryhome.developer_menu
        local rows = {}
        for _, item in ipairs(menu.layers[2] and menu.layers[2].item_table or {}) do
            table.insert(rows, item.text .. (item.checked_func() and " (chosen)" or ""))
        end
        say("home: Menu drawing's rows (want six, As now chosen; GL16 says it sends ui here):", table.concat(rows, ", "))
        shoot("04b-home-menu-drawing")
        menu:closeAll()
    end,
    function()
        shoot("05-home-menu-closed")
        say("home: closing the menu restores the frame (want none):",
            changed(grabs["02-home-developer-mode-on"], grabs["05-home-menu-closed"]))
        switch(false)
    end,
    function()
        shoot("06-home-off-again")
        say("home: turning it off again restores the frame (want none):",
            changed(grabs["01-home-developer-mode-off"], grabs["06-home-off-again"]))
        -- ONE-BIT TRIAL: the trial's scenes, from here to the book opening.
        G_reader_settings:delSetting(OneBitMenu.SETTING)
        switch(true)
    end,
    function()
        -- The menu with the switch off and the trial's row left out: master's menu.
        without_trial_row = true
        tapMark(homeScreen().top_bar.cells.dev, nil)
    end,
    function()
        shoot("13-home-menu-switch-off-no-trial-row")
        local before = loadRender(before_dir .. "04-home-developer-menu.png")
        if before then
            local differ = 0
            local a, b = grabs["13-home-menu-switch-off-no-trial-row"], before
            for y = 0, H - 1 do
                for x = 0, W - 1 do
                    if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then differ = differ + 1 end
                end
            end
            before:free()
            say("1-bit trial: the menu with the switch off (its row left out) against master's frame, pixels that differ (want 0):",
                differ)
        else
            say("1-bit trial: no master frame in renders/developer-menu-before-this-change/ to compare with")
        end
        devMenu():closeAll()
        without_trial_row = false
    end,
    function()
        tapMark(homeScreen().top_bar.cells.dev, nil)
    end,
    function()
        shoot("14-home-developer-menu-as-now")
        saveCrop("14-home-developer-menu-as-now", cropRect(devMenu().layers[1]:outerRegion()), 2)
        recordRefreshes()
        tapRowNamed("1-bit menu") -- on, at once
    end,
    function()
        sayRefreshes("1-bit trial: refreshes when the switch was tapped (want one ui over the old and new menu):")
        shoot("15-home-developer-menu-one-bit")
        local layer = devMenu().layers[1]
        one_bit_region = layer:outerRegion()
        say("1-bit trial: the switch saved (want true):", G_reader_settings:isTrue(OneBitMenu.SETTING))
        say("1-bit trial: the menu's rectangle (box and shadow):", one_bit_region)
        say("1-bit trial: the rectangle's edges on the 16 px grid (want true):", onGrid(one_bit_region))
        say("1-bit trial: grey pixels in the 1-bit menu's rectangle (want 0):", greysOnScreen(one_bit_region))
        saveCrop("15-home-developer-menu-one-bit", cropRect(one_bit_region), 2)
        -- The right half at 3x, with the page round it: values, boxes, checks, the chevron,
        -- the shadow.
        local around = cropRect(one_bit_region)
        local half = math.floor(one_bit_region.w / 2)
        saveCrop("15-home-developer-menu-one-bit",
            Geom:new{ x = one_bit_region.x + half, y = around.y, w = around.x + around.w - one_bit_region.x - half, h = around.h }, 3)
        devMenu():closeAll()
    end,
    function()
        shoot("16-home-one-bit-menu-closed")
        say("1-bit trial: closing restores the frame (want none):",
            changed(grabs["02-home-developer-mode-on"], grabs["16-home-one-bit-menu-closed"]))
        recordRefreshes()
        tapMark(homeScreen().top_bar.cells.dev, nil)
    end,
    function()
        sayRefreshes("1-bit trial: refreshes when the 1-bit menu opened (want fast over its rectangle):")
        recordRefreshes()
        tapRowNamed("Keep awake")
    end,
    function()
        sayRefreshes("1-bit trial: refreshes on a row change (want fast, inside the rectangle):")
        shoot("17-home-one-bit-keep-awake-off")
        say("1-bit trial: grey pixels after the row change (want 0):", greysOnScreen(one_bit_region))
        tapRowNamed("Keep awake")
    end,
    function()
        recordRefreshes()
        tapRowNamed("Menu drawing") -- a deeper layer, with choose-one rows
    end,
    function()
        sayRefreshes("1-bit trial: refreshes when a deeper layer opened (want fast, over it and its row):")
        shoot("17b-home-one-bit-menu-drawing")
        local menu = devMenu()
        local first, sub = menu.layers[1], menu.layers[2]
        if sub then
            say("1-bit trial: the deeper layer's rectangle on the 16 px grid (want true):", onGrid(sub:outerRegion()))
            say("1-bit trial: grey pixels in the deeper layer's rectangle, and the first's (want 0 0):",
                greysOnScreen(sub:outerRegion()), greysOnScreen(first:outerRegion()))
            saveCrop("17b-home-one-bit-menu-drawing", cropRect(sub:outerRegion():combine(first:outerRegion())), 2)
        else
            say("1-bit trial: Menu drawing opened no deeper layer")
        end
        recordRefreshes()
        tap(first.x + first.w - 8, first.y + 8) -- the first layer's title: closes the deeper one
    end,
    function()
        sayRefreshes("1-bit trial: refreshes when the deeper layer closed (want ui, where it was and for its row):")
        recordRefreshes()
        devMenu():closeAll()
    end,
    function()
        sayRefreshes("1-bit trial: refreshes on closing (want ui over the rectangle):")
        -- The same menu with Thin Bold for the row labels, to compare the two medium weights.
        OneBitMenu.LABEL_FONT = "thin/bold"
        tapMark(homeScreen().top_bar.cells.dev, nil)
    end,
    function()
        shoot("18-home-developer-menu-one-bit-thin-bold")
        local region = devMenu().layers[1]:outerRegion()
        say("1-bit trial: grey pixels with Thin Bold labels (want 0):", greysOnScreen(region))
        saveCrop("18-home-developer-menu-one-bit-thin-bold", cropRect(region), 2)
        devMenu():closeAll()
    end,
    function()
        OneBitMenu.LABEL_FONT = "classic/standard"
        G_reader_settings:delSetting(OneBitMenu.SETTING)
        switch(false)
    end,
    function()
        shoot("19-home-off-after-the-trial")
        say("1-bit trial: developer mode off again restores the frame (want none):",
            changed(grabs["01-home-developer-mode-off"], grabs["19-home-off-after-the-trial"]))
        tapIn(homeScreen():nowRegion()) -- open the book being read
    end,
    function() end,
    function()
        say("a book opened (want true):", RD() ~= nil)
        RD().readingbars:show()
    end,
    function() shoot("07-reading-bars-developer-mode-off") end,
    function() switch(true) end,
    function()
        shoot("08-reading-bars-developer-mode-on")
        say("reading bars: what the mark changed (want one small box in the bar's second row, left):",
            changed(grabs["07-reading-bars-developer-mode-off"], grabs["08-reading-bars-developer-mode-on"]))
        tapMark(RD().readingbars.bars.cells.dev, "09-reading-bars-mark-lit-at-the-tap")
    end,
    function()
        say("reading bars: what the tap lit before the menu was drawn (want the mark's cell only):",
            changed(grabs["08-reading-bars-developer-mode-on"], grabs["09-reading-bars-mark-lit-at-the-tap"]))
        shoot("10-reading-bars-developer-menu")
        RD().readingbars.developer_menu:closeAll()
    end,
    function()
        shoot("11-reading-bars-menu-closed")
        say("reading bars: closing the menu restores the frame (want none):",
            changed(grabs["08-reading-bars-developer-mode-on"], grabs["11-reading-bars-menu-closed"]))
        switch(false)
    end,
    function()
        shoot("12-reading-bars-off-again")
        say("reading bars: turning it off again restores the frame (want none):",
            changed(grabs["07-reading-bars-developer-mode-off"], grabs["12-reading-bars-off-again"]))
        say("nothing was kept awake (want 0):", UIManager._prevent_standby_count)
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
