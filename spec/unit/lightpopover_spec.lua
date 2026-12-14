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
        local function openDoor(i)
            local layer = menu.layers[1]
            local rect, row = layer:rowRect(i), layer.rows[i]
            local door = row:doorRect()
            gesture({ ges = "tap", pos = at(rect.x + door.x + 4, rect.y + door.y + 4) })
        end
        local function doorRow(i)
            local layer = menu.layers[#menu.layers]
            return layer:rowRect(i), layer.rows[i]
        end
        local function step(sign)
            local rect, row = doorRow(1)
            gesture({ ges = "tap", pos = at(rect.x + (sign < 0 and row.minus_x or row.plus_x) + px(10), rect.y + px(20)) })
        end

        it("lands a tap on the brightness rail on the nearest ten", function()
            gesture({ ges = "tap", pos = railPoint(2, 0.72) })
            assert.are.equal(70, powerd.fl_intensity)
            gesture({ ges = "tap", pos = railPoint(2, 0.06) })
            assert.are.equal(10, powerd.fl_intensity)
        end)

        it("moves brightness by one hardware step behind its door, and to either end", function()
            openDoor(2)
            assert.are.equal(2, #menu.layers)
            assert.are.equal("Brightness, Lowest, Highest", texts(menu.layers[2].item_table))
            step(1)
            assert.are.equal(48, powerd.fl_intensity)
            step(-1)
            step(-1)
            assert.are.equal(46, powerd.fl_intensity)
            local rect = doorRow(2) -- Lowest
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.are.equal(1, powerd.fl_intensity)
            assert.are.equal("1%", menu.layers[1].rows[2].value)
            rect = doorRow(3) -- Highest
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.are.equal(100, powerd.fl_intensity)
        end)

        it("gives warmth no door, and its rail the full width", function()
            local warmth, brightness = menu.layers[1].rows[3], menu.layers[1].rows[2]
            assert.is_nil(warmth:doorRect())
            assert.is_not_nil(brightness:doorRect())
            assert.is_true(warmth.rail_w > brightness.rail_w)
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
