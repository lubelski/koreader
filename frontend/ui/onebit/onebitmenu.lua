--[[--
The 1-bit developer menu: a trial. ONE-BIT TRIAL.

When a layered menu opens on an e-ink panel, the page under it can flash dark first: the
menu's rectangle holds grey (soft letter edges, grey values, a dotted shadow over the
page), so the panel draws it the slow way. A rectangle of pure black and white can be
drawn the fast way (the driver's DU mode), which does not flash.

This trial draws the developer menu, and only it, with not one grey pixel, and refreshes
it the fast way, behind a switch in that menu, "1-bit menu" (`developer_one_bit_menu`,
off unless set):

* Text in PxOS's 1-bit pixel fonts (@{ui.onebit.pixelfont}): row labels in
  `LABEL_FONT`, values in `VALUE_FONT` (ink, not grey and not italic: the smaller,
  thinner font is what makes them secondary), the title in `TITLE_FONT`.
* A switch's box with a 1 screen pixel outline and a check in whole pixels, drawn here;
  a choose-one ring, the info ring and a deeper row's chevron the same way. A disabled
  row's text and marks are checkered: every other pixel of their ink.
* A solid shadow `SHADOW_DEPTH` design units deep, down and to the right, no dots.
* No caret.
* Each layer's box and shadow placed and sized so that they start and end on multiples
  of `GRID` screen pixels, the rectangle the driver rounds every refresh out to. Then
  every pixel the panel refreshes is the menu's, black or white.
* While it is open, every refresh asks for `OPEN_MODE` ("fast") where what it refreshes
  lies inside a 1-bit layer; anything that shows the page again (closing a layer) asks
  for "ui", as layered menus do. The developer menu's "Menu drawing" row changes this
  (`OneBitMenu.refresh`; MENU DRAWING TRIAL).

Built to be deleted: this folder and `resources/pixelfonts/` hold it, and every hook in
another file is marked `ONE-BIT TRIAL` (`grep -rn "ONE-BIT TRIAL"`).

@module ui.onebit.onebitmenu
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local MenuLayer = require("ui/widget/menulayer")
local MenuLayerRow = require("ui/widget/menulayerrow")
local PixelFont = require("ui/onebit/pixelfont")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Screen = require("device").screen

local px, line = DesignTokens.px, DesignTokens.line
local colour = DesignTokens.colour

local OneBitMenu = {}

-- The switch's setting.
OneBitMenu.SETTING = "developer_one_bit_menu"

-- The fonts, each one name (a file under resources/pixelfonts/, without ".txt").
OneBitMenu.LABEL_FONT = "classic/standard" -- row labels: a medium thickness, 3 px stems
OneBitMenu.VALUE_FONT = "compact/standard" -- values and other secondary text: smaller and thinner
OneBitMenu.TITLE_FONT = "compact/bold"     -- the menu's title, in capitals

-- The shadow's depth, in design units: solid black, down and to the right.
OneBitMenu.SHADOW_DEPTH = 2

-- The driver rounds every refresh rectangle out to multiples of this many screen pixels
-- (`alignment_constraint` in base/ffi/framebuffer_mxcfb.lua, the MTK Kobos).
OneBitMenu.GRID = 16

-- The refresh mode while the menu is open, for what lies inside its layers.
OneBitMenu.OPEN_MODE = "fast"

-- The layer as MenuLayer draws it (design units): the trial keeps its places.
local L = { border = 1, title_h = 26, inset = 12, hairline = 0.5, separator = 1 }

-- The check in a switch's box: its pen, in screen pixels, moved one pixel a row, so a
-- 45° stroke's rows are a pixel wider than the pen (as PxOS's Classic draws its 45°).
local CHECK_PEN = 3

-- A deeper row's chevron: each stroke's rows (the 45° row of a 3 px pen, as the check's),
-- and its half-height as a share of the label font's capitals.
local CHEVRON_ROW = 4
local CHEVRON_HALF = 0.4

--- Whether the switch is set (whatever developer mode says).
function OneBitMenu.isSet()
    return G_reader_settings:isTrue(OneBitMenu.SETTING)
end

--- Whether the developer menu is drawn in 1 bit: developer mode on and the switch set.
function OneBitMenu.isOn()
    return require("ui/developermode").isEnabled() and OneBitMenu.isSet()
end

--[[--
The developer menu's "1-bit menu" row. `holder.menu`, once set, is the menu it is in: a
tap redraws that menu at once, in its new look.
]]
function OneBitMenu.switchItem(holder)
    return {
        text = _("1-bit menu"),
        checked_func = OneBitMenu.isSet,
        callback = function()
            G_reader_settings:saveSetting(OneBitMenu.SETTING, not OneBitMenu.isSet())
            -- Written now, as developer mode's own switch does.
            G_reader_settings:flush()
            if holder and holder.menu then OneBitMenu.apply(holder.menu, OneBitMenu.isOn()) end
        end,
    }
end

local function grid() return OneBitMenu.GRID end
local function down(v) return math.floor(v / grid()) * grid() end
local function up(v) return math.ceil(v / grid()) * grid() end
local function nearest(v) return math.floor((v + grid() / 2) / grid()) * grid() end

--- The shadow's depth in screen pixels.
function OneBitMenu.shadow()
    return px(OneBitMenu.SHADOW_DEPTH)
end

--- `rect` grown out to the grid on every side, as the driver rounds it.
function OneBitMenu.snap(rect)
    local x0, y0 = down(rect.x), down(rect.y)
    local x1, y1 = up(rect.x + rect.w), up(rect.y + rect.h)
    return Geom:new{ x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

--- A 1-bit layer's box and shadow: all it draws on, and what it refreshes. No caret.
function OneBitMenu.outerRegion(layer)
    local s = OneBitMenu.shadow()
    return Geom:new{ x = layer.x, y = layer.y, w = layer.w + s, h = layer.h + s }
end

-- A layer's height grown so that its box and shadow end on the grid.
local function snapHeight(h)
    local s = OneBitMenu.shadow()
    return up(h + s) - s
end

-- An x or y kept on the grid and inside [low, high - size].
local function onGrid(v, size, low, high)
    v = nearest(v)
    if v + size > high then v = down(high - size) end
    if v < low then v = up(low) end
    return v
end

--[[--
Make `layer` of `menu` a 1-bit layer, after the layered menu has placed and fitted it
(at most `max_h` tall): no caret; its width, height and place snapped to the grid; its
own painting and region.
]]
function OneBitMenu.adopt(menu, layer, max_h)
    local s = OneBitMenu.shadow()
    local caret = layer.caret
    layer.caret = nil
    layer.one_bit = true
    layer.paintTo = OneBitMenu.paintLayer
    layer.outerRegion = OneBitMenu.outerRegion
    layer.fitTo = function(this, most)
        MenuLayer.fitTo(this, most)
        this.h = snapHeight(this.h)
    end
    local old_h = layer.h
    -- The width: box and shadow a whole number of grid cells (rows are built again at it).
    layer.w = up(layer.w + s) - s
    layer:fitTo(max_h)
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    layer.x = onGrid(layer.x, layer.w + s, 0, screen_w)
    local anchor = menu.anchor
    if caret and caret.direction == "down" and anchor then
        -- Over the control: the shadow's foot on the grid, never over the control.
        local foot = nearest(layer.y + old_h + s)
        if foot > anchor.y then foot = down(anchor.y) end
        layer.y = math.max(0, foot - s - layer.h)
    elseif caret and anchor then
        -- Under the control: the top on the grid, never over the control.
        local top = nearest(layer.y)
        if top < anchor.y + anchor.h then top = up(anchor.y + anchor.h) end
        layer.y = math.min(top, down(screen_h - layer.h - s))
    else
        layer.y = onGrid(layer.y, layer.h + s, 0, screen_h)
    end
end

--[[--
The layered menu's refresh, for a 1-bit menu: `region` grown to the grid, and "fast"
where it lies inside a 1-bit layer (the menu's own pixels, black and white), "ui" where
something closes (`kind` "close": the page shows again), where it shows anything but
the menu, or while a tooltip is up.

MENU DRAWING TRIAL: the developer menu's "Menu drawing" row applies too (the menu's
`drawing`, see @{ui.menudrawingtrial}), so each way can be tried on a rectangle with no
grey. Under "a2", "a2" in place of "fast". Under "gl16", "ui" everywhere, with the
screen's "ui" waveform held at GL16. Under "together", the first layer's refresh covers
the control that opened it (the layered menu's `refreshOpened`) and the one refresh they
merge into is sent in "fast", though the control asked for "ui". "wait" is in the
layered menu's `onShow`. "as_now" and "one_bit" are as before. "Dither menus" off
holds the screen's hardware dithering off, as for any layered menu.
]]
function OneBitMenu.refresh(menu, region, kind)
    local snapped = OneBitMenu.snap(region)
    -- MENU DRAWING TRIAL: the way this menu opened with (ui/menudrawingtrial).
    local way = menu.drawing
    -- "gl16", and "Dither menus" off: the screen is held while the menu is open.
    if not menu.closed then require("ui/menudrawingtrial").holdFor(menu) end
    if way == "gl16" then
        return UIManager:setDirty("all", "ui", snapped)
    end
    if kind == "open" and way == "together" and menu.anchor and not menu.layers[2] then
        UIManager:setDirty("all", OneBitMenu.OPEN_MODE, snapped)
        require("ui/menudrawingtrial").forceQueuedMode(snapped, OneBitMenu.OPEN_MODE)
        return
    end
    local mode = OneBitMenu.modeFor(menu, snapped, kind)
    if mode == OneBitMenu.OPEN_MODE and way == "a2" then mode = "a2" end
    UIManager:setDirty("all", mode, snapped)
end

function OneBitMenu.modeFor(menu, rect, kind)
    if kind == "close" or menu.tooltip then return "ui" end
    for _, layer in ipairs(menu.layers) do
        if layer.one_bit and layer:outerRegion():contains(rect) then
            return OneBitMenu.OPEN_MODE
        end
    end
    return "ui"
end

--[[--
Turn the 1-bit look on or off in an open menu, at once: lay its first layer out again
(closing any above it), and refresh where the old and new layers were, with "ui", since
the page shows again where the old one was.
]]
function OneBitMenu.apply(menu, on)
    if menu.closed or not menu.layers[1] then return end
    menu:closeLayersAbove(menu.layers[1])
    local old = menu.layers[1]:outerRegion()
    menu.layers[1]:free()
    menu.one_bit = on or nil
    menu:openFirstLayer()
    UIManager:setDirty("all", "ui", old:combine(menu.layers[1]:outerRegion()))
end

-- Drawing ------------------------------------------------------------------------------

local function font(name) return PixelFont.load(name) end

--[[--
The shadow: solid, down and to the right, starting `s` along each side as the stock
shadow does. The two corners it leaves (top right and bottom left) are painted paper:
they are inside the rectangle the panel refreshes, which must hold no page pixel.
]]
function OneBitMenu.paintShadow(bb, x, y, w, h)
    local s = OneBitMenu.shadow()
    local dark = DesignTokens.darkening()
    bb:paintRect(x + w, y + s, s, h, dark)
    bb:paintRect(x + s, y + h, w, s, dark)
    bb:paintRect(x + w, y, s, s, colour.paper)
    bb:paintRect(x, y + h, s, s, colour.paper)
end

-- Paint `text` in `f` with its baseline at `baseline`.
local function textAt(bb, f, x, baseline, text, pattern)
    return f:paint(bb, x, baseline - f.ascent, text, colour.ink, pattern)
end

-- A square with a 1 px outline (dotted for a disabled row), `side` px.
local function box(bb, x, y, side, enabled)
    if enabled then
        bb:paintBorder(x, y, side, side, 1, colour.ink)
        return
    end
    for k = 0, side - 1 do
        if (x + k + y) % 2 == 0 then
            bb:paintRect(x + k, y, 1, 1, colour.ink)
        end
        if (x + k + y + side - 1) % 2 == 0 then
            bb:paintRect(x + k, y + side - 1, 1, 1, colour.ink)
        end
        if (x + y + k) % 2 == 0 then
            bb:paintRect(x, y + k, 1, 1, colour.ink)
        end
        if (x + side - 1 + y + k) % 2 == 0 then
            bb:paintRect(x + side - 1, y + k, 1, 1, colour.ink)
        end
    end
end

--[[--
The check in a switch's box of `side` px at (x, y): two strokes of a square pen of
`CHECK_PEN` px moved one pixel a row, a short one down to the right and a long one up
to the right, centred in the box. Whole pixels; checkered for a disabled row.
]]
function OneBitMenu.paintCheck(bb, x, y, side, enabled)
    local t = CHECK_PEN
    local a = math.floor(side * 0.2 + 0.5)  -- the short stroke's run
    local b = math.floor(side * 0.42 + 0.5) -- the long stroke's run
    local w, h = a + b + t, b + t
    local vx = x + math.floor((side - w) / 2) + a
    local vy = y + math.floor((side - h) / 2) + b
    local function pen(px0, py0)
        if enabled then
            bb:paintRect(px0, py0, t, t, colour.ink)
            return
        end
        for row = py0, py0 + t - 1 do
            for col = px0, px0 + t - 1 do
                if (col + row) % 2 == 0 then bb:paintRect(col, row, 1, 1, colour.ink) end
            end
        end
    end
    for k = 0, a do pen(vx - k, vy - k) end
    for k = 0, b do pen(vx + k, vy - k) end
end

--[[--
A chevron pointing right, its left end at `x` and its tip on row `cy`: two strokes at
45°, `half` rows each, every row `CHEVRON_ROW` px wide. Whole pixels; checkered for a
disabled row.
]]
function OneBitMenu.paintChevron(bb, x, cy, half, enabled)
    for k = 0, half do
        for _, row in ipairs(k == half and { cy } or { cy - half + k, cy + half - k }) do
            if enabled then
                bb:paintRect(x + k, row, CHEVRON_ROW, 1, colour.ink)
            else
                for col = x + k, x + k + CHEVRON_ROW - 1 do
                    if (col + row) % 2 == 0 then bb:paintRect(col, row, 1, 1, colour.ink) end
                end
            end
        end
    end
end

-- A ring of `d` px with a 1 px line, its top left at (x, y); filled to `fill` px across
-- in its middle when given.
local function ring(bb, x, y, d, enabled, fill)
    local c = (d - 1) / 2
    local r = d / 2
    for row = 0, d - 1 do
        for col = 0, d - 1 do
            local dist = math.sqrt((col - c) ^ 2 + (row - c) ^ 2)
            local on = dist <= r - 0.5 and dist > r - 1.5
            if fill and dist <= fill / 2 then on = true end
            if on and (enabled or (x + col + y + row) % 2 == 0) then
                bb:paintRect(x + col, y + row, 1, 1, colour.ink)
            end
        end
    end
end

-- The kinds of row this trial draws itself; any other is drawn by the stock row and
-- then turned to black and white.
local DRAWN = { switch = true, choose_one = true, deeper = true, action = true, dialog = true, info = true }

--- Paint row `row` of a 1-bit layer with its top left at (x, y).
function OneBitMenu.paintRow(row, bb, x, y)
    if not DRAWN[row.kind] then
        row:paintTo(bb, x, y)
        DesignTokens.snapToInk(bb, x, y, row.w, row.h)
        return
    end
    local D = MenuLayerRow.D
    local enabled = row.enabled
    local pattern = not enabled and "checker" or nil
    local label_font, value_font = font(OneBitMenu.LABEL_FONT), font(OneBitMenu.VALUE_FONT)
    local baseline = y + px(D.label_baseline)
    local right = x + row.w - px(D.right)

    -- The right-hand end, as the stock row lays it out.
    local mark_left = right
    if row.kind == "deeper" then
        mark_left = right - px(D.chevron_box) - px(D.value_gap)
        -- Its tip where the stock chevron's ink has its middle, which a layer opened from
        -- the row lines up with.
        local half = math.floor(label_font.caps * CHEVRON_HALF + 0.5)
        local cw = half + CHEVRON_ROW
        local cx = right - px(D.chevron_box) + math.floor((px(D.chevron_box) - cw) / 2)
        local tip = row:chevronTipY()
        OneBitMenu.paintChevron(bb, cx, tip and y + tip or baseline - math.floor(label_font.caps / 2), half, enabled)
    elseif row.kind == "switch" then
        local side = px(D.switch_box)
        local bx, by = right - side, y + px(D.switch_top)
        box(bb, bx, by, side, enabled)
        if row.checked then OneBitMenu.paintCheck(bb, bx, by, side, enabled) end
        mark_left = bx - px(D.switch_gap)
    elseif row.kind == "choose_one" then
        local d = px(D.ring)
        local rx = x + row.w - px(D.ring_right) - d
        ring(bb, rx, y + px(D.ring_top), d, enabled, row.checked and math.floor(d / 2) or nil)
        mark_left = rx
    end

    -- The label, then the info ring, then the value set flush right before the mark.
    local label_x = x + px(D.label_x)
    local info_room = row.has_info and (px(D.info.centre_after_label) + px(D.info.d) / 2) or 0
    local label = label_font:fit(row.text, math.max(1, mark_left - px(D.label_gap) - label_x - info_room))
    local label_end = label_x + label_font:inkWidth(label)
    textAt(bb, label_font, label_x, baseline, label, pattern)
    if row.has_info then
        local d = px(D.info.d)
        local cx = label_end + px(D.info.centre_after_label)
        local top = y + px(D.info.top)
        ring(bb, math.floor(cx - d / 2), top, d, true)
        local i_font = font(OneBitMenu.TITLE_FONT)
        local iw = i_font:inkWidth("i")
        -- The i's capitals' height centred in the ring.
        local i_top = top + math.floor((d - i_font.caps) / 2) - (i_font.ascent - i_font.caps)
        i_font:paint(bb, math.floor(cx - iw / 2), i_top, "i", colour.ink)
        label_end = cx + d / 2
    end
    if row.value then
        local room = mark_left - px(D.label_gap) - label_end
        if room > px(D.value_size) then
            local value = value_font:fit(row.value, room)
            textAt(bb, value_font, mark_left - value_font:inkWidth(value), baseline, value, pattern)
        end
    end
end

--[[--
Paint a 1-bit layer (it replaces MenuLayer's paintTo on the layer): the shadow, the
box with its border, the title in capitals, the fills and rules as MenuLayer draws them,
the rows, and the strips of a paged layer. No caret.
]]
function OneBitMenu.paintLayer(layer, bb)
    local x, y, w, h = layer.x, layer.y, layer.w, layer.h
    local bw = line(L.border)
    OneBitMenu.paintShadow(bb, x, y, w, h)
    bb:paintRect(x, y, w, h, colour.paper)
    bb:paintBorder(x, y, w, h, bw, colour.ink)

    -- Title: capitals, centred, their middle on the band's middle.
    local title_font = font(OneBitMenu.TITLE_FONT)
    local band = px(L.title_h)
    local title = title_font:fit((layer.title or ""):upper(), w - 2 * px(L.inset))
    local cap_top = y + math.floor((band - title_font.caps) / 2)
    title_font:paint(bb, x + math.floor((w - title_font:inkWidth(title)) / 2),
        cap_top - (title_font.ascent - title_font.caps), title, colour.ink)
    bb:paintRect(x + bw, y + band, w - 2 * bw, line(1), colour.ink)

    -- Rows: the fill of an open or chosen row, the rules between rows, then the rows.
    local first = layer:firstIndex()
    local last = math.min(#layer.item_table, first + layer.per_page - 1)
    for i = first, last do
        if layer:isFilled(i) then
            local rect = layer:rowRect(i)
            DesignTokens.paintActiveFill(bb, x + bw, rect.y, w - 2 * bw, rect.h)
        end
    end
    local inset = px(L.inset)
    for i = first + 1, last do
        if not layer:isFilled(i) and not layer:isFilled(i - 1) then
            local rect = layer:rowRect(i)
            local thick = layer.item_table[i - 1].separator and line(L.separator) or line(L.hairline)
            bb:paintRect(x + inset, rect.y, w - 2 * inset, thick, colour.ink)
        end
    end
    for i = first, last do
        OneBitMenu.paintRow(layer.rows[i], bb, x, layer:rowRect(i).y)
    end
    if layer.paged then layer:paintPager(bb) end
end

return OneBitMenu
