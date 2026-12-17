describe("Design tokens on screens of other sizes and scales", function()
    local DesignTokens, Screen
    local saved

    setup(function()
        require("commonrequire")
        DesignTokens = require("ui/designtokens")
        Screen = require("device").screen
    end)

    -- A screen `w` by `h` px, with a Screen DPI setting of `dpi` (nil: none), as
    -- Screen:scaleBySize sees it.
    local function screen(w, h, dpi)
        Screen.getWidth = function() return w end
        Screen.getHeight = function() return h end
        Screen.dpi_override = dpi ~= nil or nil
        Screen.dpi = dpi or Screen.dpi
    end

    before_each(function()
        saved = { getWidth = rawget(Screen, "getWidth"), getHeight = rawget(Screen, "getHeight"),
            dpi = Screen.dpi, dpi_override = Screen.dpi_override }
    end)
    after_each(function()
        Screen.getWidth, Screen.getHeight = saved.getWidth, saved.getHeight
        Screen.dpi, Screen.dpi_override = saved.dpi, saved.dpi_override
    end)

    describe("on the Clara BW at its default scale", function()
        before_each(function() screen(1072, 1448) end)

        it("is the design's canvas, 2 px a unit", function()
            assert.are.equal(2, DesignTokens.unit())
            assert.are.equal(536, DesignTokens.screenW())
            assert.are.equal(724, DesignTokens.screenH())
            assert.are.equal(DesignTokens.canvas.w, DesignTokens.screenW())
        end)

        it("puts a place from the right or the bottom where the design draws it", function()
            for _, x in ipairs({ 516, 506, 490, 504, 529, 526, 472 }) do
                assert.are.equal(DesignTokens.px(x), DesignTokens.px(DesignTokens.fromRight(536 - x)))
            end
            assert.are.equal(DesignTokens.px(660), DesignTokens.px(DesignTokens.fromBottom(64)))
        end)
    end)

    describe("with a Screen DPI setting", function()
        it("at 360, fits fewer units across, and a place from the right stays on the screen", function()
            screen(1072, 1448, 360)
            assert.is_true(DesignTokens.unit() > 2)
            assert.is_true(DesignTokens.screenW() < 536)
            assert.is_true(DesignTokens.px(516) > 1072) -- as drawn, past the edge
            local right = DesignTokens.px(DesignTokens.fromRight(20))
            assert.are.equal(1072 - DesignTokens.px(20), right)
            assert.is_true(right < 1072)
        end)

        it("at 240, fits more units across, and a place from the right is at the edge", function()
            screen(1072, 1448, 240)
            assert.is_true(DesignTokens.unit() < 2)
            assert.is_true(DesignTokens.screenW() > 536)
            assert.are.equal(1072 - DesignTokens.px(20), DesignTokens.px(DesignTokens.fromRight(20)))
        end)
    end)

    describe("a place inside a box", function()
        it("is from the box's right or bottom edge, given the box's size", function()
            screen(1072, 1448)
            assert.are.equal(500 - DesignTokens.px(10), DesignTokens.px(DesignTokens.fromRight(10), 500))
            assert.are.equal(300 - DesignTokens.px(10), DesignTokens.px(DesignTokens.fromBottom(10), 300))
        end)
    end)

    it("tells a place from the edge from a number", function()
        assert.is_true(DesignTokens.isFromEdge(DesignTokens.fromRight(1)))
        assert.is_true(DesignTokens.isFromEdge(DesignTokens.fromBottom(1)))
        assert.is_false(DesignTokens.isFromEdge(20))
    end)

    describe("fit", function()
        it("counts things that fit at the design's spacing, between a least and a most", function()
            -- Home's recent books: 104 wide, 126 apart, from x 20 to the right margin.
            assert.are.equal(4, DesignTokens.fit(496, 104, 126, 1, 4))
            assert.are.equal(3, DesignTokens.fit(434, 104, 126, 1, 4))
            assert.are.equal(4, DesignTokens.fit(900, 104, 126, 1, 4))
            assert.are.equal(1, DesignTokens.fit(50, 104, 126, 1, 4))
        end)

        it("lets the last one end up to half a screen pixel past the room", function()
            -- A 758 x 1024 screen is 535.8 units wide: a quarter pixel short of four books.
            screen(758, 1024)
            local room = DesignTokens.screenW() - 34 - 20
            assert.is_true(room < 482)
            assert.are.equal(4, DesignTokens.fit(room, 104, 126, 1, 4))
            assert.are.equal(3, DesignTokens.fit(481, 104, 126, 1, 4))
        end)
    end)
end)
