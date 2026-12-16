-- Windowless renders of the house keyboard (ui/widget/housekeyboard.lua). Run by
-- `tools/library-render.sh keyboard <library template>` as a user patch; do not load it on
-- a device.
--
-- The emulator has a hardware keyboard, so a prompt there shows no on-screen keyboard;
-- this patch says the device has none (`Device.hasKeyboard`), as a Kobo has none, so the
-- prompts show it as they do on the device.
--
-- A prompt with the letters, one key held, Shift on under each choice of "Keys show", the
-- 123 layer, the #+= layer, a number field, the long-press pop-up, the language key,
-- another layout (Russian) in the house look, the setting's row and its layer, and the
-- stock keyboard beside the house one. Saves PNGs in 16 greys like the Clara BW's screen
-- and writes checks to checks.txt.
local Blitbuffer = require("ffi/blitbuffer")
local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local time = require("ui/time")
local Screen = Device.screen
local px = DesignTokens.px

local out = assert(os.getenv("LIBRARY_RENDER_DIR"), "LIBRARY_RENDER_DIR not set")
local log = io.open(out .. "/checks.txt", "w")
local function say(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    log:write(table.concat(parts, " "), "\n")
    log:flush()
end

-- Render stand-ins, as in tools/library-render.lua, and no hardware keyboard.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:saveSetting("color_rendering", false)
G_reader_settings:delSetting("keyboard_keys_show")
G_reader_settings:delSetting("keyboard_layouts")
G_reader_settings:saveSetting("keyboard_layout", "en")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
Device.hasKeyboard = function() return false end

local HouseKeyboard = require("ui/widget/housekeyboard")
local InputDialog = require("ui/widget/inputdialog")
local UnifiedInterface = require("ui/unifiedinterface")

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function home() return FM() and FM().libraryhome end
local function homeScreen() return home() and home().screen end

local function gesture(ges, x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = ges, pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end
local function tap(x, y) gesture("tap", x, y) end
local function tapIn(rect) tap(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end

local grabs = {}
local function shoot(name, save)
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    if grabs[name] then grabs[name]:free() end
    grabs[name] = bb
    if save ~= false then bb:writePNG(out .. "/" .. name .. ".png") end
end

-- Pixels that differ between two grabs inside `box` (default: the whole screen), leaving
-- out `skip` if given.
local function diff(a, b, box, skip)
    box = box or Geom:new{ x = 0, y = 0, w = W, h = H }
    local n = 0
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = box.y, box.y + box.h - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = box.x, box.x + box.w - 1 do
            if ra[x] ~= rb[x] and not (skip and x >= skip.x and x < skip.x + skip.w and y >= skip.y and y < skip.y + skip.h) then
                n = n + 1
            end
        end
    end
    return n
end

-- Two grabs side by side, each cropped to `box`, with a gap.
local function sideBySide(name, left, right, box)
    local gap = 40
    local c = Blitbuffer.new(2 * box.w + gap, box.h, Blitbuffer.TYPE_BB8)
    c:fill(Blitbuffer.COLOR_WHITE)
    c:blitFrom(grabs[left], 0, 0, box.x, box.y, box.w, box.h)
    c:blitFrom(grabs[right], box.w + gap, 0, box.x, box.y, box.w, box.h)
    c:writePNG(out .. "/" .. name .. ".png")
    c:free()
end

local dialog
local function openPrompt(o)
    o = o or {}
    dialog = InputDialog:new{
        title = o.title or "New collection",
        input = o.input or "",
        input_hint = o.hint,
        input_type = o.input_type,
        buttons = { { { text = "Cancel", id = "close", callback = function() UIManager:close(dialog) end },
                      { text = o.ok or "Create", is_enter_default = true, callback = function() end } } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end
local function closePrompt()
    if dialog then
        dialog:onClose()
        UIManager:close(dialog)
        dialog = nil
    end
end
local function kb() return dialog._input_widget.keyboard end
local function text() return dialog:getInputText() end

-- A key of the shown keyboard, by what it types or its label.
local function key(name)
    for _, k in ipairs(kb()[1]) do
        if k.key == name or k.label == name then return k end
    end
    error("no key " .. tostring(name))
end
local function tapKey(name) tapIn(key(name).screen_cell) end
local function row(k) -- the house row a key is on, counting from 1
    return math.floor((k.cell.y - px(HouseKeyboard.D.rule_h)) / px(HouseKeyboard.D.row_h)) + 1
end

local function describeRows(label)
    local rows = {}
    for _, k in ipairs(kb()[1]) do
        local r = row(k)
        rows[r] = rows[r] or {}
        local name = k.label
        if k.key == " " then name = "space" elseif k.key == "\n" then name = "return"
        elseif name == HouseKeyboard.SHIFT then name = "Shift"
        elseif name == HouseKeyboard.DELETE then name = "delete"
        elseif name == HouseKeyboard.GLOBE then name = "language" end
        table.insert(rows[r], string.format("%s@%d+%d", name, k.cell.x, k.cell.w))
    end
    say(label .. ":")
    for r, keys in ipairs(rows) do say("  row", r, table.concat(keys, " ")) end
end

local steps = {
    function()
        openPrompt({ hint = "Name" })
    end,
    function()
        shoot("01-a-prompt-with-the-letters")
        local k = kb()
        say("the house keyboard is built (want true):", k.house ~= nil)
        say("its height, px (want", px(234), "):", k.dimen.h, "; the stock one's is", Screen:scaleBySize(64 * 5))
        say("it sits at the screen's foot (want", H, "):", k.dimen.y + k.dimen.h)
        describeRows("the letters, each key's cell x+w in px")
        key("g"):invert(true) -- held: the dotted fill, and no release yet
    end,
    function()
        shoot("02-one-key-held")
        local g = key("g")
        say("a held key changes nothing outside its own cell (pixels changed, want 0):",
            diff(grabs["01-a-prompt-with-the-letters"], grabs["02-one-key-held"], nil, g:inside()))
        say("...and its cell does change (want > 0):",
            diff(grabs["01-a-prompt-with-the-letters"], grabs["02-one-key-held"], g:inside()))
        g:invert(false)
    end,
    function()
        shoot("02b-let-go", false)
        say("letting go puts the key back (pixels changed, want 0):",
            diff(grabs["01-a-prompt-with-the-letters"], grabs["02b-let-go"]))
        -- A tap in row 2's blank half key at the left types a; at the right, l.
        local a = key("a")
        tap(3, a.screen_cell.y + 20)
        tap(W - 3, a.screen_cell.y + 20)
        say("taps in row 2's blank half keys type the end keys (want al):", text())
        tapKey(HouseKeyboard.DELETE)
        tapKey(HouseKeyboard.DELETE)
        tapKey(HouseKeyboard.SHIFT)
    end,
    function()
        shoot("03-shift-on-keys-show-follow-shift")
        tapKey("G")
        say("Shift gives one capital, and the next letter is small (want Gh):", (function() tapKey("h"); return text() end)())
        tapKey(HouseKeyboard.DELETE)
        tapKey(HouseKeyboard.DELETE)
        HouseKeyboard.setKeysShow("lower")
        kb():initLayer(2)
        kb():_refresh(false)
    end,
    function()
        shoot("04-keys-show-lower-case")
        tapKey(HouseKeyboard.SHIFT)
    end,
    function()
        shoot("05-shift-on-keys-show-lower-case")
        local k = key("G")
        say("with Lower case and Shift on, the key that types G shows (want g):", k.label_widget.text)
        tapKey("G")
        say("...and types (want G):", text())
        tapKey(HouseKeyboard.DELETE)
        HouseKeyboard.setKeysShow("upper")
        kb():initLayer(2)
        kb():_refresh(false)
    end,
    function()
        shoot("06-keys-show-capitals")
        local k = key("g")
        say("with Capitals and Shift off, the key that types g shows (want G):", k.label_widget.text)
        tapKey("g")
        say("...and types (want g):", text())
        tapKey(HouseKeyboard.DELETE)
        tapKey(HouseKeyboard.SHIFT)
    end,
    function()
        shoot("07-shift-on-keys-show-capitals")
        tapKey("G")
        tapKey(HouseKeyboard.DELETE)
        HouseKeyboard.setKeysShow("follow")
        kb():initLayer(2)
        kb():_refresh(false)
    end,
    function()
        shoot("07b-back-to-follow-shift", false)
        say("Follow Shift draws the letters as at first (pixels changed in the keyboard, want 0):",
            diff(grabs["01-a-prompt-with-the-letters"], grabs["07b-back-to-follow-shift"], kb().dimen))
        tapKey("123")
    end,
    function()
        shoot("08-the-123-layer")
        say("123 goes to layer 4 (want 4):", kb().keyboard_layer)
        describeRows("the numbers")
        tapKey("#+=")
    end,
    function()
        shoot("09-the-symbols-layer")
        say("#+= goes to layer 3 (want 3):", kb().keyboard_layer)
        describeRows("the symbols")
        tapKey("123")
        say("123 there goes back to layer 4 (want 4):", kb().keyboard_layer)
        tapKey("ABC")
        say("ABC goes back to the letters, layer 2 (want 2):", kb().keyboard_layer)
        closePrompt()
        openPrompt({ title = "Go to page", input_type = "number", hint = "1 to 412", ok = "Go" })
    end,
    function()
        shoot("10-a-number-field")
        say("a number field opens on the 123 layer (want 4):", kb().keyboard_layer)
        closePrompt()
        openPrompt({ input = "Caf" })
    end,
    function()
        local e = key("e")
        gesture("hold", e.screen_cell.x + math.floor(e.screen_cell.w / 2), e.screen_cell.y + math.floor(e.screen_cell.h / 2))
    end,
    function()
        shoot("11-the-long-press-pop-up")
        local popup = kb().virtualkey_popup
        say("a long press opens the stock pop-up of other characters (want true):", popup ~= nil)
        if popup then UIManager:close(popup) end
        closePrompt()
        G_reader_settings:saveSetting("keyboard_layouts", { "en", "ru" })
        openPrompt({ hint = "Name" })
    end,
    function()
        shoot("12-the-language-key-with-two-layouts")
        local ok = pcall(key, HouseKeyboard.GLOBE)
        say("with two layouts set, the language key is in the comma's place (want true):", ok)
        tapKey(HouseKeyboard.GLOBE)
    end,
    function()
        shoot("13-another-layout-russian")
        local k = kb()
        say("the language key goes to Russian, in the house look (want ru, true):",
            G_reader_settings:readSetting("keyboard_layout"), k.house ~= nil)
        say("Russian keeps its own five rows (height px, want", px(2 + 5 * 58), "):", k.dimen.h)
        describeRows("Russian")
        tapKey(HouseKeyboard.GLOBE)
        closePrompt()
        G_reader_settings:delSetting("keyboard_layouts")
        G_reader_settings:saveSetting("keyboard_layout", "en")
        tapIn(homeScreen().top_bar.cells.dots)
    end,
    function()
        local menu = home().layered_menu
        local function open(label)
            local layer = menu.layers[#menu.layers]
            for i, item in ipairs(layer.item_table) do
                local t = item.text_func and item.text_func() or item.text or ""
                if t:find(label, 1, true) == 1 then
                    tapIn(layer:rowRect(i))
                    return
                end
            end
            error("no menu row " .. label)
        end
        open("Settings")
        open("Device")
        open("Keyboard")
    end,
    function()
        shoot("14-the-setting-s-row")
        local menu = home().layered_menu
        local layer = menu.layers[#menu.layers]
        for i, item in ipairs(layer.item_table) do
            if item.text == "Keys show" then tapIn(layer:rowRect(i)) end
        end
    end,
    function()
        shoot("15-keys-show-open")
        home().layered_menu:closeAll()
    end,
    function()
        -- The stock keyboard, with the new interface off.
        G_reader_settings:saveSetting("unified_interface", false)
        openPrompt({ hint = "Name" })
    end,
    function()
        shoot("16-the-stock-keyboard")
        say("with the new interface off, the stock keyboard is built (want true):", kb().house == nil)
        local box = Geom:new{ x = 0, y = H - math.max(kb().dimen.h, px(234)) - px(120), w = W,
            h = math.max(kb().dimen.h, px(234)) + px(120) }
        sideBySide("17-the-stock-keyboard-beside-the-house-one", "16-the-stock-keyboard", "01-a-prompt-with-the-letters", box)
        -- The stock keyboard against master's own code, pixel for pixel.
        local master = os.getenv("KEYBOARD_RENDER_MASTER")
        if master == "" then master = nil end
        if master then
            local stub = { addChars = function() end }
            local function paint(class)
                local k = class:new{ inputbox = stub, keyboard_layer = 2 }
                local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
                bb:fill(Blitbuffer.COLOR_WHITE)
                k:paintTo(bb, 0, 0)
                return bb
            end
            local mine = paint(require("ui/widget/virtualkeyboard"))
            local theirs = paint(dofile(master))
            say("the stock keyboard with the new interface off is master's, pixel for pixel (pixels changed, want 0):",
                diff(mine, theirs))
            mine:free()
            theirs:free()
        end
        closePrompt()
        G_reader_settings:saveSetting("unified_interface", true)
        say("the new interface is on again (want true):", UnifiedInterface.isEnabled())
    end,
}

local function run(i)
    local step = steps[i]
    if not step then
        for _, bb in pairs(grabs) do bb:free() end
        log:close()
        UIManager:quit()
        return
    end
    local ok, err = pcall(step)
    if not ok then say("step", i, "FAILED", err) end
    UIManager:scheduleIn(1.5, function() run(i + 1) end)
end

local tries = 0
local function waitForHome()
    tries = tries + 1
    if homeScreen() then
        UIManager:scheduleIn(2, function() run(1) end)
    elseif tries > 60 then
        say("the library home never appeared")
        log:close()
        UIManager:quit()
    else
        UIManager:scheduleIn(0.5, waitForHome)
    end
end
UIManager:scheduleIn(1, waitForHome)
