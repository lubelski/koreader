describe("Modals", function()
    local Geom, KeyValuePage, ModalBox, ModalList, ModalTakeovers, SortWidget, SpinWidget, UIManager, UnifiedInterface

    setup(function()
        require("commonrequire")
        disable_plugins()
        Geom = require("ui/geometry")
        KeyValuePage = require("ui/widget/keyvaluepage")
        ModalBox = require("ui/widget/modalbox")
        ModalList = require("ui/widget/modallist")
        ModalTakeovers = require("ui/widget/modaltakeovers")
        SortWidget = require("ui/widget/sortwidget")
        SpinWidget = require("ui/widget/spinwidget")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
    end)

    after_each(function()
        ModalTakeovers.fail_for_test = nil
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        G_reader_settings:delSetting("modal_spec_value")
    end)

    local function tapAt(widget, x, y)
        widget:onTap(nil, { pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
    end
    local function press(box, id)
        for _, button in ipairs(box.buttons) do
            if button.id == id then
                tapAt(box, button.rect.x + 1, button.rect.y + 1)
                return
            end
        end
        error("no button " .. id)
    end

    describe("the closing rule", function()
        it("gives a modal that only shows things a single Done", function()
            local box = ModalList.values{ title = "Values", rows = { { "Key", "Value" } } }
            assert.are.equal(1, #box.buttons)
            assert.are.equal("Done", box.buttons[1].text)
            box:onCloseWidget()
        end)
        it("gives a modal that commits Cancel and one plainly named action", function()
            local box = ModalBox:new{ title = "A number", closing = "commit" }
            local texts = {}
            for _, button in ipairs(box.buttons) do texts[button.id] = button.text end
            assert.are.equal("Set", texts.main)
            assert.are.equal("Cancel", texts.cancel)
        end)
        it("does nothing on a tap outside the box", function()
            local done = false
            local box = ModalBox:new{ title = "x", on_done = function() done = true end }
            UIManager:show(box)
            tapAt(box, 1, 1)
            assert.is_true(UIManager:isWidgetShown(box))
            assert.is_false(done)
            box:close()
        end)
    end)

    describe("fitting without paging", function()
        local function pairs_of(n)
            local kv = {}
            for i = 1, n do kv[i] = { "Key " .. i, "Value" } end
            return kv
        end
        it("takes a page of a few plain values", function()
            assert.is_true(ModalTakeovers.valuesFit{ kv_pairs = pairs_of(7) })
            assert.is_true(ModalTakeovers.valuesFit{ kv_pairs = pairs_of(ModalTakeovers.MAX_ROWS) })
        end)
        it("leaves longer pages, links and long values full screen", function()
            assert.is_false(ModalTakeovers.valuesFit{ kv_pairs = pairs_of(ModalTakeovers.MAX_ROWS + 1) })
            assert.is_false(ModalTakeovers.valuesFit{ kv_pairs = { { "Key", "Value", callback = function() end } } })
            assert.is_false(ModalTakeovers.valuesFit{ kv_pairs = { { "Key", string.rep("x", 80) } } })
        end)
        it("does not count separators as rows", function()
            local kv = pairs_of(ModalTakeovers.MAX_ROWS)
            table.insert(kv, 3, "----")
            assert.is_true(ModalTakeovers.valuesFit{ kv_pairs = kv })
        end)
        it("arranges short lists in a modal, long ones full screen", function()
            assert.is_true(ModalTakeovers.arrangeFits{ item_table = { { text = "a" }, { text = "b" } } })
            local long = {}
            for i = 1, ModalTakeovers.MAX_ROWS + 1 do long[i] = { text = tostring(i) } end
            assert.is_false(ModalTakeovers.arrangeFits{ item_table = long })
        end)
    end)

    describe("the number modal in place of the number picker", function()
        local function picker()
            return SpinWidget:new{
                title_text = "Size", value = 20, value_min = 8, value_max = 32, default_value = 20,
                callback = function(spin) G_reader_settings:saveSetting("modal_spec_value", spin.value) end,
            }
        end

        it("is the stock picker while the new interface is off", function()
            local spin = picker()
            assert.are.equal(SpinWidget, getmetatable(spin))
            assert.is_not_nil(spin.spin_frame)
        end)

        it("leaves the setting alone on Cancel", function()
            UnifiedInterface.setEnabled(true)
            local spin = picker()
            assert.are.equal(ModalBox, getmetatable(spin))
            UIManager:show(spin)
            spin.content:step(1, 1)
            press(spin, "cancel")
            assert.is_nil(G_reader_settings:readSetting("modal_spec_value"))
            assert.is_false(UIManager:isWidgetShown(spin))
        end)

        it("changes the setting on Set, with the value on the same object as before", function()
            UnifiedInterface.setEnabled(true)
            local spin = picker()
            UIManager:show(spin)
            spin.content:step(1, 1)
            spin.content:step(1, 1)
            press(spin, "main")
            assert.are.equal(22, G_reader_settings:readSetting("modal_spec_value"))
            assert.are.equal(22, spin.value)
        end)

        it("keeps to the range", function()
            UnifiedInterface.setEnabled(true)
            local spin = picker()
            for _ = 1, 40 do spin.content:step(1, 1) end
            assert.are.equal(32, spin.content.numbers[1].value)
        end)

        it("falls back to the stock picker, and logs, when the modal fails", function()
            UnifiedInterface.setEnabled(true)
            ModalTakeovers.fail_for_test = true
            local spin = picker()
            assert.are.equal(SpinWidget, getmetatable(spin))
            assert.is_not_nil(spin.spin_frame)
        end)
    end)

    describe("other takeovers", function()
        it("shows a short key-value page as a modal of values", function()
            UnifiedInterface.setEnabled(true)
            local page = KeyValuePage:new{ title = "Statistics", kv_pairs = { { "Battery", "77%" }, { "Wi-Fi", "Off" } } }
            assert.are.equal(ModalBox, getmetatable(page))
            assert.are.equal(1, #page.buttons)
        end)

        it("applies each move of a short sort list at once", function()
            UnifiedInterface.setEnabled(true)
            local saved = 0
            local sort = SortWidget:new{ title = "Arrange", item_table = { { text = "a" }, { text = "b" } },
                callback = function() saved = saved + 1 end }
            assert.are.equal(ModalBox, getmetatable(sort))
            UIManager:show(sort)
            sort.content:move(2, 1, sort:contentArea())
            assert.are.equal("b", sort.item_table[1].text)
            assert.are.equal(1, saved)
            sort:close()
        end)

        it("lets a long pick commit only on Set", function()
            local chosen
            local box = ModalList.pick{ title = "Pick", items = { { id = "a", text = "A" }, { id = "b", text = "B" } },
                current = "a", on_set = function(id) chosen = id end }
            UIManager:show(box)
            box.content.chosen = "b"
            press(box, "cancel")
            assert.is_nil(chosen)
            box = ModalList.pick{ title = "Pick", items = { { id = "a", text = "A" }, { id = "b", text = "B" } },
                current = "a", on_set = function(id) chosen = id end }
            UIManager:show(box)
            box.content.chosen = "b"
            press(box, "main")
            assert.are.equal("b", chosen)
        end)
    end)
end)
