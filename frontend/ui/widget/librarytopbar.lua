--[[--
The library's top bar: the name of the place, search, the sun, the dots, battery and
clock, with a line under it and no shadow. A painting helper, used by the home screen
and the book list; it holds no input of its own, but says where its controls are
(`cells`).

With a way back (the book list), its left part is the way back header
(@{ui.widget.waybackheader}), as a page's is: the chevron, the name of the place the
way back goes to small above the title, and the title. Home has no way back: its
title stands alone at the left, as drawn.

@module ui.widget.librarytopbar
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local DeveloperMode = require("ui/developermode")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local WayBackHeader = require("ui/widget/waybackheader")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The bar, as drawn at 536 x 724 (design units).
local D = {
    h = 64,                      -- the bar; then a 1 px ink line
    title = { x = 20, size = 18, baseline = baselineOf(21, 18) },
    -- Search, the sun, the dots: the last two as in the reading bars.
    search = { cell_x = 287, icon = 18 },
    light = { cell_x = 334, icon = 24 },
    dots = { cell_x = 381, icon_w = 18, icon_h = 4 },
    cell = { y = 12, w = 46, h = 40, corner = 8 },
    battery = { x = 438, y = 24, w = 30, h = 15, border = 1, corner = 3, inset = 3, fill_h = 9, nub_w = 2, nub_h = 5 },
    clock = { right = 510, size = 14, baseline = baselineOf(24, 14) },
    -- Developer mode's mark: small, on the title's baseline, left of the search cell.
    -- A control: its cell is a control cell centred on it, clear of the search cell.
    -- Always in this place, so nothing moves when it shows.
    dev = { right = 271, size = 11, gap_before = 4 },
}

local LibraryTopBar = {}
LibraryTopBar.__index = LibraryTopBar

--[[--
A top bar `width` screen px wide.

@param o table: `title`; `width`; `show_search` (default true); `show_back` (a
  way back at the left, default false); `back_text` (with `show_back`: the name of
  the place the way back goes to); `back_home` (with `show_back`: it goes to Home, a bare
  chevron).
]]
function LibraryTopBar.new(o)
    local bar = setmetatable(o, LibraryTopBar)
    bar.show_search = bar.show_search ~= false
    bar.active = {} -- cell name -> true while its popover or screen is open
    -- The drawing has room for "00:00". A 12-hour clock ("10:23pm") is wider, so
    -- everything left of the clock moves left by the difference, once, here.
    bar.clock_face = face(font.semibold, D.clock.size)
    bar.shift = 0
    if DesignTokens.twelveHourClock() then
        bar.shift = LibraryPieces.widthOf("00:00pm", bar.clock_face) - LibraryPieces.widthOf("00:00", bar.clock_face)
    end
    local cy, cw, ch = px(D.cell.y), px(D.cell.w), px(D.cell.h)
    bar.cells = {
        light = Geom:new{ x = px(D.light.cell_x) - bar.shift, y = cy, w = cw, h = ch },
        dots = Geom:new{ x = px(D.dots.cell_x) - bar.shift, y = cy, w = cw, h = ch },
    }
    bar.title_x = px(D.title.x)
    if bar.show_search then
        bar.cells.search = Geom:new{ x = px(D.search.cell_x) - bar.shift, y = cy, w = cw, h = ch }
        bar.search_icon = IconWidget:new{ file = "resources/icons/library/search.svg",
            width = px(D.search.icon), height = px(D.search.icon), alpha = true }
    end
    -- The reading bars' sun, at their size.
    bar.light_icon = IconWidget:new{ file = "resources/icons/readingbars/sun.svg",
        width = px(D.light.icon), height = px(D.light.icon), alpha = true }
    bar.dots_icon = IconWidget:new{ file = "resources/icons/library/dots.svg",
        width = px(D.dots.icon_w), height = px(D.dots.icon_h), alpha = true }
    bar:makeTitle(DeveloperMode.mark() ~= nil)
    return bar
end

-- The title, cut short of the search cell, or of developer mode's mark and its cell
-- when it shows. The mark's cell (`cells.dev`) is there only while it shows. With a
-- way back, the header's two lines are cut there, and the way back stops at the
-- first control.
function LibraryTopBar:makeTitle(leave_room_for_mark)
    if self.title_widget then self.title_widget:free() end
    if self.header then self.header:free() end
    self.title_widget, self.header = nil, nil
    local stop = px(D.search.cell_x) - self.shift
    local right = stop - px(8)
    self.cells.dev = nil
    if leave_room_for_mark then
        self.dev_widget = self.dev_widget or LibraryPieces.text(DeveloperMode.MARK, face(font.bold, D.dev.size), colour.ink)
        local mark_w = self.dev_widget:getWidth()
        self.dev_x = px(D.dev.right) - self.shift - mark_w
        local cw = px(D.cell.w)
        local cell_x = self.dev_x + math.floor(mark_w / 2) - math.floor(cw / 2)
        self.cells.dev = Geom:new{ x = cell_x, y = px(D.cell.y), w = cw, h = px(D.cell.h) }
        right = math.min(right, cell_x - px(D.dev.gap_before))
        stop = math.min(stop, cell_x)
    end
    self.title_leaves_room = leave_room_for_mark
    if self.show_back then
        self.header = WayBackHeader.new{ title = self.title, back_text = self.back_text, back_home = self.back_home,
            right = right, stop = stop }
        self.title_x = self.header.x
        self.cells.back = self.header.back_cell
        return
    end
    self.title_widget = LibraryPieces.text(self.title, face(font.bold, D.title.size), colour.ink, right - self.title_x)
end

--- Height of the bar with its line, in screen px.
function LibraryTopBar.height()
    return px(D.h) + line(1)
end

--- The bottom of the bar's line, in screen px: a toast floats under it.
function LibraryTopBar.lineBottom()
    return px(D.h) + line(1)
end

--- Where the clock and battery are: refresh this when the minute changes.
function LibraryTopBar:statusRegion()
    local x = px(D.battery.x) - self.shift
    return Geom:new{ x = x, y = 0, w = self.width - x, h = px(D.h) }
end

local function paintCentred(bb, icon, cell)
    local size = icon:getSize()
    icon:paintTo(bb, cell.x + math.floor((cell.w - size.w) / 2), cell.y + math.floor((cell.h - size.h) / 2))
end

function LibraryTopBar:paintTo(bb)
    local w = self.width
    bb:paintRect(0, 0, w, px(D.h), colour.paper)
    local mark = DeveloperMode.mark() ~= nil
    if mark ~= self.title_leaves_room then self:makeTitle(mark) end -- switched since the bar was made
    if self.header then
        self.header:paintTo(bb)
    else
        LibraryPieces.paintAtBaseline(bb, self.title_widget, self.title_x, px(D.title.baseline))
    end
    for name, cell in pairs(self.cells) do
        if self.active[name] then DesignTokens.paintOpenControl(bb, cell) end
    end
    if mark then
        LibraryPieces.paintAtBaseline(bb, self.dev_widget, self.dev_x, px(D.title.baseline))
    end
    if self.search_icon then paintCentred(bb, self.search_icon, self.cells.search) end
    self.light_icon.dim = not Device:hasFrontlight() or nil -- as the reading bars' sun
    paintCentred(bb, self.light_icon, self.cells.light)
    paintCentred(bb, self.dots_icon, self.cells.dots)
    self:paintBattery(bb)
    local clock = LibraryPieces.text(DesignTokens.clockText(), self.clock_face)
    LibraryPieces.paintAtBaseline(bb, clock, px(D.clock.right) - clock:getWidth(), px(D.clock.baseline))
    clock:free()
    -- The line under the bar. No shadow: nothing passes under this bar.
    bb:paintRect(0, px(D.h), w, line(1), colour.ink)
end

function LibraryTopBar:paintBattery(bb)
    local b = D.battery
    local x, y, w, h = px(b.x) - self.shift, px(b.y), px(b.w), px(b.h)
    bb:paintBorder(x, y, w, h, line(b.border), colour.ink, px(b.corner))
    local nub_h = px(b.nub_h)
    bb:paintRect(x + w, y + math.floor((h - nub_h) / 2), px(b.nub_w), nub_h, colour.ink)
    if Device:hasBattery() then
        local level = Device:getPowerDevice():getCapacity() or 0
        local inset = px(b.inset)
        local full = w - 2 * inset
        local fill = math.floor(full * math.max(0, math.min(100, level)) / 100 + 0.5)
        local fill_h = px(b.fill_h)
        if fill > 0 then
            bb:paintRect(x + inset, y + math.floor((h - fill_h) / 2), fill, fill_h, colour.ink)
        end
    end
end

function LibraryTopBar:free()
    for _, field in ipairs({ "title_widget", "header", "dev_widget", "search_icon", "light_icon", "dots_icon" }) do
        if self[field] then self[field]:free() end
        self[field] = nil
    end
end

return LibraryTopBar
