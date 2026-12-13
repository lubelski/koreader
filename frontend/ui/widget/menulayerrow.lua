--[[--
One row of a menu layer: its kind, its state, and how it is drawn.

A row says what kind it is by what sits at its right-hand end:

* `deeper`: a chevron, with the current value before it. Opens the next layer.
* `switch`: the word On or Off, then a box with a check mark when on.
* `choose_one`: a ring, with a dot in the one in force.
* `number`: the value, then minus and plus. Changes in place.
* `dialog`: the label ends in "…"; the current value at the right.
* `action`: a label and nothing else.
* `info`: a value only; a tap does nothing.

Old menu item tables map to kinds by `MenuLayerRow.kindOf()`. An item may name its
kind outright in the optional field `row_kind`, which wins.

Fields a row reads from an item, besides the usual menu ones (`text`, `text_func`,
`enabled`, `enabled_func`, `checked`, `checked_func`, `radio`, `help_text`,
`help_text_func`, `callback`, `sub_item_table`, `sub_item_table_func`):

* `row_kind`: one of the kinds above.
* `value`, `value_func`: the current value shown at the right (any kind but action).
* `decrease_callback`, `increase_callback`: the minus and plus of a `number` row.

@module ui.widget.menulayerrow
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local TextWidget = require("ui/widget/textwidget")
local _ = require("gettext")

local px, face, baselineOf = DesignTokens.px, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

local ICONS = "resources/icons/layeredmenu/"

local MenuLayerRow = {}

MenuLayerRow.KINDS = { "deeper", "switch", "choose_one", "number", "dialog", "action", "info" }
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
}
MenuLayerRow.HEIGHT = D.h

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
function MenuLayerRow.showsInfoIcon(item, touchmenu_instance)
    return MenuLayerRow.helpOf(item, touchmenu_instance) ~= nil
end

local Row = {}
Row.__index = Row

--- A row for `item`, `width` screen pixels wide.
function MenuLayerRow.new(item, width, touchmenu_instance)
    local row = setmetatable({ item = item, w = width, h = px(D.h), owner = touchmenu_instance }, Row)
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
        self.value = self.checked and _("On") or _("Off")
    elseif self.kind == "action" or self.kind == "choose_one" then
        self.value = nil
    end
    self.value = self.value ~= nil and tostring(self.value) or nil
    self.has_info = MenuLayerRow.showsInfoIcon(item, self.owner)
    self:layout()
end

-- A string that changes whenever what the row shows changes.
function Row:signature()
    return table.concat({ self.kind, self.text, tostring(self.enabled), tostring(self.checked),
                          tostring(self.value), tostring(self.has_info) }, "\1")
end

local function text(str, text_face, colour_value, max_width)
    return TextWidget:new{ text = str, face = text_face, fgcolor = colour_value, max_width = max_width, padding = 0 }
end

local function icon(name, size_w, size_h)
    return IconWidget:new{ file = ICONS .. name .. ".svg", width = px(size_w), height = px(size_h or size_w), alpha = true }
end

function Row:layout()
    local w = self.w
    local right = w - px(D.right)
    local disabled = not self.enabled
    local ink = disabled and colour.disabled or colour.ink
    local value_colour = disabled and colour.disabled or colour.value
    local suffix = disabled and "-disabled" or ""

    -- The right-hand end: where it starts (x), and what is in it.
    local mark_left = right
    if self.kind == "deeper" then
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
    if self.mark_x and x >= self.mark_x - px(D.switch_gap) then
        return "mark"
    end
    return "row"
end

function Row:paintTo(bb, x, y)
    local baseline = y + px(D.label_baseline)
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
    if self.kind == "number" then
        local n = D.number
        at_baseline(self.number, x + self.number_x + math.floor((px(n.value_w) - self.number:getWidth()) / 2),
            y + px(n.value_baseline))
        local tap_w = px(n.tap_w)
        at_baseline(self.minus, x + self.minus_x + math.floor((tap_w - self.minus:getWidth()) / 2), y + px(n.sign_baseline))
        at_baseline(self.plus, x + self.plus_x + math.floor((tap_w - self.plus:getWidth()) / 2), y + px(n.sign_baseline))
    end
end

function Row:free()
    for _, field in ipairs({ "label", "value_widget", "chevron", "mark", "minus", "plus", "number", "info_ring", "info_i" }) do
        if self[field] then
            self[field]:free()
            self[field] = nil
        end
    end
    self.mark_x, self.mark_y = nil, nil
end

return MenuLayerRow
