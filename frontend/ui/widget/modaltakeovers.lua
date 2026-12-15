--[[--
Where the new interface's modals take over from the stock screens. Each stock widget's
`init` asks here first; while the new interface is on (see @{ui.unifiedinterface}) and
the content suits a modal, the widget being built is turned into the modal instead, so
its many callers need no change: they `new` it and `show` it as before, and its
callbacks receive the same object, with `value` (and `value_index`) set as before.

* Number pickers (`SpinWidget`, `DoubleSpinWidget`) become the number modal.
* Key-value pages with few rows, all plain values, become a modal of values.
* The sort screen with few items becomes the arrange modal.
* The date and time picker (`DateTimeWidget`) becomes the number modal with a part for
  each field it asks for (year, month, day, hour, minute, second), each with the
  field's range, step and wrap; a day follows its month and year.
* The radio-button dialog (`RadioButtonWidget`) becomes the modal's choose-one list:
  the short pick when its options fit, the long pick (with search) when they do not.

If building a modal throws, the error is logged and the stock widget is built as it
would have been.

What stays stock, and why:

* A date and time picker that a caller adds a widget to (`DateTimeWidget:addWidget`)
  other than a check button: the modal cannot show a widget it does not know. Check
  buttons (the read timer's) become switch rows under the parts.

@module ui.widget.modaltakeovers
]]

local ModalList = require("ui/widget/modallist")
local ModalNumber = require("ui/widget/modalnumber")
local UnifiedInterface = require("ui/unifiedinterface")
local T = require("ffi/util").template
local _ = require("gettext")

local ModalTakeovers = {
    -- Open choice: a key-value page or a sort list becomes a modal when it has at most
    -- this many rows (it fits without paging); longer ones stay full screen for now.
    MAX_ROWS = ModalList.MAX_ROWS,
    -- A value longer than this would be cut in a row; such pages stay full screen.
    MAX_VALUE_CHARS = 40,
    fail_for_test = nil,
}

-- Read every field through the widget's class, so its defaults survive the change of class.
local function snapshot(widget, keys)
    local f = {}
    for _, k in ipairs(keys) do f[k] = widget[k] end
    return f
end

-- Turn `widget` into a modal with `build(fields)`, or leave it be. Returns true if adopted.
local function adopt(what, widget, applies, build)
    if not UnifiedInterface.isEnabled() then return false end
    local class = getmetatable(widget)
    return UnifiedInterface.try(what, function()
        if ModalTakeovers.fail_for_test then error("made to fail by a test") end
        if not applies() then return false end
        build()
        return true
    end, function()
        setmetatable(widget, class) -- back to the stock widget, which builds as before
        return false
    end)
end

-- Number pickers ---------------------------------------------------------------------

local SPIN_FIELDS = { "title_text", "info_text", "value", "value_index", "value_table", "value_min", "value_max",
    "value_step", "value_hold_step", "precision", "wrap", "unit", "default_value", "default_text",
    "callback", "cancel_callback", "close_callback", "keep_shown_on_apply",
    "extra_text", "extra_callback", "option_text", "option_callback" }

--[[--
The buttons a stock picker passes besides cancel and OK, kept as rows above the footer:
"Use default" (from `default_value`) sets the numbers back without closing; an extra
or option button runs its callback with the current numbers, then closes unless the
picker asked to stay open.
]]
local function extraButtons(f, content_of, run_with_values)
    local buttons = {}
    if content_of.has_default then
        table.insert(buttons, { text = _("Use default"), callback = function(box) box.content:resetToDefaults() end })
    end
    for _, pair in ipairs({ { "extra_text", "extra_callback" }, { "option_text", "option_callback" } }) do
        if f[pair[1]] then
            table.insert(buttons, { text = f[pair[1]], callback = function(box)
                run_with_values(box, f[pair[2]])
                if not f.keep_shown_on_apply then box:close() end
            end })
        end
    end
    return buttons
end

function ModalTakeovers.adoptSpin(spin)
    return adopt("the number modal", spin, function() return true end, function()
        local f = snapshot(spin, SPIN_FIELDS)
        local number = {
            value = f.value_table and (f.value_index or 1) or f.value,
            min = f.value_min, max = f.value_max, step = f.value_step, hold_step = f.value_hold_step,
            default = f.default_value, default_text = f.default_text, precision = f.precision,
            unit = f.unit, value_table = f.value_table, wrap = f.wrap,
        }
        local function store(values)
            if f.value_table then
                spin.value_index = values[1]
                spin.value = f.value_table[values[1]]
            else
                spin.value = values[1]
            end
        end
        ModalNumber.new({
            title = f.title_text, subtitle = f.info_text, numbers = { number },
            extra_buttons = extraButtons(f, { has_default = f.default_value ~= nil }, function(box, callback)
                store({ box.content.numbers[1].value })
                if callback then callback(spin) end
            end),
            on_set = function(values)
                store(values)
                if f.callback then f.callback(spin) end
            end,
            on_cancel = f.cancel_callback,
            on_closed = function() if f.close_callback then f.close_callback() end end,
            keep_open = f.keep_shown_on_apply,
        }, spin)
        -- Callers that change `value` and call update() (the status bar's margins) keep working.
        spin.update = function(this)
            local n = this.content.numbers[1]
            n.value = f.value_table and (this.value_index or n.value) or this.value
            this:refresh(this.content:valueRegion(1, this:contentArea()))
        end
    end)
end

local DOUBLE_FIELDS = { "title_text", "info_text", "left_text", "left_min", "left_max", "left_value", "left_step",
    "left_hold_step", "left_precision", "left_wrap", "right_text", "right_min", "right_max", "right_value",
    "right_step", "right_hold_step", "right_precision", "right_wrap", "left_default", "right_default",
    "default_text", "unit", "callback", "cancel_callback", "close_callback", "keep_shown_on_apply",
    "extra_text", "extra_callback" }

function ModalTakeovers.adoptDoubleSpin(spin)
    return adopt("the number modal (two numbers)", spin, function() return true end, function()
        local f = snapshot(spin, DOUBLE_FIELDS)
        local function side(s)
            return {
                label = f[s .. "_text"], value = f[s .. "_value"], min = f[s .. "_min"], max = f[s .. "_max"],
                step = f[s .. "_step"] or 1, hold_step = f[s .. "_hold_step"] or 4, precision = f[s .. "_precision"],
                wrap = f[s .. "_wrap"], unit = f.unit,
                default = f.left_default and f.right_default and f[s .. "_default"] or nil,
            }
        end
        ModalNumber.new({
            title = f.title_text, subtitle = f.info_text, numbers = { side("left"), side("right") },
            extra_buttons = extraButtons(f, { has_default = f.left_default ~= nil and f.right_default ~= nil },
                function(box, callback)
                    local n = box.content.numbers
                    if callback then callback(n[1].value, n[2].value) end
                end),
            on_set = function(values)
                spin.left_value, spin.right_value = values[1], values[2]
                if f.callback then f.callback(values[1], values[2]) end
            end,
            on_cancel = f.cancel_callback,
            on_closed = function() if f.close_callback then f.close_callback() end end,
            keep_open = f.keep_shown_on_apply,
        }, spin)
    end)
end

-- Key-value pages ----------------------------------------------------------------------

--- Whether a key-value page's content suits a modal: few rows, plain short values, no links.
function ModalTakeovers.valuesFit(page)
    if page.keep_stock or page.callback_return or page.return_button or page.title_bar_left_icon or page.width
            or page.height then
        return false
    end
    local rows = 0
    for _, entry in ipairs(page.kv_pairs or {}) do
        if type(entry) == "table" then
            if entry.callback or entry.hold_callback then return false end
            local value = entry[2]
            if type(value) ~= "string" and type(value) ~= "number" and value ~= nil then return false end
            if value and #tostring(value) > ModalTakeovers.MAX_VALUE_CHARS then return false end
            rows = rows + 1
        end
    end
    return rows > 0 and rows <= ModalTakeovers.MAX_ROWS
end

function ModalTakeovers.adoptKeyValuePage(page)
    return adopt("the modal of values", page, function() return ModalTakeovers.valuesFit(page) end, function()
        local close_callback = page.close_callback
        local rows = {}
        for _, entry in ipairs(page.kv_pairs) do
            if type(entry) == "table" then
                table.insert(rows, { entry[1], entry[2], separator = entry.separator })
            elseif type(entry) == "string" and entry:sub(1, 1) == "-" and rows[#rows] then
                rows[#rows].separator = true
            end
        end
        ModalList.values({
            title = page.title, rows = rows,
            on_closed = function() if close_callback then close_callback() end end,
        }, page)
    end)
end

-- The sort screen --------------------------------------------------------------------------

-- Long key-value pages and long sort screens become pages (ui/widget/pagetakeovers). A
-- sort screen that toggles its items, or is a pick, stays stock, short or long.
function ModalTakeovers.arrangeFits(sort)
    return require("ui/widget/pagetakeovers").arrangeSuits(sort) and #sort.item_table <= ModalTakeovers.MAX_ROWS
end

function ModalTakeovers.adoptSortWidget(sort)
    return adopt("the arrange modal", sort, function() return ModalTakeovers.arrangeFits(sort) end, function()
        local callback = sort.callback
        ModalList.arrange({
            title = sort.title, items = sort.item_table,
            -- Each move applies at once: the stock screen saved with its ✓.
            on_move = function() if callback then callback() end end,
        }, sort)
    end)
end

-- Takeovers that can be given back --------------------------------------------------------

-- The raw fields of a widget, so that it can be put back as it was.
local function rawCopy(widget)
    local copy = {}
    for k, v in pairs(widget) do copy[k] = v end
    return copy
end

-- Put `widget` back as the stock widget it was, ready for the stock `init`.
local function restore(widget, copy, class)
    for k in pairs(rawCopy(widget)) do widget[k] = nil end
    for k, v in pairs(copy) do widget[k] = v end
    widget.ges_events, widget.key_events = nil, nil -- the stock init starts afresh
    setmetatable(widget, class)
    if widget._init then widget:_init() end
    widget._stock_only = true -- its own later re-inits stay stock
end

--[[--
As `adopt`, but the stock fields are kept, so that a fallback, or a caller that later
needs the stock widget (`backToStock`), gets the widget exactly as it was given.
]]
local function adoptRestoring(what, widget, applies, build)
    if widget._stock_only or not UnifiedInterface.isEnabled() then return false end
    local class = getmetatable(widget)
    local copy = rawCopy(widget)
    return UnifiedInterface.try(what, function()
        if ModalTakeovers.fail_for_test then error("made to fail by a test") end
        if not applies() then return false end
        build()
        widget._stock_copy, widget._stock_class = copy, class
        return true
    end, function()
        restore(widget, copy, class)
        return false
    end)
end

--- Give an adopted widget back to its stock class, and build it there.
function ModalTakeovers.backToStock(widget)
    if not widget._stock_copy then return false end
    restore(widget, widget._stock_copy, widget._stock_class)
    widget:init()
    return true
end

-- The date and time picker ------------------------------------------------------------

-- The stock picker's fields, in its order, with its defaults (datetimewidget.lua).
local DATE_PARTS = {
    { key = "year", min = 2021, max = 2525, hold = 4, sep = "–", group = 1 },
    { key = "month", min = 1, max = 12, hold = 3, sep = "–", group = 1 },
    { key = "day", min = 1, max = 31, hold = 3, sep = "–", group = 1 },
    { key = "hour", min = 0, max = 23, hold = 4, sep = ":", group = 2 },
    { key = "min", min = 0, max = 59, hold = 10, sep = ":", group = 2 },
    { key = "sec", min = 0, max = 59, hold = 10, sep = ":", group = 2 },
}

-- Days in `month` of `year` (the stock picker's NumberPickerWidget:getDaysInMonth).
local function daysInMonth(month, year)
    local days = ({ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 })[month] or 31
    if month == 2 and year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0) then days = 29 end
    return days
end
ModalTakeovers.daysInMonth = daysInMonth

-- Something a caller may add to the picker that the modal shows: a check button,
-- which becomes a switch row.
local function asCheck(widget)
    local CheckButton = require("ui/widget/checkbutton")
    if getmetatable(widget) ~= CheckButton or widget.radio or widget.tap_input or widget.tap_input_func then return nil end
    return {
        text = widget.text, checked = widget.checked, enabled = widget.enabled,
        on_change = function(checked)
            widget.checked = checked
            if widget.callback then widget.callback() end
        end,
    }
end

--- The parts a date and time picker asks for, by its fields: the parts, their field
-- names, and their groups (the date's, the time's).
function ModalTakeovers.dateParts(widget)
    local parts, keys, groups, index = {}, {}, {}, {}
    for _, d in ipairs(DATE_PARTS) do
        if widget[d.key] then
            table.insert(parts, {
                value = widget[d.key], min = widget[d.key .. "_min"] or d.min, max = widget[d.key .. "_max"] or d.max,
                step = (d.key == "min" and widget.min_step) or 1, hold_step = widget[d.key .. "_hold_step"] or d.hold,
                wrap = true, precision = "%02d", sep = d.sep,
            })
            table.insert(keys, d.key)
            index[d.key] = #parts
            groups[d.group] = groups[d.group] or {}
            table.insert(groups[d.group], #parts)
        end
    end
    -- A day follows its month (and its year: a leap February), as the stock picker's
    -- does; with no year, February has 28 days, as there.
    if index.day and index.month then
        local month, year, stock_max = index.month, index.year, parts[index.day].max
        parts[index.day].max_func = function(values)
            return math.min(stock_max, daysInMonth(values[month], year and values[year] or 2021))
        end
    end
    local group_list = {}
    for g = 1, 2 do
        if groups[g] then table.insert(group_list, groups[g]) end
    end
    return parts, keys, group_list
end

local DATE_FIELDS = { "title_text", "info_text", "cancel_text", "callback", "cancel_callback",
    "keep_shown_on_apply", "default_value", "default_text", "default_callback", "extra_text", "extra_callback" }

function ModalTakeovers.adoptDateTime(picker)
    return adoptRestoring("the number modal (a date or a time)", picker, function()
        return ModalTakeovers.dateParts(picker)[1] ~= nil
    end, function()
        local f = snapshot(picker, DATE_FIELDS)
        local stock_cancel_text = getmetatable(picker).cancel_text
        local parts, keys, groups = ModalTakeovers.dateParts(picker)
        local box
        local function valueOf(key)
            for i, name in ipairs(keys) do
                if name == key then return parts[i].value end
            end
        end
        local extra = {}
        if f.default_value then
            table.insert(extra, { text = f.default_text or T(_("Default value: %1"), f.default_value), callback = function()
                if f.default_callback then
                    f.default_callback({ year = valueOf("year"), month = valueOf("month"), day = valueOf("day"),
                        hour = valueOf("hour"), minute = valueOf("min"), second = valueOf("sec") })
                end
                if not f.keep_shown_on_apply then box:close() end
            end })
        end
        if f.extra_text then
            -- As in the stock picker: the caller's button, which closes the box itself if it means to.
            table.insert(extra, { text = f.extra_text, callback = function()
                if f.extra_callback then f.extra_callback(picker) end
            end })
        end
        -- A caller that renamed the stock Close button ("Disable") gave it a meaning of
        -- its own: it is a button here, and the close mark only closes.
        local cancel_is_action = f.cancel_text ~= nil and f.cancel_text ~= stock_cancel_text
        if cancel_is_action then
            table.insert(extra, { text = f.cancel_text, callback = function()
                if f.cancel_callback then f.cancel_callback(picker) end
                box:close()
            end })
        end
        box = ModalNumber.parts({
            title = f.title_text, subtitle = f.info_text, parts = parts, groups = groups, extra_buttons = extra,
            on_set = function()
                for i, key in ipairs(keys) do picker[key] = parts[i].value end
                -- The stock picker calls `self:callback(self)`.
                if f.callback then f.callback(picker, picker) end
            end,
            on_cancel = function()
                if f.cancel_callback and not cancel_is_action then f.cancel_callback(picker) end
            end,
            keep_open = f.keep_shown_on_apply,
        }, picker)
        -- What callers do with the stock picker after building it.
        picker.update = function(this, year, month, day, hour, min, sec)
            local given = { year = year, month = month, day = day, hour = hour, min = min, sec = sec }
            local values = {}
            for i, key in ipairs(keys) do values[i] = given[key] end
            this.content:setValues(values)
        end
        picker.addWidget = function(this, widget)
            local check = asCheck(widget)
            if not check then
                -- Not something the modal can show: the stock picker, with the widget.
                ModalTakeovers.backToStock(this)
                return this:addWidget(widget)
            end
            this.content.checks = this.content.checks or {}
            table.insert(this.content.checks, check)
            this:layout()
        end
        picker.getAddedWidgetAvailableWidth = function(this)
            return this.w - 2 * require("ui/designtokens").px(ModalNumber.D.parts.inset)
        end
    end)
end

-- The radio-button dialog ---------------------------------------------------------------

local RADIO_FIELDS = { "title_text", "info_text", "radio_buttons", "callback", "cancel_callback", "close_callback",
    "keep_shown_on_apply", "default_provider", "extra_text", "extra_callback" }

function ModalTakeovers.adoptRadioButtons(dialog)
    return adoptRestoring("the choose-one list", dialog, function()
        return type(dialog.radio_buttons) == "table" and dialog.radio_buttons[1] ~= nil
    end, function()
        local f = snapshot(dialog, RADIO_FIELDS)
        -- The buttons in order, row by row; the first is chosen when none is checked,
        -- as in the stock table.
        local items, current, where = {}, nil, {}
        for r, row in ipairs(f.radio_buttons) do
            for c, button in ipairs(row) do
                local id = #items + 1
                local text = button.text or ""
                if f.default_provider ~= nil and button.provider == f.default_provider then
                    text = text .. "\u{A0}\u{A0}★" -- the stock widget's mark for the default
                end
                table.insert(items, { id = id, text = text, enabled = button.enabled })
                where[id] = { button = button, row = r, col = c }
                if button.checked and not current then current = id end
            end
        end
        current = current or 1
        local box
        local function store(id)
            local w = where[id]
            dialog.provider, dialog.row, dialog.col = w.button.provider, w.row, w.col
        end
        local extra
        if f.extra_text then
            extra = { { text = f.extra_text, callback = function()
                store(box.content.chosen)
                if f.extra_callback then f.extra_callback(dialog) end
                if not f.keep_shown_on_apply then box:close() end
            end } }
        end
        box = ModalList.pick({
            title = f.title_text, subtitle = f.info_text, items = items, current = current,
            -- No search field when the options fit; the long pick, with search, when not.
            search = not ModalList.shortPickFits(#items),
            extra_buttons = extra, keep_open = f.keep_shown_on_apply,
            on_set = function(id)
                store(id)
                if f.callback then f.callback(dialog) end
            end,
            on_cancel = function() if f.cancel_callback then f.cancel_callback() end end,
            on_closed = function() if f.close_callback then f.close_callback() end end,
        }, dialog)
    end)
end

return ModalTakeovers
