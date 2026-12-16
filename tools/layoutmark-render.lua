-- Windowless renders of the layout mark (ui/layoutmark): the mark the reading bars show
-- while a book is being laid out again after a change to its text settings, and the box
-- a tap on it opens.
-- Run by `tools/library-render.sh layout-mark <library template>` as a user patch; do
-- not load it on a device.
--
-- Opens the library's "reading now" book and draws: the page with the bars down while a
-- step is on (no mark), and stock's corner icon for the same step with the new interface
-- off; the bars with the mark in each of the four steps, with developer mode off and on;
-- the mark lit at the tap; the box open in two steps. The steps are set by hand for these
-- frames, so each one holds still. Then it changes the font size for real with the bars
-- up, and follows the layout as stock drives it: it says how long it waits while the bars
-- are up, and what it does once they are down, up to the reload.
-- Saves PNGs in 16 greys like the Clara BW's screen, and checks in checks.txt.
local Blitbuffer = require("ffi/blitbuffer")
local DeveloperMode = require("ui/developermode")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local LayoutMark = require("ui/layoutmark")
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
-- battery and clock, developer mode off with no SSH server.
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
local function bars() return RD() and RD().readingbars.bars end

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

-- Where two frames differ, as a box (or nil), and in words.
local function diffBox(a, b)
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
    if x1 < 0 then return nil end
    return Geom:new{ x = x0, y = y0, w = x1 - x0 + 1, h = y1 - y0 + 1 }
end
local function changed(a, b)
    local r = diffBox(grabs[a], grabs[b])
    if not r then return "none" end
    return string.format("x %d..%d, y %d..%d (%d x %d px)", r.x, r.x + r.w - 1, r.y, r.y + r.h - 1, r.w, r.h)
end
local function inside(a, b, rect)
    local r = diffBox(grabs[a], grabs[b])
    if not r then return "none changed" end
    local ok = r.x >= rect.x and r.y >= rect.y and r.x + r.w <= rect.x + rect.w and r.y + r.h <= rect.y + rect.h
    return ok and "yes" or "NO"
end

-- Frames side by side (`names`, left to right) with 24 px of white between, scaled by `scale`
-- pixel for pixel; or one piece of each frame, `rect`, stacked top to bottom.
local function sideBySide(file, names)
    local gap = 24
    local bb = Blitbuffer.new(#names * W + (#names - 1) * gap, H, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    for i, name in ipairs(names) do bb:blitFrom(grabs[name], (i - 1) * (W + gap), 0, 0, 0, W, H) end
    bb:writePNG(out .. "/" .. file .. ".png")
    bb:free()
end
local function stacked(file, names, rect, scale)
    local gap = 8
    local h = #names * rect.h + (#names - 1) * gap
    local bb = Blitbuffer.new(rect.w * scale, h * scale, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_BLACK)
    for i, name in ipairs(names) do
        local src, top = grabs[name], (i - 1) * (rect.h + gap)
        for y = 0, rect.h * scale - 1 do
            for x = 0, rect.w * scale - 1 do
                bb:setPixel(x, top * scale + y, src:getPixel(rect.x + math.floor(x / scale), rect.y + math.floor(y / scale)))
            end
        end
    end
    bb:writePNG(out .. "/" .. file .. ".png")
    bb:free()
end

-- Set the step by hand: no automation runs, so the frame holds still. With the bars up,
-- tell them as ReaderRolling does.
local function setState(name)
    local rolling = RD().rolling
    rolling.rendering_state = name and rolling.RENDERING_STATE[name] or nil
    if bars() then
        RD().readingbars:onRenderingStateChanged()
    else
        UIManager:setDirty("all", "ui")
    end
end
local function interface(on)
    G_reader_settings:saveSetting("unified_interface", on)
    UIManager:setDirty("all", "ui")
end
local function developerMode(on)
    DeveloperMode.setEnabled(on)
    UIManager:setDirty("all", "ui")
end

-- Grab the screen when the box is asked for: the tapped mark is lit, the box not yet drawn.
local make_box = LayoutMark.box
local lit_name
LayoutMark.box = function(...)
    if lit_name then shoot(lit_name) end
    lit_name = nil
    return make_box(...)
end

local short = {
    PARTIALLY_RERENDERED = "only-this-chapter",
    FULL_RENDERING_IN_BACKGROUND = "the-rest-in-the-background",
    FULL_RENDERING_READY = "ready",
    RELOADING_DOCUMENT = "reloading",
}

local steps = {
    function()
        tapIn(homeScreen():nowRegion()) -- open the book being read
    end,
    function() end,
    function()
        say("a book opened (want true):", RD() ~= nil)
        -- Turn a few pages in, past the title page.
        RD():handleEvent(Event:new("GotoViewRel", 3))
    end,
    function() shoot("00-page-no-step") end,
    function() setState("PARTIALLY_RERENDERED") end,
    function()
        shoot("01-page-bars-down-only-this-chapter")
        say("page, bars down, a step on: what changed from no step (want none, the corner stays empty):",
            changed("00-page-no-step", "01-page-bars-down-only-this-chapter"))
        interface(false)
    end,
    function()
        shoot("02-stock-corner-icon-only-this-chapter")
        say("stock, the same step: what changed (want a small box at the top left, the corner icon):",
            changed("00-page-no-step", "02-stock-corner-icon-only-this-chapter"))
        sideBySide("pair-stock-corner-and-house-page", { "02-stock-corner-icon-only-this-chapter", "01-page-bars-down-only-this-chapter" })
        interface(true)
        setState(nil)
    end,
    function() RD().readingbars:show() end,
    function() shoot("03-bars-no-step") end,
}

-- The four steps with developer mode off, then on: each changes only the mark's cell.
local frames_off, frames_on = {}, {}
local function addStepFrames(prefix, dev_on, into, start)
    local before = start
    for i, name in ipairs(LayoutMark.STATES) do
        local frame = string.format("%02d-bars-%s-%s", prefix + i - 1, dev_on and "dev-on" or "dev-off", short[name])
        table.insert(into, frame)
        local prev = before
        table.insert(steps, function() setState(name) end)
        table.insert(steps, function()
            shoot(frame)
            local cell = bars():layoutMarkCell()
            say(frame .. ": the change from the frame before lies inside the mark's cell (want yes):",
                inside(prev, frame, cell), "|", changed(prev, frame))
        end)
        before = frame
    end
end
addStepFrames(4, false, frames_off, "03-bars-no-step")
table.insert(steps, function() setState(nil) end)
table.insert(steps, function()
    shoot("08-bars-no-step-again")
    say("the step gone: the bars as before any step (want none):", changed("03-bars-no-step", "08-bars-no-step-again"))
    developerMode(true)
end)
table.insert(steps, function() shoot("09-bars-dev-on-no-step") end)
addStepFrames(10, true, frames_on, "09-bars-dev-on-no-step")
table.insert(steps, function()
    -- DEV keeps its place: its cell's pixels are the same in every step.
    local cell = bars().cells.dev
    local differ = 0
    for _, frame in ipairs(frames_on) do
        local a, b = grabs["09-bars-dev-on-no-step"], grabs[frame]
        for y = cell.y, cell.y + cell.h - 1 do
            for x = cell.x, cell.x + cell.w - 1 do
                if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then differ = differ + 1 end
            end
        end
    end
    say("DEV keeps its place: pixels in DEV's cell that differ across the four steps (want 0):", differ)
end)
table.insert(steps, function()
    -- The top bars of all eight, stacked, twice their size: the strip for the pull request.
    local b = bars()
    local rect = Geom:new{ x = 0, y = 0, w = math.floor(W / 2), h = b.top_h + b.top_line }
    local names = {}
    for _, n in ipairs(frames_off) do table.insert(names, n) end
    for _, n in ipairs(frames_on) do table.insert(names, n) end
    stacked("strip-the-mark-in-each-step-dev-off-then-on", names, rect, 2)
    developerMode(false)
    setState("PARTIALLY_RERENDERED")
end)
table.insert(steps, function()
    shoot("14-bars-before-the-tap")
    lit_name = "15-mark-lit-at-the-tap"
    tapIn(bars():layoutMarkCell())
end)
table.insert(steps, function()
    say("the tap lit only the mark's open control before the box was drawn (want yes):",
        inside("14-bars-before-the-tap", "15-mark-lit-at-the-tap",
            require("ui/designtokens").openControlRect(bars():layoutMarkCell())))
    shoot("16-box-only-this-chapter")
    local box = RD().readingbars.layout_box
    say("box: title, footer, buttons (want Laying out the book, false, 0):", box and box.title, box and box.footer, box and #box.buttons)
    box:onClose()
end)
table.insert(steps, function()
    shoot("17-box-closed")
    say("closing the box restores the bars (want none):", changed("14-bars-before-the-tap", "17-box-closed"))
    setState("FULL_RENDERING_READY")
end)
table.insert(steps, function() tapIn(bars():layoutMarkCell()) end)
table.insert(steps, function()
    shoot("18-box-ready")
    -- The step moves on under the box: the box keeps its words, the mark changes.
    setState("RELOADING_DOCUMENT")
end)
table.insert(steps, function()
    shoot("19-box-ready-while-the-mark-says-reloading")
    say("the step moved on under the box: what changed (want the mark's cell only):",
        changed("18-box-ready", "19-box-ready-while-the-mark-says-reloading"))
    -- A tap on the shade, above the box: the box and the bars go, back to the book.
    local page = bars():pageRegion()
    tap(page.x + math.floor(page.w / 2), page.y + 40)
end)
table.insert(steps, function()
    say("a tap on the shade with the box up closes the box and the bars (want true):",
        RD().readingbars.layout_box == nil and bars() == nil)
    setState(nil)
end)

-- For real: change the size with the bars up, and follow the layout as stock steps it.
local real = { log = {} }
local function note(what)
    local rd = RD()
    local state = rd and rd.rolling and LayoutMark.state(rd)
    local top = UIManager:getTopmostVisibleWidget() or {}
    local line = string.format("%5.1f s  %-30s top window: %-14s %s", time.to_s(time.now() - real.t0), tostring(state),
        tostring(top.name or top.id or "?"), what or "")
    table.insert(real.log, line)
end
table.insert(steps, function()
    RD().readingbars:show()
end)
table.insert(steps, function()
    real.t0 = time.now()
    real.reader = RD()
    local size = RD().font.font_size or 22
    RD():handleEvent(Event:new("SetFontSize", size + 2))
    note("size changed with the bars up")
end)
table.insert(steps, function()
    note("bars up")
    shoot("20-real-only-this-chapter-under-the-bars")
end)
for _ = 1, 5 do table.insert(steps, function() note("bars up") end) end
table.insert(steps, function()
    say("for real: the step after about 9 s with the bars up (want PARTIALLY_RERENDERED, held):",
        LayoutMark.state(RD()))
    RD().readingbars:dismiss()
    note("bars down")
end)

local function finish()
    for _, line in ipairs(real.log) do say("  " .. line) end
    for _, bb in pairs(grabs) do bb:free() end
    log:close()
    UIManager:quit()
end

-- After the bars go down: follow the steps once a second until the book has reloaded.
local function follow(n)
    if RD() ~= real.reader then
        note("reloaded")
        say("for real: the book reloaded after the bars went down (want true):", true)
        if RD() and RD().rolling then
            say("for real: the step after the reload (want nil):", LayoutMark.state(RD()))
        end
        return UIManager:scheduleIn(2, function()
            if RD() then
                RD().readingbars:show()
                UIManager:scheduleIn(1.5, function()
                    shoot("21-real-after-the-reload")
                    finish()
                end)
            else
                finish()
            end
        end)
    end
    note("")
    if n > 40 then
        say("for real: the book did not reload within 40 s of the bars going down")
        return finish()
    end
    UIManager:scheduleIn(1, function() follow(n + 1) end)
end

local function run(i)
    local step = steps[i]
    if not step then
        return follow(1)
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
