--[[--
Where the new interface's modals take over from the stock screens. Each stock widget's
`init` asks here first; while the new interface is on (see @{ui.unifiedinterface}) and
the content suits a modal, the widget being built is turned into the modal instead, so
its many callers need no change: they `new` it and `show` it as before, and its
callbacks receive the same object, with `value` (and `value_index`) set as before.

* Number pickers (`SpinWidget`, `DoubleSpinWidget`) become the number modal.
* Key-value pages with few rows, all plain values, become a modal of values.
* The sort screen with few items becomes the arrange modal. (Long key-value pages and
  long sort screens become pages: see @{ui.widget.pagetakeovers}. A sort screen that
  toggles its items, or is a pick, stays stock.)

If building a modal throws, the error is logged and the stock widget is built as it
would have been.

@module ui.widget.modaltakeovers
]]

local ModalList = require("ui/widget/modallist")
local ModalNumber = require("ui/widget/modalnumber")
local UnifiedInterface = require("ui/unifiedinterface")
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

function ModalTakeovers.arrangeFits(sort)
    -- A list that also toggles its items, or is a pick, is not an arrangement the rows can show.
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

return ModalTakeovers
