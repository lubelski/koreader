--[[--
The library's top bar: the name of the place, search, the dots, battery and clock,
with a line and a soft shadow under it. A painting helper, used by the library
home and the book list; it holds no input of its own, but says where its controls
are (`cells`).

@module ui.widget.librarytopbar
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local DeveloperMode = require("ui/developermode")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local datetime = require("datetime")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The bar, as drawn at 536 x 724 (design units).
local D = {
    h = 64,                      -- the bar; then a 1 px ink line, then two shadow bands
    shadow_bands = { { h = 2, strength = 0.12 }, { h = 2, strength = 0.06 } },
    title = { x = 20, size = 18, baseline = baselineOf(21, 18) },
    back = { cell_x = 4, cell_w = 36, icon_w = 9, icon_h = 16, title_x = 44 }, -- a way back, where there is one
    search = { cell_x = 334, icon = 18 },
    dots = { cell_x = 381, icon_w = 18, icon_h = 4 },
    cell = { y = 12, w = 46, h = 40, corner = 8 },
    battery = { x = 438, y = 24, w = 30, h = 15, border = 1, corner = 3, inset = 3, fill_h = 9, nub_w = 2, nub_h = 5 },
    clock = { right = 510, size = 14, baseline = baselineOf(24, 14) },
    -- Developer mode's mark: small and grey, ending just short of the search cell,
    -- on the title's baseline. Always in this place, so nothing moves when it shows.
    dev = { right = 326, size = 11, gap_before = 8 },
}

local LibraryTopBar = {}
LibraryTopBar.__index = LibraryTopBar

--[[--
A top bar `width` screen px wide.

@param o table: `title`; `width`; `show_search` (default true); `show_back` (a
  chevron at the left, default false).
]]
function LibraryTopBar.new(o)
    local bar = setmetatable(o, LibraryTopBar)
    bar.show_search = bar.show_search ~= false
    bar.active = {} -- cell name -> true while its popover or screen is open
    local cy, cw, ch = px(D.cell.y), px(D.cell.w), px(D.cell.h)
    bar.cells = {
        dots = Geom:new{ x = px(D.dots.cell_x), y = cy, w = cw, h = ch },
    }
    bar.title_x = px(D.title.x)
    if bar.show_back then
        bar.cells.back = Geom:new{ x = px(D.back.cell_x), y = cy, w = px(D.back.cell_w), h = ch }
        bar.back_icon = IconWidget:new{ file = "resources/icons/readingbars/chevron.svg",
            width = px(D.back.icon_w), height = px(D.back.icon_h), alpha = true }
        bar.title_x = px(D.back.title_x)
    end
    if bar.show_search then
        bar.cells.search = Geom:new{ x = px(D.search.cell_x), y = cy, w = cw, h = ch }
        bar.search_icon = IconWidget:new{ file = "resources/icons/library/search.svg",
            width = px(D.search.icon), height = px(D.search.icon), alpha = true }
    end
    bar.dots_icon = IconWidget:new{ file = "resources/icons/library/dots.svg",
        width = px(D.dots.icon_w), height = px(D.dots.icon_h), alpha = true }
    bar:makeTitle(DeveloperMode.mark() ~= nil)
    bar.clock_face = face(font.semibold, D.clock.size)
    return bar
end

-- The title, cut short of the search cell, or of developer mode's mark when it shows.
function LibraryTopBar:makeTitle(leave_room_for_mark)
    if self.title_widget then self.title_widget:free() end
    local right = px(D.search.cell_x) - px(8)
    if leave_room_for_mark then
        self.dev_widget = self.dev_widget or LibraryPieces.text(DeveloperMode.mark(), face(font.bold, D.dev.size), colour.value)
        right = math.min(right, px(D.dev.right) - self.dev_widget:getWidth() - px(D.dev.gap_before))
    end
    self.title_widget = LibraryPieces.text(self.title, face(font.bold, D.title.size), colour.ink, right - self.title_x)
    self.title_leaves_room = leave_room_for_mark
end

--- Height of the bar with its line and shadow, in screen px.
function LibraryTopBar.height()
    local h = px(D.h) + line(1)
    for _, band in ipairs(D.shadow_bands) do h = h + px(band.h) end
    return h
end

--- Where the clock and battery are: refresh this when the minute changes.
function LibraryTopBar:statusRegion()
    local x = px(D.battery.x)
    return Geom:new{ x = x, y = 0, w = self.width - x, h = px(D.h) }
end

local function paintCell(bb, cell)
    local corner = px(D.cell.corner)
    bb:paintRoundedRect(cell.x, cell.y, cell.w, cell.h, colour.active, corner)
    bb:paintBorder(cell.x, cell.y, cell.w, cell.h, line(1), colour.ink, corner)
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
    LibraryPieces.paintAtBaseline(bb, self.title_widget, self.title_x, px(D.title.baseline))
    if mark then
        LibraryPieces.paintAtBaseline(bb, self.dev_widget, px(D.dev.right) - self.dev_widget:getWidth(), px(D.title.baseline))
    end
    if self.back_icon then paintCentred(bb, self.back_icon, self.cells.back) end
    for name, cell in pairs(self.cells) do
        if self.active[name] then paintCell(bb, cell) end
    end
    if self.search_icon then paintCentred(bb, self.search_icon, self.cells.search) end
    paintCentred(bb, self.dots_icon, self.cells.dots)
    self:paintBattery(bb)
    local twelve = G_reader_settings:isTrue("twelve_hour_clock")
    local clock = LibraryPieces.text(datetime.secondsToHour(os.time(), twelve), self.clock_face)
    LibraryPieces.paintAtBaseline(bb, clock, px(D.clock.right) - clock:getWidth(), px(D.clock.baseline))
    clock:free()
    -- The line under the bar, then its shadow bands.
    local y = px(D.h)
    bb:paintRect(0, y, w, line(1), colour.ink)
    y = y + line(1)
    for _, band in ipairs(D.shadow_bands) do
        bb:darkenRect(0, y, w, px(band.h), band.strength)
        y = y + px(band.h)
    end
end

function LibraryTopBar:paintBattery(bb)
    local b = D.battery
    local x, y, w, h = px(b.x), px(b.y), px(b.w), px(b.h)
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
    for _, field in ipairs({ "title_widget", "dev_widget", "search_icon", "dots_icon", "back_icon" }) do
        if self[field] then self[field]:free() end
        self[field] = nil
    end
end

return LibraryTopBar
