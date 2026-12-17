--[[--
One row of a menu layer: its kind, its state, and how it is drawn.

A row says what kind it is by what sits at its right-hand end:

* `deeper`: a chevron, with the current value before it. Opens the next layer.
* `switch`: the word On or Off, then a box with a check mark when on. An item with a
  `value` or `value_func` shows that value in place of On while it is on.
* `choose_one`: a ring, with a dot in the one in force.
* `number`: the value, then minus and plus. Changes in place.
* `dialog`: the label ends in "…"; the current value at the right.
* `action`: a label; with `row_kind = "action"` and a `value` or `value_func`, that
  value at the right too.
* `info`: a value only; a tap does nothing.
* `slider`: a taller row, the value at the right of the label and a rail under it,
  with a knob; optionally, at the rail's right, either a stepper (one round-cornered
  box split down the middle, minus on the left and plus on the right, each press
  moving the knob to the next tick that way) or a door (a square button with a
  chevron that opens a layer with finer control). See `slider`.
* `cells`: a taller row, the label at the left and, at the right, a box of two or
  three cells, each holding a small mark or a short word. The cell in force has the
  dotted fill, and nothing else marks it. A tap on another cell sets its value at once
  and the menu stays open; a tap on the cell in force does nothing. See `cells`.

Old menu item tables map to kinds by `MenuLayerRow.kindOf()`. An item may name its
kind outright in the optional field `row_kind`, which wins.

Fields a row reads from an item, besides the usual menu ones (`text`, `text_func`,
`enabled`, `enabled_func`, `checked`, `checked_func`, `radio`, `help_text`,
`help_text_func`, `callback`, `sub_item_table`, `sub_item_table_func`):

* `row_kind`: one of the kinds above.
* `chevron`: for an `action` row that opens a place of its own (a page), the chevron a
  `deeper` row has, at the same place: a tap still runs its `callback`.
* `value`, `value_func`: the current value shown at the right (any kind but action).
* `decrease_callback`, `increase_callback`: the minus and plus of a `number` row.
* `slider`: for a `slider` row, `{ stops = n, get = function() return position end,
  set = function(position) end, snap = k (optional: a tap or drag lands on a multiple
  of k positions), stepper = true (optional: a minus and a plus, see
  `MenuLayerRow.stepPosition`), handle_step = function(direction) return handled end
  (optional: asked first on a press of minus, -1, or plus, 1; when it returns true it
  has dealt with the press and the step to the next tick is skipped; for a slider
  whose press can mean more than a move along the rail), door =
  function() return item_table end (optional: the
  layer the door opens), ticks = { positions }, long_ticks = { positions } }`.
  Positions run 0 to n - 1. A slider has a stepper or a door, not both: with both
  given, the stepper is drawn and the door is not. The layered menu draws the door
  open while its layer is open (`door_open`).
* `cells`: for a `cells` row, `{ choices = { { value = v, mark = name } or { value = v,
  text = word }, ... }, get = function() return value end, set = function(value) end }`.
  A mark is one of `MenuLayerRow.MARKS` (`list`: three short lines; `grid`: four small
  squares), drawn in ink. Optionally `cell_w`, each cell's width in design units, for
  words longer than a cell's usual 55 holds.

@module ui.widget.menulayerrow
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local TextWidget = require("ui/widget/textwidget")
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

local ICONS = "resources/icons/layeredmenu/"

local MenuLayerRow = {}

MenuLayerRow.KINDS = { "deeper", "switch", "choose_one", "number", "dialog", "action", "info", "slider", "cells" }
local KNOWN_KIND = {}
for _, kind in ipairs(MenuLayerRow.KINDS) do KNOWN_KIND[kind] = true end

-- The row, as drawn (design units). Everything at the right ends 14 from the right edge.
local D = {
    h = 40,
    label_x = 14, label_size = 15, label_baseline = baselineOf(10.5, 15),
    right = 14,
    value_size = 13, value_gap = 6, label_gap = 8,
    chevron_size = 14, chevron_box = 12,
    switch_box = 18, switch_top = 11, switch_gap = 8,
    ring = 16, ring_right = 15, ring_top = 12,
    number = { right = 3, tap_w = 34, value_w = 48, value_gap = 2, value_size = 14,
               value_baseline = baselineOf(10.5, 14), sign_size = 20, sign_baseline = baselineOf(7, 20) },
    info = { d = 14, centre_after_label = 14, top = 13, i_size = 10.5, tap_half = 20 },
    -- A slider row (the light popover, drawn 324 wide), y from the row's top.
    slider = { h = 92, left = 18, right_gap = 18, rail_y = 54, rail_h = 6,
               tick_y = 67, tick_h = 6, long_tick_h = 8, -- (75 at most, clear of the row's foot at 92)
               knob_w = 22, knob_h = 28, knob_y = 43, knob_corner = 3,
               grip_dx = { 7, 11, 15 }, grip_y = 9, grip_h = 10,
               door_w = 30, door_y = 41, door_corner = 0, door_chevron_size = 16,
               stepper_w = 60, stepper_h = 30, stepper_y = 41, stepper_corner = 6, stepper_line = 0.5, sign_size = 16,
               tap_top = 32, tap_bottom = 80 },
    -- A row of cells (the book list's View menu, drawn 250 wide): a box as tall as the
    -- slider's stepper, each cell a tap target the full height of the row.
    cells = { h = 52, cell_w = 55, box_h = 30, line = 1, word_size = 13,
              list_mark = { w = 14, h = 2, pitch = 5 }, grid_mark = { side = 6, gap = 2 } },
}
MenuLayerRow.HEIGHT = D.h
MenuLayerRow.D = D

--- A row's height, in design units.
function MenuLayerRow.heightOf(item)
    if item.row_kind == "slider" then return D.slider.h end
    if item.row_kind == "cells" then return D.cells.h end
    return D.h
end

--- The kind of row an old menu item becomes.
function MenuLayerRow.kindOf(item)
    if item.row_kind and KNOWN_KIND[item.row_kind] then
        return item.row_kind
    end
    if item.sub_item_table or item.sub_item_table_func then
        return "deeper"
    end
    if item.checked_func or item.checked ~= nil then
        return item.radio and "choose_one" or "switch"
    end
    if item.callback or item.callback_func or item.tap_input or item.tap_input_func then
        return "action"
    end
    return "info"
end

function MenuLayerRow.textOf(item)
    return item.text_func and item.text_func() or item.text or ""
end

function MenuLayerRow.isEnabled(item)
    local enabled = item.enabled
    if item.enabled_func then enabled = item.enabled_func() end
    return enabled ~= false
end

function MenuLayerRow.helpOf(item, touchmenu_instance)
    return item.help_text_func and item.help_text_func(touchmenu_instance) or item.help_text
end

-- Open choice ("How many rows get an info icon"): every row that has help text.
-- `help_text_func` is not called here: some items (the status bar's Custom text) open a
-- dialog from it, as a long-press did in the old menu, so it runs only on a tap on the icon.
function MenuLayerRow.showsInfoIcon(item, touchmenu_instance)
    return item.help_text ~= nil or item.help_text_func ~= nil
end

local Row = {}
Row.__index = Row

--- A row for `item`, `width` screen pixels wide.
function MenuLayerRow.new(item, width, touchmenu_instance)
    local row = setmetatable({ item = item, w = width, h = px(MenuLayerRow.heightOf(item)), owner = touchmenu_instance }, Row)
    row:evaluate()
    return row
end

-- Read the item's state, and lay out what the row shows.
function Row:evaluate()
    self:free()
    local item = self.item
    self.kind = MenuLayerRow.kindOf(item)
    self.enabled = MenuLayerRow.isEnabled(item)
    local text = MenuLayerRow.textOf(item)
    if self.kind == "dialog" and not (text:match("…$") or text:match("%.%.%.$")) then
        text = text .. "…"
    end
    self.text = text
    self.checked = nil
    if self.kind == "switch" or self.kind == "choose_one" then
        self.checked = item.checked_func and item.checked_func() or item.checked or false
    end
    self.value = item.value_func and item.value_func() or item.value
    if self.kind == "switch" then
        self.value = self.checked and (self.value or _("On")) or _("Off")
    elseif (self.kind == "action" and item.row_kind ~= "action") or self.kind == "choose_one" then
        self.value = nil
    end
    self.value = self.value ~= nil and tostring(self.value) or nil
    self.has_info = MenuLayerRow.showsInfoIcon(item, self.owner)
    self.position = self.kind == "slider" and item.slider and item.slider.get() or nil
    self.chosen = nil
    if self.kind == "cells" then
        self.value = nil
        self.chosen = item.cells and item.cells.get() or nil
    end
    self:layout()
end

-- A string that changes whenever what the row shows changes.
function Row:signature()
    return table.concat({ self.kind, self.text, tostring(self.enabled), tostring(self.checked),
                          tostring(self.value), tostring(self.has_info), tostring(self.position),
                          tostring(self.door_open), tostring(self.chosen) }, "\1")
end

local function text(str, text_face, colour_value, max_width)
    return TextWidget:new{ text = str, face = text_face, fgcolor = colour_value, max_width = max_width, padding = 0 }
end

local function icon(name, size_w, size_h)
    return IconWidget:new{ file = ICONS .. name .. ".svg", width = px(size_w), height = px(size_h or size_w), alpha = true }
end

-- Whether an action row asks for a deeper row's chevron (`chevron`).
local function wantsChevron(row)
    return row.item and row.item.chevron and true or false
end

function Row:layout()
    local w = self.w
    local right = w - px(D.right)
    local disabled = not self.enabled
    local ink = disabled and colour.disabled or colour.ink
    local value_colour = disabled and colour.disabled or colour.value
    -- A slider row is redrawn at every step, so it holds no grey: the panel can
    -- then draw it with its fast refresh.
    if self.kind == "slider" and not disabled then value_colour = colour.ink end
    local suffix = disabled and "-disabled" or ""

    self.label_dy, self.cells_x = nil, nil

    -- The right-hand end: where it starts (x), and what is in it.
    local mark_left = right
    if self.kind == "deeper" or (wantsChevron(self) and self.kind == "action") then
        self.chevron = text("›", face(font.regular, D.chevron_size), ink)
        mark_left = right - px(D.chevron_box) - px(D.value_gap)
    elseif self.kind == "switch" then
        self.mark = icon((self.checked and "switch-on" or "switch-off") .. suffix, D.switch_box)
        self.mark_x, self.mark_y = right - px(D.switch_box), px(D.switch_top)
        mark_left = self.mark_x - px(D.switch_gap)
    elseif self.kind == "choose_one" then
        self.mark = icon((self.checked and "choice-on" or "choice-off") .. suffix, D.ring)
        self.mark_x, self.mark_y = w - px(D.ring_right) - px(D.ring), px(D.ring_top)
        mark_left = self.mark_x
    elseif self.kind == "number" then
        local n = D.number
        self.plus_x = w - px(n.right) - px(n.tap_w)
        self.minus_x = self.plus_x - px(n.tap_w)
        self.number_x = self.minus_x - px(n.value_gap) - px(n.value_w)
        self.minus = text("−", face(font.regular, n.sign_size), ink)
        self.plus = text("+", face(font.regular, n.sign_size), ink)
        self.number = text(self.value or "", face(font.semibold, n.value_size), ink, px(n.value_w))
        mark_left = self.number_x
    elseif self.kind == "slider" then
        self:layoutSlider(ink)
    elseif self.kind == "cells" then
        mark_left = self:layoutCells(ink)
    end

    -- The label, then (if any) the info icon, then the value, right-aligned before the mark.
    local label_x = px(D.label_x)
    local info_room = self.has_info and (px(D.info.centre_after_label) + px(D.info.d) / 2) or 0
    local label_max = mark_left - px(D.label_gap) - label_x - info_room
    self.label = text(self.text, face(font.medium, D.label_size), ink, math.max(1, label_max))
    local label_end = label_x + self.label:getWidth()
    if self.has_info then
        self.info_cx = label_end + px(D.info.centre_after_label)
        self.info_ring = icon("info-ring", D.info.d)
        self.info_i = text("i", face(font.serif_bold_italic, D.info.i_size), colour.ink)
        label_end = self.info_cx + px(D.info.d) / 2
    end
    if self.value and self.kind ~= "number" then
        local value_max = mark_left - px(D.label_gap) - label_end
        if value_max > px(D.value_size) then
            self.value_widget = text(self.value, face(font.italic, D.value_size), value_colour, value_max)
            self.value_right = mark_left
        end
    end
end

-- The box of cells at the right end of a `cells` row; returns where the box starts.
function Row:layoutCells(ink)
    local c = D.cells
    local choices = self.item.cells and self.item.cells.choices or {}
    self.cells_n = #choices
    self.cells_x = self.w - px(D.right) - self.cells_n * self:cellW()
    -- A row taller than the usual: the label sits in its middle.
    self.label_dy = math.floor((px(c.h) - px(D.h)) / 2)
    self.cell_words = {}
    for k, choice in ipairs(choices) do
        if choice.text and not choice.mark then
            self.cell_words[k] = text(choice.text, face(font.regular, c.word_size), ink, self:cellW() - 2 * px(4))
        end
    end
    return self.cells_x
end

-- A cell's width in a `cells` row: the row's own `cell_w`, else the usual.
function Row:cellW()
    return px(self.item.cells and self.item.cells.cell_w or D.cells.cell_w)
end

--- Cell `k` of a `cells` row's box, relative to the row.
function Row:cellRect(k)
    if not self.cells_x or k < 1 or k > self.cells_n then return nil end
    local c = D.cells
    local box_h = px(c.box_h)
    return Geom:new{ x = self.cells_x + (k - 1) * self:cellW(), y = math.floor((self.h - box_h) / 2),
        w = self:cellW(), h = box_h }
end

-- The marks a cell can hold, each painted in ink, centred on (cx, cy), with no grey.
MenuLayerRow.MARKS = {
    -- Three short lines, one under another: a list.
    list = function(bb, cx, cy, ink)
        local m = D.cells.list_mark
        local w, h, pitch = px(m.w), line(m.h), px(m.pitch)
        for k = -1, 1 do
            bb:paintRect(cx - math.floor(w / 2), cy + k * pitch - math.floor(h / 2), w, h, ink)
        end
    end,
    -- Four small squares, two by two: a grid.
    grid = function(bb, cx, cy, ink)
        local m = D.cells.grid_mark
        local side, gap = px(m.side), px(m.gap)
        local left, top = cx - side - math.floor(gap / 2), cy - side - math.floor(gap / 2)
        for _, dx in ipairs({ 0, side + gap }) do
            for _, dy in ipairs({ 0, side + gap }) do
                bb:paintRect(left + dx, top + dy, side, side, ink)
            end
        end
    end,
}

--[[--
The position a press on a slider's stepper moves to from `position`: the nearest of
the slider's `ticks` past it in `direction` (-1 for minus, 1 for plus), or one position
that way when the slider has no ticks. Nil when there is nowhere to go (minus on the
lowest tick, plus on the highest, or past either end of the scale).
]]
function MenuLayerRow.stepPosition(slider, position, direction)
    local target
    if slider.ticks and #slider.ticks > 0 then
        for _, p in ipairs(slider.ticks) do
            if (direction > 0 and p > position and (not target or p < target))
                or (direction < 0 and p < position and (not target or p > target)) then
                target = p
            end
        end
    else
        target = position + direction
    end
    if not target or target < 0 or target > slider.stops - 1 then return nil end
    return target
end

-- The rail, the stepper or the door, and the knob of a slider row (x relative to the row).
function Row:layoutSlider(ink)
    local sl = D.slider
    local slider = self.item.slider or {}
    self.rail_x = px(sl.left)
    local rail_right = self.w - px(sl.left)
    self.door_x, self.stepper_x = nil, nil
    if slider.stepper then
        self.stepper_x = self.w - px(D.right) - px(sl.stepper_w)
        rail_right = self.stepper_x - px(sl.right_gap)
        self.minus = text("−", face(font.regular, sl.sign_size), ink)
        self.plus = text("+", face(font.regular, sl.sign_size), ink)
    elseif slider.door then
        self.door_x = self.w - px(D.right) - px(sl.door_w)
        rail_right = self.door_x - px(sl.right_gap)
        self.door_chevron = text("›", face(font.regular, sl.door_chevron_size), ink)
    end
    self.rail_w = rail_right - self.rail_x
end

-- The middle of a text widget's ink, from its top: where a glyph such as a chevron
-- actually sits, which is not the middle of its line box.
local ink_middles = {}
local function inkMiddle(widget)
    local key = widget.text .. "\1" .. tostring(widget.face and widget.face.size)
    if ink_middles[key] then return ink_middles[key] end
    local Blitbuffer = require("ffi/blitbuffer")
    local size = widget:getSize()
    local bb = Blitbuffer.new(math.max(1, size.w), math.max(1, size.h), Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    widget:paintTo(bb, 0, 0)
    local first, last
    for y = 0, size.h - 1 do
        for x = 0, size.w - 1 do
            if bb:getPixel(x, y):getColor8().a < 128 then
                first = first or y
                last = y
                break
            end
        end
    end
    bb:free()
    local middle = first and math.floor((first + last) / 2 + 0.5) or math.floor(size.h / 2)
    ink_middles[key] = middle
    return middle
end

--[[--
The y of the tip of the row's chevron, relative to the row, where it has one: the
middle of the ink of a deeper row's chevron, or of a slider door's chevron. A short
layer opened from the row has its bottom edge there. Nil for a row with no chevron.
]]
function Row:chevronTipY()
    if (self.kind == "deeper" or wantsChevron(self)) and self.chevron then
        local top = px(D.label_baseline) - self.chevron:getBaseline()
        return top + inkMiddle(self.chevron)
    end
    local door = self:doorRect()
    if door and self.door_chevron then
        local top = door.y + math.floor((door.h - self.door_chevron:getSize().h) / 2)
        return top + inkMiddle(self.door_chevron)
    end
end

--- The door's square, relative to the row.
function Row:doorRect()
    if not self.door_x then return nil end
    local sl = D.slider
    return Geom:new{ x = self.door_x, y = px(sl.door_y), w = px(sl.door_w), h = px(sl.door_w) }
end

--- The stepper's box, relative to the row; minus is its left half, plus its right.
function Row:stepperRect()
    if not self.stepper_x then return nil end
    local sl = D.slider
    return Geom:new{ x = self.stepper_x, y = px(sl.stepper_y), w = px(sl.stepper_w), h = px(sl.stepper_h) }
end

--- The slider position under `x` (relative to the row), snapped as the slider asks.
function Row:sliderPositionAt(x)
    local slider = self.item.slider
    local last = slider.stops - 1
    local fraction = math.max(0, math.min(1, (x - self.rail_x) / self.rail_w))
    local snap = slider.snap or 1
    local position = math.floor(fraction * last / snap + 0.5) * snap
    return math.max(0, math.min(last, math.floor(position + 0.5)))
end

-- The x (relative to the row) of a slider position.
function Row:sliderX(position)
    local last = math.max(1, self.item.slider.stops - 1)
    return self.rail_x + math.floor(self.rail_w * position / last + 0.5)
end

-- Where the info icon is, relative to the row, for tapping and for the tooltip.
function Row:infoIconBox()
    if not self.has_info then return nil end
    local d = px(D.info.d)
    return Geom:new{ x = math.floor(self.info_cx - d / 2), y = px(D.info.top), w = d, h = d }
end

--- Which part of the row a point (relative to the row) falls on.
function Row:partAt(x, y)
    if self.has_info and math.abs(x - self.info_cx) <= px(D.info.tap_half) then
        return "info"
    end
    if self.kind == "number" then
        if x >= self.plus_x then return "plus" end
        if x >= self.minus_x then return "minus" end
    end
    if self.kind == "cells" then
        -- A cell takes the row's whole height; left of the box is the label.
        if self.cells_x and x >= self.cells_x then
            local k = math.floor((x - self.cells_x) / self:cellW()) + 1
            if k <= self.cells_n then return "cell", k end
        end
        return "row"
    end
    if self.kind == "slider" then
        local sl = D.slider
        if y < px(sl.tap_top) or y >= px(sl.tap_bottom) then return "row" end
        if self.stepper_x and x >= self.stepper_x - px(sl.right_gap) / 2 then
            return x >= self.stepper_x + math.floor(px(sl.stepper_w) / 2) and "plus" or "minus"
        end
        if self.door_x and x >= self.door_x - px(sl.right_gap) / 2 then return "door" end
        local slack = px(sl.knob_w)
        if x >= self.rail_x - slack and x < self.rail_x + self.rail_w + slack then return "rail" end
        return "row"
    end
    if self.mark_x and x >= self.mark_x - px(D.switch_gap) then
        return "mark"
    end
    return "row"
end

function Row:paintTo(bb, x, y)
    local baseline = y + px(D.label_baseline) + (self.label_dy or 0)
    local function at_baseline(widget, wx, base)
        widget:paintTo(bb, wx, (base or baseline) - widget:getBaseline())
    end
    local right = x + self.w - px(D.right)
    at_baseline(self.label, x + px(D.label_x))
    if self.has_info then
        local box = self:infoIconBox()
        self.info_ring:paintTo(bb, x + box.x, y + box.y)
        local iw = self.info_i:getWidth()
        local ih = self.info_i:getSize().h
        self.info_i:paintTo(bb, x + box.x + math.floor((box.w - iw) / 2), y + box.y + math.floor((box.h - ih) / 2))
    end
    if self.value_widget then
        at_baseline(self.value_widget, x + self.value_right - self.value_widget:getWidth())
    end
    if self.chevron then
        local box_x = right - px(D.chevron_box)
        at_baseline(self.chevron, box_x + math.floor((px(D.chevron_box) - self.chevron:getWidth()) / 2))
    end
    if self.mark then
        self.mark:paintTo(bb, x + self.mark_x, y + self.mark_y)
    end
    if self.kind == "slider" then self:paintSlider(bb, x, y) end
    if self.kind == "cells" then self:paintCells(bb, x, y) end
    if self.kind == "number" then
        local n = D.number
        at_baseline(self.number, x + self.number_x + math.floor((px(n.value_w) - self.number:getWidth()) / 2),
            y + px(n.value_baseline))
        local tap_w = px(n.tap_w)
        at_baseline(self.minus, x + self.minus_x + math.floor((tap_w - self.minus:getWidth()) / 2), y + px(n.sign_baseline))
        at_baseline(self.plus, x + self.plus_x + math.floor((tap_w - self.plus:getWidth()) / 2), y + px(n.sign_baseline))
    end
end

-- The box of cells: the cell in force has the dotted fill; a 1 px ink line round the
-- box and between the cells; each cell's mark or word in its middle.
function Row:paintCells(bb, x, y)
    if not self.cells_x or self.cells_n == 0 then return end
    local ink = self.enabled and colour.ink or colour.disabled
    local choices = self.item.cells.choices
    local first, last = self:cellRect(1), self:cellRect(self.cells_n)
    local bx, by = x + first.x, y + first.y
    local bw, bh = last.x + last.w - first.x, first.h
    local weight = line(D.cells.line)
    bb:paintRect(bx, by, bw, bh, colour.paper)
    for k, choice in ipairs(choices) do
        local cell = self:cellRect(k)
        if choice.value == self.chosen then
            DesignTokens.paintActiveFill(bb, x + cell.x, y + cell.y, cell.w, cell.h)
        end
    end
    bb:paintBorder(bx, by, bw, bh, weight, ink)
    for k, choice in ipairs(choices) do
        local cell = self:cellRect(k)
        local cx, cy = x + cell.x, y + cell.y
        if k > 1 then bb:paintRect(cx, cy, weight, cell.h, ink) end
        local mid_x, mid_y = cx + math.floor((cell.w + weight) / 2), cy + math.floor(cell.h / 2)
        local mark = choice.mark and MenuLayerRow.MARKS[choice.mark]
        local word = self.cell_words[k]
        if mark then
            mark(bb, mid_x, mid_y, ink)
        elseif word then
            local size = word:getSize()
            word:paintTo(bb, mid_x - math.floor(size.w / 2), mid_y - math.floor(size.h / 2))
        end
    end
end

function Row:paintSlider(bb, x, y)
    local sl = D.slider
    local slider = self.item.slider
    local ink = self.enabled and colour.ink or colour.disabled
    local rail_x, rail_y, rail_h = x + self.rail_x, y + px(sl.rail_y), px(sl.rail_h)
    -- Ticks under the rail: long ones at the ends and the middle.
    local long = {}
    for _, p in ipairs(slider.long_ticks or {}) do long[p] = true end
    for _, p in ipairs(slider.ticks or {}) do
        local tx = x + self:sliderX(p)
        bb:paintRect(tx, y + px(sl.tick_y), line(1), long[p] and px(sl.long_tick_h) or px(sl.tick_h), ink)
    end
    -- The rail: a 1 px outline, solid ink up to the knob.
    local knob_cx = x + self:sliderX(self.position or 0)
    bb:paintRect(rail_x, rail_y, self.rail_w, rail_h, colour.paper)
    bb:paintBorder(rail_x, rail_y, self.rail_w, rail_h, line(1), ink)
    if knob_cx > rail_x then bb:paintRect(rail_x, rail_y, knob_cx - rail_x, rail_h, ink) end
    -- The knob: a white key with three grip lines, and no shadow (a black one would
    -- hide the ticks under it).
    local kw, kh = px(sl.knob_w), px(sl.knob_h)
    local kx, ky = knob_cx - math.floor(kw / 2), y + px(sl.knob_y)
    local corner = px(sl.knob_corner)
    bb:paintRoundedRect(kx, ky, kw, kh, colour.paper, corner)
    bb:paintBorder(kx, ky, kw, kh, line(1), ink, corner)
    for _, dx in ipairs(sl.grip_dx) do
        bb:paintRect(kx + px(dx), ky + px(sl.grip_y), line(1), px(sl.grip_h), ink)
    end
    -- The stepper: minus and plus in one box, split down the middle. Its corners are a little
    -- round and its line is a hairline, lighter than the rail and the knob beside it.
    local stepper = self:stepperRect()
    if stepper then
        local sx, sy, sw, sh = x + stepper.x, y + stepper.y, stepper.w, stepper.h
        bb:paintRect(sx, sy, sw, sh, colour.paper)
        local weight = line(sl.stepper_line)
        bb:paintBorder(sx, sy, sw, sh, weight, ink, px(sl.stepper_corner))
        local half = math.floor(sw / 2)
        bb:paintRect(sx + half, sy, weight, sh, ink)
        for k, sign in ipairs({ self.minus, self.plus }) do
            local cx = sx + (k - 1) * half
            local cw = k == 1 and half or sw - half
            sign:paintTo(bb, cx + math.floor((cw - sign:getWidth()) / 2), sy + math.floor((sh - sign:getSize().h) / 2))
        end
    end
    -- The door: a square with a chevron; open (its layer showing) it takes the dotted fill.
    local door = self:doorRect()
    if door then
        local dx, dy = x + door.x, y + door.y
        bb:paintRect(dx, dy, door.w, door.h, colour.paper)
        if self.door_open then DesignTokens.paintActiveFill(bb, dx, dy, door.w, door.h) end
        bb:paintBorder(dx, dy, door.w, door.h, line(1), ink, px(sl.door_corner))
        local chevron = self.door_chevron
        chevron:paintTo(bb, dx + math.floor((door.w - chevron:getWidth()) / 2),
            dy + math.floor((door.h - chevron:getSize().h) / 2))
    end
end

function Row:free()
    for _, field in ipairs({ "label", "value_widget", "chevron", "mark", "minus", "plus", "number", "info_ring", "info_i",
                             "door_chevron" }) do
        if self[field] then
            self[field]:free()
            self[field] = nil
        end
    end
    for _, word in pairs(self.cell_words or {}) do word:free() end
    self.cell_words = nil
    self.mark_x, self.mark_y = nil, nil
end

return MenuLayerRow
