describe("Design tokens", function()
    local Blitbuffer, DesignTokens, Screen
    local INK, PAPER, GREY = 0x00, 0xFF, 0x80

    setup(function()
        require("commonrequire")
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        Screen = require("device").screen
    end)

    -- A buffer whose left half is paper, then a band of mid grey, then ink.
    local function page(w, h)
        local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
        bb:fill(Blitbuffer.COLOR_WHITE)
        local third = math.floor(w / 3)
        bb:paintRect(third, 0, third, h, Blitbuffer.Color8(GREY))
        bb:paintRect(2 * third, 0, w - 2 * third, h, Blitbuffer.COLOR_BLACK)
        return bb, third
    end
    local function values(bb, x0, x1, h)
        local seen = {}
        for row = 0, h - 1 do
            for col = x0, x1 - 1 do
                local v = bb:getPixel(col, row):getColor8().a
                seen[v] = (seen[v] or 0) + 1
            end
        end
        return seen
    end

    describe("shadows and the shade, by day and in night mode", function()
        local night_before
        before_each(function() night_before = Screen.night_mode end)
        after_each(function() Screen.night_mode = night_before end)

        it("darken with ink by day", function()
            Screen.night_mode = false
            local dark, night = DesignTokens.darkening()
            assert.are.equal(DesignTokens.colour.ink, dark)
            assert.is_false(night)
            local bb, third = page(48, 16)
            DesignTokens.paintShade(bb, 0, 0, 48, 16)
            -- Paper gains ink dots, one in eight, and ink is left alone.
            local on_paper = values(bb, 0, third, 16)
            assert.are.equal(third * 16 / 8, on_paper[INK])
            assert.are.same({ [INK] = (48 - 2 * third) * 16 }, values(bb, 2 * third, 48, 16))
            bb:free()
        end)

        it("darken with paper in night mode, where the screen shows the negative", function()
            Screen.night_mode = true
            local dark, night = DesignTokens.darkening()
            assert.are.equal(DesignTokens.colour.paper, dark)
            assert.is_true(night)
            local bb, third = page(48, 16)
            DesignTokens.paintShade(bb, 0, 0, 48, 16)
            -- The ground, dark on the screen, is untouched: nothing lightens it.
            assert.are.same({ [PAPER] = third * 16 }, values(bb, 0, third, 16))
            -- The letters lose one pixel in eight.
            local on_ink = values(bb, 2 * third, 48, 16)
            assert.are.equal((48 - 2 * third) * 16 / 8, on_ink[PAPER])
            bb:free()
        end)

        it("a box's shadow sends a letter's grey edge the dark way in both", function()
            for _, night in ipairs({ false, true }) do
                Screen.night_mode = night
                local bb, third = page(48, 40)
                -- A box in the top left corner: its shadow runs along the bottom, over all three bands.
                local depth = DesignTokens.paintBoxShadow(bb, 0, 0, 48 - 8, 8)
                local grey_band = values(bb, third, 2 * third, 8 + depth)
                local below = {}
                for row = 8, 8 + depth - 1 do
                    for col = third, 2 * third - 1 do
                        local v = bb:getPixel(col, row):getColor8().a
                        below[v] = (below[v] or 0) + 1
                    end
                end
                -- Under the shadow no grey is left, and it went to the dark side of the screen.
                assert.is_nil(below[GREY])
                if night then assert.is_nil(below[INK]) else assert.is_nil(below[PAPER]) end
                -- Above the shadow the grey is as it was.
                assert.is_true((grey_band[GREY] or 0) >= third * 8)
                bb:free()
            end
        end)
    end)
end)
