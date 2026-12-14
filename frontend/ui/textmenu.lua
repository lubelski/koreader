--[[--
The Text menu: what "Aa" in the reading bars opens for a reflowable book, with the new
interface on (see @{ui.unifiedinterface}). It takes the place of the stock bottom
panel there. Fixed-layout files (PDF, DjVu, comics) keep the stock panel, and with the
interface off nothing changes.

A layered menu (@{ui.widget.layeredmenu}) anchored on "Aa":

* Font: the font in use; opens the font list (ReaderFont's own list) as choose-one rows.
* Size: a rail that lands on whole sizes.
* Margins: one stop per stock preset of the left and right margins.
* Line spacing: a rail that lands on the stock presets.

Each of these, and Weight and Contrast, has a door at its rail's end: a layer with the
value a fine step at a time (the stock panel's own step), "Back to the default" and
"Make this the default" (what a long press did in the stock panel). Margins' door has
Left and Right on their own.
* More font styling: Weight and Contrast (one stop per stock value), the book's own
  fonts, and Rendering (hinting, kerning, render mode, zoom, image scaling).
* Page layout: Justify, Paragraph indent and Paragraph gap (the book's own, none,
  small, large), Word spacing, Top and bottom margins, the book's own styles, and Page
  (rotation, two columns, view mode).

Every control drives the setting the stock panel drives, the same way the panel does
(@{ui.widget.configdialog}): a `ConfigChange` event with the option's value, which the
book's settings keep, then the option's own event with its argument. Defaults, saving
per book and the panel itself are untouched. Justify, paragraph indent and paragraph
gap drive the stock style tweaks, through ReaderStyleTweak.

@module ui.textmenu
]]

local CreOptions = require("ui/data/creoptions")
local Event = require("ui/event")
local _ = require("gettext")
local C_ = _.pgettext

local TextMenu = {}

-- Size: the stock fine-tune step (half a point), between the stock presets' ends.
local SIZE_STEP = 0.5
-- Line spacing: the stock presets' step, and a minus and plus of 1%.
local LINE_SPACING_STEP = 1

local PRESET_NAMES = { C_("Margins", "Small"), C_("Margins", "Medium"), C_("Margins", "Large"),
    C_("Margins", "X-large"), C_("Margins", "XX-large"), C_("Margins", "XXX-large"),
    C_("Margins", "Huge"), C_("Margins", "X-huge"), C_("Margins", "XX-huge") }

--- The stock option called `name` (frontend/ui/data/creoptions.lua).
function TextMenu.option(name)
    for _, panel in ipairs(CreOptions) do
        for _, option in ipairs(panel.options or {}) do
            if option.name == name then return option end
        end
    end
end

local function same(a, b)
    if type(a) == "table" and type(b) == "table" then
        if #a ~= #b then return false end
        for i = 1, #a do if a[i] ~= b[i] then return false end end
        return true
    end
    return a == b
end

local function indexOf(values, value)
    for i, v in ipairs(values or {}) do
        if same(v, value) then return i end
    end
end

local function configurable(ui)
    return ui.document.configurable
end

--- The option's value in force for this book.
function TextMenu.current(ui, name)
    local option = TextMenu.option(name)
    if option and option.current_func then
        local value = option.current_func()
        if value ~= nil then return value end
    end
    local value = configurable(ui)[name]
    if value == nil and option then value = option.default_value end
    return value
end

--[[--
Set option `name` to `value` the way the stock panel does: a `ConfigChange` (so the
book's settings keep it), then the option's event with its argument (`args` at the
value's place when the value is a preset, else the value itself, as the panel's
fine-tune and "more" paths do). `event_name` names another event (as the panel's
"more" paths do), or is false for none. The stock handlers' notices are not shown: the
menu already shows the value.
]]
function TextMenu.apply(ui, name, value, event_name, arg)
    local option = TextMenu.option(name) or {}
    local Notification = require("ui/widget/notification")
    local source = Notification:getNotifySource()
    Notification:setNotifySource(Notification.SOURCE_NONE)
    ui:handleEvent(Event:new("ConfigChange", name, value))
    local event = event_name
    if event == nil then event = option.event end
    if event then
        if arg == nil then
            local i = indexOf(option.values, value)
            -- (not `and ... or`: an argument may be false)
            if i and option.args then arg = option.args[i] else arg = value end
        end
        ui:handleEvent(Event:new(event, arg))
    end
    Notification:setNotifySource(source)
end

-- Ticks along a slider: at the given positions, long at both ends and at `middle`.
local function ticks(positions, last, middle)
    local long = { 0, last }
    if middle then table.insert(long, middle) end
    return positions, long
end

--[[--
A slider over an option's presets, one stop each: few stops, a long
rail. A value set elsewhere that is no preset shows at the nearest one.
]]
function TextMenu.presetSlider(ui, name, nearest_of)
    local option = TextMenu.option(name)
    local values = option.values
    local positions = {}
    for i = 1, #values do positions[i] = i - 1 end
    local t, long = ticks(positions, #values - 1)
    return {
        stops = #values,
        ticks = t, long_ticks = long,
        get = function()
            local value = TextMenu.current(ui, name)
            local i = indexOf(values, value)
            if i then return i - 1 end
            local key = nearest_of or function(x) return tonumber(x) or 0 end
            local best, best_d = 1, math.huge
            for k, v in ipairs(values) do
                local d = math.abs(key(v) - key(value))
                if d < best_d then best, best_d = k, d end
            end
            return best - 1
        end,
        set = function(position) TextMenu.apply(ui, name, values[position + 1]) end,
    }
end

--[[--
A slider over a range of numbers, from `low` to `high` by `step`: the rail lands on
multiples of `snap` (in steps). Finer steps are behind the slider's door. Ticks at `marks`.
]]
function TextMenu.rangeSlider(ui, name, low, high, step, snap, marks, middle)
    local last = math.floor((high - low) / step + 0.5)
    local positions = {}
    for _, m in ipairs(marks) do table.insert(positions, math.floor((m - low) / step + 0.5)) end
    local t, long = ticks(positions, last, middle and math.floor((middle - low) / step + 0.5))
    return {
        stops = last + 1, snap = snap,
        ticks = t, long_ticks = long,
        get = function()
            local value = tonumber(TextMenu.current(ui, name)) or low
            return math.max(0, math.min(last, math.floor((value - low) / step + 0.5)))
        end,
        set = function(position) TextMenu.apply(ui, name, low + position * step) end,
    }
end

--- The reader's default for option `name`: what a book never opened before gets (the
-- default saved for all books, else the option's own), as Configurable:loadDefaults reads it.
function TextMenu.defaultOf(name)
    local saved = G_reader_settings:readSetting(CreOptions.prefix .. "_" .. name)
    if saved ~= nil then return saved end
    return TextMenu.option(name).default_value
end

--- Make the book's value of `name` the default for all books, as a long press on a
-- value in the stock panel does (ConfigDialog:onMakeDefault), without its confirmation.
function TextMenu.makeDefault(ui, name)
    local value = TextMenu.current(ui, name)
    if type(value) == "table" then
        local copy = {}
        for k, v in pairs(value) do copy[k] = v end
        value = copy
    end
    G_reader_settings:saveSetting(CreOptions.prefix .. "_" .. name, value)
end

function TextMenu.isDefault(ui, name)
    return same(TextMenu.current(ui, name), TextMenu.defaultOf(name))
end

--[[--
The two rows every door ends with: "Back to the default" (showing it, through
`label_of`) and "Make this the default". Both are off while the value is the default.
]]
function TextMenu.defaultRows(ui, name, label_of)
    local function notDefault() return not TextMenu.isDefault(ui, name) end
    return {
        {
            text = _("Back to the default"), row_kind = "action", keep_menu_open = true,
            value_func = function() return label_of(TextMenu.defaultOf(name)) end,
            enabled_func = notDefault,
            callback = function() TextMenu.apply(ui, name, TextMenu.defaultOf(name)) end,
        },
        {
            text = _("Make this the default"), row_kind = "action", keep_menu_open = true,
            enabled_func = notDefault,
            callback = function() TextMenu.makeDefault(ui, name) end,
        },
    }
end

--[[--
A number row: `get` and `set` the value, moving by `step` between `low` and `high`,
shown through `label_of`.
]]
function TextMenu.numberRow(text, get, set, step, low, high, label_of)
    local function move(direction)
        local value = (tonumber(get()) or low) + direction * step
        value = math.floor(value / step + 0.5) * step -- keep to the step's grid (0.1 + 0.2)
        value = math.max(low, math.min(high, value))
        if value ~= get() then set(value) end
    end
    return {
        text = text, row_kind = "number",
        value_func = function() return label_of(get()) end,
        decrease_callback = function() move(-1) end,
        increase_callback = function() move(1) end,
    }
end

-- A door for a single-number option: a number row, then the default rows.
local function numberDoor(ui, text, name, step, low, high, label_of)
    return function()
        local rows = { TextMenu.numberRow(text,
            function() return TextMenu.current(ui, name) end,
            function(value) TextMenu.apply(ui, name, value) end,
            step, low, high, label_of) }
        for _, row in ipairs(TextMenu.defaultRows(ui, name, label_of)) do table.insert(rows, row) end
        return rows
    end
end

-- The stock fine step for option `name` (its "more" spin), and its range.
local function fineStep(name)
    local more = TextMenu.option(name).more_options_param or {}
    return more.value_step or 1, more.value_min, more.value_max
end

local function sizeText(value)
    if value == math.floor(value) then return tostring(math.floor(value)) end
    return string.format("%.1f", value)
end

local function capitalised(s)
    s = tostring(s)
    return (s:gsub("^%l", string.upper))
end

--[[--
Choose-one rows for an option's presets, labelled `labels` (default: the stock toggle
words). A value set elsewhere that is no preset leaves none chosen.
]]
function TextMenu.chooseOne(ui, name, labels, apply)
    local option = TextMenu.option(name)
    labels = labels or option.labels or option.toggle
    local items = {}
    for i, value in ipairs(option.values) do
        table.insert(items, {
            text = capitalised(labels[i]), radio = true,
            checked_func = function() return same(TextMenu.current(ui, name), value) end,
            callback = function()
                if apply then apply(value) else TextMenu.apply(ui, name, value) end
            end,
        })
    end
    return items
end

--- The label of the preset in force, or `other` for a value that is no preset.
function TextMenu.presetLabel(ui, name, labels, other)
    local option = TextMenu.option(name)
    labels = labels or option.labels or option.toggle
    local i = indexOf(option.values, TextMenu.current(ui, name))
    if i then return capitalised(labels[i]) end
    return other or _("Custom")
end

local function deeper(ui, text, name, labels, apply)
    return {
        text = text,
        value_func = function() return TextMenu.presetLabel(ui, name, labels) end,
        sub_item_table_func = function() return TextMenu.chooseOne(ui, name, labels, apply) end,
    }
end

-- A switch for a stock option whose values are { 0, 1 }.
local function optionSwitch(ui, text, name)
    local option = TextMenu.option(name)
    return {
        text = text,
        checked_func = function() return TextMenu.current(ui, name) == 1 end,
        enabled_func = option.enabled_func and function()
            return option.enabled_func(configurable(ui), ui.document) ~= false
        end or nil,
        callback = function() TextMenu.apply(ui, name, TextMenu.current(ui, name) == 1 and 0 or 1) end,
    }
end

--- The font list: ReaderFont's own font rows, as choose-one rows.
function TextMenu.fontItems(ui)
    local font = ui.font
    if not font.face_table or font.face_table.needs_refresh then font:setupFaceMenuTable() end
    local items = {}
    for _, item in ipairs(font.face_table) do
        if item.menu_item_id then
            table.insert(items, {
                -- The font's own name: the stock list's markers (monospace, fallback,
                -- new) would need explaining.
                text = item.menu_item_id,
                radio = true, checked_func = item.checked_func, callback = item.callback,
                menu_item_id = item.menu_item_id,
            })
        end
    end
    items.open_on_menu_item_id_func = function() return font.font_face end
    return items
end

--[[--
Justify: on is the stock style tweak that justifies paragraphs, off the one that
aligns them left (each turns the other off, as in the stock style tweaks menu). Saved
per book. With neither on, the book's own alignment applies, which the stock styles
justify, so the switch shows on.
]]
local JUSTIFY, LEFT = "text_align_most_justify", "text_align_most_left"

function TextMenu.isJustified(ui)
    local tweaks = ui.styletweak
    if not tweaks then return true end
    return not (tweaks:isTweakEnabled(LEFT) or tweaks:isTweakEnabled("text_align_all_left"))
end

function TextMenu.setJustified(ui, on)
    local tweaks = ui.styletweak
    if not tweaks or TextMenu.isJustified(ui) == on then return end
    local id = on and JUSTIFY or LEFT
    if not tweaks:isTweakEnabled(id) then
        tweaks:onToggleStyleTweak(id, tweaks.tweaks_by_id[id], true)
    end
end

--[[--
Paragraph indent and paragraph gap: each a choice of the book's own, none, small or
large, made of the stock style tweaks for paragraphs (css_tweaks.lua), so they save per
book and take a global default the way every style tweak does:

* indent: none `paragraph_no_indent`, small `paragraph_indent` (1.2em, KOReader's own
  default), large `paragraph_indent_large` (2.4em, added for this menu);
* gap: none `paragraph_no_whitespace`, small `paragraph_whitespace_half` (0.5em),
  large `paragraph_whitespace` (1em).

The book's own is none of them. A choice turns the others of its group off for this
book; the stock tweaks that refine indentation (no indent on a first or following
paragraph) are left as they are and still apply on top.
]]
TextMenu.PARAGRAPH = {
    indent = { "paragraph_no_indent", "paragraph_indent", "paragraph_indent_large" },
    gap = { "paragraph_no_whitespace", "paragraph_whitespace_half", "paragraph_whitespace" },
}

--- The tweak in force for a paragraph setting ("indent" or "gap"), or nil for the book's own.
function TextMenu.paragraphChoice(ui, which)
    local tweaks = ui.styletweak
    if not tweaks then return nil end
    -- The last one in force wins, as in the style sheet (later tweaks override).
    local chosen
    for _, id in ipairs(TextMenu.PARAGRAPH[which]) do
        if tweaks:isTweakEnabled(id) then chosen = id end
    end
    return chosen
end

--- Make tweak `id` (nil: the book's own) the one in force for `which`, for this book.
function TextMenu.setParagraphChoice(ui, which, id)
    local tweaks = ui.styletweak
    if not tweaks or TextMenu.paragraphChoice(ui, which) == id then return end
    for _, other in ipairs(TextMenu.PARAGRAPH[which]) do
        if other ~= id and tweaks:isTweakEnabled(other) then
            -- As ReaderStyleTweak does: a tweak on for all books is turned off for this one.
            if tweaks.global_tweaks[other] then tweaks.doc_tweaks[other] = false else tweaks.doc_tweaks[other] = nil end
        end
    end
    if id then tweaks.doc_tweaks[id] = true end
    tweaks:updateCssText(true) -- apply it, once
end

local function paragraphItem(ui, text, which)
    local labels = { _("The book's own"), _("None"), _("Small"), _("Large") }
    local ids = { false, unpack(TextMenu.PARAGRAPH[which]) }
    local function labelOf(id)
        for i, v in ipairs(ids) do if v == (id or false) then return labels[i] end end
    end
    return {
        text = text,
        value_func = function() return labelOf(TextMenu.paragraphChoice(ui, which)) end,
        sub_item_table_func = function()
            local items = {}
            for i, id in ipairs(ids) do
                table.insert(items, {
                    text = labels[i], radio = true,
                    checked_func = function() return (TextMenu.paragraphChoice(ui, which) or false) == id end,
                    callback = function() TextMenu.setParagraphChoice(ui, which, id or nil) end,
                })
            end
            return items
        end,
    }
end

local function marginsNearest(v) return type(v) == "table" and v[1] or v end

local function percentText(value) return math.floor((tonumber(value) or 0) + 0.5) .. "%" end

local function marginsText(value)
    local option = TextMenu.option("h_page_margins")
    local i = indexOf(option.values, value)
    if i then return PRESET_NAMES[i] end
    return type(value) == "table" and (value[1] .. " / " .. value[2]) or tostring(value)
end

--[[--
The Margins door: Left and Right on their own, a point at a time, as the stock panel's
"more" for left and right margins sets them (one `h_page_margins` value of two
numbers, then SetPageHorizMargins), and the default rows.
]]
local function marginsDoor(ui)
    local more = TextMenu.option("h_page_margins").more_options_param
    local function side(i, text, step, low, high)
        return TextMenu.numberRow(text,
            function() return (TextMenu.current(ui, "h_page_margins") or {})[i] end,
            function(value)
                local margins = TextMenu.current(ui, "h_page_margins")
                local new = { margins[1], margins[2] }
                new[i] = value
                TextMenu.apply(ui, "h_page_margins", new)
            end,
            step, low, high, tostring)
    end
    return function()
        local rows = {
            side(1, _("Left"), more.left_step, more.left_min, more.left_max),
            side(2, _("Right"), more.right_step, more.right_min, more.right_max),
        }
        for _, row in ipairs(TextMenu.defaultRows(ui, "h_page_margins", marginsText)) do table.insert(rows, row) end
        return rows
    end
end

local function fontStylingItems(ui)
    local weight_labels = { "−1", C_("Font weight", "Light"), C_("Font weight", "Regular"), "+½",
        C_("Font weight", "Medium"), "+1½", C_("Font weight", "Bold") }
    local gamma = TextMenu.option("font_gamma")
    local function rendering(text, name, labels)
        return deeper(ui, text, name, labels)
    end
    -- Weight: a preset's name, else the stock "more" spin's own form (+0.25).
    local weights = TextMenu.option("font_base_weight")
    local function weightText(value)
        local i = indexOf(weights.values, value)
        if i then return weight_labels[i] end
        return string.format(weights.more_options_param.precision or "%+.2f", tonumber(value) or 0)
    end
    -- Contrast: the gamma the value stands for (the stock "more" spin's table), "Normal" at 1.
    local gamma_table = gamma.more_options_param.value_table
    local gamma_shift = gamma.more_options_param.value_table_shift or 0
    local function contrastText(value)
        if value == gamma.default_value then return C_("Contrast", "Normal") end
        local g = gamma_table[(tonumber(value) or 0) + gamma_shift]
        return g and tostring(g) or tostring(value)
    end
    local weight_step, weight_low, weight_high = fineStep("font_base_weight")
    local weight_slider = TextMenu.presetSlider(ui, "font_base_weight")
    weight_slider.door = numberDoor(ui, _("Weight"), "font_base_weight", weight_step, weight_low, weight_high, weightText)
    local contrast_slider = TextMenu.presetSlider(ui, "font_gamma")
    contrast_slider.door = numberDoor(ui, _("Contrast"), "font_gamma", 1, 1 - gamma_shift, #gamma_table - gamma_shift, contrastText)
    return {
        {
            text = _("Weight"), row_kind = "slider",
            slider = weight_slider,
            value_func = function() return weightText(TextMenu.current(ui, "font_base_weight")) end,
        },
        {
            text = _("Contrast"), row_kind = "slider",
            slider = contrast_slider,
            value_func = function() return contrastText(TextMenu.current(ui, "font_gamma")) end,
        },
        optionSwitch(ui, _("Use the book's fonts"), "embedded_fonts"),
        {
            text = _("Rendering"),
            sub_item_table_func = function()
                return {
                    rendering(_("Font hinting"), "font_hinting"),
                    rendering(_("Font kerning"), "font_kerning"),
                    rendering(_("Render mode"), "block_rendering_mode"),
                    rendering(_("Zoom"), "render_dpi"),
                    rendering(_("Image scaling"), "smooth_scaling"),
                }
            end,
        },
    }
end

local function pageLayoutItems(ui)
    local word_labels = { C_("Word spacing", "Small"), C_("Word spacing", "Medium"), C_("Word spacing", "Large") }
    local function topAndBottom(value)
        -- As the stock panel's "more" for top and bottom margins: both at once.
        TextMenu.apply(ui, "b_page_margin", value, false)
        TextMenu.apply(ui, "t_page_margin", value, "SetPageTopAndBottomMargin", { value, value })
    end
    local columns = TextMenu.option("visible_pages")
    local rotation = require("ui/data/optionsutil").rotation_labels
    return {
        {
            text = _("Justify"),
            checked_func = function() return TextMenu.isJustified(ui) end,
            callback = function() TextMenu.setJustified(ui, not TextMenu.isJustified(ui)) end,
        },
        paragraphItem(ui, _("Paragraph indent"), "indent"),
        paragraphItem(ui, _("Paragraph gap"), "gap"),
        deeper(ui, _("Word spacing"), "word_spacing", word_labels),
        {
            text = _("Top and bottom margins"),
            value_func = function()
                if TextMenu.current(ui, "t_page_margin") ~= TextMenu.current(ui, "b_page_margin") then
                    return _("Custom")
                end
                return TextMenu.presetLabel(ui, "t_page_margin", PRESET_NAMES)
            end,
            sub_item_table_func = function()
                local items = TextMenu.chooseOne(ui, "t_page_margin", PRESET_NAMES, topAndBottom)
                for _, item in ipairs(items) do
                    local checked = item.checked_func
                    item.checked_func = function()
                        return checked() and TextMenu.current(ui, "t_page_margin") == TextMenu.current(ui, "b_page_margin")
                    end
                end
                return items
            end,
        },
        optionSwitch(ui, _("Use the book's styles"), "embedded_css"),
        {
            text = _("Page"),
            sub_item_table_func = function()
                return {
                    deeper(ui, _("Rotation"), "rotation_mode", rotation),
                    {
                        text = _("Two columns"),
                        checked_func = function() return TextMenu.current(ui, "visible_pages") == 2 end,
                        enabled_func = function() return columns.enabled_func(configurable(ui)) ~= false end,
                        callback = function()
                            TextMenu.apply(ui, "visible_pages", TextMenu.current(ui, "visible_pages") == 2 and 1 or 2)
                        end,
                    },
                    deeper(ui, _("View mode"), "view_mode"),
                }
            end,
        },
    }
end

--- The Text menu's rows for `ui`, a ReaderUI with a reflowable book.
function TextMenu.items(ui)
    local sizes = G_defaults:readSetting("DCREREADER_CONFIG_FONT_SIZES")
    local spacing = TextMenu.option("line_spacing").values
    -- Size: the stock fine-tune step (half a point) and its range, from the panel's "more".
    local size_more = TextMenu.option("font_fine_tune").more_options_param
    local size_slider = TextMenu.rangeSlider(ui, "font_size", sizes[1], sizes[#sizes], SIZE_STEP,
        math.floor(1 / SIZE_STEP + 0.5), sizes, G_defaults:readSetting("DCREREADER_CONFIG_DEFAULT_FONT_SIZE"))
    size_slider.door = numberDoor(ui, _("Size"), "font_size", size_more.value_step, size_more.value_min,
        size_more.value_max, function(v) return sizeText(tonumber(v) or 0) end)
    local spacing_step, spacing_low, spacing_high = fineStep("line_spacing")
    local spacing_slider = TextMenu.rangeSlider(ui, "line_spacing", spacing[1], spacing[#spacing], LINE_SPACING_STEP,
        spacing[2] - spacing[1], spacing, TextMenu.option("line_spacing").default_value)
    spacing_slider.door = numberDoor(ui, _("Line spacing"), "line_spacing", spacing_step, spacing_low, spacing_high, percentText)
    local margins_slider = TextMenu.presetSlider(ui, "h_page_margins", marginsNearest)
    margins_slider.door = marginsDoor(ui)
    return {
        {
            text = _("Font"),
            value_func = function() return ui.font.font_face end,
            sub_item_table_func = function() return TextMenu.fontItems(ui) end,
        },
        {
            text = _("Size"), row_kind = "slider",
            slider = size_slider,
            value_func = function() return sizeText(tonumber(TextMenu.current(ui, "font_size")) or 0) end,
        },
        {
            text = _("Margins"), row_kind = "slider",
            slider = margins_slider,
            value_func = function() return marginsText(TextMenu.current(ui, "h_page_margins")) end,
        },
        {
            text = _("Line spacing"), row_kind = "slider",
            slider = spacing_slider,
            value_func = function() return percentText(TextMenu.current(ui, "line_spacing")) end,
        },
        {
            text = _("More font styling"),
            sub_item_table_func = function() return fontStylingItems(ui) end,
        },
        {
            text = _("Page layout"),
            sub_item_table_func = function() return pageLayoutItems(ui) end,
        },
    }
end

--- Whether `ui`'s book takes the Text menu: a reflowable book, not a fixed layout.
function TextMenu.isFor(ui)
    return ui and ui.rolling ~= nil and ui.document and ui.document.koptinterface == nil
end

--[[--
Show the Text menu anchored to `anchor` ("Aa"'s cell), inside `bounds`. Returns the
layered menu. `close_callback` runs when it closes.
]]
function TextMenu.show(ui, anchor, bounds, close_callback)
    local LayeredMenu = require("ui/widget/layeredmenu")
    local UIManager = require("ui/uimanager")
    local menu = LayeredMenu:new{
        title = _("Text"),
        item_table = TextMenu.items(ui),
        design_w = 324,
        anchor = anchor,
        bounds = bounds,
        close_callback = close_callback,
    }
    UIManager:show(menu)
    return menu
end

return TextMenu
