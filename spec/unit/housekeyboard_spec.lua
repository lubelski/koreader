-- The house keyboard (ui/widget/housekeyboard): the on-screen keyboard while the new
-- interface is on, built in place of the stock one.
describe("The house keyboard", function()
    local DesignTokens, Event, Geom, HouseKeyboard, InputText, Screen, UnifiedInterface, VirtualKeyboard
    local px

    setup(function()
        require("commonrequire")
        disable_plugins()
        DesignTokens = require("ui/designtokens")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        HouseKeyboard = require("ui/widget/housekeyboard")
        InputText = require("ui/widget/inputtext")
        Screen = require("device").screen
        UnifiedInterface = require("ui/unifiedinterface")
        VirtualKeyboard = require("ui/widget/virtualkeyboard")
        px = DesignTokens.px
    end)

    before_each(function()
        UnifiedInterface.setEnabled(true)
        G_reader_settings:saveSetting("keyboard_layout", "en")
        G_reader_settings:delSetting("keyboard_layouts")
        G_reader_settings:delSetting("keyboard_keys_show")
        G_reader_settings:makeFalse("flash_keyboard")
    end)

    after_each(function()
        HouseKeyboard.fail_for_test = nil
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        G_reader_settings:delSetting("keyboard_layouts")
        G_reader_settings:delSetting("keyboard_keys_show")
        G_reader_settings:delSetting("flash_keyboard")
        G_reader_settings:saveSetting("keyboard_layout", "en")
    end)

    -- An input box that records what the keyboard does to it.
    local function inputbox()
        local box = { text = "", cursor = 0 }
        function box.addChars(this, chars) this.text = this.text .. chars end
        function box.delChar(this) this.text = this.text:sub(1, -2) end
        function box.leftChar(this) this.cursor = this.cursor - 1 end
        function box.rightChar(this) this.cursor = this.cursor + 1 end
        return box
    end
    local function keyboard(layer)
        local box = inputbox()
        local kb = VirtualKeyboard:new{ inputbox = box, keyboard_layer = layer or 2 }
        return kb, box
    end
    local function keys(kb) return kb[1] end
    local function key(kb, name)
        for _, k in ipairs(keys(kb)) do
            if k.key == name or k.label == name then return k end
        end
    end
    local function rowOf(k) return math.floor((k.cell.y - px(2)) / px(58)) + 1 end
    local function row(kb, r)
        local out = {}
        for _, k in ipairs(keys(kb)) do
            if rowOf(k) == r then table.insert(out, k) end
        end
        return out
    end
    local function names(list)
        local out = {}
        for _, k in ipairs(list) do
            local n = k.label
            if k.key == " " then n = "space" elseif k.key == "\n" then n = "return"
            elseif n == HouseKeyboard.SHIFT then n = "shift" elseif n == HouseKeyboard.DELETE then n = "delete"
            elseif n == HouseKeyboard.GLOBE then n = "language" end
            table.insert(out, n)
        end
        return table.concat(out, " ")
    end
    -- A tap on the screen at (x, y), as the gesture detector sends it.
    local function tapAt(kb, x, y)
        kb:handleEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 } }))
    end
    local function tap(kb, name)
        local k = assert(key(kb, name), "no key " .. tostring(name))
        local c = k.screen_cell
        tapAt(kb, c.x + math.floor(c.w / 2), c.y + math.floor(c.h / 2))
    end
    local function shown(kb, name) return key(kb, name).label_widget.text end

    describe("with the new interface off", function()
        it("builds the stock keyboard", function()
            UnifiedInterface.setEnabled(false)
            local kb = keyboard()
            assert.is_nil(kb.house)
            assert.are.equal(5, #kb.KEYS)
            assert.are.equal(Screen:scaleBySize(64 * 5), kb.dimen.h)
            assert.are.equal(require("ui/widget/container/bottomcontainer"), getmetatable(kb[1]))
        end)
    end)

    describe("when it throws", function()
        it("builds the stock keyboard as it would have been", function()
            HouseKeyboard.fail_for_test = true
            local kb = keyboard()
            assert.is_nil(kb.house)
            assert.is_nil(rawget(kb, "addKeys"))
            assert.are.equal(5, #kb.KEYS)
            assert.are.equal(Screen:scaleBySize(64 * 5), kb.dimen.h)
        end)

        it("goes back to the stock keyboard when a later rebuild throws", function()
            local kb, box = keyboard()
            assert.is_not_nil(kb.house)
            HouseKeyboard.fail_for_test = true -- the next build throws
            tap(kb, "123")
            assert.is_nil(kb.house)
            assert.are.equal(Screen:scaleBySize(64 * 5), kb.dimen.h)
            kb:addChar("x")
            assert.are.equal("x", box.text)
        end)
    end)

    describe("the English letters", function()
        it("are four rows under the ink rule, 234 units tall", function()
            local kb = keyboard()
            assert.is_not_nil(kb.house)
            assert.are.equal(px(234), kb.dimen.h)
            assert.are.equal(Screen:getHeight() - px(234), kb.dimen.y)
            assert.are.equal("q w e r t y u i o p", names(row(kb, 1)))
            assert.are.equal("a s d f g h j k l", names(row(kb, 2)))
            assert.are.equal("shift z x c v b n m delete", names(row(kb, 3)))
            assert.are.equal("123 , space . return", names(row(kb, 4)))
            assert.are.equal(0, #row(kb, 5))
        end)

        it("place each key at its tenth of the screen", function()
            local kb = keyboard()
            local W = Screen:getWidth()
            local function x(u) return math.floor(u * W / 10 + 0.5) end
            local want = {
                { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 },
                { 0.5, 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5 },
                { 0, 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 10 },
                { 0, 1.5, 2.5, 7, 8, 10 },
            }
            for r, edges in ipairs(want) do
                local list = row(kb, r)
                for i, k in ipairs(list) do
                    assert.are.equal(x(edges[i]), k.cell.x)
                    assert.are.equal(x(edges[i + 1]) - x(edges[i]), k.cell.w)
                    assert.are.equal(px(2 + 58 * (r - 1)), k.cell.y)
                    assert.are.equal(px(2 + 58 * r) - px(2 + 58 * (r - 1)), k.cell.h)
                end
            end
        end)

        it("type, delete, move the cursor and return at a tap", function()
            local kb, box = keyboard()
            tap(kb, "h")
            tap(kb, "i")
            tap(kb, " ")
            tap(kb, ",")
            tap(kb, ".")
            tap(kb, "\n")
            assert.are.equal("hi ,.\n", box.text)
            tap(kb, HouseKeyboard.DELETE)
            assert.are.equal("hi ,.", box.text)
            tap(kb, "123")
            tap(kb, "←")
            tap(kb, "←")
            tap(kb, "→")
            assert.are.equal(-1, box.cursor)
        end)

        it("give one capital after Shift", function()
            local kb, box = keyboard()
            tap(kb, HouseKeyboard.SHIFT)
            assert.is_true(kb.shiftmode)
            assert.is_true(key(kb, HouseKeyboard.SHIFT).lit)
            tap(kb, "G")
            tap(kb, "o")
            assert.are.equal("Go", box.text)
            assert.is_false(kb.shiftmode)
        end)

        it("keep stock's swipe and long press", function()
            local kb, box = keyboard()
            local a = key(kb, "a")
            local c = a.screen_cell
            kb:handleEvent(Event:new("Gesture", { ges = "swipe", direction = "north",
                pos = Geom:new{ x = c.x + 20, y = c.y + 20, w = 0, h = 0 } }))
            assert.are.equal("A", box.text) -- the stock pop-up's north character
            kb:handleEvent(Event:new("Gesture", { ges = "hold",
                pos = Geom:new{ x = c.x + 20, y = c.y + 20, w = 0, h = 0 } }))
            assert.is_not_nil(kb.virtualkey_popup) -- the stock pop-up of other characters
            require("ui/uimanager"):close(kb.virtualkey_popup)
        end)

        it("take the dotted fill at a tap, and go back", function()
            G_reader_settings:delSetting("flash_keyboard")
            local kb, box = keyboard()
            local g = key(kb, "g")
            g:invert(true)
            assert.is_true(g.pressed)
            g:invert(false)
            assert.is_nil(g.pressed)
            tap(kb, "g")
            assert.are.equal("g", box.text)
        end)

        it("type the end key from row 2's blank half key", function()
            local kb, box = keyboard()
            local a = key(kb, "a")
            tapAt(kb, 1, a.screen_cell.y + 10)
            tapAt(kb, Screen:getWidth() - 2, a.screen_cell.y + 10)
            assert.are.equal("al", box.text)
        end)

        it("are drawn with no frame: the grid's lines are dots, the rule ink", function()
            local kb = keyboard()
            local Blitbuffer = require("ffi/blitbuffer")
            local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
            bb:fill(Blitbuffer.COLOR_WHITE)
            kb:paintTo(bb, 0, 0)
            local top = kb.dimen.y
            local function v(x, y) return bb:getPixel(x, y):getColor8().a end
            assert.are.equal(0, v(5, top)) -- the ink rule
            local line_y = top + px(2 + 58) -- between rows 1 and 2
            local blacks = 0
            for x = 100, 199 do if v(x, line_y) == 0 then blacks = blacks + 1 end end
            assert.are.equal(100 / HouseKeyboard.GRID_DOT_EVERY, blacks)
            for x = 100, 199 do assert.is_true(v(x, line_y) == 0 or v(x, line_y) == 0xFF) end
            bb:free()
        end)
    end)

    describe("the layers", function()
        it("123, #+= and ABC move between them", function()
            local kb = keyboard()
            tap(kb, "123")
            assert.are.equal(4, kb.keyboard_layer)
            assert.are.equal("1 2 3 4 5 6 7 8 9 0", names(row(kb, 1)))
            assert.are.equal("- / : ; ( ) $ & @ \"", names(row(kb, 2)))
            assert.are.equal("#+= . , ? ! ' delete", names(row(kb, 3)))
            assert.are.equal("ABC ← space → return", names(row(kb, 4)))
            tap(kb, "#+=")
            assert.are.equal(3, kb.keyboard_layer)
            assert.are.equal("[ ] { } # % ^ * + =", names(row(kb, 1)))
            assert.are.equal("_ \\ | ~ < > € £ ¥ •", names(row(kb, 2)))
            assert.are.equal("123 . , ? ! ' delete", names(row(kb, 3)))
            tap(kb, "123")
            assert.are.equal(4, kb.keyboard_layer)
            tap(kb, "ABC")
            assert.are.equal(2, kb.keyboard_layer)
            assert.are.equal("q w e r t y u i o p", names(row(kb, 1)))
        end)

        it("123 from Shift on lands on the numbers, not the symbols", function()
            local kb = keyboard()
            tap(kb, HouseKeyboard.SHIFT)
            tap(kb, "123")
            assert.are.equal(4, kb.keyboard_layer)
        end)

        it("a number field opens on the 123 layer", function()
            local box = InputText:new{ text = "", input_type = "number", parent = {} }
            assert.is_not_nil(box.keyboard.house)
            assert.are.equal(4, box.keyboard.keyboard_layer)
            assert.are.equal("1 2 3 4 5 6 7 8 9 0", names(row(box.keyboard, 1)))
            box:onCloseWidget()
        end)

        it("keep the keyboard's height for the input dialogs", function()
            local box = InputText:new{ text = "", parent = {} }
            assert.are.equal(px(234), box:getKeyboardDimen().h)
            box:onCloseWidget()
        end)
    end)

    describe("Keys show", function()
        it("changes what the letter keys show and never what is typed", function()
            for _, case in ipairs({
                { "follow", "g", "G" }, { "lower", "g", "g" }, { "upper", "G", "G" },
            }) do
                HouseKeyboard.setKeysShow(case[1])
                local kb, box = keyboard()
                assert.are.equal(case[2], shown(kb, "g"))
                assert.are.equal(",", shown(kb, ",")) -- not a letter
                tap(kb, HouseKeyboard.SHIFT)
                assert.are.equal(case[3], shown(kb, "G"))
                tap(kb, "G")
                tap(kb, "g")
                assert.are.equal("Gg", box.text)
            end
        end)

        it("is Follow Shift at first, and has three choices in the menu", function()
            assert.are.equal("follow", HouseKeyboard.keysShow())
            local item = HouseKeyboard.menuItem()
            assert.are.equal("Keys show", item.text)
            assert.are.equal("Follow Shift", item.value_func())
            assert.are.equal(3, #item.sub_item_table)
            item.sub_item_table[2].callback()
            assert.are.equal("upper", HouseKeyboard.keysShow())
            assert.is_true(item.sub_item_table[2].checked_func())
            assert.are.equal("Capitals", item.value_func())
        end)
    end)

    describe("the language key", function()
        it("shows only while more than one layout is set, in the comma's place", function()
            local kb = keyboard()
            assert.is_nil(key(kb, HouseKeyboard.GLOBE))
            G_reader_settings:saveSetting("keyboard_layouts", { "en" })
            kb = keyboard()
            assert.is_nil(key(kb, HouseKeyboard.GLOBE))
            G_reader_settings:saveSetting("keyboard_layouts", { "en", "fr" })
            kb = keyboard()
            assert.are.equal("123 language space . return", names(row(kb, 4)))
            tap(kb, "123")
            assert.is_nil(key(kb, HouseKeyboard.GLOBE)) -- not on the numbers
        end)

        it("goes to the next layout, which is built in the house look", function()
            G_reader_settings:saveSetting("keyboard_layouts", { "en", "ru" })
            local kb = keyboard()
            tap(kb, HouseKeyboard.GLOBE)
            assert.are.equal("ru", G_reader_settings:readSetting("keyboard_layout"))
            assert.is_not_nil(kb.house)
        end)
    end)

    describe("every layout", function()
        it("builds in the house look on every layer, and paints", function()
            local Blitbuffer = require("ffi/blitbuffer")
            local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
            for lang in pairs(VirtualKeyboard.lang_to_keyboard_layout) do
                G_reader_settings:saveSetting("keyboard_layout", lang)
                local box = InputText:new{ text = "", parent = {} }
                local kb = box.keyboard
                assert.is_not_nil(kb.house, lang)
                for layer = kb.min_layer, kb.max_layer do
                    kb:initLayer(layer)
                    assert.is_not_nil(kb.house, lang .. " layer " .. layer)
                    assert.is_true(#keys(kb) > 0, lang .. " layer " .. layer)
                    kb:paintTo(bb, 0, 0)
                end
                box:onCloseWidget()
            end
            bb:free()
        end)
    end)

    describe("another layout", function()
        it("gets the house look on its own rows, number row and all", function()
            G_reader_settings:saveSetting("keyboard_layout", "ru")
            local kb, box = keyboard()
            assert.is_not_nil(kb.house)
            assert.is_false(kb.house.en)
            assert.are.equal(#kb.KEYS, 5)
            assert.are.equal(px(2 + 58 * 5), kb.dimen.h)
            assert.are.equal("1 2 3 4 5 6 7 8 9 0 ,", names(row(kb, 1)))
            assert.are.equal(HouseKeyboard.HouseKey, getmetatable(key(kb, "й")))
            tap(kb, "й")
            tap(kb, HouseKeyboard.SHIFT)
            tap(kb, "Ц")
            assert.are.equal("йЦ", box.text)
            -- A short row's ends take the room beyond them, as English row 2's do.
            for _, k in ipairs(keys(kb)) do
                assert.is_true(k.dimen.x >= 0 and k.dimen.x + k.dimen.w <= Screen:getWidth())
            end
        end)
    end)
end)
