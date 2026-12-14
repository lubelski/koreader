describe("Text menu", function()
    local DocumentRegistry, Event, Geom, ReaderUI, TextMenu, Screen, px
    local sample_epub = "spec/front/unit/data/juliet.epub"
    local sample_pdf = "spec/front/unit/data/sample.pdf"
    local readerui

    setup(function()
        require("commonrequire")
        disable_plugins()
        DocumentRegistry = require("document/documentregistry")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        ReaderUI = require("apps/reader/readerui")
        TextMenu = require("ui/textmenu")
        Screen = require("device").screen
        px = require("ui/designtokens").px
        readerui = ReaderUI:new{ dimen = Screen:getSize(), document = DocumentRegistry:openDocument(sample_epub) }
        readerui:paintTo(Screen.bb, 0, 0)
    end)

    teardown(function()
        readerui:closeDocument()
        readerui:onClose()
    end)

    local function texts(items)
        local t = {}
        for _, item in ipairs(items) do table.insert(t, item.text) end
        return table.concat(t, ", ")
    end
    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function c(name) return readerui.document.configurable[name] end

    it("is for reflowable books only", function()
        assert.is_true(TextMenu.isFor(readerui))
        local pdf = ReaderUI:new{ dimen = Screen:getSize(), document = DocumentRegistry:openDocument(sample_pdf) }
        assert.is_false(TextMenu.isFor(pdf))
        pdf:closeDocument()
        pdf:onClose()
    end)

    it("has the quick controls and two doors", function()
        assert.are.equal("Font, Size, Margins, Line spacing, More font styling, Page layout",
            texts(TextMenu.items(readerui)))
    end)

    describe("in a layered menu", function()
        local menu
        before_each(function()
            menu = TextMenu.show(readerui, Geom:new{ x = Screen:getWidth() - px(170), y = px(60), w = px(46), h = px(40) })
        end)
        after_each(function() menu:closeAll() end)

        local function gesture(ges) menu:handleEvent(Event:new("Gesture", ges)) end
        local function layer() return menu.layers[#menu.layers] end
        local function rowNamed(text)
            local l = layer()
            for i, item in ipairs(l.item_table) do
                if item.text == text then return l:rowRect(i), l.rows[i], i end
            end
            error("no row " .. text)
        end
        local function railPoint(text, fraction)
            local rect, row = rowNamed(text)
            return at(rect.x + row.rail_x + math.floor(row.rail_w * fraction + 0.5), rect.y + px(57))
        end
        -- Open the door of slider row `text` in the top layer.
        local function openDoor(text)
            local rect, row = rowNamed(text)
            local door = row:doorRect()
            gesture({ ges = "tap", pos = at(rect.x + door.x + math.floor(door.w / 2), rect.y + door.y + math.floor(door.h / 2)) })
        end
        -- Tap minus (-1) or plus (1) on number row `text` in the top layer.
        local function step(text, sign)
            local rect, row = rowNamed(text)
            local x = sign < 0 and row.minus_x or row.plus_x
            gesture({ ges = "tap", pos = at(rect.x + x + px(10), rect.y + px(20)) })
        end
        local function tapRow(text)
            local rect = rowNamed(text)
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
        end

        it("sets the size on whole points from the rail, and by half a point behind its door", function()
            local sizes = G_defaults:readSetting("DCREREADER_CONFIG_FONT_SIZES")
            local low, high = sizes[1], sizes[#sizes]
            -- 30% along: the nearest whole size to low + 0.3 * (high - low)
            gesture({ ges = "tap", pos = railPoint("Size", 0.3) })
            local expected = math.floor(low + 0.3 * (high - low) + 0.5)
            assert.are.equal(expected, c("font_size"))
            assert.are.equal(expected, readerui.document.configurable.font_size)
            openDoor("Size")
            assert.are.equal(2, #menu.layers)
            assert.are.equal("Size, Back to the default, Make this the default", texts(layer().item_table))
            local size_row = menu.layers[1].rows[2]
            assert.are.equal(2, menu.layers[1].opened_row) -- the slider row opened it
            step("Size", 1)
            assert.are.equal(expected + 0.5, c("font_size"))
            -- The slider row under the door shows the new value.
            assert.are.equal(tostring(expected + 0.5), menu.layers[1].rows[2].value)
            assert.is_true(size_row.door_open or menu.layers[1]:isActive(2))
        end)

        it("goes back to the default, and makes a value the default, behind a door", function()
            local key = "copt_font_size"
            local saved = G_reader_settings:readSetting(key)
            G_reader_settings:delSetting(key)
            local default = TextMenu.option("font_size").default_value
            TextMenu.apply(readerui, "font_size", default)
            menu:refreshAll()
            openDoor("Size")
            local _, back = rowNamed("Back to the default")
            local _, make = rowNamed("Make this the default")
            assert.are.equal(tostring(default), back.value)
            assert.is_false(back.enabled)
            assert.is_false(make.enabled)
            step("Size", 1)
            _, back = rowNamed("Back to the default")
            assert.is_true(back.enabled)
            tapRow("Make this the default")
            assert.are.equal(default + 0.5, G_reader_settings:readSetting(key))
            _, back = rowNamed("Back to the default")
            assert.are.equal(tostring(default + 0.5), back.value)
            assert.is_false(back.enabled)
            step("Size", 1)
            tapRow("Back to the default")
            assert.are.equal(default + 0.5, c("font_size"))
            if saved ~= nil then G_reader_settings:saveSetting(key, saved) else G_reader_settings:delSetting(key) end
        end)

        it("sets left and right margins on their own behind Margins' door", function()
            gesture({ ges = "tap", pos = railPoint("Margins", 0.15) }) -- the second preset
            local start = c("h_page_margins")
            openDoor("Margins")
            assert.are.equal("Left, Right, Back to the default, Make this the default", texts(layer().item_table))
            step("Left", 1)
            assert.are.same({ start[1] + 1, start[2] }, c("h_page_margins"))
            step("Right", -1)
            assert.are.same({ start[1] + 1, start[2] - 1 }, c("h_page_margins"))
            assert.are.same({ start[1] + 1, start[3] or start[2] - 1 },
                { readerui.typeset.unscaled_margins[1], readerui.typeset.unscaled_margins[3] })
        end)

        it("steps weight and contrast by the stock fine steps behind their doors", function()
            tapRow("More font styling")
            TextMenu.apply(readerui, "font_base_weight", 0)
            menu:refreshAll()
            openDoor("Weight")
            step("Weight", 1)
            assert.are.equal(0.25, c("font_base_weight"))
            menu:closeLayersAbove(menu.layers[2])
            TextMenu.apply(readerui, "font_gamma", 15)
            menu:refreshAll()
            openDoor("Contrast")
            step("Contrast", 1)
            assert.are.equal(16, c("font_gamma"))
        end)

        it("steps the margins one stock preset per stop", function()
            local values = TextMenu.option("h_page_margins").values
            gesture({ ges = "tap", pos = railPoint("Margins", 1) })
            assert.are.same(values[#values], c("h_page_margins"))
            gesture({ ges = "tap", pos = railPoint("Margins", 0) })
            assert.are.same(values[1], c("h_page_margins"))
        end)

        it("lands line spacing on the presets, and steps it by 1% behind its door", function()
            gesture({ ges = "tap", pos = railPoint("Line spacing", 0.68) })
            assert.are.equal(110, c("line_spacing")) -- 70 + 0.68 * 60 = 110.8, nearest preset 110
            openDoor("Line spacing")
            step("Line spacing", -1)
            assert.are.equal(109, c("line_spacing"))
        end)

        it("chooses a font from ReaderFont's own list", function()
            tapRow("Font")
            local fonts = layer()
            assert.is_true(#fonts.item_table > 1)
            local target
            for i, item in ipairs(fonts.item_table) do
                if item.menu_item_id ~= readerui.font.font_face then target = i break end
            end
            local rect = fonts:rowRect(target)
            if not rect then return end -- (on another page of the list)
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.are.equal(fonts.item_table[target].menu_item_id, readerui.font.font_face)
        end)

        it("opens More font styling and Page layout behind their doors", function()
            tapRow("More font styling")
            assert.are.equal("Weight, Contrast, Use the book's fonts, Rendering", texts(layer().item_table))
            gesture({ ges = "tap", pos = railPoint("Weight", 1) })
            local weights = TextMenu.option("font_base_weight").values
            assert.are.equal(weights[#weights], c("font_base_weight"))
            menu:closeLayersAbove(menu.layers[1])
            tapRow("Page layout")
            assert.are.equal("Justify, Paragraph indent, Paragraph gap, Word spacing, Top and bottom margins, "
                .. "Use the book's styles, Page",
                texts(layer().item_table))
        end)

        it("switches the book's styles off and on through the stock event", function()
            tapRow("Page layout")
            local before = c("embedded_css")
            tapRow("Use the book's styles")
            assert.are_not.equal(before, c("embedded_css"))
            tapRow("Use the book's styles")
            assert.are.equal(before, c("embedded_css"))
        end)

        it("justifies through the stock text alignment style tweaks", function()
            tapRow("Page layout")
            assert.is_true(TextMenu.isJustified(readerui))
            tapRow("Justify")
            assert.is_false(TextMenu.isJustified(readerui))
            assert.is_true(readerui.styletweak:isTweakEnabled("text_align_most_left"))
            tapRow("Justify")
            assert.is_true(TextMenu.isJustified(readerui))
            assert.is_true(readerui.styletweak:isTweakEnabled("text_align_most_justify"))
            assert.is_false(readerui.styletweak:isTweakEnabled("text_align_most_left"))
        end)

        it("sets paragraph indent and gap through the stock paragraph style tweaks, one at a time", function()
            local tweaks = readerui.styletweak
            tapRow("Page layout")
            tapRow("Paragraph indent")
            assert.are.equal("The book's own, None, Small, Large", texts(layer().item_table))
            local rect = layer():rowRect(4) -- Large
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.is_true(tweaks:isTweakEnabled("paragraph_indent_large"))
            assert.is_truthy(tweaks:getCssText():find("text-indent: 2.4em", 1, true))
            rect = layer():rowRect(2) -- None
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.is_true(tweaks:isTweakEnabled("paragraph_no_indent"))
            assert.is_false(tweaks:isTweakEnabled("paragraph_indent_large"))
            rect = layer():rowRect(1) -- the book's own
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.is_nil(TextMenu.paragraphChoice(readerui, "indent"))
            -- A stock refinement stays as the reader set it.
            tweaks.doc_tweaks["paragraph_first_no_indent"] = true
            TextMenu.setParagraphChoice(readerui, "indent", "paragraph_indent")
            assert.is_true(tweaks:isTweakEnabled("paragraph_first_no_indent"))
            tweaks.doc_tweaks["paragraph_first_no_indent"] = nil
            TextMenu.setParagraphChoice(readerui, "indent", nil)
            -- Gap: small is the stock half-line spacing.
            TextMenu.setParagraphChoice(readerui, "gap", "paragraph_whitespace_half")
            assert.is_truthy(tweaks:getCssText():find("margin-top: .5em", 1, true))
            TextMenu.setParagraphChoice(readerui, "gap", nil)
        end)

        it("turns a paragraph tweak on for all books off for this book only", function()
            local tweaks = readerui.styletweak
            tweaks.global_tweaks["paragraph_whitespace"] = true
            TextMenu.setParagraphChoice(readerui, "gap", "paragraph_no_whitespace")
            assert.is_false(tweaks.doc_tweaks["paragraph_whitespace"])
            assert.is_true(tweaks.global_tweaks["paragraph_whitespace"])
            assert.are.equal("paragraph_no_whitespace", TextMenu.paragraphChoice(readerui, "gap"))
            tweaks.global_tweaks["paragraph_whitespace"] = nil
            tweaks.doc_tweaks["paragraph_whitespace"] = nil
            TextMenu.setParagraphChoice(readerui, "gap", nil)
        end)

        it("sets top and bottom margins together", function()
            tapRow("Page layout")
            tapRow("Top and bottom margins")
            local values = TextMenu.option("t_page_margin").values
            local rect = layer():rowRect(1)
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.are.equal(values[1], c("t_page_margin"))
            assert.are.equal(values[1], c("b_page_margin"))
            assert.are.same({ readerui.typeset.unscaled_margins[2], readerui.typeset.unscaled_margins[4] },
                { values[1], values[1] })
        end)

        it("chooses a word spacing preset", function()
            tapRow("Page layout")
            tapRow("Word spacing")
            local values = TextMenu.option("word_spacing").values
            local rect = layer():rowRect(3)
            gesture({ ges = "tap", pos = at(rect.x + px(40), rect.y + px(20)) })
            assert.are.same(values[3], c("word_spacing"))
        end)
    end)

    it("saves a change with the book, as the stock panel does", function()
        TextMenu.apply(readerui, "font_size", 27.5)
        readerui:handleEvent(Event:new("SaveSettings"))
        assert.are.equal(27.5, readerui.doc_settings:readSetting("copt_font_size"))
    end)
end)
