describe("The foot row for turning pages", function()
    local Blitbuffer, DesignTokens, Geom, PageScreen, ScrollList, UIManager, UnifiedInterface, Screen, px

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        Geom = require("ui/geometry")
        PageScreen = require("ui/widget/pagescreen")
        ScrollList = require("ui/widget/scrolllist")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        Screen = require("device").screen
        px = DesignTokens.px
    end)

    after_each(function()
        G_reader_settings:delSetting(ScrollList.PAGING_SETTING)
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function middle(rect) return at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
    local function rows(n)
        local t = {}
        for i = 1, n do t[i] = { text = "Row " .. i, value = i * 3, depth = 1 } end
        return t
    end
    local function paint(widget)
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        bb:fill(Blitbuffer.COLOR_WHITE)
        widget:paintTo(bb, 0, 0)
        return bb
    end
    -- How many pixels in `rect` of `bb` are not paper.
    local function inkIn(bb, rect)
        local n = 0
        for y = rect.y, rect.y + rect.h - 1 do
            for x = rect.x, rect.x + rect.w - 1 do
                if bb:getPixel(x, y):getColor8().a ~= 0xFF then n = n + 1 end
            end
        end
        return n
    end

    -- A page of `n` text rows on the scroll list, with the foot row, seven rows a page.
    local list, page
    local function showList(n, o)
        o = o or { foot_row = true, per_page = 7 }
        list = ScrollList.new(rows(n), nil, o)
        page = PageScreen:new{ title = "A list", back_text = "Home", body = list }
        UIManager:show(page)
        return list
    end
    after_each(function()
        if page then UIManager:close(page) end
        page, list = nil, nil
    end)

    describe("the setting", function()
        it("is the scroll bar unless the foot row is chosen", function()
            assert.is_false(ScrollList.footRowChosen())
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            assert.is_true(ScrollList.footRowChosen())
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "scroll_bar")
            assert.is_false(ScrollList.footRowChosen())
        end)
    end)

    describe("a list with the foot row", function()
        it("puts a row 40 tall at the foot of the list, and fits whole rows above it", function()
            showList(60, { foot_row = true })
            local rect = list.rect
            assert.are.equal(px(40), list.foot.h)
            assert.are.equal(rect.y + rect.h, list.foot.y + list.foot.h)
            local fits = math.floor((list.foot.y - list.list_top) / list.row_h)
            assert.are.equal(fits, list.per_page)
            local last = list:rowRect(list.first + list.per_page - 1)
            assert.is_true(last.y + last.h <= list.foot.y)
            -- One row fewer than without it, here: 40 is less than a row of 46 and the room left over.
            local without = ScrollList.new(rows(60))
            without:layout(rect)
            assert.is_true(list.per_page == without.per_page - 1 or list.per_page == without.per_page)
        end)

        it("says the place in words: the first and last on screen, and how many", function()
            showList(21)
            assert.are.equal("1 – 7 of 21", ScrollList.placeText(1, 7, 21))
            assert.are.equal("8 – 14 of 21", ScrollList.placeText(8, 14, 21))
            assert.are.equal("15 – 21 of 21", ScrollList.placeText(15, 21, 21))
            assert.are.equal("22 of 22", ScrollList.placeText(22, 22, 22))
        end)

        it("draws no bar at rest, and a touch at the right edge is a touch on the list", function()
            showList(21)
            local bb = paint(page)
            local rail = list:restRail()
            assert.are.equal(0, inkIn(bb, Geom:new{ x = rail.x - 2, y = rail.y, w = rail.w + 4, h = list.foot.y - rail.y }))
            bb:free()
            local edge = at(list.rect.x + list.rect.w - px(4), list.rect.y + px(100))
            assert.are.equal("list", list:zoneAt(edge))
            list:onTap(edge)
            assert.is_false(list.control_shown)
            -- Without the option, the same touch shows the wider control, as before.
            UIManager:close(page)
            showList(21, { per_page = 7 })
            assert.is_nil(list.foot)
            assert.are.equal("edge", list:zoneAt(edge))
            list:onTap(edge)
            assert.is_true(list.control_shown)
        end)

        it("has four buttons in cells 44 wide, from 196 in from the right edge (x 340 as drawn), the row's full height", function()
            showList(21)
            local line = DesignTokens.line(1)
            local first = list.foot.x + DesignTokens.px(DesignTokens.fromRight(196), list.foot.w)
            for k = 1, 4 do
                local cell = list:footButtonRect(k)
                assert.are.equal(first + px((k - 1) * 44), cell.x)
                assert.is_true(math.abs(px(44) - cell.w) <= 1) -- edges rounded where the design puts them
                assert.are.equal(list.foot.y + line, cell.y)
                assert.are.equal(list.foot.y + list.foot.h, cell.y + cell.h)
            end
            assert.are.same({ "first", "back", "forward", "last" }, ScrollList.FOOT_BUTTONS)
        end)

        it("leaves first and back undrawn on the first page, and a tap there does nothing", function()
            showList(21)
            local bb = paint(page)
            assert.are.equal(0, inkIn(bb, list:footButtonRect(1)))
            assert.are.equal(0, inkIn(bb, list:footButtonRect(2)))
            assert.is_true(inkIn(bb, list:footButtonRect(3)) > 0)
            assert.is_true(inkIn(bb, list:footButtonRect(4)) > 0)
            bb:free()
            list:onTap(middle(list:footButtonRect(1)))
            list:onTap(middle(list:footButtonRect(2)))
            assert.are.equal(1, list.first)
        end)

        it("leaves forward and last undrawn on the last page, and a tap there does nothing", function()
            showList(21)
            list:goToRow(21)
            local bb = paint(page)
            assert.is_true(inkIn(bb, list:footButtonRect(1)) > 0)
            assert.is_true(inkIn(bb, list:footButtonRect(2)) > 0)
            assert.are.equal(0, inkIn(bb, list:footButtonRect(3)))
            assert.are.equal(0, inkIn(bb, list:footButtonRect(4)))
            bb:free()
            list:onTap(middle(list:footButtonRect(3)))
            list:onTap(middle(list:footButtonRect(4)))
            assert.are.equal(15, list.first)
        end)

        it("draws all four on a middle page, and nothing moves from one page to the next", function()
            showList(21)
            list:goToRow(8)
            local bb = paint(page)
            for k = 1, 4 do assert.is_true(inkIn(bb, list:footButtonRect(k)) > 0) end
            bb:free()
        end)

        it("turns the page with each button: forward, last, back, first", function()
            showList(30)
            list:onTap(middle(list:footButtonRect(3)))
            assert.are.equal(8, list.first)
            list:onTap(middle(list:footButtonRect(4)))
            assert.are.equal(29, list.first)
            list:onTap(middle(list:footButtonRect(2)))
            assert.are.equal(22, list.first)
            list:onTap(middle(list:footButtonRect(1)))
            assert.are.equal(1, list.first)
        end)

        it("lights a button at the tap, before the page turns", function()
            showList(21)
            local lit_ink
            local force = UIManager.forceRePaint
            UIManager.forceRePaint = function()
                local bb = paint(page)
                lit_ink = inkIn(bb, list:footButtonRect(3))
                bb:free()
            end
            local rest = paint(page)
            local rest_ink = inkIn(rest, list:footButtonRect(3))
            rest:free()
            list:onTap(middle(list:footButtonRect(3)))
            UIManager.forceRePaint = force
            assert.is_true(lit_ink > rest_ink) -- the dotted fill under the chevron
            assert.are.equal(8, list.first)
            assert.is_nil(list.lit_button)
        end)

        it("goes to the place on the rail that is tapped, and does nothing on the thumb", function()
            showList(70) -- ten pages
            local rail = list:footRail()
            list:onTap(at(rail.x + rail.w - 1, rail.y))
            assert.are.equal(64, list.first) -- the last page
            list:onTap(at(rail.x, rail.y))
            assert.are.equal(1, list.first)
            list:onTap(at(rail.x + math.floor(rail.w / 2), rail.y + px(10)))
            local mid = list:pageIndex()
            assert.is_true(mid == 5 or mid == 6)
            local thumb = list:footThumb()
            local before = list.first
            list:onTap(middle(thumb))
            assert.are.equal(before, list.first)
        end)

        it("still turns the page with a swipe up or down, on the rows or on the foot row", function()
            showList(21)
            local function swipe(direction, y)
                local from, to = at(300, y), at(300, y)
                if direction == "north" then from.y = y + 100 else to.y = y + 100 end
                list:onSwipe({ direction = direction, pos = from, end_pos = to })
            end
            swipe("north", list.list_top + px(100))
            assert.are.equal(8, list.first)
            swipe("north", list.foot.y + px(10))
            assert.are.equal(15, list.first)
            swipe("south", list.list_top + px(100))
            assert.are.equal(8, list.first)
        end)

        it("does nothing on a long press of the foot row", function()
            showList(21)
            local pos = middle(list:footButtonRect(3))
            list:onHold({ pos = pos })
            list:onHoldRelease({ pos = pos })
            assert.are.equal(1, list.first)
        end)

        it("is not drawn for a list that fits on one page, as the bar is not", function()
            showList(5)
            assert.is_false(list:scrolls())
            local bb = paint(page)
            assert.are.equal(0, inkIn(bb, list.foot))
            bb:free()
            assert.are.equal("list", list:zoneAt(middle(list:footButtonRect(3))))
            list:onTap(middle(list:footButtonRect(3)))
            assert.are.equal(1, list.first)
        end)
    end)

    describe("the screens that page a list of rows", function()
        local Menu, ContentsPage, SortWidget, KeyValuePage
        setup(function()
            Menu = require("ui/widget/menu")
            SortWidget = require("ui/widget/sortwidget")
            KeyValuePage = require("ui/widget/keyvaluepage")
            ContentsPage = require("ui/contentspage")
        end)
        before_each(function() UnifiedInterface.setEnabled(true) end)
        after_each(function()
            G_reader_settings:delSetting("unified_interface")
            G_reader_settings:delSetting("reading_bars_on_tap")
        end)

        local function menu(n)
            local items = {}
            for i = 1, n do items[i] = { text = "Item " .. i } end
            return Menu:new{ title = "Plain", item_table = items, covers_fullscreen = true, is_borderless = true,
                is_popout = false }
        end

        it("give the generic list page the foot row, with whole rows of 46 above it", function()
            local plain = menu(40)._list_page.list
            assert.is_nil(plain.foot)
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            local footed = menu(40)._list_page.list
            assert.is_not_nil(footed.foot)
            assert.are.equal(px(46), footed.row_h)
            assert.are.equal(math.floor((footed.foot.y - footed.list_top) / footed.row_h), footed.per_page)
            assert.is_true(footed.per_page < plain.per_page)
        end)

        it("give a long arrange list the foot row; a long page of values keeps the bar", function()
            local items = {}
            for i = 1, 30 do items[i] = { text = "Item " .. i } end
            local pairs_ = {}
            for i = 1, 60 do pairs_[i] = { "Key " .. i, "Value " .. i } end
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            local sort = SortWidget:new{ title = "Arrange", item_table = items, callback = function() end }
            UIManager:show(sort)
            assert.is_not_nil(sort.body.list.foot)
            UIManager:close(sort)
            local kvp = KeyValuePage:new{ title = "Long", kv_pairs = pairs_ }
            UIManager:show(kvp)
            assert.is_nil(kvp.body.list.foot)
            UIManager:close(kvp)
        end)

        it("give the book's contents the foot row", function()
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            local ui = {
                toc = { toc = {}, fillToc = function() end, getTocIndexByPage = function() return 1 end,
                        cleanUpTocTitle = function(_, t) return t end },
                getCurrentPage = function() return 1 end,
                doc_props = { display_title = "A book" },
            }
            for i = 1, 40 do ui.toc.toc[i] = { title = "Chapter " .. i, page = i, depth = 1 } end
            local contents = ContentsPage.show(ui)
            assert.is_not_nil(contents.body.foot)
            UIManager:close(contents)
        end)
    end)

    describe("the book list", function()
        local LibraryBookListScreen
        setup(function() LibraryBookListScreen = require("ui/widget/librarybooklistscreen") end)
        local screen
        local function books(n)
            local t = {}
            for i = 1, n do t[i] = { file = "book" .. i, title = "Book " .. i, authors = "An Author", status = "reading", percent = 0.5 } end
            return t
        end
        local function show(n, layout)
            screen = LibraryBookListScreen:new{ books = books(n), filter = "all", layout = layout,
                actions = { actions = function() end, open = function() end } }
            UIManager:show(screen)
            return screen
        end
        after_each(function()
            if screen then UIManager:close(screen) end
            screen = nil
        end)

        it("keeps rows 82 tall and the bar with the scroll bar chosen", function()
            show(21)
            assert.is_nil(screen.list.foot)
            assert.are.equal(px(82), screen.list.row_h)
            assert.are.equal(7, screen.list.per_page)
        end)

        it("has rows 80 tall with the foot row, so seven still fit above it", function()
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            show(21)
            assert.is_not_nil(screen.list.foot)
            assert.are.equal(px(80), screen.list.row_h)
            -- Seven on a screen of the design's shape (the Clara BW: the renders); fewer on a shorter one.
            local fits = math.floor((screen.list.foot.y - px(122)) / px(80))
            assert.are.equal(math.min(7, fits), screen.list.per_page)
            local last = screen:rowRect(screen.list.per_page)
            assert.is_true(last.y + last.h <= screen.list.foot.y)
            assert.are.equal(screen.dimen.h - px(40), screen.list.foot.y)
        end)

        it("keeps eight books a page in the grid with the foot row, all above it", function()
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            show(21, "grid")
            assert.is_not_nil(screen.list.foot)
            assert.are.equal(8, screen.list.per_page)
            for slot = 1, 8 do
                local cell = screen:cellRect(slot)
                assert.is_true(cell.y + cell.h <= screen.list.foot.y)
            end
        end)

        it("turns its pages from the foot row's buttons", function()
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            show(21)
            local forward = screen.list:footButtonRect(3)
            local per_page = screen.list.per_page
            screen:onTap(nil, { pos = middle(forward) })
            assert.are.equal(1 + per_page, screen.list.first)
            assert.are.equal("Book " .. (1 + per_page), screen:pageBooks()[1].title)
            screen:onTap(nil, { pos = middle(screen.list:footButtonRect(4)) })
            assert.are.equal((screen.list:pageCount() - 1) * per_page + 1, screen.list.first)
        end)

        it("follows a change of the setting, keeping the first book on screen", function()
            show(21)
            screen.list:goToRow(8)
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            screen:pagingChanged()
            assert.is_not_nil(screen.list.foot)
            assert.are.equal(px(80), screen.list.row_h)
            -- The page that holds book 8: the same page on a screen of the design's shape.
            assert.is_true(screen.list.first <= 8 and 8 < screen.list.first + screen.list.per_page)
            G_reader_settings:delSetting(ScrollList.PAGING_SETTING)
            screen:pagingChanged()
            assert.is_nil(screen.list.foot)
            assert.are.equal(px(82), screen.list.row_h)
        end)
    end)

    describe("the Lists row on the Settings page's General section", function()
        local FileManager
        local home_dir = "spec/front/unit/data"
        setup(function()
            FileManager = require("apps/filemanager/filemanager")
            G_reader_settings:saveSetting("home_dir", home_dir)
        end)
        teardown(function() G_reader_settings:delSetting("home_dir") end)
        local fm
        before_each(function()
            UnifiedInterface.setEnabled(true)
            FileManager:showFiles(home_dir)
            fastforward_ui_events()
            fm = FileManager.instance
        end)
        after_each(function()
            fm.libraryhome:close()
            fm:onClose()
            G_reader_settings:delSetting("unified_interface")
            G_reader_settings:delSetting("reading_bars_on_tap")
        end)

        -- The rows of the Settings page's General section, and the file browser's Display tab.
        local function display()
            local SettingsModel = require("ui/settingsmodel")
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            local tab
            for _, t in ipairs(fm.menu.tab_item_table) do
                if t.id == "filemanager_settings" then tab = t end
            end
            local lists = {}
            for _, node in ipairs(model:section("general").rows) do
                if node.address == "house > lists" then table.insert(lists, 1, node.item) end
            end
            return lists, tab
        end

        it("is a row of two cells, Scroll bar and Foot row, Scroll bar in force", function()
            local display_rows, tab = display()
            local lists = display_rows[1]
            assert.are.equal("Lists", lists.text)
            assert.are.equal("cells", lists.row_kind)
            assert.are.equal("Scroll bar", lists.cells.choices[1].text)
            assert.are.equal("Foot row", lists.cells.choices[2].text)
            assert.are.equal("scroll_bar", lists.cells.get())
            -- The file browser's own tab is left as it was.
            assert.are_not.equal("Lists", tab[1].text)
        end)

        it("sets the paging, and sets it back", function()
            local lists = display()[1]
            lists.cells.set("foot_row")
            assert.is_true(ScrollList.footRowChosen())
            assert.are.equal("foot_row", lists.cells.get())
            lists.cells.set("scroll_bar")
            assert.is_false(ScrollList.footRowChosen())
            assert.is_nil(G_reader_settings:readSetting(ScrollList.PAGING_SETTING))
        end)

        it("gives each cell room for its whole word, and the usual rows keep 55", function()
            local LayeredMenu = require("ui/widget/layeredmenu")
            local LibraryPieces = require("ui/widget/librarypieces")
            local menu = LayeredMenu:new{ title = "Display", item_table = { display()[1] }, design_w = 280 }
            UIManager:show(menu)
            local row = menu.layers[1].rows[1]
            for k, word in ipairs({ "Scroll bar", "Foot row" }) do
                assert.are.equal(px(76), row:cellRect(k).w)
                local whole = LibraryPieces.widthOf(word, DesignTokens.face(DesignTokens.font.regular, 13))
                assert.are.equal(whole, row.cell_words[k]:getSize().w)
            end
            menu:closeAll()
            local plain = LayeredMenu:new{ title = "View", design_w = 250, item_table = { { text = "Layout",
                row_kind = "cells", cells = { choices = { { value = "list", mark = "list" }, { value = "grid", mark = "grid" } },
                get = function() return "list" end, set = function() end } } } }
            UIManager:show(plain)
            assert.are.equal(px(55), plain.layers[1].rows[1]:cellRect(1).w)
            plain:closeAll()
        end)
    end)
end)
