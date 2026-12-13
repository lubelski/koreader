-- Windowless renders of the layered menu, opened from the reading bars' dots.
-- Run by `tools/readingbars-render.sh layers` as a user patch; do not load it on a device.
--
-- Drives the reader with synthetic taps, saves PNGs in 16 greys like the Clara BW's
-- screen, writes pixel checks and counts to checks.txt, and quits.
local Blitbuffer = require("ffi/blitbuffer")
local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local InfoMessage = require("ui/widget/infomessage")
local LayeredMenu = require("ui/widget/layeredmenu")
local MenuLayerRow = require("ui/widget/menulayerrow")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local time = require("ui/time")
local Screen = Device.screen
local px = DesignTokens.px

local out = assert(os.getenv("READINGBARS_RENDER_DIR"), "READINGBARS_RENDER_DIR not set")
local log = io.open(out .. "/checks.txt", "w")
local function say(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    log:write(table.concat(parts, " "), "\n")
    log:flush()
end

-- Render stand-ins: a fixed battery level (the emulator has none), and no
-- keyboard shortcut column in lists (the Clara BW has no keys).
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end -- a still clock, so frames compare
require("ui/widget/menu").is_enable_shortcut = false

local function UI() return require("apps/reader/readerui").instance end
local function plugin() return UI().readingbars end
local function menu() return plugin().layered_menu end
local W, H = Screen:getWidth(), Screen:getHeight()

local function tap(x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end
local function tapIn(rect) tap(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end

local function grab()
    -- 8-bit grey, then rounded to the 16 levels an e-ink screen shows.
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    return bb
end

-- Pixels that differ between two grabs, outside the given rects (and where they are).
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

local grabs = {}
local function shoot(name, save)
    local bb = grab()
    if grabs[name] then grabs[name]:free() end
    grabs[name] = bb
    if save ~= false then bb:writePNG(out .. "/" .. name .. ".png") end
end

-- The row of `layer` whose label is `text`.
local function rowOf(layer, text)
    for i, item in ipairs(layer.item_table) do
        if MenuLayerRow.textOf(item):find(text, 1, true) == 1 then return i end
    end
    error("no row " .. text)
end
local function tapRow(layer, text)
    local i = rowOf(layer, text)
    local rect = layer:rowRect(i)
    tap(rect.x + px(30), rect.y + math.floor(rect.h / 2))
end
local function top() return menu().layers[#menu().layers] end
local function layerAt(n) return menu().layers[n] end

-- How many items in the reader's menu tree have a hold_callback, and how many of
-- those have no other way to run (no callback, no sub-menu). With `expand`, sub-menus
-- built by a function are built and counted too (these can repeat a pattern many times,
-- such as one action list per gesture).
local function countHoldCallbacks(expand)
    local total, only, seen = 0, 0, {}
    local function walk(items, depth)
        if seen[items] or depth > 12 then return end
        seen[items] = true
        for _, item in ipairs(items) do
            if type(item) == "table" and not seen[item] then
                seen[item] = true
                if item.hold_callback or item.hold_callback_func then
                    total = total + 1
                    if not (item.callback or item.callback_func or item.sub_item_table or item.sub_item_table_func
                            or item.checked_func or item.tap_input or item.tap_input_func) then
                        only = only + 1
                    end
                end
                local sub = item.sub_item_table
                if not sub and expand and item.sub_item_table_func then
                    local ok, result = pcall(item.sub_item_table_func)
                    sub = ok and result or nil
                end
                if type(sub) == "table" then walk(sub, depth + 1) end
            end
        end
    end
    local m = UI().menu
    if not m.tab_item_table then m:setUpdateItemTable() end
    for _, tab in ipairs(m.tab_item_table) do walk(tab, 1) end
    return total, only
end

-- A hand-made menu with every kind of row. Placeholder data only.
local night, spacing = true, 1.2
local function placeholderHelp(what)
    return "Placeholder for this row's explanation: two or three sentences on what " .. what .. " does."
end
local function rowKindsMenu()
    local kinds = {
        { text = "Profile", value = "Bedtime", sub_item_table = {
            { text = "Bedtime", radio = true, checked_func = function() return true end, callback = function() end },
            { text = "Daytime", radio = true, checked_func = function() return false end, callback = function() end },
        } },
        { text = "Night mode", checked_func = function() return night end, callback = function() night = not night end,
          help_text = placeholderHelp("night mode") },
        { text = "Book cover", radio = true, checked_func = function() return true end, callback = function() end },
        { text = "Line spacing", row_kind = "number", value_func = function() return string.format("%.1f", spacing) end,
          decrease_callback = function() spacing = spacing - 0.1 end, increase_callback = function() spacing = spacing + 0.1 end,
          help_text = placeholderHelp("line spacing") },
        { text = "Sleep message", row_kind = "dialog", value = "None", keep_menu_open = true,
          callback = function() UIManager:show(InfoMessage:new{ text = "A placeholder dialog." }) end },
        { text = "Sync now", keep_menu_open = true, callback = function() end },
        { text = "Version", value = "2026.11" },
    }
    local disabled = {}
    for _, item in ipairs(kinds) do
        local copy = {}
        for k, v in pairs(item) do copy[k] = v end
        copy.enabled = false
        copy.help_text = nil
        table.insert(disabled, copy)
    end
    local long = {}
    for i = 1, 30 do table.insert(long, { text = "Placeholder item " .. i, keep_menu_open = true, callback = function() end }) end
    table.insert(kinds, { text = "Disabled rows", sub_item_table = disabled })
    table.insert(kinds, { text = "A long list", sub_item_table = long })
    return kinds
end

local function openRowKinds()
    local bars = plugin().bars
    local m = LayeredMenu:new{
        title = "Row kinds", item_table = rowKindsMenu(), design_w = 308,
        anchor = bars.cells.menu, bounds = bars:layerBounds(),
        close_callback = function() plugin().layered_menu = nil end,
    }
    plugin().layered_menu = m
    UIManager:show(m)
end

local DOTS
local steps = {
    function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        shoot("00-page", false)
        tap(math.floor(W / 2), math.floor(H / 16))
    end,
    function()
        shoot("00-l1", false)
        DOTS = plugin().bars.cells.menu
        tapIn(DOTS)
    end,
    function() shoot("01-drawer-from-dots"); tapRow(top(), "Settings") end,
    function() shoot("02-second-layer"); tapRow(top(), "Screen") end,
    function()
        shoot("03-third-layer")
        local parent, layer = layerAt(2), layerAt(3)
        say("opening a sub-layer: parent pixels changed outside the new layer and the opened row (want 0):",
            diff(grabs["02-second-layer"], grabs["03-third-layer"], { layer:outerRegion(), parent:rowRegion(layer.opener) }))
        -- A tap on the parent's title bar (visible above the third layer) closes the third.
        tap(parent.x + px(20), parent.y + px(10))
    end,
    function()
        shoot("04-third-layer-closed", false)
        say("closing the third layer: pixels changed from before it opened (want 0):",
            diff(grabs["02-second-layer"], grabs["04-third-layer-closed"]))
        tap(px(30), math.floor(H / 2)) -- outside every layer, on the dimmed page
    end,
    function()
        shoot("05-all-closed", false)
        -- A tap on the dimmed page goes back to the book in one tap, past open layers.
        say("a tap on the dimmed page with layers open: pixels changed from the page before L1 (want 0):",
            diff(grabs["00-page"], grabs["05-all-closed"]))
        say("layered menu still open after the tap outside (want false):", plugin().layered_menu ~= nil)
        say("bars still up after the tap outside (want false):", plugin().bars ~= nil)
        tap(math.floor(W / 2), math.floor(H / 16))
    end,
    function() tapIn(DOTS) end,
    function() tapRow(top(), "Settings") end,
    function() tapRow(top(), "Screen") end,
    function() tapRow(top(), "Screen DPI") end,
    function() shoot("06-choose-one-rows"); menu():closeAll() end,
    function() openRowKinds() end,
    function() shoot("07-every-kind-of-row"); tapRow(top(), "Disabled rows") end,
    function() shoot("08-disabled-rows-and-an-open-row"); menu():closeLayersAbove(layerAt(1)) end,
    function()
        shoot("09-before-plus", false)
        local layer = top()
        local i = rowOf(layer, "Line spacing")
        local rect = layer:rowRect(i)
        local row = layer.rows[i]
        tap(rect.x + row.plus_x + px(17), rect.y + math.floor(rect.h / 2))
    end,
    function()
        shoot("10-after-plus", false)
        local layer = top()
        say("a number row's plus: pixels changed outside that row (want 0):",
            diff(grabs["09-before-plus"], grabs["10-after-plus"], { layer:rowRect(rowOf(layer, "Line spacing")) }))
        local i = rowOf(layer, "Night mode")
        local rect, box = layer:rowRect(i), layer.rows[i]:infoIconBox()
        tap(rect.x + box.x + math.floor(box.w / 2), rect.y + box.y + math.floor(box.h / 2))
    end,
    function() shoot("11-tooltip"); tap(px(30), math.floor(H / 2)) end,
    function()
        say("tooltip closed by a tap, menu still open (want true):", menu() ~= nil and menu().tooltip == nil)
        tapRow(top(), "Sleep message")
    end,
    function() shoot("12-dialog-row-open") end,
    function()
        local stack = UIManager._window_stack
        UIManager:close(stack[#stack].widget)
    end,
    function() tapRow(top(), "A long list") end,
    function() local layer = top(); tapIn(layer:slotRect(layer.slots)) end,
    function()
        shoot("13-long-menu-page-two")
        local total, only = countHoldCallbacks(false)
        say("reader menu items with a hold_callback, fixed sub-menus only:", total, "reachable only by long-press:", only)
        total, only = countHoldCallbacks(true)
        say("...counting sub-menus built by functions too:", total, "reachable only by long-press:", only)
        menu():closeAll()
    end,
}

local function run(i)
    local step = steps[i]
    if not step then
        for _, bb in pairs(grabs) do bb:free() end
        G_reader_settings:delSetting("reading_bars_on_tap")
        log:close()
        UIManager:quit()
        return
    end
    local ok, err = pcall(step)
    if not ok then say("step", i, "FAILED", err) end
    UIManager:scheduleIn(1.2, function() run(i + 1) end)
end

local tries = 0
local function waitForReader()
    tries = tries + 1
    if UI() and UI().document and UI().readingbars then
        UI():handleEvent(Event:new("GotoPage", tonumber(os.getenv("READINGBARS_RENDER_PAGE")) or 73))
        UIManager:scheduleIn(3, function() run(1) end)
    elseif tries > 120 then
        say("reader never opened, or the plugin is not loaded")
        log:close()
        UIManager:quit()
    else
        UIManager:scheduleIn(0.5, waitForReader)
    end
end
UIManager:scheduleIn(1, waitForReader)
