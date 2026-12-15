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
        if id == "close" then
            tapAt(box, box.close_rect.x + math.floor(box.close_rect.w / 2), box.close_rect.y + math.floor(box.close_rect.h / 2))
            return
        end
        for _, button in ipairs(box.buttons) do
            if button.id == id then
                tapAt(box, button.rect.x + 1, button.rect.y + 1)
                return
            end
        end
        error("no button " .. id)
    end

    describe("the closing rule", function()
        it("gives a modal that only shows things no footer: the close mark closes it", function()
            local closed = false
            local box = ModalList.values{ title = "Values", rows = { { "Key", "Value" } },
                on_closed = function() closed = true end }
            assert.are.equal(0, #box.buttons)
            assert.are.equal(box.y + box.header_h + 2 * require("ui/designtokens").line(1) + box.content_h, box.y + box.h)
            UIManager:show(box)
            press(box, "close")
            assert.is_false(UIManager:isWidgetShown(box))
            assert.is_true(closed)
        end)
        it("closes a modal that only shows things on a tap on the shade", function()
            local box = ModalList.values{ title = "Values", rows = { { "Key", "Value" } } }
            UIManager:show(box)
            tapAt(box, 1, 1)
            assert.is_false(UIManager:isWidgetShown(box))
        end)
        it("keeps the footer of every other box", function()
            assert.are.equal(1, #ModalBox:new{ title = "x" }.buttons)
            assert.are.equal(1, #ModalList.arrange{ title = "x", items = { { text = "a" } } }.buttons)
        end)
        it("takes a place and a size from its caller, and keeps them whatever its content", function()
            local px = require("ui/designtokens").px
            local content = { height = function() return 10 end, paintTo = function() end }
            local box = ModalBox:new{ title = "x", footer = false, design_top = 40, design_bottom = 652, content = content }
            assert.are.equal(px(40), box.y)
            assert.are.equal(px(652), box.y + box.h)
            assert.are.equal(0, #box.buttons)
            assert.is_true(box.content_h > 10)
        end)
        it("gives a modal that commits one plainly named action, and no Cancel", function()
            local box = ModalBox:new{ title = "A number", closing = "commit" }
            assert.are.equal(1, #box.buttons)
            assert.are.equal("Set", box.buttons[1].text)
            box = ModalBox:new{ title = "Margins", closing = "commit", action_text = "Apply" }
            assert.are.equal("Apply", box.buttons[1].text)
        end)
        it("always has a close mark at the top right, which cancels", function()
            local cancelled, acted = false, false
            local box = ModalBox:new{ title = "A number", closing = "commit",
                on_cancel = function() cancelled = true end, on_action = function() acted = true end }
            UIManager:show(box)
            assert.is_true(box.close_rect.x > box.x + box.w / 2)
            assert.is_true(box.close_rect.y < box.y + box.header_h)
            press(box, "close")
            assert.is_true(cancelled)
            assert.is_false(acted)
            assert.is_false(UIManager:isWidgetShown(box))
        end)
        it("puts extra buttons in rows above the footer, not beside its button", function()
            local used = false
            local box = ModalBox:new{ title = "x", closing = "commit",
                extra_buttons = { { text = "Use default", callback = function() used = true end } } }
            assert.are.equal(2, #box.buttons)
            local row = box.buttons[2]
            assert.is_true(row.row)
            assert.is_true(row.rect.y + row.rect.h <= box.buttons[1].rect.y)
            UIManager:show(box)
            tapAt(box, row.rect.x + 10, row.rect.y + 10)
            assert.is_true(used)
            assert.is_true(UIManager:isWidgetShown(box))
            box:close()
        end)
        it("takes a tap on the shade as the close mark", function()
            local cancelled = false
            local box = ModalBox:new{ title = "x", closing = "commit", on_cancel = function() cancelled = true end }
            UIManager:show(box)
            tapAt(box, 1, 1)
            assert.is_true(cancelled)
            assert.is_false(UIManager:isWidgetShown(box))
        end)
        it("does nothing on a tap on the shade when it may not be dismissed", function()
            local cancelled = false
            local box = ModalBox:new{ title = "x", closing = "commit", dismissable = false,
                on_cancel = function() cancelled = true end }
            UIManager:show(box)
            tapAt(box, 1, 1)
            assert.is_true(UIManager:isWidgetShown(box))
            assert.is_false(cancelled)
            press(box, "close")
            assert.is_true(cancelled)
        end)
        it("has a short bar with the title at the left, and its one button as a cell across the foot", function()
            local box = ModalBox:new{ title = "A number", closing = "commit" }
            local D = ModalBox.D
            local px = require("ui/designtokens").px
            assert.are.equal(px(D.bar.h), box.header_h)
            local cell = box.buttons[1]
            assert.are.equal(box.x, cell.rect.x)
            assert.are.equal(box.w, cell.rect.w)
            assert.are.equal(box.y + box.h - px(D.footer.h), cell.rect.y)
        end)
        it("puts the caller's line at the top of the body", function()
            local box = ModalBox:new{ title = "A number", subtitle = "Applies to dictionary pop-ups" }
            assert.is_not_nil(box.note_widget)
            assert.is_true(box.header_h > require("ui/designtokens").px(ModalBox.D.bar.h))
            assert.is_true(box:contentArea().y > box.y + box.header_h)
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
            press(spin, "close")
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
            assert.are.equal(0, #page.buttons) -- it only shows: no footer, the close mark closes it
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
            press(box, "close")
            assert.is_nil(chosen)
            box = ModalList.pick{ title = "Pick", items = { { id = "a", text = "A" }, { id = "b", text = "B" } },
                current = "a", on_set = function(id) chosen = id end }
            UIManager:show(box)
            box.content.chosen = "b"
            press(box, "main")
            assert.are.equal("b", chosen)
        end)

        it("pages a long pick with a strip at each end and with swipes, and counts nothing", function()
            local items = {}
            for i = 1, 60 do table.insert(items, { id = i, text = "Choice " .. i }) end
            local box = ModalList.pick{ title = "Pick", items = items, current = 1 }
            UIManager:show(box)
            local pick, area = box.content, box:contentArea()
            assert.are.equal(1, pick.pinned)
            assert.are.same({ false, true }, { pick:hasMore() })
            -- The strips are shorter than a row and sit round the page of others.
            local up, down = pick:stripRect(true, area), pick:stripRect(false, area)
            local first, last = pick:slotRect(2, area), pick:slotRect(1 + pick.per_page, area)
            assert.is_true(up.h < first.h)
            assert.are.equal(up.y + up.h, first.y)
            assert.are.equal(last.y + last.h, down.y)
            assert.is_true(down.y + down.h <= area.y + area.h)
            -- A tap on the foot strip, then on the top one.
            pick:onTap(Geom:new{ x = down.x + 20, y = down.y + 4, w = 0, h = 0 }, area)
            assert.are.equal(2, pick.page)
            assert.are.same({ true, true }, { pick:hasMore() })
            pick:onTap(Geom:new{ x = up.x + 20, y = up.y + 4, w = 0, h = 0 }, area)
            assert.are.equal(1, pick.page)
            pick:onTap(Geom:new{ x = up.x + 20, y = up.y + 4, w = 0, h = 0 }, area)
            assert.are.equal(1, pick.page) -- nothing earlier: nothing happens
            -- Swipes.
            pick:onSwipe({ direction = "north" }, area)
            assert.are.equal(2, pick.page)
            pick:onSwipe({ direction = "south" }, area)
            assert.are.equal(1, pick.page)
            pick:onSwipe({ direction = "west" }, area)
            assert.are.equal(1, pick.page)
            -- The last page has nothing later, and a search goes back to the first page.
            pick.page = math.ceil(59 / pick.per_page)
            assert.are.same({ true, false }, { pick:hasMore() })
            pick:setQuery("Choice 5")
            assert.are.equal(1, pick.page)
            box:paintTo(require("device").screen.bb, 0, 0)
            box:close()
        end)
    end)
end)
