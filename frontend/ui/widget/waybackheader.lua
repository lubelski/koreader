--[[--
The left part of a bar that has a way back: the chevron, the name of the place the way
back goes to small above, and the title under it, both starting at the same x. The
title is at the same place and size on every bar with a way back, whatever the name
above it. Each line is cut on its own with an ellipsis, at the same right end, so a
long name never squeezes the title and a long title never squeezes the name.

The chevron and the small name are one control (`back_cell`): the bar's full height,
from the left edge to a little past the end of the small name, never narrower than
the chevron's own cell, and never into the bar's right end.

A painting helper. The library's top bar (@{ui.widget.librarytopbar}, on a book list)
and a page's bar (@{ui.widget.pagescreen}) both draw their left part with it, so the
two cannot drift apart. Each bar keeps its own right end, and says how far the lines
may run.

Developer mode can change the small line, for judging small type on the panel
(@{ui.developermode}): its size (`headerSmallLineSize`, 12 down to 8; it keeps the
baseline it has at 12, so it stays attached to the title and only its top moves) and
capitals (`headerSmallLineCapitals`: upper-cased, in the semibold face). Read when the
header is made, so a change applies to the next page or list opened.

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.waybackheader
]]

local DesignTokens = require("ui/designtokens")
local DeveloperMode = require("ui/developermode")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local Utf8Proc = require("ffi/utf8proc")

local px, face, baselineOf = DesignTokens.px, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The left part of a bar, as drawn at 536 x 724 (design units).
local D = {
    bar_h = 64,
    chevron = { x = 17, w = 9, h = 16 },     -- centred on the bar's height
    x = 44,                                  -- where both lines start
    -- The name of the place the way back goes to: its text box's top at 12 units.
    back = { size = 12, top = 11, after = 12 }, -- the way back runs `after` past its end
    title = { size = 18, top = 27 },
    -- The way back is never narrower than the library bar's chevron cell was (4 + 36).
    min_back_right = 40,
    -- What a bar keeps between the lines and the first control of its right end.
    gap = 8,
}
D.back.baseline = baselineOf(D.back.top, D.back.size)
D.title.baseline = baselineOf(D.title.top, D.title.size)

local WayBackHeader = {}
WayBackHeader.__index = WayBackHeader
WayBackHeader.D = D

--- The small line's size and whether it is in capitals: the design's, unless developer
-- mode says otherwise.
function WayBackHeader.smallLine()
    return DeveloperMode.headerSmallLineSize(), DeveloperMode.headerSmallLineCapitals()
end

--[[--
A header for a bar `width` screen px wide.

@param o table: `title`; `back_text` (the name of the place the way back goes to);
  `right` (screen x: where both lines are cut); `stop` (screen x the way back may not
  pass, the first control of the bar's right end; default `right`).
]]
function WayBackHeader.new(o)
    local header = setmetatable(o, WayBackHeader)
    header.x = px(D.x)
    header.mid = math.floor(px(D.bar_h) / 2)
    local room = math.max(px(D.title.size), header.right - header.x)
    header.chevron = IconWidget:new{ file = "resources/icons/readingbars/chevron.svg",
        width = px(D.chevron.w), height = px(D.chevron.h), alpha = true }
    local size, capitals = WayBackHeader.smallLine()
    local back_text = header.back_text or ""
    if capitals then back_text = Utf8Proc.uppercase_dumb(back_text) end
    header.back_size, header.back_capitals = size, capitals
    header.back_widget = LibraryPieces.text(back_text,
        face(capitals and font.semibold or font.regular, size), colour.ink, room)
    header.title_widget = LibraryPieces.text(header.title or "", face(font.bold, D.title.size), colour.ink, room)
    -- The way back: the chevron and the small name, the bar's full height.
    local stop = header.stop or header.right
    local back_right = header.x + header.back_widget:getWidth() + px(D.back.after)
    back_right = math.max(px(D.min_back_right), math.min(back_right, stop))
    header.back_cell = Geom:new{ x = 0, y = 0, w = back_right, h = px(D.bar_h) }
    return header
end

--- The baselines of the small line and the title, in screen px.
function WayBackHeader.baselines()
    return px(D.back.baseline), px(D.title.baseline)
end

--- Paint the chevron and the two lines. The bar's ground is the caller's.
function WayBackHeader:paintTo(bb)
    self.chevron:paintTo(bb, px(D.chevron.x), self.mid - math.floor(px(D.chevron.h) / 2))
    local back_baseline, title_baseline = WayBackHeader.baselines()
    LibraryPieces.paintAtBaseline(bb, self.back_widget, self.x, back_baseline)
    LibraryPieces.paintAtBaseline(bb, self.title_widget, self.x, title_baseline)
end

function WayBackHeader:free()
    for _, field in ipairs({ "chevron", "back_widget", "title_widget" }) do
        if self[field] then self[field]:free() end
        self[field] = nil
    end
end

return WayBackHeader
