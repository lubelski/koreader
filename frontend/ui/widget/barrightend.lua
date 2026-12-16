--[[--
The right end of the house's top bars: one set of dots, then a small clock and a small
battery. The library's bar (@{ui.widget.librarytopbar}, on Home and a book list) and a
page's bar (@{ui.widget.pagescreen}) both draw their right end with it, so the two
cannot drift apart, as their left parts share @{ui.widget.waybackheader}.

From the right: the battery, 20 by 10 with its nub, ending at the house's right margin
(x 516); the clock, 11 units in the face the clock has always used, 6 units before the
battery and right-aligned there; then the dots' cell, 44 by 40, 8 units before the
clock's room. The clock's room is its widest text for the clock setting (12 or 24
hours), so nothing to the left of it moves when the hour gains a digit. As drawn,
"9:41pm" starts at x 448 and the dots' cell at x 396; the room for a wider time moves
the dots left of that by the difference.

Developer mode's mark ("DEV"), where a bar shows it (`developer_mark`): small, on Home's
title's baseline, left of the dots, with a control cell of its own centred on it. It is
always in the same place, so nothing moves when it shows.

The dots' menu is @{ui.widget.bardotsmenu}. A painting helper: it holds no input, but
says where its controls are (`cells`) and how far the bar's title may run (`titleRight`,
`stop`). It keeps the clock's minute tick for the bar that shows it (`startClock`).

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.barrightend
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local DeveloperMode = require("ui/developermode")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local UIManager = require("ui/uimanager")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The right end, as drawn at 536 x 724 (design units).
local D = {
    bar_h = 64,
    right = 516,                                   -- the house's right margin: the battery's nub ends here
    cell = { y = 12, w = 44, h = 40 },             -- the dots' cell
    dots = { icon_w = 18, icon_h = 4, gap = 8 },   -- `gap`: from the dots' cell to the clock's room
    clock = { size = 11, baseline = 36, gap = 6 }, -- `gap`: from the clock to the battery
    battery = { w = 20, h = 10, y = 27, border = 1, corner = 2, inset = 2, fill_h = 6, nub_w = 1.5, nub_h = 4 },
    -- Developer mode's mark: on Home's title's baseline, its right end `right_gap` before
    -- the dots' cell; its cell is a control cell (46 wide) centred on it, and the title
    -- stops `gap_before` short of that cell.
    dev = { size = 11, baseline = baselineOf(21, 18), right_gap = 16, cell_w = 46, gap_before = 4 },
    title_gap = 8,                                 -- what the title keeps before the first control
}

local BarRightEnd = {}
BarRightEnd.__index = BarRightEnd
BarRightEnd.D = D

-- The clock's room, by clock setting and face size: measured once.
local room_cache = {}

--[[--
The width of the widest text the clock can show with the clock setting in force: every
hour, on the hour, as the bars write it, and the zeros a 12- or 24-hour clock's widest
minutes take.
]]
function BarRightEnd.clockRoom(clock_face)
    local twelve = DesignTokens.twelveHourClock()
    local key = tostring(twelve) .. ":" .. px(D.clock.size)
    if room_cache[key] then return room_cache[key] end
    local texts = twelve and { "00:00am", "00:00pm" } or { "00:00" }
    for hour = 0, 23 do
        table.insert(texts, DesignTokens.clockText(os.time{ year = 2001, month = 1, day = 1, hour = hour, min = 0 }))
    end
    local room = 0
    for _, text in ipairs(texts) do room = math.max(room, LibraryPieces.widthOf(text, clock_face)) end
    room_cache[key] = room
    return room
end

--- Forget the measured rooms (a spec that changes the clock setting or the screen).
function BarRightEnd.forgetClockRoom()
    room_cache = {}
end

--[[--
A right end. `o.developer_mark`: show developer mode's mark while developer mode is on
(the library's bar does; a page's does not).
]]
function BarRightEnd.new(o)
    local re = setmetatable(o or {}, BarRightEnd)
    local b = D.battery
    re.battery = Geom:new{ x = px(D.right - b.nub_w - b.w), y = px(b.y), w = px(b.w), h = px(b.h) }
    re.clock_face = face(font.semibold, D.clock.size)
    re.clock_right = re.battery.x - px(D.clock.gap)
    re.clock_room = BarRightEnd.clockRoom(re.clock_face)
    local dots_x = re.clock_right - re.clock_room - px(D.dots.gap) - px(D.cell.w)
    re.cells = { dots = Geom:new{ x = dots_x, y = px(D.cell.y), w = px(D.cell.w), h = px(D.cell.h) } }
    re.dots_icon = IconWidget:new{ file = "resources/icons/library/dots.svg",
        width = px(D.dots.icon_w), height = px(D.dots.icon_h), alpha = true }
    re:placeMark()
    return re
end

--- Whether developer mode's mark shows on this right end now.
function BarRightEnd:markWanted()
    return self.developer_mark and DeveloperMode.mark() ~= nil or false
end

--[[--
Place developer mode's mark and its cell (`cells.dev`), or take them away, as developer
mode now says. Returns true when that changed what the title may take.
]]
function BarRightEnd:placeMark()
    local want = self:markWanted()
    if want == (self.cells.dev ~= nil) and self.mark_placed then return false end
    self.mark_placed = true
    self.cells.dev = nil
    if want then
        self.dev_widget = self.dev_widget or LibraryPieces.text(DeveloperMode.MARK, face(font.bold, D.dev.size), colour.ink)
        local mark_w = self.dev_widget:getWidth()
        self.dev_x = self.cells.dots.x - px(D.dev.right_gap) - mark_w
        local cw = px(D.dev.cell_w)
        local cell_x = self.dev_x + math.floor(mark_w / 2) - math.floor(cw / 2)
        self.cells.dev = Geom:new{ x = cell_x, y = px(D.cell.y), w = cw, h = px(D.cell.h) }
    end
    return true
end

--- The screen x of the right end's first control: what a way back may not pass.
function BarRightEnd:stop()
    return self.cells.dev and self.cells.dev.x or self.cells.dots.x
end

--- The screen x where the bar's title and the small line above it are cut.
function BarRightEnd:titleRight()
    local right = self.cells.dots.x - px(D.title_gap)
    if self.cells.dev then right = math.min(right, self.cells.dev.x - px(D.dev.gap_before)) end
    return right
end

--- Where the clock and the battery are: what the minute's tick refreshes.
function BarRightEnd:statusRegion()
    local x = self.clock_right - self.clock_room
    return Geom:new{ x = x, y = 0, w = px(D.right) - x, h = px(D.bar_h) }
end

--[[--
Paint the right end. The bar's ground is the caller's. `active` (optional) names the
cells drawn as an open control (`dots`, `dev`).
]]
function BarRightEnd:paintTo(bb, active)
    active = active or {}
    for name, cell in pairs(self.cells) do
        if active[name] then DesignTokens.paintOpenControl(bb, cell) end
    end
    if self.cells.dev then
        LibraryPieces.paintAtBaseline(bb, self.dev_widget, self.dev_x, px(D.dev.baseline))
    end
    local dots, size = self.cells.dots, self.dots_icon:getSize()
    self.dots_icon:paintTo(bb, dots.x + math.floor((dots.w - size.w) / 2), dots.y + math.floor((dots.h - size.h) / 2))
    local clock = LibraryPieces.text(DesignTokens.clockText(), self.clock_face)
    LibraryPieces.paintAtBaseline(bb, clock, self.clock_right - clock:getWidth(), px(D.clock.baseline))
    clock:free()
    self:paintBattery(bb)
end

function BarRightEnd:paintBattery(bb)
    local b = D.battery
    local r = self.battery
    bb:paintBorder(r.x, r.y, r.w, r.h, line(b.border), colour.ink, px(b.corner))
    local nub_h = px(b.nub_h)
    bb:paintRect(r.x + r.w, r.y + math.floor((r.h - nub_h) / 2), math.max(1, px(b.nub_w)), nub_h, colour.ink)
    if Device:hasBattery() then
        local level = Device:getPowerDevice():getCapacity() or 0
        local inset = px(b.inset)
        local full = r.w - 2 * inset
        local fill = math.floor(full * math.max(0, math.min(100, level)) / 100 + 0.5)
        local fill_h = px(b.fill_h)
        if fill > 0 then
            bb:paintRect(r.x + inset, r.y + math.floor((r.h - fill_h) / 2), fill, fill_h, colour.ink)
        end
    end
end

--[[--
Keep the clock's time: at each new minute, `tick()` runs (it refreshes `statusRegion`).
A `tick` that returns false stops the clock: the bar is no longer shown.
]]
function BarRightEnd:startClock(tick)
    self:stopClock()
    local function schedule()
        UIManager:scheduleIn(61 - tonumber(os.date("%S")), self.clock_tick)
    end
    self.clock_tick = function()
        if tick() == false then
            self.clock_tick = nil
            return
        end
        schedule()
    end
    schedule()
end

function BarRightEnd:stopClock()
    if self.clock_tick then UIManager:unschedule(self.clock_tick) end
    self.clock_tick = nil
end

function BarRightEnd:free()
    self:stopClock()
    for _, field in ipairs({ "dots_icon", "dev_widget" }) do
        if self[field] then self[field]:free() end
        self[field] = nil
    end
end

return BarRightEnd
