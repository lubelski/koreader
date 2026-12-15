--[[--
The Menu drawing trial: what layered menus ask of the screen, and a record of what
the screen was really sent. MENU DRAWING TRIAL.

An experiment behind developer mode, chosen in the developer menu's "Menu drawing" row
(`DeveloperMode.menuDrawing`). When a menu opens over a page, the e-ink panel shows the
part of the page the menu will cover go dark first. Each way varies one thing in what
the panel is told:

* `as_now`: the house way. Every refresh in "ui".
* `one_bit` ("DU"): "fast" in place of "ui" while the menu is open, "ui" where
  something closes.
* `a2`: as `one_bit`, with "a2" in place of "fast".
* `gl16`: every refresh the menu asks for, closing included, in "ui", while the screen's
  "ui" waveform is held at GL16 (`holdGL16`). Only on the Kobo MTK driver
  (`gl16Waveform`); elsewhere it is plain "ui".
* `together`: the control that opened the menu is not lit ahead of it
  (`sendsTriggerAhead`): its cell and the menu's rectangle go out as one refresh.
* `wait`: the lit control is sent as now, then the code waits until the panel has
  finished it (`sendTriggerAndWait`) before the menu is sent.

Beside the way, a switch, "Dither menus" (`DeveloperMode.menuDithering`, on unless set
off): off, the screen's hardware dithering is held off while a menu is open
(`holdNoDither`), so that no refresh the menu asks for carries the dithering flag. A
menu repaints every window, and UIManager puts a dither hint from any repainted window
that is `dithered` (the covers on Home and the book list) on every refresh it sends,
unless `Screen.hw_dithering` is false.

The way and the switch are read when a menu opens and kept for that menu
(`LayeredMenu.drawing`, `LayeredMenu.dithering`); `holdFor` takes the holds they ask
for, and `release` or `sendAndRelease` lets them go as the menu closes. The
code that acts on it is in `LayeredMenu:refresh`, `refreshOpened` and `onShow`, and in
@{ui.onebit.onebitmenu} for the 1-bit developer menu.

The record (`setRecording`): while developer mode is on, the last `RECORD_SIZE`
refreshes sent to the screen are kept in memory: when, how long after the one before,
the refresh mode, the rectangle given to the driver code, and how long the call took;
on the Kobo MTK driver, also the numbers the driver code passed to the panel's driver
(`update_data` after the call). Nothing is written anywhere until asked:
`DeveloperMode` writes it to `refreshes.txt` in its request folder on a `refreshes`
request, which `tools/kobo-dev.sh refreshes` makes.

Built to be removed: this file, and every hook marked `MENU DRAWING TRIAL`
(`grep -rn "MENU DRAWING TRIAL"`), with the Menu drawing parts of
@{ui.widget.layeredmenu}, @{ui.developermode} and @{ui.developermenu}.

Every step that depends on the device's screen is guarded: on an error it is logged,
and the menu opens as now.

@module ui.menudrawingtrial
]]

local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")

local MenuDrawingTrial = {}

-- An fts as milliseconds, to the microsecond.
local function ms(fts) return time.to_us(fts) / 1000 end

-- The screen to act on. A seam for specs: nil means the device's screen.
MenuDrawingTrial.screen = nil

local function screen()
    return MenuDrawingTrial.screen or require("device").screen
end

local function way()
    return require("ui/developermode").menuDrawing()
end

--- Run `fn`; on an error, log it with `what`. Returns `fn`'s first result, or nil.
local function guard(what, fn, ...)
    local ok, result = pcall(fn, ...)
    if not ok then
        logger.err("Menu drawing trial:", what, "failed:", result)
        return nil
    end
    return result
end
MenuDrawingTrial.guard = guard

-- GL16 ---------------------------------------------------------------------------

-- The waveform numbers of the MTK drivers (base/ffi/mxcfb_kobo_h.lua, the HWTCON
-- enum; the Kindle MTK header has the same): DU, GC16, GL16, GLR16, A2.
local MTK = { du = 1, gc16 = 2, gl16 = 3, glr16 = 4, a2 = 6 }

--[[--
The GL16 waveform's number if `scr` is the Kobo MTK framebuffer driver, else nil. It
is that driver if it sends its refreshes through `mech_refresh` and its fast, A2,
partial and full waveforms are the MTK driver's DU, A2, GLR16 and GC16
(`base/ffi/framebuffer_mxcfb.lua`, the Kobo MTK branch). A screen whose device says it
is not a Kobo is not.
]]
function MenuDrawingTrial.gl16Waveform(scr)
    scr = scr or screen()
    if type(scr) ~= "table" or type(scr.mech_refresh) ~= "function" then return nil end
    if scr.waveform_fast ~= MTK.du or scr.waveform_a2 ~= MTK.a2
        or scr.waveform_partial ~= MTK.glr16 or scr.waveform_full ~= MTK.gc16
        or scr.waveform_ui == nil then
        return nil
    end
    local device = scr.device
    if type(device) == "table" and type(device.isKobo) == "function" and not device:isKobo() then
        return nil
    end
    return MTK.gl16
end

--- Whether the GL16 way can be tried on this screen (else it sends plain "ui").
function MenuDrawingTrial.canGL16()
    return guard("looking for GL16", MenuDrawingTrial.gl16Waveform) ~= nil
end

-- Who holds the screen's "ui" waveform at GL16, and what it was before.
local hold = {
    owner = nil,  -- the menu that holds it
    screen = nil, -- the screen it was set on
    saved = nil,  -- the screen's waveform_ui before
}

--- Whether the screen's "ui" waveform is held at GL16 now.
function MenuDrawingTrial.gl16Held()
    return hold.owner ~= nil
end

local failed = setmetatable({}, { __mode = "k" }) -- menus whose hold failed: not tried again

--[[--
Hold the screen's "ui" refreshes at the GL16 waveform for `owner` (a menu): the
framebuffer's `refreshUIImp` reads `waveform_ui` when it sends. Does nothing where the
screen is not the Kobo MTK driver. A second menu takes the hold over. Returns true if
the screen is held.
]]
function MenuDrawingTrial.holdGL16(owner)
    if failed[owner] then return false end
    local held = guard("holding GL16", function()
        if hold.owner then
            hold.owner = owner
            return true
        end
        local scr = screen()
        local gl16 = MenuDrawingTrial.gl16Waveform(scr)
        if not gl16 then return false end
        local saved = scr.waveform_ui
        scr.waveform_ui = gl16
        hold.screen, hold.saved, hold.owner = scr, saved, owner
        return true
    end)
    if held == nil then failed[owner] = true end
    return held == true
end

--- Put the screen's "ui" waveform back as it was, now.
function MenuDrawingTrial.restoreGL16()
    if not hold.owner then return end
    local scr, saved = hold.screen, hold.saved
    hold.owner, hold.screen, hold.saved = nil, nil, nil
    guard("putting the ui waveform back", function() scr.waveform_ui = saved end)
end

--- `owner` has closed: put the screen's "ui" waveform back now, if it held it.
function MenuDrawingTrial.releaseGL16(owner)
    if hold.owner and hold.owner == owner then MenuDrawingTrial.restoreGL16() end
end

-- Dithering ----------------------------------------------------------------------------

-- Who holds the screen's hardware dithering off.
local dither_hold = {
    owner = nil,  -- the menu that holds it
    screen = nil, -- the screen it was set on (its hw_dithering was true)
}
local dither_failed = setmetatable({}, { __mode = "k" }) -- menus whose hold failed

--- Whether the screen's hardware dithering is held off now.
function MenuDrawingTrial.ditherHeld()
    return dither_hold.owner ~= nil
end

--[[--
Hold the screen's hardware dithering off for `owner` (a menu): UIManager drops the
dither hint of every refresh it sends while `Screen.hw_dithering` is false. Only that
flag changes: software dithering (`sw_dithering`, which images read when they draw) is
left as it is, so the screen is drawn exactly as before. Does nothing where hardware
dithering is off already. A second menu takes the hold over. Returns true if held.
]]
function MenuDrawingTrial.holdNoDither(owner)
    if dither_failed[owner] then return false end
    local held = guard("holding dithering off", function()
        if dither_hold.owner then
            dither_hold.owner = owner
            return true
        end
        local scr = screen()
        if scr.hw_dithering ~= true then return false end
        scr.hw_dithering = false
        dither_hold.screen, dither_hold.owner = scr, owner
        return true
    end)
    if held == nil then dither_failed[owner] = true end
    return held == true
end

--- Put the screen's hardware dithering back on, now, if it is held off.
function MenuDrawingTrial.restoreDither()
    if not dither_hold.owner then return end
    local scr = dither_hold.screen
    dither_hold.owner, dither_hold.screen = nil, nil
    guard("putting dithering back", function() scr.hw_dithering = true end)
end

-- Both holds ---------------------------------------------------------------------------

--- Take the holds `menu` asks for: GL16 under "gl16", dithering off with its switch off.
function MenuDrawingTrial.holdFor(menu)
    if menu.drawing == "gl16" then MenuDrawingTrial.holdGL16(menu) end
    if menu.dithering == false then MenuDrawingTrial.holdNoDither(menu) end
end

--- Whether `owner` holds anything.
function MenuDrawingTrial.holds(owner)
    return owner ~= nil and (hold.owner == owner or dither_hold.owner == owner)
end

--- `owner` has closed: put back whatever it held, now.
function MenuDrawingTrial.release(owner)
    MenuDrawingTrial.releaseGL16(owner)
    if dither_hold.owner and dither_hold.owner == owner then MenuDrawingTrial.restoreDither() end
end

--[[--
A menu that holds something is closing itself (`closeAll`): send what is queued now
(its closing refreshes, and the control it hung from going out), so that they go out
held too, then put the screen back.
]]
function MenuDrawingTrial.sendAndRelease(owner)
    if not MenuDrawingTrial.holds(owner) then return end
    guard("sending the closing refreshes", function() UIManager:forceRePaint() end)
    MenuDrawingTrial.release(owner)
end

-- A safety net, after each refresh sent while recording: a hold whose menu is no longer
-- shown is let go.
local function checkHold()
    for _, owner in ipairs({ hold.owner, dither_hold.owner }) do
        if owner and owner.closed and not UIManager:isWidgetShown(owner) and not owner.closing then
            logger.warn("Menu drawing trial: a hold outlived its menu; putting the screen back")
            MenuDrawingTrial.release(owner)
        end
    end
end

-- The control that opened the menu ------------------------------------------------

--[[--
Whether the lit control that opens a menu is sent to the screen ahead of the menu: true,
except under `together`. Callers that send it ahead (`UIManager:forceRePaint()` after
lighting it) ask this first.
]]
function MenuDrawingTrial.sendsTriggerAhead()
    local result = guard("reading the way", way)
    return result ~= "together"
end

--[[--
Under `wait`, as a menu is shown: send the lit control if it is still queued, then wait
until the panel has finished the last refresh sent. A queue with nothing in it is not
sent: a repaint with no refresh asked for refreshes the whole screen.
]]
function MenuDrawingTrial.sendTriggerAndWait()
    guard("sending the control and waiting", function()
        if UIManager._refresh_stack[1] then UIManager:forceRePaint() end
        local start, wall = time.now(), time.realtime()
        UIManager:waitForVSync()
        MenuDrawingTrial.note({ wait = true, at = start, wall = wall, took = ms(time.since(start)) })
    end)
end

--[[--
Ask every queued refresh that holds `region` for `mode` instead. The 1-bit menu, under
`together`, sends the lit control with itself in its own mode, though the control asked
for a higher one and the higher one wins when refreshes merge.
]]
function MenuDrawingTrial.forceQueuedMode(region, mode)
    for _, refresh in ipairs(UIManager._refresh_stack) do
        if refresh.region:contains(region) then refresh.mode = mode end
    end
end

-- The record ------------------------------------------------------------------------

-- How many refreshes are kept.
MenuDrawingTrial.RECORD_SIZE = 200

-- The framebuffer's refresh methods, by the mode UIManager names them with.
local IMPS = {
    { "refreshFullImp", "full" },
    { "refreshPartialImp", "partial" },
    { "refreshNoMergePartialImp", "[partial]" },
    { "refreshFlashPartialImp", "flashpartial" },
    { "refreshUIImp", "ui" },
    { "refreshNoMergeUIImp", "[ui]" },
    { "refreshFlashUIImp", "flashui" },
    { "refreshFastImp", "fast" },
    { "refreshA2Imp", "a2" },
}

local record = {
    entries = {},
    screen = nil,    -- the screen wrapped, while recording
    saved = nil,     -- its own fields before the wrap, by name (false: none)
    wrappers = nil,  -- ours, by name
    depth = 0,       -- refresh methods call each other: only the outermost is a refresh
    current = nil,   -- the entry being sent
    last = nil,      -- when the last one was sent (monotonic)
}

--- Whether refreshes are being recorded.
function MenuDrawingTrial.isRecording()
    return record.screen ~= nil
end

--- The recorded refreshes, oldest first (a copy).
function MenuDrawingTrial.entries()
    local out = {}
    for k, entry in ipairs(record.entries) do out[k] = entry end
    return out
end

-- What a menu open now was opened with: its way and its dithering switch, or nil.
local function openMenuWay()
    local stack = UIManager._window_stack
    for k = #stack, 1, -1 do
        local widget = stack[k].widget
        if widget.name == "layeredmenu" and widget.drawing then return widget.drawing, widget.dithering end
    end
end

--- Add `entry` to the record, with the time and the ways in force. Not while not recording.
function MenuDrawingTrial.note(entry)
    if not record.screen then return end
    guard("noting a refresh", function()
        -- When it was sent: the start of the call, where the caller says.
        local now = entry.at or time.now()
        entry.at = nil
        entry.wall = entry.wall or time.realtime()
        entry.gap = record.last and ms(now - record.last) or nil
        record.last = now
        entry.way = way()
        entry.menu, entry.menu_dithering = openMenuWay()
        table.insert(record.entries, entry)
        while #record.entries > MenuDrawingTrial.RECORD_SIZE do table.remove(record.entries, 1) end
    end)
end

-- What the Kobo MTK driver code left in `update_data` after the call, or nil.
local function driverNumbers(scr)
    local data = scr.update_data
    if not data then return nil end
    local region = data.update_region
    return {
        waveform = tonumber(data.waveform_mode),
        update_mode = tonumber(data.update_mode),
        flags = tonumber(data.flags),
        dither_mode = tonumber(data.dither_mode),
        left = tonumber(region.left), top = tonumber(region.top),
        width = tonumber(region.width), height = tonumber(region.height),
        marker = tonumber(data.update_marker),
    }
end

local function wrapImp(mode, original)
    return function(this, x, y, w, h, dither)
        record.depth = record.depth + 1
        local outer = record.depth == 1
        local entry, start
        if outer then
            start = time.now()
            entry = { mode = mode, x = x, y = y, w = w, h = h, dither = dither and true or nil,
                      at = start, wall = time.realtime() }
            record.current = entry
        end
        local ok, err = pcall(original, this, x, y, w, h, dither)
        record.depth = record.depth - 1
        if outer then
            record.current = nil
            entry.took = ms(time.since(start))
            MenuDrawingTrial.note(entry)
            guard("checking the GL16 hold", checkHold)
        end
        if not ok then error(err, 0) end
    end
end

local function wrapMech(original)
    return function(this, is_flashing, waveform_mode, x, y, w, h, dither)
        local entry = record.current
        local marker_before = this.marker
        local ok, err = pcall(original, this, is_flashing, waveform_mode, x, y, w, h, dither)
        guard("reading what the driver was sent", function()
            if not entry then
                -- Sent by something other than a refresh method: noted on its own.
                entry = { mode = "?", x = x, y = y, w = w, h = h }
                MenuDrawingTrial.note(entry)
            end
            entry.asked_waveform = tonumber(waveform_mode)
            entry.flashing = is_flashing and true or false
            if this.marker ~= nil and this.marker == marker_before then
                -- No new marker: the driver code dropped the rectangle (too small).
                entry.dropped = true
            else
                entry.driver = driverNumbers(this)
            end
        end)
        if not ok then error(err, 0) end
    end
end

-- Wrap the screen's refresh methods, on the screen object itself.
local function install(scr)
    record.screen, record.saved, record.wrappers = scr, {}, {}
    record.depth, record.current, record.last = 0, nil, nil
    for _, imp in ipairs(IMPS) do
        local name, mode = imp[1], imp[2]
        local original = scr[name]
        if type(original) == "function" then
            record.saved[name] = rawget(scr, name) or false
            record.wrappers[name] = wrapImp(mode, original)
            rawset(scr, name, record.wrappers[name])
        end
    end
    if type(scr.mech_refresh) == "function" then
        record.saved.mech_refresh = rawget(scr, "mech_refresh") or false
        record.wrappers.mech_refresh = wrapMech(scr.mech_refresh)
        rawset(scr, "mech_refresh", record.wrappers.mech_refresh)
    end
end

-- Put back what was there, where nothing else has replaced our wrapper since.
local function uninstall()
    local scr = record.screen
    for name, saved in pairs(record.saved or {}) do
        if rawget(scr, name) == record.wrappers[name] then
            rawset(scr, name, saved or nil)
        end
    end
    record.screen, record.saved, record.wrappers, record.current, record.last = nil, nil, nil, nil, nil
    record.depth = 0
    record.entries = {}
end

--[[--
Record refreshes (true) or stop and forget them (false). Developer mode calls this with
its switch: with developer mode off, nothing is wrapped and nothing is recorded.
]]
function MenuDrawingTrial.setRecording(on)
    if on and not record.screen then
        install(screen())
    elseif not on and record.screen then
        uninstall()
    end
end

-- The record as text ------------------------------------------------------------------

local function clock(fts)
    local sec, usec = time.split_s_us(fts)
    return os.date("%H:%M:%S", sec) .. string.format(".%03d", math.floor(usec / 1000))
end

local UPDATE_MODES = { [0] = "partial", [1] = "full" }

--[[--
One line for `entry`: the time, the milliseconds since the one before, the mode asked
for, the rectangle given to the driver code, how long the call took; then what the
driver was sent, where known: the waveform asked for, and as passed to the panel's
driver the waveform, update mode, flags, dither mode, the rectangle after rounding (in
the panel's own orientation) and the marker; then the Menu drawing way saved, the way
of a menu open then, and "nodither" if that menu had "Dither menus" off.
]]
function MenuDrawingTrial.formatEntry(e)
    local gap = e.gap and string.format("+%dms", math.floor(e.gap + 0.5)) or "+-"
    local parts = { clock(e.wall), string.format("%8s", gap) }
    if e.wait then
        table.insert(parts, string.format("%-12s waited %.1fms for the panel", "wait", e.took or 0))
    else
        table.insert(parts, string.format("%-12s %d,%d %dx%d %.1fms", e.mode or "?",
            e.x or -1, e.y or -1, e.w or -1, e.h or -1, e.took or 0))
        if e.dither then table.insert(parts, "dither") end
        if e.asked_waveform then
            table.insert(parts, string.format("| asked wf %d%s", e.asked_waveform, e.flashing and " flashing" or ""))
        end
        if e.dropped then
            table.insert(parts, "| dropped (too small), not sent")
        elseif e.driver then
            local d = e.driver
            table.insert(parts, string.format("| sent wf %s %s flags 0x%x dither 0x%x at %s,%s %sx%s marker %s",
                tostring(d.waveform), UPDATE_MODES[d.update_mode] or tostring(d.update_mode),
                d.flags or 0, d.dither_mode or 0,
                tostring(d.left), tostring(d.top), tostring(d.width), tostring(d.height), tostring(d.marker)))
        end
    end
    table.insert(parts, "| way " .. tostring(e.way) .. (e.menu and (" menu " .. e.menu) or "")
        .. (e.menu and e.menu_dithering == false and " nodither" or ""))
    return table.concat(parts, " ")
end

--- The record as text, oldest first, one line each.
function MenuDrawingTrial.text()
    local lines = {}
    for _, entry in ipairs(record.entries) do
        table.insert(lines, guard("writing a line", MenuDrawingTrial.formatEntry, entry) or "?")
    end
    if not lines[1] then
        table.insert(lines, record.screen and "# no refreshes recorded yet" or "# not recording: developer mode is off")
    end
    return table.concat(lines, "\n") .. "\n"
end

-- For specs: forget everything, putting the screen back.
function MenuDrawingTrial.resetForTest()
    if record.screen then uninstall() end
    record.entries = {}
    if hold.owner then MenuDrawingTrial.restoreGL16() end
    if dither_hold.owner then MenuDrawingTrial.restoreDither() end
    MenuDrawingTrial.screen = nil
end

return MenuDrawingTrial
