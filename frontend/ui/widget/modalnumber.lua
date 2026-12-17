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

`ModalNumber.parts{...}` holds a part for each field of a date, a time or a duration
(see there): a column per part, plus above the value and minus below it.

Sizes are the design's (round 2, Proposed B), in the table `D`.

@module ui.widget.modalnumber
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")
local MenuLayerRow = require("ui/widget/menulayerrow")
local ModalBox = require("ui/widget/modalbox")
local T = require("ffi/util").template
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- One stepper block, as drawn (design units, x from the box's left, y from the block's top).
-- x from the box's left edge, or `fromRight` from its right edge: the value, the plus and
-- minus column and the divider stand at the box's right, the words take the room left.
local D = {
    block_h = 166,                -- one number (round 4 of the modal drawings)
    block_h_each_of_two = 144,    -- each of two numbers (not drawn: the stepper's height plus a margin)
    value = { size = 56, right = fromRight(106), baseline = baselineOf(38, 56) },
    plus = { x = fromRight(86), w = 64, size = 34, baseline = baselineOf(26, 34), tap_top = 14, tap_bottom = 76 },
    minus = { size = 34, baseline = baselineOf(82, 34), tap_bottom = 138 },
    divider = { x = fromRight(74), w = 40, y = 76 },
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
    return Geom:new{ x = area.x, y = top + px(D.value_region.top), w = px(D.plus.x, area.w),
        h = px(D.value_region.bottom) - px(D.value_region.top) }
end

function NumberContent:paintTo(bb, x, y, w)
    local value_right, plus_x = px(D.value.right, w), px(D.plus.x, w)
    for i, n in ipairs(self.numbers) do
        local top = self:blockTop(i, y)
        local value = LibraryPieces.text(formatted(n, n.value), face(font.bold, D.value.size))
        LibraryPieces.paintAtBaseline(bb, value, x + value_right - value:getWidth(), top + px(D.value.baseline))
        value:free()
        local col_x, col_w = x + plus_x, px(D.plus.w)
        local plus = LibraryPieces.text("+", face(font.regular, D.plus.size))
        LibraryPieces.paintAtBaseline(bb, plus, col_x + math.floor((col_w - plus:getWidth()) / 2), top + px(D.plus.baseline))
        plus:free()
        local minus = LibraryPieces.text("−", face(font.regular, D.minus.size))
        LibraryPieces.paintAtBaseline(bb, minus, col_x + math.floor((col_w - minus:getWidth()) / 2), top + px(D.minus.baseline))
        minus:free()
        bb:paintRect(x + px(D.divider.x, w), top + px(D.divider.y), px(D.divider.w), line(1), colour.rule)
        local words_baseline = D.words.baseline
        if n.label then
            local label = LibraryPieces.text(n.label, face(font.regular, D.label.size), colour.ink,
                value_right - px(D.words.x) - px(90))
            LibraryPieces.paintAtBaseline(bb, label, x + px(D.words.x), top + px(D.label.baseline))
            label:free()
            words_baseline = D.labelled_words_baseline
        end
        local words = NumberContent.words(n)
        if words ~= "" then
            local words_text = LibraryPieces.text(words, face(font.italic, D.words.size), colour.value,
                value_right - px(D.words.x) - px(90))
            LibraryPieces.paintAtBaseline(bb, words_text, x + px(D.words.x), top + px(words_baseline))
            words_text:free()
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
        local col_x = area.x + px(D.plus.x, area.w)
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

-- Parts: a number for each field of a date, a time or a duration ----------------------

--[[--
A row of parts, each a column: plus above the value, minus below it, in the number
box's type and signs (no boxes). Between two parts in a row, the part's separator
("–" in a date, ":" in a time). Parts are given in groups (a date, a time): all the
groups share one row when they fit the box, and each group takes a row of its own when
they do not, so the type never shrinks. Each part keeps room for its widest value, so
nothing moves as a value changes.

Under the rows, optional switch rows (`checks`), the menus' switch row kind.

    part = { value = 12, min = 1, max = 12, step = 1, hold_step = 3, wrap = true,
             precision = "%02d", sep = "–",
             max_func = function(values) return 31 end } -- optional: a range that
             -- follows the other parts (a day follows its month); values by index
]]
local P = {
    row_h = 160,                                  -- one row of parts
    value = { size = 56, baseline = baselineOf(50, 56), top = 56, bottom = 120 },
    plus = { size = 34, baseline = baselineOf(13, 34), tap_top = 0 },
    minus = { size = 34, baseline = baselineOf(111, 34), tap_bottom = 160 },
    min_w = 64,                                   -- a part is never narrower than the stepper
    sep_gap = 16,                                 -- room each side of a separator
    gap = 32,                                     -- between parts with no separator
    top_pad = 4, bottom_pad = 8,
    inset = 22,                                   -- the box's contents inset, for checks
    check_h = 40,
}
D.parts = P

local PartsContent = {}
PartsContent.__index = PartsContent

local function partText(part, value)
    if part.precision then
        local ok, s = pcall(string.format, part.precision, value)
        if ok then return s end
    end
    return tostring(value)
end

function PartsContent:values()
    local values = {}
    for i, part in ipairs(self.parts) do values[i] = part.value end
    return values
end

function PartsContent:rangeOf(i)
    local part = self.parts[i]
    local high = part.max
    if part.max_func then high = part.max_func(self:values()) or high end
    return part.min, high
end

-- The widest a part's value can be, and a separator's room, in screen pixels.
function PartsContent:measure()
    if self.widths then return end
    local value_face = face(font.bold, P.value.size)
    self.widths, self.sep_w = {}, {}
    for i, part in ipairs(self.parts) do
        local w = px(P.min_w)
        for _, v in ipairs({ part.min, part.max, part.value }) do
            if v ~= nil then w = math.max(w, LibraryPieces.widthOf(partText(part, v), value_face)) end
        end
        self.widths[i] = w
        if part.sep then
            self.sep_w[i] = LibraryPieces.widthOf(part.sep, value_face) + 2 * px(P.sep_gap)
        else
            self.sep_w[i] = px(P.gap)
        end
    end
end

-- How wide a run of parts is when laid in one row.
function PartsContent:rowWidth(indexes)
    local w = 0
    for k, i in ipairs(indexes) do
        if k > 1 then w = w + self.sep_w[i] end
        w = w + self.widths[i]
    end
    return w
end

--- Lay the parts in rows for a box `w` wide: one row if every group fits, else a row a group.
function PartsContent:layoutRows(w)
    if self.rows_w == w then return end
    self:measure()
    self.rows_w = w
    local all = {}
    for _, group in ipairs(self.groups) do
        for _, i in ipairs(group) do table.insert(all, i) end
    end
    local room = w - 2 * px(P.inset)
    if self:rowWidth(all) <= room or #self.groups < 2 then
        self.rows = { all }
    else
        self.rows = self.groups
    end
    -- Each part's column, from the box's left: every row is centred.
    self.columns = {}
    for r, indexes in ipairs(self.rows) do
        local x = math.floor((w - self:rowWidth(indexes)) / 2)
        for k, i in ipairs(indexes) do
            local c = { row = r, w = self.widths[i] }
            if k > 1 then
                c.sep_x = x
                x = x + self.sep_w[i]
            end
            c.x = x
            x = x + self.widths[i]
            -- The part's tap targets reach halfway into the room on each side.
            local before = k > 1 and math.floor(self.sep_w[i] / 2) or px(P.gap)
            local after_i = indexes[k + 1]
            local after = after_i and (self.sep_w[after_i] - math.floor(self.sep_w[after_i] / 2)) or px(P.gap)
            c.tap_x, c.tap_w = c.x - before, c.w + before + after
            self.columns[i] = c
        end
    end
end

function PartsContent:partsHeight()
    return px(P.top_pad) + #self.rows * px(P.row_h) + px(P.bottom_pad)
end

function PartsContent:height(w)
    self.w = w
    self:layoutRows(w)
    return self:partsHeight() + #(self.checks or {}) * px(P.check_h)
end

-- The part's column on the screen, the rows' top at `area_y`.
function PartsContent:columnRect(i, area)
    local c = self.columns[i]
    local top = area.y + px(P.top_pad) + (c.row - 1) * px(P.row_h)
    return c, top
end

--- Where part `i`'s value is drawn: the region a step repaints.
function PartsContent:valueRegion(i, area)
    local c, top = self:columnRect(i, area)
    return Geom:new{ x = area.x + c.x, y = top + px(P.value.top), w = c.w, h = px(P.value.bottom) - px(P.value.top) }
end

function PartsContent:checkRect(k, area)
    local y = area.y + self:partsHeight() + (k - 1) * px(P.check_h)
    return Geom:new{ x = area.x + line(1), y = y, w = area.w - 2 * line(1), h = px(P.check_h) }
end

function PartsContent:paintTo(bb, x, y, w)
    self:layoutRows(w)
    local value_face, sign_face = face(font.bold, P.value.size), face(font.regular, P.plus.size)
    for i, part in ipairs(self.parts) do
        local c = self.columns[i]
        local top = y + px(P.top_pad) + (c.row - 1) * px(P.row_h)
        local cx = x + c.x + math.floor(c.w / 2)
        local value = LibraryPieces.text(partText(part, part.value), value_face)
        LibraryPieces.paintAtBaseline(bb, value, cx - math.floor(value:getWidth() / 2), top + px(P.value.baseline))
        value:free()
        if c.sep_x then
            local sep = LibraryPieces.text(part.sep, value_face)
            LibraryPieces.paintAtBaseline(bb, sep, x + c.sep_x + px(P.sep_gap), top + px(P.value.baseline))
            sep:free()
        end
        local plus = LibraryPieces.text("+", sign_face)
        LibraryPieces.paintAtBaseline(bb, plus, cx - math.floor(plus:getWidth() / 2), top + px(P.plus.baseline))
        plus:free()
        local minus = LibraryPieces.text("−", face(font.regular, P.minus.size))
        LibraryPieces.paintAtBaseline(bb, minus, cx - math.floor(minus:getWidth() / 2), top + px(P.minus.baseline))
        minus:free()
    end
    self:freeCheckRows()
    self.check_rows = {}
    local area = Geom:new{ x = x, y = y, w = w, h = 0 }
    for k, check in ipairs(self.checks or {}) do
        local rect = self:checkRect(k, area)
        bb:paintRect(x + px(P.inset), rect.y, w - 2 * px(P.inset), line(0.5), colour.ink)
        local row = MenuLayerRow.new({ text = check.text, checked = check.checked and true or false,
            enabled = check.enabled ~= false, callback = function() end }, w - 2 * (px(P.inset) - px(14)))
        self.check_rows[k] = row
        row:paintTo(bb, x + px(P.inset) - px(14), rect.y)
    end
end

-- Which part a tap is on, and which way: plus (1) above the value, minus (-1) below.
function PartsContent:hit(pos, area)
    for i in ipairs(self.parts) do
        local c, top = self:columnRect(i, area)
        if pos.x >= area.x + c.tap_x and pos.x < area.x + c.tap_x + c.tap_w then
            if pos.y >= top + px(P.plus.tap_top) and pos.y < top + px(P.value.top) then return i, 1 end
            if pos.y >= top + px(P.value.bottom) and pos.y < top + px(P.minus.tap_bottom) then return i, -1 end
        end
    end
end

--- Bring every part back inside its range (a day past the end of a shorter month);
-- returns the parts that changed.
function PartsContent:clampAll()
    local changed = {}
    for i, part in ipairs(self.parts) do
        local low, high = self:rangeOf(i)
        local v = part.value
        if high and v > high then v = high end
        if low and v < low then v = low end
        if v ~= part.value then
            part.value = v
            table.insert(changed, i)
        end
    end
    return changed
end

--- Step part `i` by `direction` (1 or -1), by its step or its hold step, wrapping or
-- stopping at its ends. Returns the parts whose values changed.
function PartsContent:step(i, direction, hold)
    local part = self.parts[i]
    local low, high = self:rangeOf(i)
    local v = part.value + (hold and part.hold_step or part.step or 1) * direction
    if part.wrap and low and high then
        if v > high then v = low elseif v < low then v = high end
    else
        if low then v = math.max(low, v) end
        if high then v = math.min(high, v) end
    end
    if v == part.value then return {} end
    part.value = v
    local changed = { i }
    for _, j in ipairs(self:clampAll()) do
        if j ~= i then table.insert(changed, j) end
    end
    return changed
end

function PartsContent:repaintParts(changed, area)
    for _, i in ipairs(changed) do self.box:refresh(self:valueRegion(i, area)) end
end

function PartsContent:press(pos, area, hold)
    local i, direction = self:hit(pos, area)
    if i then
        self:repaintParts(self:step(i, direction, hold), area)
        return
    end
    if hold then return end
    for k, check in ipairs(self.checks or {}) do
        if self:checkRect(k, area):contains(pos) then
            if check.enabled ~= false then
                check.checked = not check.checked
                if check.on_change then check.on_change(check.checked) end
                self.box:refresh(self:checkRect(k, area))
            end
            return
        end
    end
end

function PartsContent:onTap(pos, area) self:press(pos, area, false) end
-- A long-press steps by the larger step: a shortcut, since taps reach every value.
function PartsContent:onHold(pos, area) self:press(pos, area, true) end

--- Set parts to `values` (by index; nil leaves a part alone), and repaint them.
function PartsContent:setValues(values)
    local changed = {}
    for i, part in ipairs(self.parts) do
        if values[i] ~= nil and values[i] ~= part.value then
            part.value = values[i]
            table.insert(changed, i)
        end
    end
    for _, j in ipairs(self:clampAll()) do table.insert(changed, j) end
    if self.box and self.box.content_h then self:repaintParts(changed, self.box:contentArea()) end
end

function PartsContent:freeCheckRows()
    for _, row in pairs(self.check_rows or {}) do row:free() end
    self.check_rows = nil
end

function PartsContent:free()
    self:freeCheckRows()
end

local ModalNumber = {}
ModalNumber.D = D
ModalNumber.Content = NumberContent
ModalNumber.PartsContent = PartsContent

--[[--
Make a box of parts (a date, a time, a duration): `parts`, `groups` (lists of part
indexes, laid in one row when they fit, else a row each), `checks` (optional switch
rows: `{ text, checked, enabled, on_change = function(checked) end }`), and the
number box's `title`, `subtitle`, `extra_buttons`, `on_set(values)`, `on_cancel()`,
`on_closed`, `keep_open`, `action_text`. With `into`, built into that table.
]]
function ModalNumber.parts(o, into)
    local groups = o.groups
    if not groups then
        groups = { {} }
        for i in ipairs(o.parts) do groups[1][i] = i end
    end
    local content = setmetatable({ parts = o.parts, groups = groups, checks = o.checks }, PartsContent)
    content:clampAll()
    local fields = {
        title = o.title, subtitle = o.subtitle, closing = "commit", action_text = o.action_text or _("Set"),
        extra_buttons = o.extra_buttons, content = content,
        on_action = function()
            if o.on_set then o.on_set(content:values()) end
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
