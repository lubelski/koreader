describe("Layered menu", function()
    local DesignTokens, Event, Geom, LayeredMenu, MenuLayerRow, UIManager, Screen
    local px

    setup(function()
        require("commonrequire")
        DesignTokens = require("ui/designtokens")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        LayeredMenu = require("ui/widget/layeredmenu")
        MenuLayerRow = require("ui/widget/menulayerrow")
        UIManager = require("ui/uimanager")
        Screen = require("device").screen
        px = DesignTokens.px
    end)

    describe("row kinds from old item tables", function()
        local kindOf
        setup(function() kindOf = MenuLayerRow.kindOf end)

        it("goes deeper for a sub-menu, fixed or built", function()
            assert.are.equal("deeper", kindOf{ text = "a", sub_item_table = {} })
            assert.are.equal("deeper", kindOf{ text = "a", sub_item_table_func = function() return {} end })
        end)
        it("is a sub-menu first, even with a check mark", function()
            assert.are.equal("deeper", kindOf{ text = "a", checked_func = function() end, sub_item_table = {} })
        end)
        it("chooses one with checked_func and radio, else switches", function()
            assert.are.equal("choose_one", kindOf{ text = "a", radio = true, checked_func = function() end, callback = function() end })
            assert.are.equal("switch", kindOf{ text = "a", checked_func = function() end, callback = function() end })
            assert.are.equal("switch", kindOf{ text = "a", checked = true })
        end)
        it("is an action with a plain callback", function()
            assert.are.equal("action", kindOf{ text = "a", callback = function() end })
            assert.are.equal("action", kindOf{ text = "a", callback_func = function() end })
        end)
        it("is information with no callback and no children", function()
            assert.are.equal("info", kindOf{ text = "a" })
            assert.are.equal("info", kindOf{ text = "a", hold_callback = function() end })
        end)
        it("honours row_kind, and ignores an unknown one", function()
            assert.are.equal("dialog", kindOf{ text = "a", row_kind = "dialog", callback = function() end })
            assert.are.equal("number", kindOf{ text = "a", row_kind = "number" })
            assert.are.equal("action", kindOf{ text = "a", row_kind = "unheard-of", callback = function() end })
        end)
        it("adds an ellipsis to a dialog row once", function()
            local row = MenuLayerRow.new({ text = "Sleep message", row_kind = "dialog", callback = function() end }, px(274))
            assert.are.equal("Sleep message…", row.text)
            row:free()
            row = MenuLayerRow.new({ text = "Set…", row_kind = "dialog", callback = function() end }, px(274))
            assert.are.equal("Set…", row.text)
            row:free()
        end)
        it("shows a switch's state as a word", function()
            local row = MenuLayerRow.new({ text = "a", checked_func = function() return true end, callback = function() end }, px(274))
            assert.are.equal("On", row.value)
            row:free()
        end)
        it("reads enabled_func and help_text", function()
            local row = MenuLayerRow.new({ text = "a", enabled_func = function() return false end, help_text = "Help." }, px(274))
            assert.is_false(row.enabled)
            assert.is_true(row.has_info)
            row:free()
        end)
    end)

    describe("placing a sub-layer", function()
        local bounds
        before_each(function()
            bounds = Geom:new{ x = px(12), y = px(124), w = Screen:getWidth() - 2 * px(12), h = px(490) }
        end)

        it("starts just below its parent's top when it is tall enough to reach its row from there", function()
            local parent = Geom:new{ x = px(250), y = px(124), w = px(274), h = px(352) }
            local row = Geom:new{ x = px(250), y = px(232), w = px(274), h = px(40) }
            local x, y, max_h = LayeredMenu.placeSubLayer(parent, row, px(300), bounds)
            assert.are.equal(px(250) - px(28), x)
            assert.are.equal(px(124) + px(13), y)
            assert.are.equal(bounds.y + bounds.h - y, max_h)
        end)
        it("rises from its row when it is short, its bottom edge on the row's middle", function()
            local parent = Geom:new{ x = px(250), y = px(124), w = px(274), h = px(352) }
            local row = Geom:new{ x = px(250), y = px(400), w = px(274), h = px(40) }
            local _, y = LayeredMenu.placeSubLayer(parent, row, px(100), bounds)
            assert.are.equal(row.y + math.floor(row.h / 2) - px(100), y)
        end)
        it("covers its whole row when it would end part of the way down it", function()
            local parent = Geom:new{ x = px(250), y = px(124), w = px(274), h = px(352) }
            local row = Geom:new{ x = px(250), y = px(232), w = px(274), h = px(40) }
            local _, y = LayeredMenu.placeSubLayer(parent, row, px(125), bounds)
            assert.are.equal(row.y + row.h - px(125), y)
        end)
        it("always reaches the middle of the row that opened it, and never starts above its parent's drop", function()
            local parent = Geom:new{ x = px(222), y = px(252), w = px(274), h = px(312) }
            for _, h in ipairs({ px(66), px(146), px(232), px(330) }) do
                for _, top in ipairs({ px(280), px(400), px(520) }) do
                    local row = Geom:new{ x = px(222), y = top, w = px(274), h = px(40) }
                    local _, y = LayeredMenu.placeSubLayer(parent, row, h, bounds)
                    local middle = row.y + math.floor(row.h / 2)
                    assert.is_true(y <= middle and y + h >= middle)
                    assert.is_true(y >= bounds.y and y + h <= bounds.y + bounds.h)
                end
            end
        end)
        it("never starts above the bounds", function()
            local parent = Geom:new{ x = px(222), y = px(252), w = px(274), h = px(312) }
            local row = Geom:new{ x = px(222), y = px(400), w = px(274), h = px(40) }
            local _, y = LayeredMenu.placeSubLayer(parent, row, bounds.h + px(100), bounds)
            assert.are.equal(bounds.y, y)
        end)
        it("does not step past the left edge of the bounds", function()
            local parent = Geom:new{ x = px(20), y = px(124), w = px(274), h = px(200) }
            local row = Geom:new{ x = px(20), y = px(152), w = px(274), h = px(40) }
            local x = LayeredMenu.placeSubLayer(parent, row, px(100), bounds)
            assert.are.equal(bounds.x, x)
        end)
    end)

    it("makes one row per tab of an old menu", function()
        local go = function() end
        local items = LayeredMenu.itemsFromTabs({
            { id = "navi", { text = "One" } },
            { id = "filemanager", callback = go },
            { id = "main", { text = "Two" } },
        })
        assert.are.equal(3, #items)
        assert.are.equal("deeper", MenuLayerRow.kindOf(items[1]))
        assert.are.equal(go, items[2].callback)
        assert.are.equal("action", MenuLayerRow.kindOf(items[2]))
    end)

    describe("taps", function()
        local menu, night, ran, closed

        local function tapAt(x, y)
            menu:handleEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 } }))
        end
        local function tapRow(layer, i)
            local rect = layer:rowRect(i)
            tapAt(rect.x + px(30), rect.y + math.floor(rect.h / 2))
        end

        before_each(function()
            night, ran, closed = false, 0, false
            menu = LayeredMenu:new{
                title = "Test",
                item_table = {
                    { text = "Deeper", sub_item_table = {
                        { text = "Inner", sub_item_table = { { text = "Innermost", callback = function() end } } },
                    } },
                    { text = "Night", checked_func = function() return night end, callback = function() night = not night end },
                    { text = "Run", callback = function() ran = ran + 1 end },
                    { text = "Run and stay", keep_menu_open = true, callback = function() ran = ran + 1 end },
                    { text = "Off", enabled = false, callback = function() ran = ran + 1 end },
                    { text = "Info" },
                },
                anchor = Geom:new{ x = Screen:getWidth() - px(56), y = 0, w = px(56), h = px(112) },
                bounds = Geom:new{ x = px(12), y = px(124), w = Screen:getWidth() - 2 * px(12), h = Screen:getHeight() - px(124) - px(12) },
                close_callback = function() closed = true end,
            }
            UIManager:show(menu)
        end)
        after_each(function()
            if not menu.closed then menu:closeAll() end
        end)

        it("opens a sub-layer over the first, and marks the row that opened it", function()
            tapRow(menu.layers[1], 1)
            assert.are.equal(2, #menu.layers)
            assert.are.equal(1, menu.layers[1].opened_row)
            assert.is_nil(menu.layers[2].caret)
            assert.is_not_nil(menu.layers[1].caret)
        end)
        it("closes the layers above when a lower layer is tapped", function()
            tapRow(menu.layers[1], 1)
            tapRow(menu.layers[2], 1)
            assert.are.equal(3, #menu.layers)
            local first = menu.layers[1]
            tapAt(first.x + first.w - px(4), first.y + px(10)) -- the first layer's title bar
            assert.are.equal(1, #menu.layers)
            assert.is_nil(first.opened_row)
        end)
        it("closes everything on a tap outside every layer", function()
            tapAt(px(4), Screen:getHeight() - px(4))
            assert.is_true(menu.closed)
            assert.is_true(closed)
        end)
        it("keeps a switch open and redraws it", function()
                        tapRow(menu.layers[1], 2)
            assert.is_true(night)
            assert.is_falsy(menu.closed)
            assert.are.equal("On", menu.layers[1].rows[2].value)
        end)
        it("closes after an action, unless it keeps the menu open", function()
            tapRow(menu.layers[1], 4)
            assert.are.equal(1, ran)
            assert.is_falsy(menu.closed)
            tapRow(menu.layers[1], 3)
            assert.are.equal(2, ran)
            assert.is_true(menu.closed)
        end)
        it("does nothing on a disabled row or an information row", function()
            tapRow(menu.layers[1], 5)
            tapRow(menu.layers[1], 6)
            assert.are.equal(0, ran)
            assert.is_falsy(menu.closed)
        end)
        it("lets callbacks written for TouchMenu close the menu", function()
            menu.layers[1]:closeMenu()
            assert.is_true(menu.closed)
        end)
    end)
end)
