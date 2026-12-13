--[[--
The number modal: one or two numbers, each shown large with a stepper beside it (plus
above minus, no box, as in the number row), the default and range in words at the left.
"Cancel" and "Set".

    ModalNumber.new{
        title = "Font size", subtitle = "Applies to dictionary pop-ups",
        numbers = { { value = 20, min = 10, max = 30, step = 1, hold_step = 4,
                      default = 20, precision = "%d", unit = "pt", label = nil } },
        on_set = function(values) end, on_cancel = function() end,
        extra_buttons = { { text = "Use default", callback = function(box) end } },
        keep_open = false,
    }

Sizes are the design's (round 2, Proposed B), in the table `D`.

@module ui.widget.modalnumber
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")
local ModalBox = require("ui/widget/modalbox")
local T = require("ffi/util").template
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- One stepper block, as drawn (design units, x from the box's left, y from the block's top).
local D = {
    block_h = 166,                -- one number (round 4 of the modal drawings)
    block_h_each_of_two = 144,    -- each of two numbers (not drawn: the stepper's height plus a margin)
    value = { size = 56, right = 374, baseline = baselineOf(38, 56) },
    plus = { x = 394, w = 64, size = 34, baseline = baselineOf(26, 34), tap_top = 14, tap_bottom = 76 },
    minus = { size = 34, baseline = baselineOf(82, 34), tap_bottom = 138 },
    divider = { x = 406, w = 40, y = 76 },
    words = { x = 22, size = 13, baseline = baselineOf(62, 13) },
    label = { size = 15, baseline = baselineOf(36, 15) },
    labelled_words_baseline = baselineOf(62, 13),
    value_region = { top = 14, bottom = 138 },
}

local NumberContent = {}
NumberContent.__index = NumberContent

local function formatted(n, value)
    local text
    if n.value_table then
        text = tostring(n.value_table[value] or "")
    elseif n.precision then
        local ok, s = pcall(string.format, n.precision, value)
        text = ok and s or tostring(value)
    else
        text = tostring(value)
    end
    if n.unit and n.unit ~= "" then
        text = text .. (n.unit == "°" and "" or "\u{202F}") .. n.unit
    end
    return text
end
NumberContent.formatted = formatted

--- "Default 20 · 10 to 30", or the parts of it that are known.
function NumberContent.words(n)
    local parts = {}
    if n.default ~= nil then table.insert(parts, T(_("Default %1"), n.default_text or formatted(n, n.default))) end
    local low, high = n.min, n.max
    if n.value_table then low, high = 1, #n.value_table end
    if low and high then table.insert(parts, T(_("%1 to %2"), formatted(n, low), formatted(n, high))) end
    return table.concat(parts, "  ·  ")
end

function NumberContent:blockHeight()
    return #self.numbers > 1 and px(D.block_h_each_of_two) or px(D.block_h)
end

function NumberContent:height()
    return #self.numbers * self:blockHeight()
end

function NumberContent:blockTop(i, area_y)
    return area_y + (i - 1) * self:blockHeight()
end

function NumberContent:valueRegion(i, area)
    local top = self:blockTop(i, area.y)
    return Geom:new{ x = area.x, y = top + px(D.value_region.top), w = px(D.plus.x),
        h = px(D.value_region.bottom) - px(D.value_region.top) }
end

function NumberContent:paintTo(bb, x, y)
    for i, n in ipairs(self.numbers) do
        local top = self:blockTop(i, y)
        local value = LibraryPieces.text(formatted(n, n.value), face(font.bold, D.value.size))
        LibraryPieces.paintAtBaseline(bb, value, x + px(D.value.right) - value:getWidth(), top + px(D.value.baseline))
        value:free()
        local col_x, col_w = x + px(D.plus.x), px(D.plus.w)
        local plus = LibraryPieces.text("+", face(font.regular, D.plus.size))
        LibraryPieces.paintAtBaseline(bb, plus, col_x + math.floor((col_w - plus:getWidth()) / 2), top + px(D.plus.baseline))
        plus:free()
        local minus = LibraryPieces.text("−", face(font.regular, D.minus.size))
        LibraryPieces.paintAtBaseline(bb, minus, col_x + math.floor((col_w - minus:getWidth()) / 2), top + px(D.minus.baseline))
        minus:free()
        bb:paintRect(x + px(D.divider.x), top + px(D.divider.y), px(D.divider.w), line(1), colour.rule)
        local words_baseline = D.words.baseline
        if n.label then
            local label = LibraryPieces.text(n.label, face(font.regular, D.label.size), colour.ink, px(D.value.right) - px(D.words.x) - px(90))
            LibraryPieces.paintAtBaseline(bb, label, x + px(D.words.x), top + px(D.label.baseline))
            label:free()
            words_baseline = D.labelled_words_baseline
        end
        local words = NumberContent.words(n)
        if words ~= "" then
            local w = LibraryPieces.text(words, face(font.italic, D.words.size), colour.value,
                px(D.value.right) - px(D.words.x) - px(90))
            LibraryPieces.paintAtBaseline(bb, w, x + px(D.words.x), top + px(words_baseline))
            w:free()
        end
    end
end

-- Step number `i` by `direction` (1 or -1), by `step` or the hold step.
function NumberContent:step(i, direction, hold)
    local n = self.numbers[i]
    local step = (hold and n.hold_step or n.step or 1) * direction
    local low, high = n.min, n.max
    if n.value_table then low, high, step = 1, #n.value_table, (hold and n.hold_step or 1) * direction end
    local v = n.value + step
    if n.wrap and low and high then
        if v > high then v = low elseif v < low then v = high end
    else
        if low then v = math.max(low, v) end
        if high then v = math.min(high, v) end
    end
    -- Keep float steps from drifting (0.1 + 0.2).
    if math.floor(v) ~= v then v = tonumber(string.format("%.6f", v)) end
    if v == n.value then return false end
    n.value = v
    return true
end

function NumberContent:hit(pos, area)
    for i in ipairs(self.numbers) do
        local top = self:blockTop(i, area.y)
        local col_x = area.x + px(D.plus.x)
        if pos.x >= col_x - px(16) and pos.x < col_x + px(D.plus.w) + px(16) then
            if pos.y >= top + px(D.plus.tap_top) and pos.y < top + px(D.plus.tap_bottom) then return i, 1 end
            if pos.y >= top + px(D.plus.tap_bottom) and pos.y < top + px(D.minus.tap_bottom) then return i, -1 end
        end
    end
end

function NumberContent:onTap(pos, area)
    local i, direction = self:hit(pos, area)
    if i and self:step(i, direction, false) then self.box:refresh(self:valueRegion(i, area)) end
end

-- A long-press steps by the larger step: a shortcut, since taps reach every value.
function NumberContent:onHold(pos, area)
    local i, direction = self:hit(pos, area)
    if i and self:step(i, direction, true) then self.box:refresh(self:valueRegion(i, area)) end
end

--- Set every number back to its default, refreshing only the values.
function NumberContent:resetToDefaults()
    local area = self.box:contentArea()
    for i, n in ipairs(self.numbers) do
        if n.default ~= nil and n.value ~= n.default then
            n.value = n.default
            self.box:refresh(self:valueRegion(i, area))
        end
    end
end

local ModalNumber = {}
ModalNumber.D = D
ModalNumber.Content = NumberContent

--[[--
Make a number modal. `o` holds the ModalBox fields (title, subtitle, extra_buttons...)
and `numbers` (see the module's usage), `on_set(values)`, `on_cancel()`, `keep_open`.
Returns a ModalBox ready to show. With `into`, the modal is built into that table
(an existing widget being adopted, see ui/widget/modaltakeovers).
]]
function ModalNumber.new(o, into)
    local content = setmetatable({ numbers = o.numbers }, NumberContent)
    local fields = {
        title = o.title, subtitle = o.subtitle, closing = "commit", action_text = o.action_text or _("Set"),
        extra_buttons = o.extra_buttons, content = content,
        on_action = function()
            local values = {}
            for i, n in ipairs(content.numbers) do values[i] = n.value end
            if o.on_set then o.on_set(values) end
            if o.keep_open then return false end
        end,
        on_cancel = function() if o.on_cancel then o.on_cancel() end end,
        on_closed = o.on_closed,
    }
    local box
    if into then
        for k, v in pairs(fields) do into[k] = v end
        box = setmetatable(into, ModalBox)
        box:init()
    else
        box = ModalBox:new(fields)
    end
    content.box = box
    return box
end

return ModalNumber
