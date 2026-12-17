--[[--
A row of the Settings page (@{ui.settingspage}): one stock menu item at the page's full
width, 52 tall, the label at the left and the control at the right. The kinds are the
menus' own (@{ui.widget.menulayerrow}, `MenuLayerRow.kindOf`), and each looks as it
does there, drawn wider:

* a switch: the word On or Off (or the value the item shows while on) and the box;
* a choice of one, inside a page of choices: the ring, with a dot in the one in force;
* a select (a short choice of one, @{ui.settingsmodel}): the value in force and a
  chevron pointing down, 14 clear of the row's right end. Open, the value and the
  chevron are drawn as an open control (the dotted fill and a 1 px ink border), from a
  little before the value to the row's right end, so nothing moves;
* a row of cells: the box of cells at the right, the one in force filled;
* a row that goes deeper, or a long choice that opens a page: its value, if it has one,
  and a chevron; and a row that opens a menu of the house's in place of a stock window
  (`chevron`, the Light section's first row), a chevron too;
* a row that opens a box, an action, and a row that only says something: the value, if
  it shows one.

Under each row a dotted rule, or a 1 unit ink line where stock has a separator. A row
that is lit (at the tap, or while what it opened is up) has the dotted fill. A disabled
row is in the disabled grey.

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.settingsrow
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local MenuLayerRow = require("ui/widget/menulayerrow")
local SettingsModel = require("ui/settingsmodel")
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

local ICONS = "resources/icons/layeredmenu/"

-- As drawn at 536 x 724 (design units), x from the screen's left edge (`fromRight`: from
-- its right edge), y from the row's top. The label takes the room the controls leave.
local D = {
    h = 52, x = 20, right = fromRight(20),
    label_size = 16, label_baseline = baselineOf(15, 16),
    value_size = 14, value_baseline = baselineOf(16.5, 14), value_gap = 6, label_gap = 12,
    chevron = { size = 18, box = 12 },          -- a deeper row's "›"
    select = { half = 5, t = 1.5, clear = 14, gap = 8, open_before = 10, open_h = 30 },
    switch_box = 18, switch_gap = 8,
    ring = 16,
    cells = { box_h = 30, cell_w = 55, line = 1, word_size = 13 },
    rule = 1, separator = 1,
    fill_right = fromRight(10),
}

local SettingsRow = {}
SettingsRow.D = D

--- The row's height, in screen px.
function SettingsRow.height()
    return px(D.h)
end

--[[--
A row for `node` (`{ item, address }`): what it is and shows, read now. Fields: `node`,
`item`, `kind`, `label`, `value`, `enabled`, `checked`, `chosen` (a cells row's value in
force), `choices` (a select's), `separator`. The page sets `chevron` on a row that opens a
house menu.
]]
function SettingsRow.new(node)
    local item = node.item
    local d = SettingsModel.describe(item)
    local row = {
        node = node, item = item, kind = d.kind, label = d.label, value = d.value, choices = d.choices,
        enabled = MenuLayerRow.isEnabled(item), separator = item.separator and true or false,
    }
    if row.kind == "switch" or row.kind == "choose_one" then
        local ok, checked = pcall(function() return item.checked_func and item.checked_func() or item.checked end)
        row.checked = ok and checked and true or false
        if row.kind == "switch" then
            row.value = row.checked and (row.value or _("On")) or _("Off")
        end
    end
    if row.kind == "cells" then
        row.value = nil
        row.chosen = item.cells and item.cells.get() or nil
    end
    return row
end

--- A string that changes whenever what the row shows changes.
function SettingsRow.signature(row)
    return table.concat({ row.kind, row.label, tostring(row.value), tostring(row.enabled), tostring(row.checked),
        tostring(row.chosen) }, "\1")
end

-- A cells row's cell width (screen px).
local function cellW(row)
    return px(row.item.cells and row.item.cells.cell_w or D.cells.cell_w)
end

--- Cell `k` of a cells row at `rect`, in screen px.
function SettingsRow.cellRect(row, rect, k)
    local choices = row.item.cells and row.item.cells.choices or {}
    if k < 1 or k > #choices then return nil end
    local w = cellW(row)
    local x = px(D.right) - #choices * w + (k - 1) * w
    local h = px(D.cells.box_h)
    return Geom:new{ x = x, y = rect.y + math.floor((rect.h - h) / 2), w = w, h = h }
end

-- The select's chevron: its centre x and its left edge.
local function selectChevron()
    local s = D.select
    local half = px(s.half)
    local cx = px(D.right) - px(s.clear) - half
    return cx, cx - half
end

--- The colour of a row's value: the values' grey, the disabled grey, or ink on an open
-- select's dots (so it reads there; only its colour changes, nothing moves).
function SettingsRow.valueColour(row, open)
    if open then return colour.ink end
    return row.enabled and colour.value or colour.disabled
end

-- The value's widget, cut to `max_w`.
local function valueWidget(row, max_w, open)
    return LibraryPieces.text(row.value, face(font.italic, D.value_size), SettingsRow.valueColour(row, open),
        math.max(px(D.value_size), max_w))
end

-- The most a value may take: half the room between the label's start and the mark.
local function valueRoom(mark_left)
    return math.floor((mark_left - px(D.x)) / 2)
end

--[[--
The screen rect of a select's control at rest and open: from a little before its value
to the row's right end, `D.select.open_h` tall, on the row's middle.
]]
function SettingsRow.selectRect(row, rect)
    local _, chevron_left = selectChevron()
    local value_left = chevron_left - px(D.select.gap)
    if row.value and row.value ~= "" then
        local w = valueWidget(row, valueRoom(chevron_left))
        value_left = value_left - w:getWidth()
        w:free()
    end
    local x = value_left - px(D.select.open_before)
    local h = px(D.select.open_h)
    return Geom:new{ x = x, y = rect.y + math.floor((rect.h - h) / 2), w = px(D.right) - x, h = h }
end

--- What a point in the row falls on: "cell" and its index in a cells row, else "row".
function SettingsRow.partAt(row, rect, pos)
    if row.kind == "cells" then
        local choices = row.item.cells and row.item.cells.choices or {}
        for k = 1, #choices do
            local cell = SettingsRow.cellRect(row, rect, k)
            if pos.x >= cell.x and pos.x < cell.x + cell.w then return "cell", k end
        end
    end
    return "row"
end

--- Whether the row has a control at its right end (a touch there is the row's, not the bar's).
function SettingsRow.hasEndControl(row)
    return row.kind == "switch" or row.kind == "choose_one" or row.kind == "select" or row.kind == "cells"
end

-- A chevron of two strokes pointing down, as `DesignTokens.paintChevron` draws one, in `ink`.
local function paintDownChevron(bb, cx, y, half, t, ink)
    for k = 0, half do
        bb:paintRect(cx - k, y + half - k, 1, t, ink)
        bb:paintRect(cx + k, y + half - k, 1, t, ink)
    end
end

local function icon(name, size)
    return IconWidget:new{ file = ICONS .. name .. ".svg", width = px(size), height = px(size), alpha = true }
end

--[[--
Paint `row` in `rect`. `state`: `lit` (the dotted fill across the row), `open` (a
select drawn open), `cut` (the cut of the next row: no rule under it).
]]
function SettingsRow.paint(bb, row, rect, state)
    state = state or {}
    local disabled = not row.enabled
    local ink = disabled and colour.disabled or colour.ink
    local suffix = disabled and "-disabled" or ""
    local right = px(D.right)
    local baseline = rect.y + px(D.label_baseline)
    local value_baseline = rect.y + px(D.value_baseline)
    if state.lit then
        DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(D.fill_right) - rect.x, rect.h)
    end

    -- The right-hand end: where it starts, and what is in it.
    local mark_left = right
    if row.kind == "deeper" or row.kind == "choices" or row.chevron then
        local chevron = LibraryPieces.text("›", face(font.regular, D.chevron.size), ink)
        local box = px(D.chevron.box)
        LibraryPieces.paintAtBaseline(bb, chevron, right - box + math.floor((box - chevron:getWidth()) / 2), baseline)
        chevron:free()
        mark_left = right - box - px(D.value_gap)
    elseif row.kind == "select" then
        local cx, chevron_left = selectChevron()
        if state.open then
            local open = SettingsRow.selectRect(row, rect)
            DesignTokens.paintActiveFill(bb, open.x, open.y, open.w, open.h)
            bb:paintBorder(open.x, open.y, open.w, open.h, line(1), colour.ink)
        end
        local half, t = px(D.select.half), math.max(2, px(D.select.t))
        paintDownChevron(bb, cx, rect.y + math.floor((rect.h - half - t) / 2), half, t, ink)
        mark_left = chevron_left - px(D.select.gap)
    elseif row.kind == "switch" then
        local mark = icon((row.checked and "switch-on" or "switch-off") .. suffix, D.switch_box)
        local mx = right - px(D.switch_box)
        mark:paintTo(bb, mx, rect.y + math.floor((rect.h - px(D.switch_box)) / 2))
        mark:free()
        mark_left = mx - px(D.switch_gap)
    elseif row.kind == "choose_one" then
        local mark = icon((row.checked and "choice-on" or "choice-off") .. suffix, D.ring)
        local mx = right - px(D.ring)
        mark:paintTo(bb, mx, rect.y + math.floor((rect.h - px(D.ring)) / 2))
        mark:free()
        mark_left = mx - px(D.switch_gap)
    elseif row.kind == "cells" then
        mark_left = SettingsRow.paintCells(bb, row, rect, ink) - px(D.label_gap)
    end

    -- The value, right-aligned before the mark; then the label, cut where the value starts.
    local label_right = mark_left
    if row.value and row.value ~= "" and row.kind ~= "cells" and row.kind ~= "choose_one" then
        local value = valueWidget(row, valueRoom(mark_left), state.open)
        local vx = mark_left - value:getWidth()
        LibraryPieces.paintAtBaseline(bb, value, vx, value_baseline)
        value:free()
        label_right = vx - px(D.label_gap)
    end
    local x = px(D.x)
    local label = LibraryPieces.text(row.label or "", face(font.regular, D.label_size), ink,
        math.max(px(D.label_size), label_right - x))
    LibraryPieces.paintAtBaseline(bb, label, x, baseline)
    label:free()

    if not state.cut then
        local bottom = rect.y + rect.h
        if row.separator then
            local thick = line(D.separator)
            bb:paintRect(x, bottom - thick, right - x, thick, colour.ink)
        else
            DesignTokens.paintLightRule(bb, x, bottom - line(D.rule), right - x, line(D.rule))
        end
    end
end

-- The box of cells at the right end; returns where it starts.
function SettingsRow.paintCells(bb, row, rect, ink)
    local choices = row.item.cells and row.item.cells.choices or {}
    if #choices == 0 then return px(D.right) end
    local first, last = SettingsRow.cellRect(row, rect, 1), SettingsRow.cellRect(row, rect, #choices)
    local bx, by, bw, bh = first.x, first.y, last.x + last.w - first.x, first.h
    local weight = line(D.cells.line)
    bb:paintRect(bx, by, bw, bh, colour.paper)
    for k, choice in ipairs(choices) do
        if choice.value == row.chosen then
            local cell = SettingsRow.cellRect(row, rect, k)
            DesignTokens.paintActiveFill(bb, cell.x, cell.y, cell.w, cell.h)
        end
    end
    bb:paintBorder(bx, by, bw, bh, weight, ink)
    for k, choice in ipairs(choices) do
        local cell = SettingsRow.cellRect(row, rect, k)
        if k > 1 then bb:paintRect(cell.x, cell.y, weight, cell.h, ink) end
        local mid_x, mid_y = cell.x + math.floor((cell.w + weight) / 2), cell.y + math.floor(cell.h / 2)
        local mark = choice.mark and MenuLayerRow.MARKS[choice.mark]
        if mark then
            mark(bb, mid_x, mid_y, ink)
        elseif choice.text then
            local word = LibraryPieces.text(choice.text, face(font.regular, D.cells.word_size), ink, cell.w - 2 * px(4))
            local size = word:getSize()
            word:paintTo(bb, mid_x - math.floor(size.w / 2), mid_y - math.floor(size.h / 2))
            word:free()
        end
    end
    return bx
end

return SettingsRow
