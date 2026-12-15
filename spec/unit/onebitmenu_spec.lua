-- ONE-BIT TRIAL: specs for the 1-bit developer menu trial (ui/onebit). Delete with it.
describe("1-bit developer menu (trial)", function()
    local Blitbuffer, DesignTokens, DeveloperMenu, Event, Geom, LayeredMenu, OneBitMenu, PixelFont, UIManager, Screen
    local px

    setup(function()
        require("commonrequire")
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        DeveloperMenu = require("ui/developermenu")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        LayeredMenu = require("ui/widget/layeredmenu")
        OneBitMenu = require("ui/onebit/onebitmenu")
        PixelFont = require("ui/onebit/pixelfont")
        UIManager = require("ui/uimanager")
        Screen = require("device").screen
        px = DesignTokens.px
    end)

    describe("the pixel font", function()
        -- A font of four glyphs: A (3 px wide, 1 blank column), V, the box, and a space.
        local SMALL = table.concat({
            "# A test font.",
            "font: Test",
            "line: 4",
            "ascent: 3",
            "caps: 3",
            "xheight: 2",
            "descent: 1",
            "fallback: U+FFFD",
            "kern U+0041 U+0056 -1",
            "",
            "glyph U+0020",
            "..", "..", "..", "..",
            "",
            "glyph U+0041 A",
            ".#..", "#.#.", "###.", "....",
            "",
            "glyph U+0056 V",
            "#.#.", "#.#.", ".#..", "....",
            "",
            "glyph U+FFFD",
            "###.", "#.#.", "###.", "....",
        }, "\n")

        it("reads the header, the glyphs' rows and the kerning pairs", function()
            local font = PixelFont.parse(SMALL, "test")
            assert.are.equal(4, font.line)
            assert.are.equal(3, font.ascent)
            assert.are.equal(4, font.glyph_count)
            local a = font:glyph(0x41)
            assert.are.equal(4, a.advance)
            assert.are.same({ 1, 1 }, a.runs[0])
            assert.are.same({ 0, 1, 2, 1 }, a.runs[1])
            assert.are.same({ 0, 3 }, a.runs[2])
            assert.is_nil(a.runs[3])
            assert.are.equal(-1, font:kerning(0x41, 0x56))
            assert.are.equal(0, font:kerning(0x56, 0x41))
        end)

        it("measures a string by advances, with a kerning pair and without", function()
            local font = PixelFont.parse(SMALL, "test")
            assert.are.equal(8, font:width("VA"))     -- no pair
            assert.are.equal(7, font:width("AV"))     -- the pair: one closer
            assert.are.equal(6, font:inkWidth("AV"))  -- up to the last ink
            assert.are.equal(10, font:width("A A"))
        end)

        it("draws and measures a character it lacks as its fallback", function()
            local font = PixelFont.parse(SMALL, "test")
            assert.is_false(font:has(0x4E2D))
            assert.are.equal(font:glyph(0xFFFD), font:glyph(0x4E2D))
            assert.are.equal(4, font:width("中"))
            assert.are.equal(8, font:width("A中"))
        end)

        it("paints its ink as whole black pixels and nothing else", function()
            local font = PixelFont.parse(SMALL, "test")
            local bb = Blitbuffer.new(12, 4, Blitbuffer.TYPE_BB8)
            bb:fill(Blitbuffer.COLOR_WHITE)
            font:paint(bb, 0, 0, "AV", Blitbuffer.COLOR_BLACK)
            local want = { ".#.#.#......", "#.##.#......", "###.#.......", "............" }
            for y = 0, 3 do
                local got = {}
                for x = 0, 11 do
                    local v = bb:getPixel(x, y):getColor8().a
                    assert.is_true(v == 0 or v == 0xFF)
                    got[x + 1] = v == 0 and "#" or "."
                end
                assert.are.equal(want[y + 1], table.concat(got))
            end
            bb:free()
        end)

        it("refuses a malformed grid", function()
            assert.has.errors(function() PixelFont.parse(SMALL:gsub("%.#%.%.\n", ".x..\n", 1), "bad") end)
            assert.has.errors(function() PixelFont.parse((SMALL:gsub("glyph U%+FFFD.*$", "")), "bad") end)
            assert.has.errors(function() PixelFont.parse((SMALL:gsub("#%.#%.\n", "#.#..\n", 1)), "bad") end)
        end)

        it("loads the PxOS fonts the trial uses, with their metrics, a known glyph and a kerning pair", function()
            local classic = PixelFont.load("classic/standard")
            assert.are.equal(33, classic.line)
            assert.are.equal(27, classic.ascent)
            assert.are.equal(21, classic.caps)
            assert.are.equal(215, classic.glyph_count)
            -- Classic's l: a 3 px stem from the cap height to the baseline.
            local l = classic:glyph(0x6C)
            assert.are.same({ 0, 3 }, l.runs[6])
            assert.are.same({ 0, 3 }, l.runs[26])
            assert.is_nil(l.runs[5])
            assert.is_nil(l.runs[27])
            local compact = PixelFont.load("compact/standard")
            assert.are.equal(22, compact.line)
            assert.are.equal(14, compact.caps)
            local t, a = compact:glyph(0x54).advance, compact:glyph(0x61).advance
            assert.are.equal(-2, compact:kerning(0x54, 0x61))
            assert.are.equal(t + a - 2, compact:width("Ta"))
            assert.are.equal(215, PixelFont.load("compact/bold").glyph_count)
            assert.are.equal(215, PixelFont.load("thin/bold").glyph_count)
        end)

        it("shortens text that does not fit, with an ellipsis", function()
            local classic = PixelFont.load("classic/standard")
            local fitted = classic:fit("Remote requests", classic:inkWidth("Remote"))
            assert.is_truthy(fitted:find("…$"))
            assert.is_true(classic:inkWidth(fitted) <= classic:inkWidth("Remote"))
            assert.are.equal("Remote", classic:fit("Remote", 1000))
        end)
    end)

    describe("the developer menu", function()
        local dirty, menu

        local function anchor()
            return Geom:new{ x = math.floor(Screen:getWidth() / 2) - px(23), y = px(12), w = px(46), h = px(40) }
        end
        local function bounds()
            return Geom:new{ x = px(12), y = px(64), w = Screen:getWidth() - 2 * px(12), h = Screen:getHeight() - px(76) }
        end
        local function open()
            menu = DeveloperMenu.show(nil, anchor(), bounds(), nil, 10)
            return menu
        end
        local function tapRow(layer, i)
            local rect = layer:rowRect(i)
            menu:handleEvent(Event:new("Gesture", { ges = "tap",
                pos = Geom:new{ x = rect.x + px(30), y = rect.y + math.floor(rect.h / 2), w = 0, h = 0 } }))
        end
        local function rowNamed(layer, text)
            for i, item in ipairs(layer.item_table) do
                if item.text == text then return i end
            end
        end
        local function onGrid(rect)
            local g = OneBitMenu.GRID
            return rect.x % g == 0 and rect.y % g == 0 and (rect.x + rect.w) % g == 0 and (rect.y + rect.h) % g == 0
        end
        -- A screen-sized ground of greys, so that a page pixel left in the rectangle shows.
        local function greyGround()
            local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
            for y = 0, bb:getHeight() - 1 do
                bb:paintRect(0, y, bb:getWidth(), 1, Blitbuffer.Color8(0x11 * (1 + y % 14)))
            end
            return bb
        end
        local function greysIn(bb, rect)
            local n = 0
            for y = rect.y, rect.y + rect.h - 1 do
                for x = rect.x, rect.x + rect.w - 1 do
                    local v = bb:getPixel(x, y):getColor8().a
                    if v ~= 0 and v ~= 0xFF then n = n + 1 end
                end
            end
            return n
        end

        local setDirty
        before_each(function()
            G_reader_settings:makeTrue("developer_mode")
            G_reader_settings:delSetting(OneBitMenu.SETTING)
            dirty = {}
            setDirty = UIManager.setDirty
            UIManager.setDirty = function(this, widget, mode, region)
                table.insert(dirty, { mode = mode, region = region and Geom:new(region) })
                return setDirty(this, widget, mode, region)
            end
        end)
        after_each(function()
            UIManager.setDirty = setDirty
            if menu and not menu.closed then menu:closeAll() end
            menu = nil
            G_reader_settings:delSetting(OneBitMenu.SETTING)
            G_reader_settings:delSetting("developer_mode")
        end)

        it("has a 1-bit menu switch, off unless set, just before Developer mode", function()
            local items = DeveloperMenu.items(nil)
            assert.are.equal("1-bit menu", items[#items - 1].text)
            assert.is_false(items[#items - 1].checked_func())
            assert.is_false(OneBitMenu.isOn())
            G_reader_settings:makeTrue(OneBitMenu.SETTING)
            assert.is_true(OneBitMenu.isOn())
            -- With developer mode off, it is off whatever it says.
            G_reader_settings:makeFalse("developer_mode")
            assert.is_false(OneBitMenu.isOn())
        end)

        it("with the switch off, is a stock layered menu: same paint, same refreshes", function()
            open()
            assert.is_nil(menu.one_bit)
            local layer = menu.layers[1]
            for _, field in ipairs({ "paintTo", "outerRegion", "fitTo", "one_bit" }) do
                assert.is_nil(rawget(layer, field))
            end
            assert.is_not_nil(layer.caret)
            -- The same items through LayeredMenu itself paint the same pixels.
            local stock = LayeredMenu:new{ title = "Developer", item_table = DeveloperMenu.items(nil),
                design_w = DeveloperMenu.DESIGN_W, anchor = anchor(), anchor_gap = 10, bounds = bounds() }
            local a, b = greyGround(), greyGround()
            menu:paintTo(a)
            stock:paintTo(b)
            local differ = 0
            for y = 0, a:getHeight() - 1 do
                for x = 0, a:getWidth() - 1 do
                    if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then differ = differ + 1 end
                end
            end
            assert.are.equal(0, differ)
            a:free()
            b:free()
            stock:onCloseWidget()
            -- A row change refreshes the row as before, "ui", unsnapped.
            dirty = {}
            tapRow(layer, rowNamed(layer, "Keep awake"))
            assert.is_true(#dirty > 0)
            for _, d in ipairs(dirty) do assert.are.equal(LayeredMenu.REFRESH_MODE, d.mode) end
            assert.are.same(layer:rowRect(rowNamed(layer, "Keep awake")), dirty[1].region)
        end)

        it("with the switch on, its rectangle is on the 16 px grid and holds only black and white", function()
            G_reader_settings:makeTrue(OneBitMenu.SETTING)
            open()
            assert.is_true(menu.one_bit)
            local layer = menu.layers[1]
            assert.is_nil(layer.caret)
            local region = layer:outerRegion()
            assert.is_true(onGrid(region))
            assert.are.equal(layer.x + layer.w + OneBitMenu.shadow(), region.x + region.w)
            -- Below the mark, never over it.
            assert.is_true(region.y >= anchor().y + anchor().h)
            local bb = greyGround()
            menu:paintTo(bb)
            assert.are.equal(0, greysIn(bb, region))
            -- The shadow: solid, down and to the right.
            local s = OneBitMenu.shadow()
            assert.are.equal(0, bb:getPixel(layer.x + layer.w + s - 1, layer.y + layer.h):getColor8().a)
            assert.are.equal(0, bb:getPixel(layer.x + s, layer.y + layer.h + s - 1):getColor8().a)
            bb:free()
        end)

        it("asks for fast on opening and on a row change, and ui on closing", function()
            G_reader_settings:makeTrue(OneBitMenu.SETTING)
            open()
            local layer = menu.layers[1]
            local region = layer:outerRegion()
            menu:onShow()
            assert.are.equal("fast", dirty[#dirty].mode)
            assert.are.same(region, dirty[#dirty].region)
            dirty = {}
            tapRow(layer, rowNamed(layer, "Keep awake"))
            assert.is_true(#dirty > 0)
            for _, d in ipairs(dirty) do
                assert.are.equal("fast", d.mode)
                assert.is_true(onGrid(d.region))
                assert.is_true(region:contains(d.region))
            end
            dirty = {}
            menu:closeAll()
            local closing = {}
            for _, d in ipairs(dirty) do if d.region then table.insert(closing, d) end end
            assert.are.equal(1, #closing)
            assert.are.equal("ui", closing[1].mode)
            assert.are.same(region, closing[1].region)
        end)

        it("asks for fast whatever Menu drawing says: no white-first pass, no sharpening", function()
            G_reader_settings:makeTrue(OneBitMenu.SETTING)
            for _, way in ipairs({ "white_first", "one_bit_then_sharpen", "as_now" }) do
                G_reader_settings:saveSetting("developer_menu_drawing", way)
                open()
                dirty = {}
                menu:onShow()
                assert.are.equal(1, #dirty)
                assert.are.equal("fast", dirty[1].mode)
                assert.is_nil(menu.sharpen_task)
                menu:closeAll()
            end
            G_reader_settings:delSetting("developer_menu_drawing")
        end)

        it("gives a deeper layer the same rules: fast to open, ui to close", function()
            menu = LayeredMenu:new{
                title = "Test", one_bit = true, design_w = 300,
                item_table = {
                    { text = "Deeper", sub_item_table = { { text = "Inner", checked = true, callback = function() end } } },
                    { text = "Choose", radio = true, checked = true, callback = function() end },
                },
                anchor = anchor(), bounds = bounds(),
            }
            UIManager:show(menu)
            dirty = {}
            tapRow(menu.layers[1], 1)
            assert.are.equal(2, #menu.layers)
            local sub = menu.layers[2]
            assert.is_true(sub.one_bit)
            assert.is_true(onGrid(sub:outerRegion()))
            for _, d in ipairs(dirty) do assert.are.equal("fast", d.mode) end
            local bb = greyGround()
            menu:paintTo(bb)
            assert.are.equal(0, greysIn(bb, sub:outerRegion()))
            assert.are.equal(0, greysIn(bb, menu.layers[1]:outerRegion()))
            bb:free()
            -- Closing the deeper layer shows the page where it stood out: "ui" there.
            dirty = {}
            menu:closeLayersAbove(menu.layers[1])
            local modes = {}
            for _, d in ipairs(dirty) do modes[d.mode] = true end
            assert.is_true(modes.ui)
        end)

        it("saves the switch and takes effect at once, in the open menu", function()
            open()
            local before = menu.layers[1]:outerRegion()
            local i = rowNamed(menu.layers[1], "1-bit menu")
            dirty = {}
            tapRow(menu.layers[1], i)
            assert.is_true(G_reader_settings:isTrue(OneBitMenu.SETTING))
            assert.is_true(menu.one_bit)
            assert.is_falsy(menu.closed)
            local layer = menu.layers[1]
            assert.is_true(layer.one_bit)
            assert.is_nil(layer.caret)
            assert.is_true(layer.rows[i].checked)
            -- One "ui" refresh over where the old and the new layer were.
            local found = false
            for _, d in ipairs(dirty) do
                if d.mode == "ui" and d.region:contains(before) and d.region:contains(layer:outerRegion()) then found = true end
            end
            assert.is_true(found)
            -- And back.
            tapRow(menu.layers[1], i)
            assert.is_false(G_reader_settings:isTrue(OneBitMenu.SETTING))
            assert.is_nil(menu.one_bit)
            assert.is_not_nil(menu.layers[1].caret)
            assert.are.same(before, menu.layers[1]:outerRegion())
        end)
    end)
end)
