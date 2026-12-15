--[[--
Small pieces the library screens share: the progress meter, a book's cover in a box,
and text placed by its baseline. Sizes are design units (see @{ui.designtokens}).

@module ui.widget.librarypieces
]]

local DesignTokens = require("ui/designtokens")
local ImageWidget = require("ui/widget/imagewidget")
local TextWidget = require("ui/widget/textwidget")

local px, line = DesignTokens.px, DesignTokens.line
local colour = DesignTokens.colour

local LibraryPieces = {}

-- The progress meter, as drawn: a hairline track, a fill up to the place, a mark at it.
LibraryPieces.METER = { track_h = 1, fill_h = 2, mark_w = 4, mark_h = 6 }

--[[--
Paint a progress meter `w` screen px wide whose track's centre line is at `y`.
`fraction` is 0..1. The track is mark grey; the fill and the mark are ink.
]]
function LibraryPieces.paintMeter(bb, x, y, w, fraction)
    local m = LibraryPieces.METER
    fraction = math.max(0, math.min(1, fraction or 0))
    local track_h, fill_h = line(m.track_h), line(m.fill_h)
    bb:paintRect(x, y - math.floor(track_h / 2), w, track_h, colour.mark)
    local here = x + math.floor(w * fraction + 0.5)
    if here > x then
        bb:paintRect(x, y - math.floor(fill_h / 2), here - x, fill_h, colour.ink)
    end
    local mark_w, mark_h = px(m.mark_w), px(m.mark_h)
    local mark_x = math.max(x, math.min(x + w - mark_w, here - math.floor(mark_w / 2)))
    bb:paintRect(mark_x, y - math.floor(mark_h / 2), mark_w, mark_h, colour.ink)
end

--- A text widget, with no padding, for painting by baseline.
function LibraryPieces.text(str, face, fgcolor, max_width)
    return TextWidget:new{ text = str or "", face = face, fgcolor = fgcolor or colour.ink, max_width = max_width, padding = 0 }
end

--- Paint `widget` so that its baseline sits at `baseline_y`.
function LibraryPieces.paintAtBaseline(bb, widget, x, baseline_y)
    widget:paintTo(bb, x, baseline_y - widget:getBaseline())
end

--- Width of `str` in `face`.
function LibraryPieces.widthOf(str, face)
    local widget = LibraryPieces.text(str, face)
    local w = widget:getWidth()
    widget:free()
    return w
end

--[[--
A cover in a box: the image fills the box (cropped from the centre), with a 1 px ink
border. Without an image, a placeholder card. Returns an object with `paintTo(bb, x, y)`
and `free()`. The caller keeps ownership of `cover_bb`.

`edges` (optional) gives the border's width on each side in screen px, `{ left, top,
right, bottom }`, for a border that is not the same all round (the grid's covers have a
spine at the left).
]]
function LibraryPieces.coverBox(cover_bb, w, h, edges)
    local box = { w = w, h = h }
    local border = line(1)
    edges = edges or { left = border, top = border, right = border, bottom = border }
    if cover_bb then
        local inner_w, inner_h = w - edges.left - edges.right, h - edges.top - edges.bottom
        local iw, ih = cover_bb:getWidth(), cover_bb:getHeight()
        box.image = ImageWidget:new{
            image = cover_bb,
            image_disposable = false,
            width = inner_w,
            height = inner_h,
            scale_factor = math.max(inner_w / iw, inner_h / ih),
        }
    end
    function box.paintTo(_, bb, x, y)
        if box.image then
            box.image:paintTo(bb, x + edges.left, y + edges.top)
        else
            bb:paintRect(x, y, w, h, colour.placeholder)
        end
        bb:paintRect(x, y, w, edges.top, colour.ink)
        bb:paintRect(x, y + h - edges.bottom, w, edges.bottom, colour.ink)
        bb:paintRect(x, y, edges.left, h, colour.ink)
        bb:paintRect(x + w - edges.right, y, edges.right, h, colour.ink)
    end
    function box.free()
        if box.image then box.image:free() end
        box.image = nil
    end
    return box
end

return LibraryPieces
