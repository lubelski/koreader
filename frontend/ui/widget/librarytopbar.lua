--[[--
The library's top bar: the name of the place at the left, and at the right end the
house's right end (@{ui.widget.barrightend}): one set of dots, a small battery and a
small clock, as on every page's bar. Home's bar alone (`home_controls`) also has search
and the light (the sun) on it, left of the dots. A line under it and no shadow. A painting helper, used
by the home screen and the book list; it holds no input of its own, but says where its
controls are (`cells`).

With a way back (the book list), its left part is the way back header
(@{ui.widget.waybackheader}), as a page's is: the chevron, the name of the place the
way back goes to small above the title, and the title. Home has no way back: its
title stands alone at the left, as drawn.

Developer mode's mark shows on this bar while developer mode is on: small, on Home's
title's baseline, left of the first control, with its own cell (`cells.dev`).

@module ui.widget.librarytopbar
]]

local BarRightEnd = require("ui/widget/barrightend")
local DesignTokens = require("ui/designtokens")
local LibraryPieces = require("ui/widget/librarypieces")
local WayBackHeader = require("ui/widget/waybackheader")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The bar, as drawn at 536 x 724 (design units). Its right end is the shared one's
-- (`BarRightEnd.D`).
local D = {
    h = 64,                      -- the bar; then a 1 px ink line
    title = { x = 20, size = 18, baseline = baselineOf(21, 18) },
}

local LibraryTopBar = {}
LibraryTopBar.__index = LibraryTopBar

--[[--
A top bar `width` screen px wide.

@param o table: `title`; `width`; `show_back` (a way back at the left, default false);
  `back_text` (with `show_back`: the name of the place the way back goes to);
  `back_home` (with `show_back`: it goes to Home, a bare chevron); `home_controls`
  (Home's bar: search and the light on the bar, `cells.search` and `cells.light`).
]]
function LibraryTopBar.new(o)
    local bar = setmetatable(o, LibraryTopBar)
    bar.active = {} -- cell name -> true while its popover or screen is open
    bar.right_end = BarRightEnd.new{ developer_mark = true, home_controls = bar.home_controls }
    bar.title_x = px(D.title.x)
    bar:makeTitle()
    return bar
end

-- The title, cut short of the dots, or of developer mode's mark and its cell when it
-- shows. With a way back, the header's two lines are cut there, and the way back stops
-- at the first control. `cells` holds the dots, the mark's cell while it shows, and the
-- way back.
function LibraryTopBar:makeTitle()
    if self.title_widget then self.title_widget:free() end
    if self.header then self.header:free() end
    self.title_widget, self.header = nil, nil
    local right_end = self.right_end
    right_end:placeMark()
    local right, stop = right_end:titleRight(), right_end:stop()
    self.cells = { dots = right_end.cells.dots, dev = right_end.cells.dev,
        search = right_end.cells.search, light = right_end.cells.light }
    self.title_leaves_room = right_end.cells.dev ~= nil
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
    return self.right_end:statusRegion()
end

--- Keep the clock's time while the bar is shown (`shown()` says whether it still is):
-- `refresh(rect)` repaints the clock and battery at each new minute.
function LibraryTopBar:startClock(shown, refresh)
    self.right_end:startClock(function()
        if not shown() then return false end
        refresh(self:statusRegion())
    end)
end

function LibraryTopBar:stopClock()
    self.right_end:stopClock()
end

function LibraryTopBar:paintTo(bb)
    local w = self.width
    bb:paintRect(0, 0, w, px(D.h), colour.paper)
    if self.right_end:markWanted() ~= self.title_leaves_room then self:makeTitle() end -- switched since the bar was made
    if self.header then
        self.header:paintTo(bb)
    else
        LibraryPieces.paintAtBaseline(bb, self.title_widget, self.title_x, px(D.title.baseline))
    end
    self.right_end:paintTo(bb, self.active)
    -- The line under the bar. No shadow: nothing passes under this bar.
    bb:paintRect(0, px(D.h), w, line(1), colour.ink)
end

function LibraryTopBar:free()
    for _, field in ipairs({ "title_widget", "header", "right_end" }) do
        if self[field] then self[field]:free() end
        self[field] = nil
    end
end

return LibraryTopBar
