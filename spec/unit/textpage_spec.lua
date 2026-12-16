describe("Long text as a page", function()
    local DesignTokens, Geom, PageScreen, TextPage, TextTakeovers, TextViewer, UIManager, UnifiedInterface
    local px

    setup(function()
        require("commonrequire")
        disable_plugins()
        DesignTokens = require("ui/designtokens")
        Geom = require("ui/geometry")
        PageScreen = require("ui/widget/pagescreen")
        TextPage = require("ui/widget/textpage")
        TextTakeovers = require("ui/widget/texttakeovers")
        TextViewer = require("ui/widget/textviewer")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        px = DesignTokens.px
    end)

    before_each(function()
        UnifiedInterface.setEnabled(true)
    end)

    after_each(function()
        TextTakeovers.fail_for_test = nil
        local left = {}
        for w in UIManager:topdown_widgets_iter() do table.insert(left, w) end
        for _, w in ipairs(left) do UIManager:close(w) end
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        G_reader_settings:delSetting("textviewer_text_types")
        G_reader_settings:delSetting("textviewer_pinned_pages")
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function tapAt(widget, x, y) return widget:onTap(nil, { pos = at(x, y) }) end
    local function longText(paragraphs)
        local t = {}
        for i = 1, paragraphs do
            t[i] = "Paragraph " .. i .. ". " .. string.rep("It was a dark and stormy night; the rain fell in torrents. ", 4)
        end
        return table.concat(t, "\n")
    end
    local function rowsOf(menu)
        local rows = {}
        for _, item in ipairs(menu.layers[#menu.layers].item_table) do
            local text = item.text_func and item.text_func() or item.text
            rows[text] = item
            table.insert(rows, text)
        end
        return rows
    end
    local function openDots(page)
        local cell = page.dots_cell
        tapAt(page, cell.x + math.floor(cell.w / 2), cell.y + math.floor(cell.h / 2))
        return page.dots_menu
    end

    describe("the takeover", function()
        it("turns a stock viewer into a page, titled with the viewer's title", function()
            local viewer = TextViewer:new{ title = "A Christmas Carol", text = longText(3) }
            assert.are.equal(TextTakeovers.TextViewerPage, getmetatable(viewer))
            assert.are.equal("A Christmas Carol", viewer.title)
            assert.is_not_nil(viewer.dots_cell)
        end)

        it("titles a file's page with the file's name", function()
            local viewer = TextViewer:new{ file = "/books/notes/sample.txt", text = "Some notes." }
            assert.are.equal("sample.txt", viewer.title)
        end)

        it("builds the stock viewer with the new interface off", function()
            UnifiedInterface.setEnabled(false)
            local viewer = TextViewer:new{ title = "Plain", text = longText(3) }
            assert.are.equal(TextViewer, getmetatable(viewer))
            assert.is_not_nil(viewer.scroll_widget)
        end)

        it("falls back to the stock viewer when building the page fails", function()
            TextTakeovers.fail_for_test = true
            local viewer = TextViewer:new{ title = "Plain", text = longText(3) }
            assert.are.equal(TextViewer, getmetatable(viewer))
            assert.is_not_nil(viewer.scroll_widget)
            assert.is_not_nil(viewer.button_table)
        end)

        it("keeps the stock viewer for HTML, an anchored note, a modal viewer, and an unnamed symbol", function()
            local html = TextViewer:new{ title = "HTML", text = "<p>Hi</p>", text_format = "html" }
            assert.are.equal(TextViewer, getmetatable(html))
            local md = TextViewer:new{ file = "/books/readme.md", text = "# Hi" }
            assert.are.equal(TextViewer, getmetatable(md))
            local note = TextViewer:new{ title = "Note", text = "A note.", anchor = function() return nil end }
            assert.are.equal(TextViewer, getmetatable(note))
            local clipboard = TextViewer:new{ title = "Clipboard", text = "Copied.", modal = true }
            assert.are.equal(TextViewer, getmetatable(clipboard))
            local symbol = TextViewer:new{ title = "Odd", text = "Text.",
                buttons_table = { { { text = "\u{2318}", callback = function() end } } } }
            assert.are.equal(TextViewer, getmetatable(symbol))
        end)

        it("takes over plain text a caller marked as HTML-capable but forced to plain", function()
            local viewer = TextViewer:new{ title = "Forced", text = "<p>Hi</p>", text_format = "html", force_txt = true }
            assert.are.equal(TextTakeovers.TextViewerPage, getmetatable(viewer))
        end)

        it("names the stock arrows and bin, and keeps words as they are", function()
            local BD = require("ui/bidi")
            local prev, next_, first, last = BD.getArrowLabels()
            assert.are.equal("Previous", TextTakeovers.labelFor(prev))
            assert.are.equal("Next", TextTakeovers.labelFor(next_))
            assert.are.equal("First", TextTakeovers.labelFor(first))
            assert.are.equal("Last", TextTakeovers.labelFor(last))
            assert.are.equal("Delete", TextTakeovers.labelFor("\u{F48E}"))
            assert.are.equal("Copy all", TextTakeovers.labelFor("Copy all"))
            assert.are.equal("Überschrift", TextTakeovers.labelFor("Überschrift"))
            assert.is_nil(TextTakeovers.labelFor("\u{2318}"))
        end)
    end)

    describe("the page", function()
        it("pages a long text forward and back, and the bar follows", function()
            local viewer = TextViewer:new{ title = "Long", text = longText(60) }
            UIManager:show(viewer)
            local body = viewer.body
            assert.is_true(body:pageCount() > 2)
            assert.are.equal(1, body:pageIndex())
            local rail = body.list:restRail()
            local thumb_at_start = body.list:proportion(rail, px(4))
            -- A tap on the right half goes forward, on the left half back.
            local mid_y = viewer.body_rect.y + math.floor(viewer.body_rect.h / 2)
            tapAt(viewer, px(400), mid_y)
            assert.are.equal(2, body:pageIndex())
            assert.is_true(body.list:proportion(rail, px(4)) > thumb_at_start)
            tapAt(viewer, px(100), mid_y)
            assert.are.equal(1, body:pageIndex())
            -- A swipe up or left goes forward.
            viewer:onSwipe(nil, { pos = at(px(200), px(400)), end_pos = at(px(200), px(200)), direction = "north" })
            assert.are.equal(2, body:pageIndex())
            viewer:onSwipe(nil, { pos = at(px(400), px(400)), end_pos = at(px(100), px(400)), direction = "west" })
            assert.are.equal(3, body:pageIndex())
            viewer:onSwipe(nil, { pos = at(px(100), px(400)), end_pos = at(px(400), px(400)), direction = "east" })
            assert.are.equal(2, body:pageIndex())
            -- No wrap at the start.
            body:showPage(1)
            tapAt(viewer, px(100), mid_y)
            assert.are.equal(1, body:pageIndex())
        end)

        it("shows each page's lines from where the last page ended", function()
            local viewer = TextViewer:new{ title = "Long", text = longText(60) }
            UIManager:show(viewer)
            local body = viewer.body
            local per = body.lines_per_page
            body:showPage(2)
            body:showInBox(2)
            assert.are.equal(per + 1, body.box.virtual_line_num)
            assert.are.equal(body.box.vertical_string_list[per + 1].offset, body:firstChar())
        end)

        it("runs the close callback on the way back", function()
            local closed = 0
            local viewer = TextViewer:new{ title = "Long", text = longText(3), close_callback = function() closed = closed + 1 end }
            UIManager:show(viewer)
            tapAt(viewer, viewer.back_x + 4, px(32))
            assert.is_false(UIManager:isWidgetShown(viewer))
            assert.are.equal(1, closed)
        end)

        it("closes as the stock viewer did when a caller calls onClose", function()
            local closed = false
            local viewer = TextViewer:new{ title = "Long", text = longText(3), close_callback = function() closed = true end }
            UIManager:show(viewer)
            viewer:onClose()
            assert.is_false(UIManager:isWidgetShown(viewer))
            assert.is_true(closed)
        end)

        it("names the place it goes back to", function()
            local under = PageScreen:new{ title = "Contents", back_text = "A book" }
            UIManager:show(under)
            local viewer = TextViewer:new{ title = "Long", text = longText(3) }
            assert.are.equal("Contents", viewer.back_text)
            UIManager:close(under)
            local alone = TextViewer:new{ title = "Long", text = longText(3) }
            assert.are.equal("Back", alone.back_text)
        end)

        it("keeps the caller's fixed-width text, alignment and direction", function()
            local viewer = TextViewer:new{ title = "Code", text = "a = 1\nb = 2", text_type = "code",
                para_direction_rtl = true, auto_para_direction = false, alignment = "right" }
            local name = TextPage.type(viewer.body.options)
            assert.are.equal("smallinfont", name)
            assert.is_true(viewer.body.options.monospace)
            assert.are.equal(16, viewer.body.options.font_size)
            assert.is_true(viewer.body.options.para_direction_rtl)
            assert.are.equal("right", viewer.body.options.alignment)
        end)

        it("selects a word on a long press, by the text box's own selection, for the caller's callback", function()
            local selected
            local viewer = TextViewer:new{ title = "Words", text = "Marley was dead: to begin with.",
                text_selection_callback = function(text) selected = text end }
            UIManager:show(viewer)
            local bb = require("ffi/blitbuffer").new(viewer.dimen.w, viewer.dimen.h)
            viewer:paintTo(bb)
            bb:free()
            local body = viewer.body
            local word = at(body.text_x + 4, body.text_y + math.floor(body.box.line_height_px / 2))
            viewer:onHold(nil, { pos = word })
            viewer:onHoldRelease(nil, { pos = word })
            assert.are.equal("Marley", selected)
            assert.are.equal(1, body:pageIndex())
        end)

        it("keeps the stock poor text formatting's bold", function()
            local Box = require("ui/widget/textboxwidget")
            local text = Box.PTF_HEADER .. "A " .. Box.PTF_BOLD_START .. "bold" .. Box.PTF_BOLD_END .. " word"
            local chars, bold = TextPage.parse(text)
            assert.are.equal("A bold word", table.concat(chars))
            assert.is_true(bold[3] and bold[6] and not bold[2] and not bold[7])
            assert.are.equal(text, TextPage.build(chars, bold))
            assert.are.equal("plain", TextPage.build({ "p", "l", "a", "i", "n" }, {}))
        end)
    end)

    describe("the dots", function()
        it("hold the caller's buttons, which run, and leave a caller's Close to the way back", function()
            local ran = {}
            local viewer
            viewer = TextViewer:new{
                title = "Translation", text = longText(3),
                buttons_table = {
                    { { text = "Copy all", callback = function() table.insert(ran, "copy") end },
                      { text = "Disabled", enabled = false, callback = function() table.insert(ran, "disabled") end } },
                    {},
                    { { text = "Close", callback = function() viewer:onClose() end } },
                },
            }
            UIManager:show(viewer)
            local menu = openDots(viewer)
            assert.is_not_nil(menu)
            assert.is_true(viewer.dots_open)
            local rows = rowsOf(menu)
            assert.are.equal("Copy all", rows[1])
            assert.are.equal("Disabled", rows[2])
            assert.is_nil(rows["Close"])
            -- No Find: the stock viewer shows its own buttons only with no caller's, or when asked.
            assert.is_nil(rows["Find…"])
            assert.is_not_nil(rows["Text"])
            assert.is_false(rows["Disabled"].enabled_func())
            rows["Copy all"].callback()
            assert.are.same({ "copy" }, ran)
            assert.is_nil(viewer.dots_menu)
            assert.is_false(viewer.dots_open)
            assert.is_true(UIManager:isWidgetShown(viewer))
        end)

        it("hold the viewer's own Find and a file's pins when the stock viewer shows them", function()
            local viewer = TextViewer:new{ file = "/books/notes/sample.txt", text = longText(60) }
            UIManager:show(viewer)
            local rows = rowsOf(openDots(viewer))
            assert.is_not_nil(rows["Find…"])
            assert.is_not_nil(rows["Find next"])
            assert.is_false(rows["Find next"].enabled_func())
            assert.is_not_nil(rows["Pin this page"])
            assert.is_false(rows["Go to pinned page"].enabled_func())
            viewer.body:showPage(3)
            rows["Pin this page"].callback()
            local pinned = viewer.pinned_page
            assert.are.equal(viewer.body:firstChar(), pinned)
            assert.are.equal(pinned, G_reader_settings:readSetting("textviewer_pinned_pages")["/books/notes/sample.txt"])
            viewer.body:showPage(1)
            rows["Go to pinned page"].callback()
            assert.are.equal(3, viewer.body:pageIndex())
        end)

        it("find goes to the page holding the match, marks it, and finds the next", function()
            local text = longText(60) .. "\nThe needle is here.\n" .. longText(5) .. "\nA second needle."
            local viewer = TextViewer:new{ title = "Haystack", text = text }
            UIManager:show(viewer)
            viewer.search_value = "needle"
            viewer._find_next = false
            viewer:findCallback()
            local first = viewer.found_at
            assert.is_true(first > 1)
            assert.are.equal(viewer.body:pageOfChar(first), viewer.body:pageIndex())
            assert.are.equal(first, viewer.body.mark.from)
            viewer:findCallback() -- next
            assert.is_true(viewer.found_at > first)
            assert.are.equal(viewer.body:pageOfChar(viewer.found_at), viewer.body:pageIndex())
        end)

        it("change the text's size, keeping the page's place, and save it for its kind", function()
            local viewer = TextViewer:new{ title = "Long", text = longText(60) }
            UIManager:show(viewer)
            viewer.body:showPage(3)
            local top_char = viewer.body:firstChar()
            local text_rows = rowsOf(openDots(viewer))["Text"].sub_item_table
            text_rows[1].increase_callback()
            assert.are.equal(21, viewer.body.options.font_size)
            assert.are.equal(viewer.body:pageOfChar(top_char), viewer.body:pageIndex())
            assert.are.equal(21, G_reader_settings:readSetting("textviewer_text_types").general.font_size)
            text_rows[3].callback()
            assert.is_true(viewer.body.options.justified)
        end)

        it("are on every page, a page with no rows holding the head alone", function()
            local page = PageScreen:new{ title = "Contents", back_text = "A book" }
            assert.is_not_nil(page.dots_cell)
            assert.are.same({}, page:dotsRows())
        end)
    end)
end)
