--[[--
Design tokens for the reading bars and layered menus: sizes, type and colours.

Every size in the design is drawn at 536 x 724, half a Kobo Clara BW. `px()` turns
a design size into screen pixels: exactly double on the Clara BW (1072 x 1448), and
scaled the way the rest of KOReader scales (Screen:scaleBySize) elsewhere.

The screen is not always 536 x 724 design units: another screen size, or a Screen DPI
setting, changes how many units fit across and down (`screenW()`, `screenH()`). So a
place is held to an edge. A number in a widget's `D` table is from the left (an x) or
from the top (a y), as drawn. A place written `fromRight(n)` is `n` units in from the
screen's right edge, and `fromBottom(n)` is `n` up from its bottom edge; `px()` turns
either into the screen pixel. A width between two places is the room between them,
`px(right) - px(left)`, so it takes what the screen has. On the Clara BW at its default
scale, `px(fromRight(536 - x))` is `px(x)`: that screen is drawn exactly as designed.

@module ui.designtokens
]]

local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local Screen = require("device").screen

local DesignTokens = {}

-- Screen:scaleBySize(1000) on the Clara BW (1072 x 1448, no DPI override).
local CLARA_BW_SCALE_PER_1000 = 1787

-- The design's canvas, in design units: a Clara BW at its default scale.
DesignTokens.canvas = { w = 536, h = 724 }

--- Screen pixels a design unit: 2 on the Clara BW at its default scale.
function DesignTokens.unit()
    return 2 * Screen:scaleBySize(1000) / CLARA_BW_SCALE_PER_1000
end

-- A place held to the screen's right or bottom edge: see fromRight and fromBottom.
local Edge = {}
Edge.__index = Edge
Edge.__tostring = function(e)
    return e.from_right and ("fromRight(" .. e.from_right .. ")") or ("fromBottom(" .. e.from_bottom .. ")")
end

--- A place `inset` design units in from the right edge (the screen's, or a box's), for a `D` table.
function DesignTokens.fromRight(inset)
    return setmetatable({ from_right = inset }, Edge)
end

--- A place `inset` design units up from the bottom edge (the screen's, or a box's), for a `D` table.
function DesignTokens.fromBottom(inset)
    return setmetatable({ from_bottom = inset }, Edge)
end

--- Whether `v` is a place held to the right or bottom edge.
function DesignTokens.isFromEdge(v)
    return getmetatable(v) == Edge
end

--[[--
Screen pixels for a design size, or for a place in a `D` table.

A number is a size, or a place from the left or the top. A place made by @{fromRight}
or @{fromBottom} comes back as the x or y it is at on this screen: from the screen's
right or bottom edge, or, given `within` (screen px), from the right or bottom of a
thing that wide or tall, such as a box or a row, as an x or y inside it.
]]
function DesignTokens.px(v, within)
    if getmetatable(v) == Edge then
        if v.from_right then
            return (within or Screen:getWidth()) - DesignTokens.px(v.from_right)
        end
        return (within or Screen:getHeight()) - DesignTokens.px(v.from_bottom)
    end
    return math.floor(v * 2 * Screen:scaleBySize(1000) / CLARA_BW_SCALE_PER_1000 + 0.5)
end

--- The screen's width in design units: 536 on the Clara BW at its default scale.
function DesignTokens.screenW()
    return Screen:getWidth() / DesignTokens.unit()
end

--- The screen's height in design units: 724 on the Clara BW at its default scale.
function DesignTokens.screenH()
    return Screen:getHeight() / DesignTokens.unit()
end

--[[--
How many things of `size`, `step` apart, fit in `room` design units, from `min` to `max`.

For things that repeat across or down at the design's spacing, where the count gives:
the first is at the start, each next `step` on, and the last must end inside the room,
give or take half a screen pixel (a screen a fraction of a pixel short of the design's
width still takes the design's count).
]]
function DesignTokens.fit(room, size, step, min, max)
    local slack = 0.5 / DesignTokens.unit()
    local n = math.floor((room + slack - size) / step) + 1
    n = math.max(min or 1, n)
    if max then n = math.min(max, n) end
    return n
end

--- Screen pixels for a line width: never less than one pixel.
function DesignTokens.line(v)
    return math.max(1, DesignTokens.px(v))
end

--- A font face whose pixel size is the design size through `px()`.
-- Font:getFace() scales the size it is given, so ask for the size that lands there.
function DesignTokens.face(name, design_size)
    return Font:getFace(name, DesignTokens.px(design_size) / (Screen:scaleBySize(1000) / 1000))
end

--- Baseline of a text box placed at `top` in the design.
-- The design uses Inter, whose ascender is 0.96875 em.
function DesignTokens.baselineOf(top, size)
    return top + 0.96875 * size
end

-- KOReader ships Noto Sans in Regular, Bold, Italic and Bold Italic only:
-- Medium uses Regular, Semi Bold uses Bold.
DesignTokens.font = {
    regular = "cfont",                  -- NotoSans-Regular
    medium = "cfont",                   -- (no Medium: Regular)
    semibold = "tfont",                 -- (no Semi Bold: Bold)
    bold = "tfont",                     -- NotoSans-Bold
    italic = "NotoSans-Italic.ttf",
    serif_bold_italic = "NotoSerif-BoldItalic.ttf",
}

-- The design's colours, as the nearest of the screen's 16 greys.
DesignTokens.colour = {
    ink = Blitbuffer.COLOR_BLACK,        -- #17171C in the design: full black reads better on e-ink
    paper = Blitbuffer.COLOR_WHITE,      -- #FFFFFF
    active = Blitbuffer.COLOR_GRAY_D,    -- #DDDDDD
    mark = Blitbuffer.COLOR_DARK_GRAY,   -- #808087
    value = Blitbuffer.COLOR_GRAY_7,     -- #73737A
    disabled = Blitbuffer.COLOR_GRAY_9,  -- #999999
    rule = Blitbuffer.COLOR_LIGHT_GRAY,  -- #C9C9D1: rules between rows in the library
    placeholder = Blitbuffer.COLOR_GRAY_D, -- #D4D4DA: a cover not yet known
}

-- The shadow under popovers and layers: the layer's own shape, drawn `passes` times
-- at offsets from `near` to `far` (design units, down and right), each pass darkening
-- by `step`. The passes overlap, so the shadow is darkest by the box and fades out.
DesignTokens.layer_shadow = { depth = 5, black_depth = 2 } -- a box's drop shadow: see paintBoxShadow

--[[--
The clock as the bars show it: "2:23pm" on a 12-hour clock, "14:23" on a 24-hour one.

The fork's bars default to the 12-hour clock: where the reader has never chosen, the
choice is saved as 12-hour once, so the stock "12-hour clock" setting shows the truth
and still turns it off.
]]
function DesignTokens.twelveHourClock()
    if G_reader_settings:hasNot("twelve_hour_clock") then
        G_reader_settings:saveSetting("twelve_hour_clock", true)
    end
    return G_reader_settings:isTrue("twelve_hour_clock")
end

function DesignTokens.clockText(seconds)
    local text = require("datetime").secondsToHour(seconds or os.time(), DesignTokens.twelveHourClock())
    -- "2:23 PM" becomes "2:23pm": shorter, and quieter beside the battery.
    return (text:gsub("%s*([AaPp][Mm])$", string.lower))
end

--[[--
A bar's shadow over what is under it: it only ever darkens, and uses no grey levels.

On paper it is rows of black dots. The row touching the bar's ink line is the
lightest, one dot in eight, so the line stays a line. The rows beyond it are an even
lattice, one dot in three, deep enough to read as a region. Pass `line_below` when
the bar's line is under the shadow (the bottom bar), so the light row is still the
one touching it.

On a letter there is nothing darker than black to go to, so the letter's soft grey
edge is what darkens: every grey pixel in the band goes to black. The letters come
out a touch heavier, which is how they read as lying in the shadow too.

No real grey on purpose. An e-ink panel reaches any grey in several steps, which
shows as the shadow flashing black first, even for one flat light grey.
]]
--[[--
The colour that darkens what the reader sees, and whether night mode is on.

In night mode the screen shows the negative of what is drawn (`Screen.night_mode`): ink
comes out light and paper dark. A shadow or a shade drawn in ink would then lighten the
page. So in night mode they are drawn in paper: dots of paper take light out of the
letters under them. Over the page's own ground, which is already as dark as the screen
goes, nothing is left to darken and nothing shows.
]]
function DesignTokens.darkening()
    if Screen.night_mode then
        return DesignTokens.colour.paper, true
    end
    return DesignTokens.colour.ink, false
end

-- One pixel of shadow, `from_edge` pixels away from the edge that casts it.
local function shadowPixel(bb, col, row, from_edge, dark, night)
    local dot
    if from_edge == 0 then
        dot = (col + row) % 8 == 0
    else
        dot = (col + row) % 3 == 0
    end
    -- Only the darker greys go to black: a letter's edge does, a light grey fill or
    -- rule under the shadow (an active row, a list's hairline) keeps its tone. In night
    -- mode the same, seen in the negative: all but the darkest drawn greys go to paper.
    local value = bb:getPixel(col, row):getColor8().a
    local darkens
    if night then darkens = value > 0x3F else darkens = value < 0xC0 end
    if dot or darkens then
        bb:paintRect(col, row, 1, 1, dark)
    end
end

function DesignTokens.paintBarShadow(bb, x, y, w, h, line_below)
    local ink, night = DesignTokens.darkening()
    for i = 0, h - 1 do
        local from_line = line_below and (h - 1 - i) or i
        for col = x, x + w - 1 do
            shadowPixel(bb, col, y + i, from_line, ink, night)
        end
    end
end

--- Whether a box's shadow is solid black (an experiment: see paintBoxShadow). The
-- developer module is asked late: it loads modules that load this one.
function DesignTokens.blackShadows()
    return require("ui/developermode").blackShadows()
end

--[[--
A box's drop shadow, down and to the right: the bars' shadow, bent round a corner.

The same rules as @{paintBarShadow}: dots on paper, a letter's grey edge to black,
the lightest row against the box, no grey levels. It is `layer_shadow.depth` deep
and starts that far along each side, so the box reads as lifted off the page.
Square corners only.

An experiment (developer mode's "Black shadows", `DeveloperMode.blackShadows`): the
shadow in solid black, as the 1-bit menu draws its own. It is `layer_shadow.black_depth`
deep, starts that far along each side, and has no dots: nothing under it keeps its
tone. In night mode it is solid paper, by the same rule as the dots.

@return the shadow's depth in screen px
]]
function DesignTokens.paintBoxShadow(bb, x, y, w, h)
    if DesignTokens.blackShadows() then
        local depth = DesignTokens.px(DesignTokens.layer_shadow.black_depth)
        local dark = DesignTokens.darkening()
        bb:paintRect(x + w, y + depth, depth, h, dark)     -- down the right side, and the corner
        bb:paintRect(x + depth, y + h, w - depth, depth, dark) -- along the bottom
        return depth
    end
    local ink, night = DesignTokens.darkening()
    local depth = DesignTokens.px(DesignTokens.layer_shadow.depth)
    -- Down the right side, and round the corner.
    for row = y + depth, y + h + depth - 1 do
        for col = x + w, x + w + depth - 1 do
            shadowPixel(bb, col, row, math.max(col - (x + w), row - (y + h)), ink, night)
        end
    end
    -- Along the bottom.
    for row = y + h, y + h + depth - 1 do
        for col = x + depth, x + w - 1 do
            shadowPixel(bb, col, row, row - (y + h), ink, night)
        end
    end
    return depth
end

--[[--
The fill that says "this one is open" or "this one is chosen": an even lattice of
black dots, one pixel in four, under the item's own mark or text.

Dots in place of a grey fill, so the panel can draw it with its fast refresh. An
open control in a bar adds a 1 px ink border round it. A chosen row in a menu has
the fill alone.
]]
function DesignTokens.paintActiveFill(bb, x, y, w, h)
    for row = y, y + h - 1 do
        for col = x + (-2 * row - x) % 4, x + w - 1, 4 do
            bb:paintRect(col, row, 1, 1, DesignTokens.colour.ink)
        end
    end
end

-- An open control, in design units: see paintOpenControl.
DesignTokens.open_control = { w = 46, h = 40 }

--- Where an open control is drawn for a control in `cell` (a Geom): 46 by 40, centred on it.
function DesignTokens.openControlRect(cell)
    local w, h = DesignTokens.px(DesignTokens.open_control.w), DesignTokens.px(DesignTokens.open_control.h)
    return Geom:new{ x = cell.x + math.floor((cell.w - w) / 2), y = cell.y + math.floor((cell.h - h) / 2), w = w, h = h }
end

--[[--
A control whose popover, menu or screen is open: the dotted fill with a 1 px ink border,
square, 46 by 40, centred on the control's `cell`. Drawn under the control's mark, which
is in ink so it reads on the dots. The library's top bar, the reading bars and the dots
on a row of the book list all draw it here.

@return the rect it covers, in screen px: what to refresh when it comes or goes
]]
function DesignTokens.paintOpenControl(bb, cell)
    local r = DesignTokens.openControlRect(cell)
    DesignTokens.paintActiveFill(bb, r.x, r.y, r.w, r.h)
    bb:paintBorder(r.x, r.y, r.w, r.h, DesignTokens.line(1), DesignTokens.colour.ink)
    return r
end

--[[--
The shade: the page set back behind the bars or a box. A sparse, even lattice of
black dots, one pixel in eight, anchored to the screen, so that two shades that meet
or overlap line up and painting it twice changes nothing.

Black dots only, so the panel can use its fast refresh. In night mode the dots are
paper (see @{darkening}): the letters dim and the dark ground stays as it is.
]]
function DesignTokens.paintShade(bb, x, y, w, h)
    local ink = DesignTokens.darkening()
    for row = y, y + h - 1 do
        for col = x + (-2 * row - x) % 8, x + w - 1, 8 do
            bb:paintRect(col, row, 1, 1, ink)
        end
    end
end

--[[--
Turn every pixel in a rect to black or white: for a mark drawn from an icon (the close
mark, a choose-one ring) where no grey may be, so it comes and goes on the fast
refresh. Pixels darker than light grey go to black.
]]
function DesignTokens.snapToInk(bb, x, y, w, h)
    local ink, paper = DesignTokens.colour.ink, DesignTokens.colour.paper
    for row = y, y + h - 1 do
        for col = x, x + w - 1 do
            local value = bb:getPixel(col, row):getColor8().a
            if value ~= 0x00 and value ~= 0xFF then
                bb:paintRect(col, row, 1, 1, value < 0xC0 and ink or paper)
            end
        end
    end
end

--[[--
A light rule or rail without a grey: every other pixel black, as a checkerboard.

For the hairline between rows of a list and the rail of a scroll bar, where a light
grey used to be. A 1 px rule comes out as a dotted line.
]]
function DesignTokens.paintLightRule(bb, x, y, w, h)
    for row = y, y + h - 1 do
        for col = x + (x + row) % 2, x + w - 1, 2 do
            bb:paintRect(col, row, 1, 1, DesignTokens.colour.ink)
        end
    end
end

--[[--
A chevron of two strokes, pointing up or down: the mark on the strips that turn the
page of a long menu or a long pick. Centred on `cx`, its top at `y`, `half` pixels to
each side and `t` pixels thick. Painted, not a glyph, so it holds no grey.
]]
function DesignTokens.paintChevron(bb, cx, y, half, t, up)
    for k = 0, half do
        local row = up and k or half - k
        bb:paintRect(cx - k, y + row, 1, t, DesignTokens.colour.ink)
        bb:paintRect(cx + k, y + row, 1, t, DesignTokens.colour.ink)
    end
end

return DesignTokens
