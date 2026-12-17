--[[--
The house keyboard: the on-screen keyboard while the new interface is on.

`VirtualKeyboard:init` asks here first. While the new interface is on (see
@{ui.unifiedinterface}) the keyboard being built is given the house's keys and look, in
place, so its callers (`InputText`, `InputDialog` and the rest) need no change: they
make it, show it, ask its `dimen` for its height and close it as before. Its keys act as
the stock keys do (they are `VirtualKey`s, and take the stock key's callbacks): a tap
types, a hold opens the stock pop-up of other characters, a swipe does what it does in
stock.

The look, for every layout: a 2 unit ink rule seats the keyboard on the screen; the
keys have no frame of their own and are drawn as one grid of light lines (a 1 pixel
line of dots, `GRID_DOT_EVERY`), a line between rows right across and a line between
neighbours for the row's full height, and one at each end of a row that does not reach
the screen's edges; a tapped key takes the dotted fill, with its label still in ink,
and goes back when the tap ends; no corner marks; Shift, delete, space, return, the
cursor arrows and the language key are icons. Rows are 58 units tall.

The English layout gets the house's own rows: four rows, no number row, with a `123`
key that swaps to the numbers and the common marks (layer 4, the stock symbol layer,
which a number field opens on), `#+=` there for the rest of the symbols (layer 3) and
`ABC` back to the letters (layers 2 and 1, Shift). Every other layout keeps its own
rows, number row and all, in the house look.

The setting "Keys show" (`keyboard_keys_show`: "lower", "upper", or "follow", the
default) says what the letter keys show: small letters, capitals, or small letters and
capitals while Shift is on, as stock. It never changes what is typed.

The pop-up of other characters on a long press stays as stock draws it.

If building the house keyboard throws, the error is logged and the stock keyboard is
built as it would have been; if a later rebuild (a change of layer) throws, the
keyboard goes back to the stock one from then on.

@module ui.widget.housekeyboard
]]

local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local Utf8Proc = require("ffi/utf8proc")
local VirtualKeyboard = require("ui/widget/virtualkeyboard")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")
local Screen = Device.screen
local _ = require("gettext")

local px, face = DesignTokens.px, DesignTokens.face
local colour = DesignTokens.colour

local HouseKeyboard = {
    fail_for_test = nil,
    SETTING = "keyboard_keys_show",
    KEYS_SHOW = { "lower", "upper", "follow" },
}

-- How many pixels along a grid line one is black: 2 is every other pixel, the house's
-- light rule (`DesignTokens.paintLightRule`). 3 would be one in three, lighter still.
-- The dots are anchored to the screen, so lines that cross share their dots.
HouseKeyboard.GRID_DOT_EVERY = 2

-- The keyboard, in design units. Keys share the screen's width (a letter key is a tenth of it,
-- whatever the scale), so the keys stretch and none is dropped.
local D = {
    rule_h = 2,       -- the ink rule along the top
    row_h = 58,
    letter_size = 20, -- letters and marks, in the body's regular face
    word_size = 14,   -- 123, ABC, #+= and other short words
    icons = {         -- each icon's box: w, h
        shift = { 22, 22 }, ["shift-on"] = { 22, 22 }, ["caps-lock"] = { 22, 22 },
        delete = { 28, 20 }, space = { 32, 12 }, ["return"] = { 22, 22 },
        left = { 20, 20 }, right = { 20, 20 }, up = { 20, 20 }, down = { 20, 20 },
        globe = { 20, 20 },
    },
}
HouseKeyboard.D = D

local ICONS = "resources/icons/keyboard/"

-- The stock layouts' special labels (private-use glyphs of the keyboard's font).
local SHIFT = "\238\180\181"     -- U+ED35
local CAPS_LOCK = "\238\180\177" -- U+ED31
local DELETE = "\238\157\173"    -- U+E76D
local GLOBE = "🌐"
local RETURN_LABEL = "⮠"
HouseKeyboard.SHIFT, HouseKeyboard.CAPS_LOCK, HouseKeyboard.DELETE, HouseKeyboard.GLOBE = SHIFT, CAPS_LOCK, DELETE, GLOBE

-- The English layout's own rows ------------------------------------------------------

local en_popup = dofile("frontend/ui/data/keyboardlayouts/keypopup/en_popup.lua")

-- A key on the house's rows: `at` and `w` in keys (a tenth of the screen); `key` is
-- what it types (a string, or a stock pop-up table whose first entry is typed), or
-- `kind` names a key that does something else.
local function letterRow(letters, upper, at)
    local row = {}
    for i, l in ipairs(letters) do
        local name = upper and ("_" .. l:upper() .. "_") or ("_" .. l .. "_")
        table.insert(row, { at = at + i - 1, w = 1, key = en_popup[name] or (upper and l:upper() or l) })
    end
    return row
end

local function charRow(chars, at, w)
    local row = {}
    for i, c in ipairs(chars) do
        table.insert(row, { at = at + (i - 1) * w, w = w, key = c })
    end
    return row
end

local function join(...)
    local out = {}
    for _, part in ipairs({ ... }) do
        if part.at then table.insert(out, part) else
            for _, k in ipairs(part) do table.insert(out, k) end
        end
    end
    return out
end

local DELETE_KEY = { at = 8.5, w = 1.5, kind = "delete" }
local RETURN_KEY = { at = 8, w = 2, kind = "return" }
local SPACE_KEY = { at = 2.5, w = 4.5, kind = "space" }
-- The marks on the numbers' and symbols' third row: five keys sharing seven keys' room.
local MARKS = charRow({ en_popup.prd, en_popup.com, "?", en_popup._1p, "'" }, 1.5, 1.4)

local function letters(upper)
    return {
        letterRow({ "q", "w", "e", "r", "t", "y", "u", "i", "o", "p" }, upper, 0),
        letterRow({ "a", "s", "d", "f", "g", "h", "j", "k", "l" }, upper, 0.5),
        join({ at = 0, w = 1.5, kind = "shift" },
            letterRow({ "z", "x", "c", "v", "b", "n", "m" }, upper, 1.5), DELETE_KEY),
        { { at = 0, w = 1.5, kind = "numbers" }, { at = 1.5, w = 1, key = en_popup.com, language = true },
          SPACE_KEY, { at = 7, w = 1, key = en_popup.prd }, RETURN_KEY },
    }
end

--[[--
The English rows, by layer: 1 the letters with Shift, 2 the letters, 4 the numbers
(`123`), 3 the rest of the symbols (`#+=`). Every symbol is one the stock English
layout offers, on a key or in a pop-up; a key with a stock pop-up table keeps its
other characters on a long press.
]]
HouseKeyboard.EN = {
    [1] = letters(true),
    [2] = letters(false),
    [4] = {
        charRow({ en_popup._1_, en_popup._2_, en_popup._3_, en_popup._4_, en_popup._5_,
                  en_popup._6_, en_popup._7_, en_popup._8_, en_popup._9_, en_popup._0_ }, 0, 1),
        charRow({ en_popup.dsh, en_popup.sla, ":", ";", "(", ")", en_popup._4p, "&", en_popup._at, en_popup.quo }, 0, 1),
        join({ at = 0, w = 1.5, kind = "symbols" }, MARKS, DELETE_KEY),
        { { at = 0, w = 1.5, kind = "letters" }, { at = 1.5, w = 1, kind = "left" }, SPACE_KEY,
          { at = 7, w = 1, kind = "right" }, RETURN_KEY },
    },
    [3] = {
        charRow({ "[", "]", "{", "}", en_popup.hsh, en_popup._5p, "^", en_popup.pdc, en_popup.pls, en_popup.eql }, 0, 1),
        charRow({ "_", "\\", en_popup.bar, "~", en_popup.ls1, en_popup.mr1, "€", "£", "¥", "•" }, 0, 1),
        join({ at = 0, w = 1.5, kind = "numbers" }, MARKS, DELETE_KEY),
        { { at = 0, w = 1.5, kind = "letters" }, { at = 1.5, w = 1, kind = "left" }, SPACE_KEY,
          { at = 7, w = 1, kind = "right" }, RETURN_KEY },
    },
}
HouseKeyboard.EN_COLUMNS = 10

-- What a `kind` key is to the stock key code: its label (which picks its callbacks) and
-- what it types. The keys that change layer get their callbacks here.
local KIND = {
    shift = { label = SHIFT },
    delete = { label = DELETE },
    space = { label = "_", key = " " },
    ["return"] = { label = RETURN_LABEL, key = "\n" },
    left = { label = "←" },
    right = { label = "→" },
    globe = { label = GLOBE },
    numbers = { label = "123", layer = 4 },
    symbols = { label = "#+=", layer = 3 },
    letters = { label = "ABC", layer = 2 },
}

-- The setting -----------------------------------------------------------------------

--- What the letter keys show: "lower", "upper" or "follow" (the default).
function HouseKeyboard.keysShow()
    local v = G_reader_settings:readSetting(HouseKeyboard.SETTING)
    if v == "lower" or v == "upper" then return v end
    return "follow"
end

function HouseKeyboard.setKeysShow(v)
    if v == "follow" then
        G_reader_settings:delSetting(HouseKeyboard.SETTING)
    else
        G_reader_settings:saveSetting(HouseKeyboard.SETTING, v)
    end
end

-- A single character that has a small and a capital form.
local function isLetter(s)
    if type(s) ~= "string" or s == "" or util.splitToChars(s)[2] then return false end
    return Utf8Proc.lowercase_dumb(s) ~= Utf8Proc.uppercase_dumb(s)
end

--- The label a key shows for `label`, under the setting `mode`.
function HouseKeyboard.shownLabel(label, mode)
    mode = mode or HouseKeyboard.keysShow()
    if mode == "follow" or not isLetter(label) then return label end
    if mode == "lower" then return Utf8Proc.lowercase_dumb(label) end
    return Utf8Proc.uppercase_dumb(label)
end

--- Whether the language key shows: while more than one keyboard layout is set.
function HouseKeyboard.manyLayouts()
    local set = {}
    for _, lang in ipairs(G_reader_settings:readSetting("keyboard_layouts", {})) do
        if VirtualKeyboard.lang_to_keyboard_layout[lang] then set[lang] = true end
    end
    local current = G_reader_settings:readSetting("keyboard_layout")
    if current and VirtualKeyboard.lang_to_keyboard_layout[current] then set[current] = true end
    return util.tableSize(set) > 1
end

-- A key -----------------------------------------------------------------------------

local HouseKey -- made on first use: VirtualKey:extend{}

local function iconFor(key)
    local label = key.label
    if label == SHIFT then
        return key.keyboard.shiftmode and "shift-on" or "shift"
    elseif label == CAPS_LOCK then return "caps-lock"
    elseif label == DELETE then return "delete"
    elseif label == GLOBE then return "globe"
    elseif label == "←" then return "left"
    elseif label == "→" then return "right"
    elseif label == "↑" then return "up"
    elseif label == "↓" then return "down"
    elseif key.key == " " then return "space"
    elseif key.key == "\n" then return "return"
    end
end

-- The key's label or icon, as a widget, and whether it is a word (set smaller).
local function labelWidget(key)
    local icon = iconFor(key)
    if icon then
        local size = D.icons[icon]
        return IconWidget:new{ file = ICONS .. icon .. ".svg", width = px(size[1]), height = px(size[2]), alpha = true }
    end
    local text = key.label or ""
    if text == "⌥" and key.alt_label then text = key.alt_label end -- the stock symbol key's word
    text = HouseKeyboard.shownLabel(text, key.keyboard.house.keys_show)
    local is_word = #util.splitToChars(text) > 1
    local size = is_word and D.word_size or D.letter_size
    local max_w = key.cell.w - 2 * px(4)
    local widget = TextWidget:new{ text = text, face = face(DesignTokens.font.regular, size), fgcolor = colour.ink, padding = 0 }
    -- A long word (a layout's own name for a key) gets smaller until it fits.
    while widget:getWidth() > max_w and size > 8 do
        widget:free()
        size = size - 1
        widget = TextWidget:new{ text = text, face = face(DesignTokens.font.regular, size), fgcolor = colour.ink, padding = 0 }
    end
    return widget, size
end

local function keyClass()
    if HouseKey then return HouseKey end
    HouseKey = VirtualKeyboard.VirtualKey:extend{}

    --[[--
    Made with `keyboard`, `key`, `key_chars`, `label`, `alt_label`, `cell` (the drawn
    cell, relative to the keyboard's top left, in px), `line_left` and `line_top` (the
    cell's own first column or row is a grid line), `touch` (where a tap counts, relative
    to the cell) and, for a key that changes layer, `to_layer`.
    ]]
    function HouseKey:init()
        self.width, self.height = self.cell.w, self.cell.h -- the stock pop-up's key size
        self:initCallbacks()
        if self.to_layer then
            local keyboard, layer = self.keyboard, self.to_layer
            self.callback = function() keyboard:houseLayer(layer) end
            self.hold_callback, self.swipe_callback, self.hold_cb_is_popup = nil, nil, nil
            self.skiptap = true
        end
        self.lit = (self.label == SHIFT and self.keyboard.shiftmode) or self.label == CAPS_LOCK
            or (self.keyboard.umlautmode_keys[self.label] and self.keyboard.umlautmode)
            or (self.keyboard.symbolmode_keys[self.label] and self.keyboard.symbolmode)
            or (self.label ~= SHIFT and self.keyboard.shiftmode_keys[self.label] and self.keyboard.shiftmode)
            or false
        self.label_widget, self.label_size = labelWidget(self)
        -- Where a tap counts, on the screen: placed for the keyboard at the screen's foot,
        -- and moved with it when it is painted.
        self.dimen = Geom:new{ x = 0, y = 0, w = self.touch.w, h = self.touch.h }
        self:place(self.keyboard.house.origin_x, self.keyboard.house.origin_y)
        self:initGestures()
        self.flash_keyboard = G_reader_settings:nilOrTrue("flash_keyboard")
    end

    -- The keyboard's top left is at (x, y): where the cell and its tap area are.
    function HouseKey:place(x, y)
        self.screen_cell = Geom:new{ x = x + self.cell.x, y = y + self.cell.y, w = self.cell.w, h = self.cell.h }
        self.dimen.x = self.screen_cell.x + self.touch.x
        self.dimen.y = self.screen_cell.y + self.touch.y
    end

    -- The part of the cell that is not a grid line: what a tap fills.
    function HouseKey:inside()
        local c = self.screen_cell
        local l, t = self.line_left and 1 or 0, self.line_top and 1 or 0
        return Geom:new{ x = c.x + l, y = c.y + t, w = c.w - l, h = c.h - t }
    end

    function HouseKey:paintTo(bb, x, y)
        if x and y then self:place(x - self.cell.x, y - self.cell.y) end
        local r = self:inside()
        bb:paintRect(r.x, r.y, r.w, r.h, colour.paper)
        if self.lit or self.pressed or self.focused then
            DesignTokens.paintActiveFill(bb, r.x, r.y, r.w, r.h)
        end
        local c, w = self.screen_cell, self.label_widget
        local size = w:getSize()
        local lx = c.x + math.floor((c.w - size.w) / 2)
        if w.getBaseline then
            -- Text sits on one baseline across the keyboard: half a cap height below the middle.
            local baseline = c.y + math.floor(c.h / 2 + 0.36 * px(self.label_size) + 0.5)
            w:paintTo(bb, lx, baseline - w:getBaseline())
        else
            w:paintTo(bb, lx, c.y + math.floor((c.h - size.h) / 2))
        end
    end

    -- A tap: the dotted fill on the key, and back, on the panel's fast update.
    function HouseKey:invert(on)
        self.pressed = on and true or nil
        if not self.screen_cell then return end
        self:paintTo(Screen.bb)
        UIManager:setDirty(nil, "a2", self:inside())
    end

    function HouseKey:onFocus() self.focused = true end
    function HouseKey:onUnfocus() self.focused = nil end

    function HouseKey:free()
        if self.label_widget then
            self.label_widget:free()
            self.label_widget = nil
        end
    end

    HouseKeyboard.HouseKey = HouseKey
    return HouseKey
end

-- The keyboard as drawn: the rule, the grid, the keys ----------------------------------

local Board = WidgetContainer:extend{}

-- A light line: a 1 pixel line of dots, one pixel in GRID_DOT_EVERY black.
local function paintGridLine(bb, x, y, w, h)
    local every = HouseKeyboard.GRID_DOT_EVERY
    for row = y, y + h - 1 do
        for col = x + (-(x + row)) % every, x + w - 1, every do
            bb:paintRect(col, row, 1, 1, colour.ink)
        end
    end
end
HouseKeyboard.paintGridLine = paintGridLine

function Board:paintTo(bb, x, y)
    -- At the foot of the window, which is the screen, as stock's BottomContainer puts it.
    local d = self.dimen
    d.x, d.y = x, y + self.screen_h - d.h
    bb:paintRect(d.x, d.y, d.w, d.h, colour.paper)
    bb:paintRect(d.x, d.y, d.w, self.rule_h, colour.ink)
    for _, l in ipairs(self.lines) do
        paintGridLine(bb, d.x + l.x, d.y + l.y, l.w, l.h)
    end
    for _, key in ipairs(self) do
        key:paintTo(bb, d.x + key.cell.x, d.y + key.cell.y)
    end
end

function Board:getSize()
    return Geom:new{ w = self.dimen.w, h = self.screen_h }
end

-- Building ------------------------------------------------------------------------------

--[[--
The rows for the keyboard's current layer, as house keys to make: each a table of key
fields with `at` and `w` in columns, and the number of columns across the screen.
]]
local function rowsFor(kb)
    local house = kb.house
    if house.en then
        local rows = HouseKeyboard.EN[kb.keyboard_layer] or HouseKeyboard.EN[2]
        local many = HouseKeyboard.manyLayouts()
        local out = {}
        for i, row in ipairs(rows) do
            out[i] = {}
            for _, k in ipairs(row) do
                local spec = { at = k.at, w = k.w }
                local kind = k.kind
                if k.language and many then kind = "globe" end
                if kind then
                    local def = KIND[kind]
                    spec.label, spec.key, spec.to_layer = def.label, def.key, def.layer
                else
                    local chars = k.key
                    if type(chars) == "table" then
                        spec.key, spec.key_chars = chars[1], chars
                    else
                        spec.key = chars
                    end
                    spec.label = spec.key
                end
                table.insert(out[i], spec)
            end
        end
        return out, HouseKeyboard.EN_COLUMNS
    end
    -- Another layout: its own rows, as stock lays them out (centred, widths in keys).
    local out, columns = {}, #kb.KEYS[1]
    for i = 1, #kb.KEYS do
        out[i] = {}
        local at = 0
        for j = 1, #kb.KEYS[i] do
            local key_chars = kb.KEYS[i][j][kb.keyboard_layer]
            local key, label, alt_label, width_factor
            if type(key_chars) == "table" then
                key, label, alt_label, width_factor = key_chars[1], key_chars.label, key_chars.alt_label, key_chars.width
            else
                key, key_chars = key_chars, nil
            end
            width_factor = width_factor or kb.KEYS[i][j].width or kb.KEYS[i].width or 1.0
            label = label or kb.KEYS[i][j].label or key
            alt_label = alt_label or kb.KEYS[i][j].alt_label
            if label == SHIFT and kb.shiftmode and (not kb.release_shift or kb.symbolmode) then
                key, label = label, CAPS_LOCK
            end
            table.insert(out[i], { at = at, w = width_factor, key = key, key_chars = key_chars,
                label = label, alt_label = alt_label })
            at = at + width_factor
        end
        out[i].span = at
        columns = math.max(columns, at)
    end
    for _, row in ipairs(out) do
        local shift = (columns - row.span) / 2
        for _, spec in ipairs(row) do spec.at = spec.at + shift end
    end
    return out, columns
end

-- The keys and the board for the current layer.
local function build(kb)
    if HouseKeyboard.fail_for_test then error("made to fail by a test") end
    local Key = keyClass()
    local W = Screen:getWidth()
    local rows, columns = rowsFor(kb)
    local rule_h = px(D.rule_h)
    local h = px(D.rule_h + D.row_h * #rows)
    local function colX(u) return math.floor(u * W / columns + 0.5) end
    local function rowY(r) return px(D.rule_h + D.row_h * r) end -- top of row r (0-based)
    kb.house.origin_x, kb.house.origin_y = 0, Screen:getHeight() - h
    kb.house.keys_show = HouseKeyboard.keysShow()

    kb:free() -- the previous layer's keys
    kb.layout = {}
    local board = Board:new{
        dimen = Geom:new{ x = 0, y = Screen:getHeight() - h, w = W, h = h },
        screen_h = Screen:getHeight(), rule_h = rule_h, lines = {},
    }
    for r, row in ipairs(rows) do
        local top, bottom = rowY(r - 1), rowY(r)
        if r > 1 then table.insert(board.lines, { x = 0, y = top, w = W, h = 1 }) end
        local layout_row = {}
        for k, spec in ipairs(row) do
            local x0, x1 = colX(spec.at), colX(spec.at + spec.w)
            local line_left = x0 > 0
            if line_left then table.insert(board.lines, { x = x0, y = top, w = 1, h = bottom - top }) end
            local is_last = k == #row
            if is_last and x1 < W then -- a row short of the right edge ends in a line too
                table.insert(board.lines, { x = x1, y = top, w = 1, h = bottom - top })
            end
            -- The first and last keys of a short row take the blank room beyond them.
            local touch_x0 = k == 1 and 0 or x0
            local touch_x1 = is_last and W or x1
            local cell = Geom:new{ x = x0, y = top, w = x1 - x0, h = bottom - top }
            local key = Key:new{
                keyboard = kb, key = spec.key, key_chars = spec.key_chars, label = spec.label,
                alt_label = spec.alt_label, to_layer = spec.to_layer,
                cell = cell, line_left = line_left, line_top = r > 1,
                touch = Geom:new{ x = touch_x0 - x0, y = 0, w = touch_x1 - touch_x0, h = bottom - top },
            }
            if not key.key_chars and key.label ~= DELETE then
                key.swipe_callback = nil
            end
            table.insert(board, key)
            table.insert(layout_row, key)
        end
        table.insert(kb.layout, layout_row)
    end
    kb[1] = board
    kb.dimen = board.dimen
    kb.height = h
end

-- The keyboard's own methods while it is the house keyboard.
local House = {}

function House.addKeys(kb)
    if kb.house.building then return build(kb) end
    local ok, err = pcall(build, kb)
    if ok then return end
    logger.err("New interface: the house keyboard failed, going back to the stock one:", err)
    HouseKeyboard.release(kb)
    kb._stock_only = true
    VirtualKeyboard.init(kb)
end

--- Swap to `layer` (a key that changes layer: 123, #+=, ABC).
function House.houseLayer(kb, layer)
    kb.release_shift = nil
    kb:initLayer(layer)
    kb:_refresh(false)
end

local METHODS = { "addKeys", "houseLayer" }

--- Take the house's methods and fields off `kb`.
function HouseKeyboard.release(kb)
    for _, name in ipairs(METHODS) do kb[name] = nil end
    kb.house = nil
end

-- Build `kb` as the house keyboard: what `VirtualKeyboard:init` does, with the house's
-- rows for English and the house's look for every layout.
local function adoptNow(kb)
    if HouseKeyboard.fail_for_test then error("made to fail by a test") end
    local lang = kb:getKeyboardLayout()
    local name = kb.lang_to_keyboard_layout[lang] or kb.lang_to_keyboard_layout["en"]
    local layout = require("ui/data/keyboardlayouts/" .. name)
    for _, method in ipairs(METHODS) do kb[method] = House[method] end
    kb.house = { en = name == "en_keyboard", building = true }
    kb.KEYS = layout.keys or {}
    if kb.house.en then
        kb.shiftmode_keys = { [SHIFT] = true }
        kb.symbolmode_keys = {}
        kb.utf8mode_keys = { [GLOBE] = true }
        kb.umlautmode_keys = {}
        kb.min_layer, kb.max_layer = 1, 4
    else
        kb.shiftmode_keys = layout.shiftmode_keys or {}
        kb.symbolmode_keys = layout.symbolmode_keys or {}
        kb.utf8mode_keys = layout.utf8mode_keys or {}
        kb.umlautmode_keys = layout.umlautmode_keys or {}
        kb.min_layer, kb.max_layer = layout.min_layer, layout.max_layer
    end
    kb.width = Screen:getWidth()
    kb:initLayer(kb.keyboard_layer)
    kb.house.building = nil
    kb.tap_interval_override = time.ms(G_reader_settings:readSetting("ges_tap_interval_on_keyboard_ms", 0))
    kb:registerKeyEvents()
    if layout.wrapInputBox then
        kb.uwrap_func = layout.wrapInputBox(kb.inputbox) or kb.uwrap_func
    end
end

local function rawCopy(t)
    local copy = {}
    for k, v in pairs(t) do copy[k] = v end
    return copy
end

--[[--
Make `kb` (a `VirtualKeyboard` being built) the house keyboard, or leave it be.
Returns true if adopted; false while the new interface is off, or when building the
house keyboard threw (the stock init then goes on as it would have).
]]
function HouseKeyboard.adopt(kb)
    if kb._stock_only or not UnifiedInterface.isEnabled() then return false end
    local copy = rawCopy(kb)
    return UnifiedInterface.try("the house keyboard", function()
        adoptNow(kb)
        return true
    end, function()
        -- Back as it was, for the stock init.
        if kb.free and kb[1] then pcall(kb.free, kb) end
        for k in pairs(rawCopy(kb)) do kb[k] = nil end
        for k, v in pairs(copy) do kb[k] = v end
        return false
    end) or false
end

--- The menu item for "Keys show", for the keyboard's settings (only with the new interface on).
function HouseKeyboard.menuItem()
    local names = { lower = _("Lower case"), upper = _("Capitals"), follow = _("Follow Shift") }
    local items = {}
    for _, v in ipairs(HouseKeyboard.KEYS_SHOW) do
        table.insert(items, {
            text = names[v],
            radio = true,
            checked_func = function() return HouseKeyboard.keysShow() == v end,
            callback = function() HouseKeyboard.setKeysShow(v) end,
        })
    end
    return {
        text = _("Keys show"),
        value_func = function() return names[HouseKeyboard.keysShow()] end,
        sub_item_table = items,
    }
end

return HouseKeyboard
