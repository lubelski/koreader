describe("Light popover", function()
    local Device, Event, Geom, LayeredMenu, LightPopover, UIManager, px, Screen

    setup(function()
        require("commonrequire")
        disable_plugins()
        Device = require("device")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        LayeredMenu = require("ui/widget/layeredmenu")
        LightPopover = require("ui/lightpopover")
        UIManager = require("ui/uimanager")
        px = require("ui/designtokens").px
        Screen = Device.screen
    end)

    -- A power daemon with a Clara BW's ranges: brightness 0 to 100, warmth 0 to 10.
    local function fakePowerd()
        local p = { fl_min = 0, fl_max = 100, fl_intensity = 47, on = true,
                    fl_warmth_min = 0, fl_warmth_max = 10, warmth = 30 }
        function p:frontlightIntensity() return self.on and self.fl_intensity or 0 end
        function p:isFrontlightOn() return self.on end
        function p:setIntensity(v) self.fl_intensity = v end
        function p:turnOnFrontlight() self.on = true end
        function p:turnOffFrontlight() self.on = false end
        function p:toggleFrontlight() self.on = not self.on end
        function p:updateResumeFrontlightState() end
        function p:frontlightWarmth() return self.warmth end
        function p:toNativeWarmth(w) return math.floor(w / 10 + 0.5) end
        function p:fromNativeWarmth(n) return n * 10 end
        function p:setWarmth(w) self.warmth = w end
        return p
    end

    local function texts(items)
        local t = {}
        for _, item in ipairs(items) do table.insert(t, item.text) end
        return table.concat(t, ", ")
    end

    after_each(function()
        G_reader_settings:delSetting("night_mode")
    end)

    it("has Screen light, Brightness, Warmth and Night mode", function()
        assert.are.equal("Screen light, Brightness, Warmth, Night mode",
            texts(LightPopover.items({}, fakePowerd())))
    end)

    it("hides Warmth without natural light", function()
        local has = Device.hasNaturalLight
        Device.hasNaturalLight = function() return false end
        local items = LightPopover.items({}, fakePowerd())
        Device.hasNaturalLight = has
        assert.are.equal("Screen light, Brightness, Night mode", texts(items))
    end)

    it("gives warmth one stop per hardware position", function()
        local powerd = fakePowerd()
        assert.are.equal(11, LightPopover.warmthSlider(powerd).stops)
        powerd.fl_warmth_max = 24
        assert.are.equal(25, LightPopover.warmthSlider(powerd).stops)
    end)

    describe("in a layered menu", function()
        local menu, powerd

        before_each(function()
            powerd = fakePowerd()
            menu = LayeredMenu:new{
                title = "Screen appearance", item_table = LightPopover.items({}, powerd), design_w = 324,
                anchor = Geom:new{ x = Screen:getWidth() - px(100), y = px(60), w = px(46), h = px(40) },
            }
            UIManager:show(menu)
        end)
        after_each(function() menu:closeAll() end)

        local function gesture(ges)
            menu:handleEvent(Event:new("Gesture", ges))
        end
        local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
        -- A point on row `i`'s rail at `fraction` of its length.
        local function railPoint(i, fraction)
            local layer = menu.layers[1]
            local rect, row = layer:rowRect(i), layer.rows[i]
            return at(rect.x + row.rail_x + math.floor(row.rail_w * fraction), rect.y + px(57))
        end
        -- The middle of the minus (`sign` -1) or plus (1) half of row `i`'s stepper.
        local function stepperPoint(i, sign)
            local layer = menu.layers[1]
            local rect, row = layer:rowRect(i), layer.rows[i]
            local box = row:stepperRect()
            local x = box.x + math.floor(box.w / 4) + (sign > 0 and math.floor(box.w / 2) or 0)
            return at(rect.x + x, rect.y + box.y + math.floor(box.h / 2))
        end
        local function press(i, sign)
            gesture({ ges = "tap", pos = stepperPoint(i, sign) })
        end

        it("lands a tap on the brightness rail on the nearest ten", function()
            gesture({ ges = "tap", pos = railPoint(2, 0.72) })
            assert.are.equal(70, powerd.fl_intensity)
            gesture({ ges = "tap", pos = railPoint(2, 0.06) })
            assert.are.equal(10, powerd.fl_intensity)
        end)

        it("moves brightness to the next ten with each press of its stepper, from between two", function()
            press(2, -1) -- from 47
            assert.are.equal(40, powerd.fl_intensity)
            press(2, -1)
            assert.are.equal(30, powerd.fl_intensity)
            powerd.fl_intensity = 47
            press(2, 1)
            assert.are.equal(50, powerd.fl_intensity)
            press(2, 1)
            assert.are.equal(60, powerd.fl_intensity)
            assert.are.equal("60%", menu.layers[1].rows[2].value)
            assert.are.equal(1, #menu.layers) -- the popover stays open, and nothing opens over it
        end)

        it("moves warmth one stop with each press of its stepper", function()
            press(3, 1) -- from 3 of 10
            assert.are.equal(40, powerd.warmth)
            press(3, -1)
            press(3, -1)
            assert.are.equal(20, powerd.warmth)
            assert.are.equal(1, #menu.layers)
        end)

        it("does nothing on minus at the lowest tick, or on plus at the highest", function()
            powerd.fl_intensity = 100
            press(2, 1)
            assert.are.equal(100, powerd.fl_intensity)
            assert.is_true(powerd.on)
            powerd.fl_intensity, powerd.on = 0, false
            press(2, -1)
            assert.are.equal(0, powerd.fl_intensity)
            assert.is_false(powerd.on)
            powerd.warmth = 0
            press(3, -1)
            assert.are.equal(0, powerd.warmth)
            powerd.warmth = 100
            press(3, 1)
            assert.are.equal(100, powerd.warmth)
        end)

        it("turns the light off with minus from the lowest ten, and on again at that ten with plus", function()
            local function row() return menu.layers[1].rows[2] end
            powerd.fl_intensity = 30
            menu:refreshAll()
            press(2, -1)
            assert.are.equal(20, powerd.fl_intensity)
            press(2, -1)
            assert.are.equal(10, powerd.fl_intensity)
            assert.are.equal(10, row().position)
            press(2, -1) -- off: the level is kept, and the knob shows it
            assert.is_false(powerd.on)
            assert.are.equal(10, powerd.fl_intensity)
            assert.are.equal(10, row().position)
            assert.is_false(menu.layers[1].item_table[1].checked_func()) -- Screen light reads off
            press(2, -1) -- minus while off changes nothing
            assert.is_false(powerd.on)
            assert.are.equal(10, powerd.fl_intensity)
            assert.are.equal(10, row().position)
            press(2, 1) -- on again at the kept level; the knob does not move
            assert.is_true(powerd.on)
            assert.are.equal(10, powerd.fl_intensity)
            assert.are.equal(10, row().position)
            press(2, 1)
            assert.is_true(powerd.on)
            assert.are.equal(20, powerd.fl_intensity)
            assert.are.equal(20, row().position)
            assert.are.equal(1, #menu.layers)
        end)

        it("turns the light on at the lowest ten with plus, when it is off with no level kept", function()
            powerd.fl_intensity, powerd.on = 0, false
            press(2, 1)
            assert.is_true(powerd.on)
            assert.are.equal(10, powerd.fl_intensity)
        end)

        it("gives both sliders a stepper and no door, and rails that end at the same x", function()
            local brightness, warmth = menu.layers[1].rows[2], menu.layers[1].rows[3]
            for _, row in ipairs({ brightness, warmth }) do
                assert.is_not_nil(row:stepperRect())
                assert.is_nil(row:doorRect())
            end
            assert.are.equal(brightness.rail_x, warmth.rail_x)
            assert.are.equal(brightness.rail_w, warmth.rail_w)
            assert.is_true(brightness.rail_x + brightness.rail_w < brightness:stepperRect().x)
        end)

        it("never reads a press on the stepper as a tap on the rail, and moves no knob on a drag from it", function()
            local row = menu.layers[1].rows[2]
            local box = row:stepperRect()
            -- The stepper's left edge, and the gap just before it, are minus, not the rail.
            assert.are.equal("minus", row:partAt(box.x, box.y + 4))
            assert.are.equal("minus", row:partAt(box.x - px(4), box.y + 4))
            assert.are.equal("plus", row:partAt(box.x + box.w - 2, box.y + 4))
            -- A drag from the stepper onto the rail moves nothing.
            local from = stepperPoint(2, -1)
            gesture({ ges = "pan", start_pos = from, pos = railPoint(2, 0.5) })
            gesture({ ges = "pan_release", pos = railPoint(2, 0.2) })
            assert.are.equal(47, powerd.fl_intensity)
            gesture({ ges = "swipe", pos = from, end_pos = railPoint(2, 0.2), direction = "west" })
            assert.are.equal(47, powerd.fl_intensity)
            gesture({ ges = "hold", pos = from })
            gesture({ ges = "hold_release", pos = railPoint(2, 0.2) })
            assert.are.equal(47, powerd.fl_intensity)
        end)

        it("turns the light off at the rail's start, and on again further along", function()
            gesture({ ges = "tap", pos = railPoint(2, 0) })
            assert.is_false(powerd.on)
            gesture({ ges = "tap", pos = railPoint(2, 0.5) })
            assert.is_true(powerd.on)
            assert.are.equal(50, powerd.fl_intensity)
        end)

        it("moves the knob only when a drag is released", function()
            local start, finish = railPoint(2, 0.47), railPoint(2, 0.91)
            gesture({ ges = "pan", start_pos = start, pos = railPoint(2, 0.7) })
            assert.are.equal(47, powerd.fl_intensity)
            gesture({ ges = "pan_release", pos = finish })
            assert.are.equal(90, powerd.fl_intensity)
            gesture({ ges = "swipe", pos = railPoint(2, 0.9), end_pos = railPoint(2, 0.2), direction = "west" })
            assert.are.equal(20, powerd.fl_intensity)
        end)

        it("steps warmth by hardware position", function()
            gesture({ ges = "tap", pos = railPoint(3, 0.64) })
            assert.are.equal(60, powerd.warmth) -- position 6 of 10
        end)

        it("switches the light off and on", function()
            local rect = menu.layers[1]:rowRect(1)
            gesture({ ges = "tap", pos = at(rect.x + rect.w - px(20), rect.y + px(20)) })
            assert.is_false(powerd.on)
        end)

        it("switches night mode through the reader's own event, and shows its state", function()
            -- Stands in for the device listener, which is what hears the event in a book.
            local heard = 0
            local listener = require("ui/widget/widget"):new{}
            function listener:onToggleNightMode()
                heard = heard + 1
                G_reader_settings:flipNilOrFalse("night_mode")
            end
            UIManager:show(listener)
            local layer = menu.layers[1]
            assert.is_false(layer.item_table[4].checked_func())
            local rect = layer:rowRect(4)
            gesture({ ges = "tap", pos = at(rect.x + rect.w - px(20), rect.y + px(20)) })
            UIManager:close(listener)
            assert.are.equal(1, heard)
            assert.is_true(layer.item_table[4].checked_func())
            assert.are.equal(1, #menu.layers) -- the popover stays open
        end)
    end)
end)
