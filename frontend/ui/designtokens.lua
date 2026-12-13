--[[--
Design tokens for the reading bars and layered menus: sizes, type and colours.

Every size in the design is drawn at 536 x 724, half a Kobo Clara BW. `px()` turns
a design size into screen pixels: exactly double on the Clara BW (1072 x 1448), and
scaled the way the rest of KOReader scales (Screen:scaleBySize) elsewhere.

@module ui.designtokens
]]

local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Screen = require("device").screen

local DesignTokens = {}

-- Screen:scaleBySize(1000) on the Clara BW (1072 x 1448, no DPI override).
local CLARA_BW_SCALE_PER_1000 = 1787

--- Screen pixels for a design size.
function DesignTokens.px(v)
    return math.floor(v * 2 * Screen:scaleBySize(1000) / CLARA_BW_SCALE_PER_1000 + 0.5)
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
DesignTokens.layer_shadow = { near = 2, far = 8, passes = 7, step = 0.045 }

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
lattice, one dot in four, deep enough to read as a region. Pass `line_below` when
the bar's line is under the shadow (the bottom bar), so the light row is still the
one touching it.

On a letter there is nothing darker than black to go to, so the letter's soft grey
edge is what darkens: every grey pixel in the band goes to black. The letters come
out a touch heavier, which is how they read as lying in the shadow too.

No real grey on purpose. An e-ink panel reaches any grey in several steps, which
shows as the shadow flashing black first, even for one flat light grey.
]]
function DesignTokens.paintBarShadow(bb, x, y, w, h, line_below)
    local ink = DesignTokens.colour.ink
    for i = 0, h - 1 do
        local from_line = line_below and (h - 1 - i) or i
        local first, step = (2 * from_line) % 4, 4
        if from_line == 0 then first, step = 0, 8 end
        local row = y + i
        for col = x, x + w - 1 do
            local dot = (col - x - first) % step == 0
            if dot or bb:getPixel(col, row):getColor8().a < 0xF0 then
                bb:paintRect(col, row, 1, 1, ink)
            end
        end
    end
end

return DesignTokens
