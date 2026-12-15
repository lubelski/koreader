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
        it("rises from its row when it is short, its bottom edge on the chevron's tip", function()
            local parent = Geom:new{ x = px(250), y = px(124), w = px(274), h = px(352) }
            local row = Geom:new{ x = px(250), y = px(400), w = px(274), h = px(40) }
            local tip = row.y + px(19)
            local _, y = LayeredMenu.placeSubLayer(parent, row, px(100), bounds, tip)
            assert.are.equal(tip - px(100), y)
            -- With no chevron given, the row's middle.
            _, y = LayeredMenu.placeSubLayer(parent, row, px(100), bounds)
            assert.are.equal(row.y + math.floor(row.h / 2) - px(100), y)
        end)
        it("rises from a slider's door with its bottom edge on the door's chevron, below the row's middle", function()
            local row_item = { text = "Margins", row_kind = "slider", slider = {
                stops = 9, get = function() return 1 end, set = function() end, door = function() return {} end } }
            local slider_row = MenuLayerRow.new(row_item, px(324))
            local tip = slider_row:chevronTipY()
            local door = slider_row:doorRect()
            assert.is_true(tip > door.y and tip < door.y + door.h)
            assert.is_true(tip > math.floor(slider_row.h / 2))
            local parent = Geom:new{ x = px(196), y = px(124), w = px(324), h = px(425) }
            local row = Geom:new{ x = px(196), y = px(283), w = px(324), h = slider_row.h }
            local _, y = LayeredMenu.placeSubLayer(parent, row, px(140), bounds, row.y + tip)
            assert.are.equal(row.y + tip - px(140), y)
            slider_row:free()
        end)
        it("takes a deeper row's tip from where its chevron is painted", function()
            local deeper = MenuLayerRow.new({ text = "Page", sub_item_table = { { text = "x" } } }, px(274))
            local tip = deeper:chevronTipY()
            assert.is_true(tip > px(8) and tip < deeper.h - px(8))
            deeper:free()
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

    describe("a slider's door", function()
        local menu, position, opened_at_tap
        before_each(function()
            position, opened_at_tap = 3, nil
            menu = LayeredMenu:new{
                title = "Test", design_w = 324,
                item_table = {
                    { text = "Slider", row_kind = "slider", slider = {
                        stops = 11, get = function() return position end, set = function(p) position = p end,
                        door = function()
                            opened_at_tap = menu.layers[1].opened_row -- drawn open before the layer is built
                            return { { text = "Finer", row_kind = "number", value_func = function() return position end,
                                increase_callback = function() position = position + 1 end } }
                        end,
                    } },
                    { text = "Plain", row_kind = "slider", slider = { stops = 5, get = function() return 0 end, set = function() end } },
                },
                anchor = Geom:new{ x = Screen:getWidth() - px(100), y = 0, w = px(46), h = px(100) },
            }
            UIManager:show(menu)
        end)
        after_each(function() if not menu.closed then menu:closeAll() end end)

        it("takes the room of the rail's end, and only on a slider that has one", function()
            local with, without = menu.layers[1].rows[1], menu.layers[1].rows[2]
            assert.is_not_nil(with:doorRect())
            assert.is_nil(without:doorRect())
            assert.is_true(with.rail_w < without.rail_w)
        end)

        it("opens its layer from the slider row, lit at the tap, and fills the door alone", function()
            local layer = menu.layers[1]
            local rect, row = layer:rowRect(1), layer.rows[1]
            local door = row:doorRect()
            menu:handleEvent(Event:new("Gesture", { ges = "tap",
                pos = Geom:new{ x = rect.x + door.x + 4, y = rect.y + door.y + 4, w = 0, h = 0 } }))
            assert.are.equal(2, #menu.layers)
            assert.are.equal(1, opened_at_tap)
            assert.are.equal(1, layer.opened_row)
            assert.is_true(layer:isActive(1))
            assert.is_false(layer:isFilled(1))
            menu:paintTo(Screen.bb)
            assert.is_true(layer.rows[1].door_open)
            -- A change in the door's layer shows on the slider row under it.
            local finer = menu.layers[2]
            local frect, frow = finer:rowRect(1), finer.rows[1]
            menu:handleEvent(Event:new("Gesture", { ges = "tap",
                pos = Geom:new{ x = frect.x + frow.plus_x + 4, y = frect.y + 4, w = 0, h = 0 } }))
            assert.are.equal(4, position)
            assert.are.equal(4, layer.rows[1].position)
        end)
    end)

    describe("a slider's stepper", function()
        local step
        setup(function() step = MenuLayerRow.stepPosition end)

        it("moves to the next tick that way, from a tick or between two", function()
            local slider = { stops = 101, ticks = { 0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100 } }
            assert.are.equal(40, step(slider, 47, -1))
            assert.are.equal(50, step(slider, 47, 1))
            assert.are.equal(30, step(slider, 40, -1))
            assert.are.equal(50, step(slider, 40, 1))
        end)

        it("moves one position on a slider with no ticks", function()
            assert.are.equal(3, step({ stops = 5 }, 2, 1))
            assert.are.equal(1, step({ stops = 5 }, 2, -1))
        end)

        it("goes nowhere past the lowest tick or the highest, or the scale's ends", function()
            local slider = { stops = 11, ticks = { 0, 5, 10 } }
            assert.is_nil(step(slider, 0, -1))
            assert.is_nil(step(slider, 10, 1))
            assert.is_nil(step({ stops = 5 }, 0, -1))
            assert.is_nil(step({ stops = 5 }, 4, 1))
        end)

        it("takes the place of a door, so a slider shows one or the other", function()
            local row = MenuLayerRow.new({ text = "Both", row_kind = "slider", slider = {
                stops = 5, get = function() return 0 end, set = function() end,
                stepper = true, door = function() return {} end } }, px(324))
            assert.is_not_nil(row:stepperRect())
            assert.is_nil(row:doorRect())
            row:free()
        end)

        it("asks the slider's handle_step first, and steps to the next tick only when it declines", function()
            local position, asked, handled = 2, {}, false
            local menu = LayeredMenu:new{
                title = "Test", design_w = 324,
                item_table = { { text = "Slider", row_kind = "slider", slider = {
                    stops = 5, stepper = true,
                    get = function() return position end, set = function(p) position = p end,
                    handle_step = function(direction)
                        table.insert(asked, direction)
                        return handled
                    end,
                } } },
                anchor = Geom:new{ x = Screen:getWidth() - px(100), y = 0, w = px(46), h = px(100) },
            }
            UIManager:show(menu)
            local function press(sign)
                local layer = menu.layers[1]
                local rect, box = layer:rowRect(1), layer.rows[1]:stepperRect()
                local x = box.x + math.floor(box.w / 4) + (sign > 0 and math.floor(box.w / 2) or 0)
                menu:handleEvent(Event:new("Gesture", { ges = "tap",
                    pos = Geom:new{ x = rect.x + x, y = rect.y + box.y + math.floor(box.h / 2), w = 0, h = 0 } }))
            end
            press(1)
            assert.are.equal(3, position) -- declined: the usual step
            handled = true
            press(-1)
            assert.are.equal(3, position) -- dealt with: no step
            assert.are.same({ 1, -1 }, asked)
            assert.are.equal(1, #menu.layers)
            menu:closeAll()
        end)
    end)

    describe("a row of cells", function()
        local Blitbuffer
        local menu, value, sets
        setup(function() Blitbuffer = require("ffi/blitbuffer") end)
        local function cellsItem(choices)
            return { text = "Layout", row_kind = "cells", cells = {
                choices = choices,
                get = function() return value end,
                set = function(v) value, sets = v, sets + 1 end,
            } }
        end
        local function open(choices)
            menu = LayeredMenu:new{
                title = "View", design_w = 250,
                item_table = { cellsItem(choices or { { value = "list", mark = "list" }, { value = "grid", mark = "grid" } }) },
                anchor = Geom:new{ x = Screen:getWidth() - px(51), y = px(72), w = px(46), h = px(40) },
            }
            UIManager:show(menu)
        end
        before_each(function() value, sets = "list", 0 end)
        after_each(function() if menu and not menu.closed then menu:closeAll() end end)

        local function tapCell(k)
            local layer = menu.layers[1]
            local rect, cell = layer:rowRect(1), layer.rows[1]:cellRect(k)
            menu:handleEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{
                x = rect.x + cell.x + math.floor(cell.w / 2), y = rect.y + cell.y + math.floor(cell.h / 2), w = 0, h = 0 } }))
        end
        -- Whether cell `k` has the dotted fill: ink in a corner of it, clear of its mark.
        local function filled(k)
            local layer = menu.layers[1]
            local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
            bb:fill(Blitbuffer.COLOR_WHITE)
            menu:paintTo(bb, 0, 0)
            local rect, cell = layer:rowRect(1), layer.rows[1]:cellRect(k)
            local ink = 0
            for y = rect.y + cell.y + px(3), rect.y + cell.y + px(8) do
                for x = rect.x + cell.x + px(3), rect.x + cell.x + px(10) do
                    if bb:getPixel(x, y):getColor8().a < 0x80 then ink = ink + 1 end
                end
            end
            bb:free()
            return ink > 0
        end

        it("is a kind of its own, a taller row with its box at the right end", function()
            assert.are.equal("cells", MenuLayerRow.kindOf(cellsItem({})))
            open()
            local layer = menu.layers[1]
            local row = layer.rows[1]
            assert.is_true(row.h > px(MenuLayerRow.HEIGHT))
            local last = row:cellRect(2)
            assert.are.equal(row.w - px(14), last.x + last.w)
            assert.are.equal(px(30), last.h) -- as tall as a slider's stepper
            assert.is_nil(row:cellRect(3))
        end)

        it("sets at a tap on a cell, the menu staying open and the fill moving to that cell", function()
            open()
            assert.is_true(filled(1))
            assert.is_false(filled(2))
            tapCell(2)
            assert.are.equal("grid", value)
            assert.are.equal(1, sets)
            assert.is_falsy(menu.closed)
            assert.are.equal(1, #menu.layers)
            assert.are.equal("grid", menu.layers[1].rows[1].chosen)
            assert.is_false(filled(1))
            assert.is_true(filled(2))
        end)

        it("does nothing on a tap on the cell in force, or on the label", function()
            open()
            tapCell(1)
            assert.are.equal(0, sets)
            local rect = menu.layers[1]:rowRect(1)
            menu:handleEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{
                x = rect.x + px(30), y = rect.y + math.floor(rect.h / 2), w = 0, h = 0 } }))
            assert.are.equal(0, sets)
            assert.is_falsy(menu.closed)
        end)

        it("holds three cells as well, each a short word", function()
            open({ { value = "s", text = "S" }, { value = "m", text = "M" }, { value = "l", text = "L" } })
            value = "s"
            menu:refreshAll()
            local row = menu.layers[1].rows[1]
            assert.are.equal(3, row.cells_n)
            assert.is_not_nil(row.cell_words[3])
            tapCell(3)
            assert.are.equal("l", value)
            assert.is_true(filled(3))
        end)
    end)

    describe("a menu too long for its room", function()
        local menu, layer

        local function gesture(ges)
            menu:handleEvent(Event:new("Gesture", ges))
        end
        local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end

        before_each(function()
            local items = {}
            for i = 1, 30 do
                table.insert(items, { text = "Item " .. i, keep_menu_open = true, callback = function() end })
            end
            menu = LayeredMenu:new{
                title = "Long",
                item_table = items,
                anchor = Geom:new{ x = Screen:getWidth() - px(56), y = 0, w = px(56), h = px(112) },
                bounds = Geom:new{ x = px(12), y = px(124), w = Screen:getWidth() - 2 * px(12), h = px(420) },
            }
            UIManager:show(menu)
            layer = menu.layers[1]
        end)
        after_each(function()
            if not menu.closed then menu:closeAll() end
        end)

        it("pages, with a strip shorter than a row at each end and whole rows between", function()
            assert.is_true(layer.paged)
            assert.is_true(layer.page_count > 1)
            local top, bottom = layer:slotRect(1), layer:slotRect(layer.slots)
            local row_h = px(MenuLayerRow.HEIGHT)
            assert.is_true(top.h < row_h)
            assert.are.equal(top.h, bottom.h)
            assert.are.equal(top.y + top.h, layer:rowRect(1).y)
            assert.are.equal(layer:rowRect(layer.per_page).y + row_h, bottom.y)
            assert.is_true(layer.y + layer.h <= menu.bounds.y + menu.bounds.h)
            -- The strips are the targets, the rows keep theirs.
            assert.are.equal("earlier", (layer:hit(at(layer.x + 20, top.y + 2))))
            assert.are.equal("later", (layer:hit(at(layer.x + 20, bottom.y + 2))))
            local what, i = layer:hit(at(layer.x + 20, top.y + top.h + 2))
            assert.are.same({ "row", 1 }, { what, i })
        end)

        it("says there is more with a chevron, and only that way", function()
            assert.are.same({ false, true }, { layer:hasMore() })
            menu:turnPage(layer, 1)
            assert.are.same({ true, true }, { layer:hasMore() })
            menu:turnPage(layer, layer.page_count)
            assert.are.equal(2, layer.page) -- a step past the end does nothing
            layer.page = layer.page_count
            assert.are.same({ true, false }, { layer:hasMore() })
        end)

        it("turns the page on a tap on a strip", function()
            local top, bottom = layer:slotRect(1), layer:slotRect(layer.slots)
            gesture({ ges = "tap", pos = at(layer.x + px(40), bottom.y + math.floor(bottom.h / 2)) })
            assert.are.equal(2, layer.page)
            assert.is_not_nil(layer:rowRect(layer.per_page + 1))
            gesture({ ges = "tap", pos = at(layer.x + px(40), top.y + math.floor(top.h / 2)) })
            assert.are.equal(1, layer.page)
            gesture({ ges = "tap", pos = at(layer.x + px(40), top.y + math.floor(top.h / 2)) })
            assert.are.equal(1, layer.page) -- nothing earlier: nothing happens
            assert.are.equal(1, #menu.layers)
        end)

        it("turns the page on a swipe up or down, and on a slow drag", function()
            local mid = at(layer.x + px(60), layer:rowRect(2).y + 4)
            gesture({ ges = "swipe", direction = "north", pos = mid })
            assert.are.equal(2, layer.page)
            gesture({ ges = "swipe", direction = "south", pos = mid })
            assert.are.equal(1, layer.page)
            gesture({ ges = "swipe", direction = "east", pos = mid })
            assert.are.equal(1, layer.page)
            -- A drag too slow to be a swipe, up by more than a row.
            gesture({ ges = "pan", pos = mid, start_pos = mid })
            gesture({ ges = "pan_release", pos = at(mid.x + 6, mid.y - px(MenuLayerRow.HEIGHT) - 10) })
            assert.are.equal(2, layer.page)
            -- A small wobble is not a scroll.
            gesture({ ges = "pan", pos = mid, start_pos = mid })
            gesture({ ges = "pan_release", pos = at(mid.x, mid.y + 8) })
            assert.are.equal(2, layer.page)
        end)

        it("leaves a swipe on a menu that fits alone", function()
            menu:closeAll()
            menu = LayeredMenu:new{
                title = "Short",
                item_table = { { text = "One", callback = function() end }, { text = "Two", callback = function() end } },
                anchor = Geom:new{ x = Screen:getWidth() - px(56), y = 0, w = px(56), h = px(112) },
                bounds = Geom:new{ x = px(12), y = px(124), w = Screen:getWidth() - 2 * px(12), h = px(420) },
            }
            UIManager:show(menu)
            local short = menu.layers[1]
            assert.is_false(short.paged)
            gesture({ ges = "swipe", direction = "north", pos = at(short.x + px(40), short:rowRect(1).y + 4) })
            assert.are.equal(1, short.page)
            assert.are.equal(1, #menu.layers)
        end)
    end)
end)
