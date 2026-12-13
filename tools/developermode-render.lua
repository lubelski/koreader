-- Windowless renders of developer mode's mark, on the library home and the reading bars.
-- Run by `tools/library-render.sh developer-mode <library template>` as a user patch;
-- do not load it on a device.
--
-- Draws each screen with developer mode off, then on, saves both as PNGs in 16 greys
-- like the Clara BW's screen, and checks that only the mark's own pixels change.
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
-- battery and clock. Developer mode starts off; on battery and with no SSH server, so
-- turning it on here changes only the mark.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
G_reader_settings:delSetting("developer_mode")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
DeveloperMode.isOnPower = function() return false end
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

local function switch(on)
    DeveloperMode.setEnabled(on)
    UIManager:setDirty("all", "ui")
end

local steps = {
    function() shoot("01-home-developer-mode-off") end,
    function() switch(true) end,
    function()
        shoot("02-home-developer-mode-on")
        say("home: what the mark changed (want one small box left of the search icon):",
            changed(grabs["01-home-developer-mode-off"], grabs["02-home-developer-mode-on"]))
        switch(false)
    end,
    function()
        shoot("03-home-off-again")
        say("home: turning it off again restores the frame (want none):",
            changed(grabs["01-home-developer-mode-off"], grabs["03-home-off-again"]))
        tapIn(homeScreen():nowRegion()) -- open the book being read
    end,
    function() end,
    function()
        say("a book opened (want true):", RD() ~= nil)
        RD().readingbars:show()
    end,
    function() shoot("04-reading-bars-developer-mode-off") end,
    function() switch(true) end,
    function()
        shoot("05-reading-bars-developer-mode-on")
        say("reading bars: what the mark changed (want one small box in the bar's second row, left):",
            changed(grabs["04-reading-bars-developer-mode-off"], grabs["05-reading-bars-developer-mode-on"]))
        switch(false)
    end,
    function()
        shoot("06-reading-bars-off-again")
        say("reading bars: turning it off again restores the frame (want none):",
            changed(grabs["04-reading-bars-developer-mode-off"], grabs["06-reading-bars-off-again"]))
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
