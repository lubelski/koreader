-- Windowless renders of the reading bars plugin, for review and pull requests.
-- Run by tools/readingbars-render.sh as a user patch; do not load it on a device.
--
-- Drives the reader with synthetic taps (through the real touch zones), saves a
-- PNG per scene in 16 greys like the Clara BW's screen, writes checks.txt, quits.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local time = require("ui/time")
local Screen = Device.screen

local out = assert(os.getenv("READINGBARS_RENDER_DIR"), "READINGBARS_RENDER_DIR not set")
local log = io.open(out .. "/checks.txt", "w")
local function say(...)
    log:write(table.concat({ ... }, " "), "\n")
    log:flush()
end

-- Render stand-ins: a fixed battery level (the emulator has none) and clock, and no
-- keyboard shortcut column in lists (the Clara BW has no keys).
Device:getPowerDevice().getCapacity = function() return 77 end
-- The light as on a Clara BW: brightness 47 of 100, warmth 3 of 10 stops (shown 30%).
do
    local powerd = Device:getPowerDevice()
    powerd.fl_warmth_min, powerd.fl_warmth_max, powerd.warmth_scale = 0, 10, 10
    powerd.fl_intensity, powerd.fl_warmth, powerd.is_fl_on = 47, 30, true
end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end -- a still clock, so frames compare
require("ui/widget/menu").is_enable_shortcut = false

local function UI() return require("apps/reader/readerui").instance end
local function plugin() return UI().readingbars end
local W, H = Screen:getWidth(), Screen:getHeight()
local px = require("ui/designtokens").px

local function tap(x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end

-- Places to tap, from the design (drawn at 536 x 724).
local function controlAt(index) -- 1 Aa, 2 sun, 3 dots
    return W - (4 - index) * px(56) + math.floor(px(56) / 2), math.floor((px(59) + px(112)) / 2)
end
local function contentsAt() return math.floor(px(56) / 2), H - px(724) + px(656) end
local TOP_ZONE = { math.floor(W / 2), math.floor(H / 16) }
-- Above the status bar, whose own tap zone (bottom 1/13) changes what it shows.
local BOTTOM_ZONE = { math.floor(W / 2), H - math.floor(H / 10) }
local PAGE = { math.floor(W / 2), math.floor(H / 2) }

local function grab()
    -- 8-bit grey, then rounded to the 16 levels an e-ink screen shows.
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    -- The copy holds what was drawn. In night mode the panel shows its negative.
    local night = Screen.night_mode
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do
            local level = math.floor(row[x] / 17 + 0.5) * 17
            row[x] = night and 255 - level or level
        end
    end
    return bb
end
local function save(name, bb)
    bb:writePNG(out .. "/" .. name .. ".png")
end

-- Number of pixels that differ between two grabs, outside the given rows.
-- (`box`, if given, is a rectangle left out as well.)
local function diff(a, b, skip, box)
    local n = 0
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = 0, H - 1 do
        local skipped = false
        for _, r in ipairs(skip or {}) do
            if y >= r.y and y < r.y + r.h then skipped = true break end
        end
        if not skipped then
            local ra, rb = da + y * a.stride, db + y * b.stride
            for x = 0, W - 1 do
                if ra[x] ~= rb[x] and not (box and box:contains({ x = x, y = y, w = 0, h = 0 })) then n = n + 1 end
            end
        end
    end
    return n
end

local function reset()
    pcall(function() plugin():closeLayeredMenu() end)
    for _ = 1, 12 do
        local stack = UIManager._window_stack
        local top = stack[#stack].widget
        if #stack <= 1 or top == UI() then break end
        UIManager:close(top)
    end
    pcall(function() plugin():dismiss(true) end)
    pcall(function() UI().menu:onCloseReaderMenu() end)
    pcall(function() UI().config:onCloseConfigMenu() end)
    UIManager:setDirty("all", "full")
end

local function setEnabled(on) G_reader_settings:saveSetting("reading_bars_on_tap", on) end

local grabs = {}
local light_row, plus_row
local checks
local scenes = {
    { "01-page-before-tap", function() setEnabled(true) end },
    { "02-l1-after-tap", function() tap(TOP_ZONE[1], TOP_ZONE[2]) end },
    { "03-l1-aa-opens-the-text-menu", function() tap(TOP_ZONE[1], TOP_ZONE[2]); tap(controlAt(1)) end },
    { "04-l1-sun-opens-the-light-popover", function() tap(TOP_ZONE[1], TOP_ZONE[2]); tap(controlAt(2)) end },
    { "04b-light-a-tap-on-the-rail-lands-on-seventy", function()
        tap(TOP_ZONE[1], TOP_ZONE[2]); tap(controlAt(2))
        UIManager:scheduleIn(0.7, function()
            local layer = plugin().light_popover.layers[1]
            local rect, row = layer:rowRect(2), layer.rows[2]
            grabs.light_before = grab()
            light_row = layer:rowRegion(2)
            tap(rect.x + row.rail_x + math.floor(row.rail_w * 0.72), rect.y + px(57))
        end)
    end },
    { "04d-light-plus-on-brightness-goes-from-47-to-50", function()
        local powerd = Device:getPowerDevice()
        powerd.fl_intensity = 47 -- the earlier scene left it at 70
        tap(TOP_ZONE[1], TOP_ZONE[2]); tap(controlAt(2))
        UIManager:scheduleIn(0.7, function()
            local layer = plugin().light_popover.layers[1]
            local rect, row = layer:rowRect(2), layer.rows[2]
            local box = row:stepperRect()
            grabs.plus_before = grab()
            plus_row = layer:rowRegion(2)
            tap(rect.x + box.x + math.floor(box.w * 3 / 4), rect.y + box.y + math.floor(box.h / 2))
            say("plus on brightness from 47 (want 50):", powerd.fl_intensity)
        end)
    end },
    -- The one scene drawn in night mode: the emulator shows the negative, as the panel does.
    { "04c-light-night-mode", function()
        tap(TOP_ZONE[1], TOP_ZONE[2]); tap(controlAt(2))
        UIManager:scheduleIn(0.7, function()
            local layer = plugin().light_popover.layers[1]
            local rect = layer:rowRect(#layer.item_table)
            tap(rect.x + px(40), rect.y + px(20))
        end)
    end, after = function() UI():handleEvent(Event:new("SetNightMode", false)) end },
    { "05-l1-dots-open-the-layered-menu", function() tap(TOP_ZONE[1], TOP_ZONE[2]); tap(controlAt(3)) end },
    { "06-l1-contents-opens-the-contents-page", function() tap(TOP_ZONE[1], TOP_ZONE[2]); tap(contentsAt()) end },
    { "07-l1-tap-on-page-hides-it", function() tap(TOP_ZONE[1], TOP_ZONE[2]); tap(PAGE[1], PAGE[2]) end },
    { "08-bottom-tap-shows-l1", function() tap(BOTTOM_ZONE[1], BOTTOM_ZONE[2]) end },
    { "09-l1-after-light-dialog-closes", function()
        tap(TOP_ZONE[1], TOP_ZONE[2]); tap(controlAt(2))
        UIManager:scheduleIn(0.5, function()
            local stack = UIManager._window_stack
            UIManager:close(stack[#stack].widget)
            say("sun still marked open after its dialog closed (want false):", tostring(plugin().bars.active.light ~= nil))
        end)
    end },
    { "10-setting-off-old-menu", function() setEnabled(false); tap(TOP_ZONE[1], TOP_ZONE[2]) end },
    { "11-where-the-setting-is", function()
        setEnabled(true)
        UI().menu:onShowMenu(3)
        local menu = UI().menu.menu_container[1]
        -- The switch for the new interface comes last in the Settings tab.
        while menu.page < menu.page_num do menu:onNextPage() end
    end },
    -- Last: it closes the book. No image, since the file browser shows local paths.
    { "12-chevron-leaves-book", function()
        pcall(checks)
        setEnabled(true); tap(TOP_ZONE[1], TOP_ZONE[2]); tap(px(20), px(56))
    end, no_image = true },
}

-- A piece of a grab, scaled up `scale` times pixel for pixel, saved as a PNG.
local function saveCrop(name, bb, rect, scale)
    local out_bb = Blitbuffer.new(rect.w * scale, rect.h * scale, Blitbuffer.TYPE_BB8)
    for y = 0, rect.h * scale - 1 do
        for x = 0, rect.w * scale - 1 do
            out_bb:setPixel(x, y, bb:getPixel(rect.x + math.floor(x / scale), rect.y + math.floor(y / scale)))
        end
    end
    out_bb:writePNG(out .. "/" .. name .. ".png")
    out_bb:free()
end

-- The leftmost ink column in a band of rows, from x0 up to x1.
local function leftEdge(bb, y0, y1, x0, x1)
    local best
    for y = y0, y1 - 1 do
        for x = x0, x1 - 1 do
            if bb:getPixel(x, y):getColor8().a < 128 then
                if not best or x < best then best = x end
                break
            end
        end
    end
    return best
end

-- The contents mark against the meter's left end, before and after this change: the
-- bottom-left corner at 2x. "Before" is a render of the bars made before the change,
-- kept beside this folder by hand (renders/bars-before-this-change), if present.
local function alignmentCrops(after)
    local rect = Geom:new{ x = 0, y = H - px(104), w = px(200), h = px(104) }
    saveCrop("13-contents-mark-after-2x", after, rect, 2)
    local mark_band = { H - px(724) + px(645), H - px(724) + px(668) }
    local meter_band = { H - px(724) + px(694), H - px(724) + px(700) }
    local function edges(bb, label)
        say(label, "left edges in px: contents mark", leftEdge(bb, mark_band[1], mark_band[2], 0, px(56)),
            "meter", leftEdge(bb, meter_band[1], meter_band[2], 0, px(100)),
            "chapter", leftEdge(bb, mark_band[1], mark_band[2], px(56), px(200)),
            "chevron", leftEdge(bb, px(40), px(70), 0, px(40)),
            "title", leftEdge(bb, px(8), px(34), px(112), px(300)))
    end
    edges(after, "after:")
    local before_path = out .. "/../bars-before-this-change/02-l1-after-tap.png"
    if io.open(before_path, "r") then
        local RenderImage = require("ui/renderimage")
        local img = RenderImage:renderImageFile(before_path, false)
        if img then
            local before = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
            before:blitFrom(img)
            img:free()
            saveCrop("13-contents-mark-before-2x", before, rect, 2)
            edges(before, "before:")
            before:free()
        end
    end
end

function checks()
    pcall(alignmentCrops, grabs["02-l1-after-tap"])
    if grabs.light_before and light_row then
        say("a tap on the brightness rail changes only that row (pixels changed outside it, want 0):",
            diff(grabs.light_before, grabs["04b-light-a-tap-on-the-rail-lands-on-seventy"], nil, light_row))
    end
    if grabs.plus_before and plus_row then
        say("plus on brightness changes only that row (pixels changed outside it, want 0):",
            diff(grabs.plus_before, grabs["04d-light-plus-on-brightness-goes-from-47-to-50"], nil, plus_row))
        say("plus on brightness changes that row (pixels changed inside it, want more than 0):",
            diff(grabs.plus_before, grabs["04d-light-plus-on-brightness-goes-from-47-to-50"], nil, nil) -
            diff(grabs.plus_before, grabs["04d-light-plus-on-brightness-goes-from-47-to-50"], nil, plus_row))
    end
    local bars = require("ui/widget/readingbarswidget")
    local probe = bars:new{ ui = UI(), icons_dir = "resources/icons/readingbars", actions = {} }
    local skip = { probe.top_region, probe.bottom_region }
    say("page dimmed under L1 (pixels changed outside the bars, want more than 0):", diff(grabs["01-page-before-tap"], grabs["02-l1-after-tap"], skip))
    say("page restored after L1 hides (pixels changed, want 0):", diff(grabs["01-page-before-tap"], grabs["07-l1-tap-on-page-hides-it"]))
    say("refresh mode:", bars.REFRESH_MODE)
    probe:onCloseWidget()
end

local function run(i)
    local scene = scenes[i]
    if not scene then
        local fm = require("apps/filemanager/filemanager").instance
        say("chevron left the book for the file browser (want true):", tostring(fm ~= nil and UI() == nil))
        for _, bb in pairs(grabs) do bb:free() end
        setEnabled(false)
        log:close()
        UIManager:quit()
        return
    end
    local ok, err = pcall(scene[2])
    UIManager:scheduleIn(1.5, function()
        if not scene.no_image then
            local bb = grab()
            save(scene[1], bb)
            grabs[scene[1]] = bb
        end
        local shown = UI() ~= nil and plugin().bars ~= nil
        say(scene[1], ok and "ok" or ("FAILED " .. tostring(err)), "bars shown:", tostring(shown))
        if scene.after then pcall(scene.after) end
        if UI() then pcall(reset) end
        UIManager:scheduleIn(1, function() run(i + 1) end)
    end)
end

local tries = 0
local function waitForReader()
    tries = tries + 1
    if UI() and UI().document and UI().readingbars then
        -- Day mode, whatever an earlier run left in the settings.
        UI():handleEvent(Event:new("SetNightMode", false))
        -- A page in the middle of the book, the same every run.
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
