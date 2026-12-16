-- The bars' right end (ui/widget/barrightend): one set of dots, a small clock and a small
-- battery, the same on Home, a book list and every page; and what the dots open
-- (ui/widget/bardotsmenu): Light and Search at the head, then the page's own rows.
describe("The bar's right end", function()
    local BarDotsMenu, BarRightEnd, Blitbuffer, ContentsPage, DesignTokens, Device
    local DocumentRegistry, FileManager, Geom, LayeredMenu, LibraryPieces, LibraryTopBar, MenuLayer
    local PageScreen, ReaderUI, ReadCollection, ScrollList, TextViewer, UIManager, UnifiedInterface, Screen
    local px, line
    local home_dir = "spec/front/unit/data"
    local sample_epub = "spec/front/unit/data/juliet.epub"
    local PLAYS = "Plays for a right end spec"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        BarDotsMenu = require("ui/widget/bardotsmenu")
        BarRightEnd = require("ui/widget/barrightend")
        Blitbuffer = require("ffi/blitbuffer")
        ContentsPage = require("ui/contentspage")
        DesignTokens = require("ui/designtokens")
        Device = require("device")
        DocumentRegistry = require("document/documentregistry")
        FileManager = require("apps/filemanager/filemanager")
        Geom = require("ui/geometry")
        LayeredMenu = require("ui/widget/layeredmenu")
        LibraryPieces = require("ui/widget/librarypieces")
        LibraryTopBar = require("ui/widget/librarytopbar")
        MenuLayer = require("ui/widget/menulayer")
        PageScreen = require("ui/widget/pagescreen")
        ReaderUI = require("apps/reader/readerui")
        ReadCollection = require("readcollection")
        ScrollList = require("ui/widget/scrolllist")
        TextViewer = require("ui/widget/textviewer")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        Screen = Device.screen
        px, line = DesignTokens.px, DesignTokens.line
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        G_reader_settings:delSetting("twelve_hour_clock")
        BarRightEnd.forgetClockRoom()
    end)

    after_each(function()
        G_reader_settings:delSetting("developer_mode")
        BarDotsMenu.fail_light_for_test = nil
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function middle(rect) return at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end

    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end

    local function page(o)
        o = o or {}
        o.body = o.body or ScrollList.new({ { text = "Row 1" }, { text = "Row 2" } })
        o.title = o.title or "Contents"
        o.back_text = o.back_text or "Frankenstein"
        return PageScreen:new(o)
    end

    local function width(text, font, size)
        return LibraryPieces.widthOf(text, DesignTokens.face(font, size))
    end

    -- Runs `fn` with `object[name]` replaced by `stub`, putting it back after.
    local function with(object, name, stub, fn)
        local saved = object[name]
        object[name] = stub
        local ok, err = pcall(fn)
        object[name] = saved
        if not ok then error(err, 0) end
    end

    local function setClock(twelve)
        G_reader_settings:saveSetting("twelve_hour_clock", twelve)
    end

    describe("its cells", function()
        it("put the clock at the right margin, the battery 6 before the clock's room, the dots 8 before the battery", function()
            local re = BarRightEnd.new{}
            local b = BarRightEnd.D.battery
            assert.are.equal(px(516), re.clock_right)
            local nub_right = re.clock_right - re.clock_room - px(6)
            assert.are.same(Geom:new{ x = nub_right - px(b.nub_w + 20), y = px(27), w = px(20), h = px(10) }, re.battery)
            local dots = re.cells.dots
            assert.are.same(Geom:new{ x = re.battery.x - px(8) - px(44), y = px(12), w = px(44), h = px(40) }, dots)
            assert.are.same(Geom:new{ x = re.battery.x, y = 0, w = px(516) - re.battery.x, h = px(64) }, re:statusRegion())
            re:free()
        end)

        it("put the battery left of the clock on Home, a book list and a page, with a 12- and a 24-hour clock", function()
            for _, twelve in ipairs({ true, false }) do
                setClock(twelve)
                local home = LibraryTopBar.new{ title = "Home", width = Screen:getWidth(), home_controls = true }
                local list_bar = LibraryTopBar.new{ title = "All books", width = Screen:getWidth(), show_back = true }
                local p = page()
                for _, re in ipairs({ home.right_end, list_bar.right_end, p.right_end }) do
                    assert.is_true(re.cells.dots.x + re.cells.dots.w <= re.battery.x)
                    assert.is_true(re.battery.x + re.battery.w < re.clock_right - re.clock_room)
                    assert.are.equal(px(516), re.clock_right)
                end
                home:free()
                list_bar:free()
                p:onCloseWidget()
            end
            G_reader_settings:delSetting("twelve_hour_clock")
        end)

        it("are in the same place on Home, on a book list and on a page", function()
            local home = LibraryTopBar.new{ title = "Home", width = Screen:getWidth(), home_controls = true }
            local list_bar = LibraryTopBar.new{ title = "All books", width = Screen:getWidth(), show_back = true,
                back_home = true }
            local p = page()
            assert.are.same(home.cells.dots, list_bar.cells.dots)
            assert.are.same(home.cells.dots, p.dots_cell)
            assert.are.same(home:statusRegion(), p.right_end:statusRegion())
            -- And they draw the same pixels.
            local a = Blitbuffer.new(Screen:getWidth(), px(65))
            local c = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
            a:fill(Blitbuffer.COLOR_WHITE)
            c:fill(Blitbuffer.COLOR_WHITE)
            home:paintTo(a)
            p:paintTo(c)
            local x0 = home.cells.dots.x - px(2)
            for y = 0, px(64) - 1 do
                for x = x0, Screen:getWidth() - 1 do
                    assert.are.equal(a:getPixel(x, y):getColor8().a, c:getPixel(x, y):getColor8().a)
                end
            end
            home:free()
            list_bar:free()
            p:onCloseWidget()
        end)

        it("put search and the sun on Home's bar alone, left of the dots at one even pitch", function()
            local home = LibraryTopBar.new{ title = "Home", width = Screen:getWidth(), home_controls = true }
            local dots, light, search = home.cells.dots, home.cells.light, home.cells.search
            assert.are.same(Geom:new{ x = dots.x - px(47), y = dots.y, w = dots.w, h = dots.h }, light)
            assert.are.same(Geom:new{ x = dots.x - 2 * px(47), y = dots.y, w = dots.w, h = dots.h }, search)
            -- Their open controls (46 wide) do not overlap.
            assert.is_true(DesignTokens.openControlRect(search).x + px(46) <= DesignTokens.openControlRect(light).x)
            -- The title is cut short of search.
            local long = LibraryTopBar.new{ title = string.rep("Holiday reading ", 8), width = Screen:getWidth(),
                home_controls = true }
            assert.is_true(long.title_x + long.title_widget:getWidth() <= long.cells.search.x - px(8))
            local list_bar = LibraryTopBar.new{ title = "All books", width = Screen:getWidth(), show_back = true }
            assert.is_nil(list_bar.cells.search)
            assert.is_nil(list_bar.cells.light)
            local p = page()
            assert.is_nil(p.right_end.cells.search)
            -- Developer mode's mark sits left of search, in its own cell.
            G_reader_settings:makeTrue("developer_mode")
            local dev_bar = LibraryTopBar.new{ title = "Home", width = Screen:getWidth(), home_controls = true }
            local mark_w = width("DEV", DesignTokens.font.bold, 11)
            local mark_x = dev_bar.cells.search.x - px(16) - mark_w
            assert.are.equal(mark_x + math.floor(mark_w / 2) - math.floor(px(46) / 2), dev_bar.cells.dev.x)
            assert.is_true(dev_bar.cells.dev.x + dev_bar.cells.dev.w <= dev_bar.cells.search.x)
            assert.are.same(home.cells.search, dev_bar.cells.search)
            home:free()
            long:free()
            list_bar:free()
            dev_bar:free()
            p:onCloseWidget()
        end)
    end)

    describe("the clock's room", function()
        after_each(function()
            G_reader_settings:delSetting("twelve_hour_clock")
        end)

        it("holds the widest time a 12-hour clock shows, so the dots never move with the hour", function()
            setClock(true)
            local face = DesignTokens.face(DesignTokens.font.semibold, 11)
            local re = BarRightEnd.new{}
            assert.is_true(re.clock_room >= width("00:00pm", DesignTokens.font.semibold, 11))
            for hour = 0, 23 do
                local text = DesignTokens.clockText(os.time{ year = 2001, month = 1, day = 1, hour = hour, min = 59 })
                assert.is_true(LibraryPieces.widthOf(text, face) <= re.clock_room, text)
            end
            re:free()
        end)

        it("is narrower with a 24-hour clock, and the battery and the dots sit further right", function()
            setClock(true)
            local twelve = BarRightEnd.new{}
            setClock(false)
            local twentyfour = BarRightEnd.new{}
            assert.is_true(twentyfour.clock_room >= width("00:00", DesignTokens.font.semibold, 11))
            assert.is_true(twentyfour.clock_room < twelve.clock_room)
            assert.is_true(twentyfour.cells.dots.x > twelve.cells.dots.x)
            assert.is_true(twentyfour.battery.x > twelve.battery.x)
            -- The clock's right end stays at the margin.
            assert.are.equal(twelve.clock_right, twentyfour.clock_right)
            twelve:free()
            twentyfour:free()
        end)

        it("draws the clock right-aligned at the margin, in 11 units, the battery's gap kept clear", function()
            local re = BarRightEnd.new{}
            assert.are.equal(DesignTokens.face(DesignTokens.font.semibold, 11), re.clock_face)
            local bb = Blitbuffer.new(Screen:getWidth(), px(64))
            bb:fill(Blitbuffer.COLOR_WHITE)
            re:paintTo(bb)
            local nub_right = re.battery.x + re.battery.w + math.max(1, px(BarRightEnd.D.battery.nub_w))
            local function clear(x0, x1)
                for y = 0, px(64) - 1 do
                    for x = x0, x1 do
                        assert.are.equal(0xFF, bb:getPixel(x, y):getColor8().a)
                    end
                end
            end
            -- Nothing between the battery's nub and the clock's room, nor right of the clock.
            clear(nub_right, re.clock_right - re.clock_room - 1)
            clear(re.clock_right + 1, Screen:getWidth() - 1)
            -- The clock's ink ends at the margin.
            local inked = false
            for y = 0, px(64) - 1 do
                for x = re.clock_right - px(4), re.clock_right do
                    if bb:getPixel(x, y):getColor8().a < 0x80 then inked = true end
                end
            end
            assert.is_true(inked)
            re:free()
        end)
    end)

    describe("the title", function()
        it("is cut short of the dots on a page and on a book list, and the way back stops at the dots", function()
            local long = string.rep("Holiday reading for the long winter ", 3)
            local p = page{ title = long, back_text = long }
            assert.is_true(p.title_x + p.title_widget:getWidth() <= p.dots_cell.x - px(8))
            assert.is_true(p.back_x + p.back_widget:getWidth() <= p.dots_cell.x - px(8))
            assert.is_true(p.back_cell.x + p.back_cell.w <= p.dots_cell.x)
            local bar = LibraryTopBar.new{ title = long, back_text = long, width = Screen:getWidth(), show_back = true }
            assert.is_true(bar.header.x + bar.header.title_widget:getWidth() <= bar.cells.dots.x - px(8))
            assert.is_true(bar.cells.back.w <= bar.cells.dots.x)
            local home = LibraryTopBar.new{ title = long, width = Screen:getWidth() }
            assert.is_true(home.title_x + home.title_widget:getWidth() <= home.cells.dots.x - px(8))
            p:onCloseWidget()
            bar:free()
            home:free()
        end)

        it("is cut short of developer mode's mark, which sits left of the dots in its own cell", function()
            G_reader_settings:makeTrue("developer_mode")
            local long = string.rep("Holiday reading for the long winter ", 3)
            local bar = LibraryTopBar.new{ title = long, width = Screen:getWidth() }
            local dev, dots = bar.cells.dev, bar.cells.dots
            assert.is_not_nil(dev)
            local mark_w = width("DEV", DesignTokens.font.bold, 11)
            local mark_x = dots.x - px(16) - mark_w
            assert.are.equal(mark_x + math.floor(mark_w / 2) - math.floor(px(46) / 2), dev.x)
            assert.is_true(dev.x + dev.w <= dots.x)
            assert.is_true(bar.title_x + bar.title_widget:getWidth() <= dev.x - px(4))
            -- The dots do not move when the mark shows.
            G_reader_settings:delSetting("developer_mode")
            local plain = LibraryTopBar.new{ title = long, width = Screen:getWidth() }
            assert.are.same(plain.cells.dots, dots)
            assert.is_nil(plain.cells.dev)
            bar:free()
            plain:free()
        end)

        it("leaves the mark off a page's bar", function()
            G_reader_settings:makeTrue("developer_mode")
            local p = page()
            assert.is_nil(p.right_end.cells.dev)
            p:onCloseWidget()
        end)
    end)

    describe("the dots' menu", function()
        local fm

        before_each(function()
            UnifiedInterface.setEnabled(true)
            FileManager:showFiles(home_dir)
            fastforward_ui_events()
            fm = FileManager.instance
        end)

        after_each(function()
            local lh = fm.libraryhome
            if lh.layered_menu then lh.layered_menu:closeAll() end
            if lh.light_popover then lh.light_popover:closeAll() end
            if lh.list then UIManager:close(lh.list) end
            while topWidget() ~= fm and topWidget() ~= lh.screen and topWidget() do UIManager:close(topWidget()) end
            fm.collections.coll_list = nil
            lh:close()
            fm:onClose()
            for name in pairs(ReadCollection.coll) do
                if name == PLAYS then ReadCollection:removeCollection(name) end
            end
            G_reader_settings:delSetting("unified_interface")
            G_reader_settings:delSetting("reading_bars_on_tap")
        end)

        local function openHomeDots()
            local screen = fm.libraryhome.screen
            screen:onTap(nil, { pos = middle(screen.top_bar.cells.dots) })
            return fm.libraryhome.layered_menu, screen
        end

        local function head(menu) return menu.layers[1].head end

        local function openListDots()
            fm.libraryhome:showBookList()
            local list = fm.libraryhome.list
            list:onTap(nil, { pos = middle(list.top_bar.cells.dots) })
            return fm.libraryhome.layered_menu, list
        end

        it("hangs from the dots on Home, 250 wide, the main menu's rows with no head and no title", function()
            local menu, screen = openHomeDots()
            assert.is_not_nil(menu)
            assert.are.equal(menu, topWidget())
            local layer = menu.layers[1]
            assert.are.equal(px(250), layer.w)
            assert.is_nil(menu.title)
            assert.is_nil(head(menu))
            assert.is_true(layer.untitled)
            -- The rows start under the box's top border.
            assert.are.equal(line(1), layer.rows_top)
            local first = layer:rowRect(1)
            assert.are.equal(layer.y + line(1), first.y)
            -- The notch under the dots, the box 22 below the dots' cell.
            local dots = screen.top_bar.cells.dots
            assert.are.equal(dots.x + math.floor(dots.w / 2), layer.caret.x)
            assert.are.equal(dots.y + dots.h + px(22), layer.y)
            assert.is_true(screen.top_bar.active.dots)
        end)

        it("hangs from the dots on a book list with Light and Search at its head and no title", function()
            local menu, list = openListDots()
            local layer = menu.layers[1]
            assert.are.equal(px(250), layer.w)
            assert.are.equal("light", head(menu)[1].id)
            assert.are.equal("Light", head(menu)[1].text)
            assert.are.equal("search", head(menu)[2].id)
            assert.are.equal("Search", head(menu)[2].text)
            -- Two cells, each half the menu's width, the head's height.
            local a, b = layer:headCellRect(1), layer:headCellRect(2)
            assert.are.equal(layer.x + math.floor(layer.w / 2), b.x)
            assert.is_true(math.abs(a.w - b.w) <= 1)
            assert.are.equal(px(56) - line(1), a.h)
            assert.are.equal(px(56) + line(1), layer.rows_top)
            local dots = list.top_bar.cells.dots
            assert.are.equal(dots.x + math.floor(dots.w / 2), layer.caret.x)
            assert.is_true(list.top_bar.active.dots)
        end)

        it("opens Home's search from the bar's own search cell, lit at the tap", function()
            local screen = fm.libraryhome.screen
            local searched, lit = 0, nil
            with(fm.filesearcher, "onShowFileSearch", function() searched = searched + 1 end, function()
                with(UIManager, "forceRePaint", function() lit = lit or screen.top_bar.active.search end, function()
                    screen:onTap(nil, { pos = middle(screen.top_bar.cells.search) })
                end)
            end)
            assert.are.equal(1, searched)
            assert.is_true(lit)
            assert.is_true(fm.filesearcher.include_metadata)
            assert.is_nil(screen.top_bar.active.search)
            assert.is_nil(fm.libraryhome.layered_menu)
        end)

        it("opens the light popover from Home's sun, hung from the sun, which is lit at the tap and stays open", function()
            local screen = fm.libraryhome.screen
            local lit
            with(UIManager, "forceRePaint", function() lit = lit or screen.top_bar.active.light end, function()
                screen:onTap(nil, { pos = middle(screen.top_bar.cells.light) })
            end)
            assert.is_true(lit)
            local popover = fm.libraryhome.light_popover
            assert.is_not_nil(popover)
            assert.are.equal("Screen appearance", popover.title)
            local sun = screen.top_bar.cells.light
            assert.are.equal(sun.x + math.floor(sun.w / 2), popover.layers[1].caret.x)
            assert.is_true(screen.top_bar.active.light)
            assert.is_nil(screen.top_bar.active.dots)
            popover:closeAll()
            assert.is_nil(screen.top_bar.active.light)
        end)

        it("leaves Home's sun dim and doing nothing on a device without a light", function()
            with(Device, "hasFrontlight", function() return false end, function()
                local screen = fm.libraryhome.screen
                screen:onTap(nil, { pos = middle(screen.top_bar.cells.light) })
                assert.is_nil(fm.libraryhome.light_popover)
                assert.is_nil(screen.top_bar.active.light)
            end)
        end)

        it("holds the main menu's rows on Home, whole and in order, the Search layer among them", function()
            local menu = openHomeDots()
            local rows = menu.layers[1].item_table
            local main = fm.libraryhome:menuItems()
            assert.are.equal(#main, #rows)
            for i, item in ipairs(main) do assert.are.equal(item.text, rows[i].text) end
            local search
            for _, item in ipairs(rows) do
                if item.text == "Search" then search = item end
            end
            assert.is_not_nil(search)
            assert.is_not_nil(search.sub_item_table)
            assert.are.equal("Exit KOReader", rows[#rows].text)
        end)

        it("holds the head alone on a book list, and ends under it", function()
            local menu, list = openListDots()
            assert.is_not_nil(menu)
            local layer = menu.layers[1]
            assert.are.equal(0, #layer.item_table)
            assert.are.equal(2, #layer.head)
            assert.are.equal(px(56) + line(1), layer.h)
            assert.is_true(list.top_bar.active.dots)
            menu:closeAll()
            assert.is_nil(list.top_bar.active.dots)
        end)

        it("opens the light popover from Light on a book list, the list's dots open while it is up", function()
            fm.libraryhome:showBookList()
            local list = fm.libraryhome.list
            list:onTap(nil, { pos = middle(list.top_bar.cells.dots) })
            local menu = fm.libraryhome.layered_menu
            menu:onTap(nil, { pos = middle(menu.layers[1]:headCellRect(1)) })
            local popover = fm.libraryhome.light_popover
            assert.is_not_nil(popover)
            assert.are.equal(popover, topWidget())
            assert.is_true(list.top_bar.active.dots)
            popover:closeAll()
            assert.is_nil(list.top_bar.active.dots)
        end)

        it("leaves the book list's strip, its dots and the funnel as they were", function()
            fm.libraryhome:showBookList()
            local list = fm.libraryhome.list
            list:onTap(nil, { pos = middle(list:viewDotsCell()) })
            local menu = fm.libraryhome.layered_menu
            assert.is_not_nil(menu)
            assert.is_nil(menu.layers[1].head)
            assert.are.equal("Layout", menu.layers[1].item_table[1].text)
        end)

        it("holds the Collections page's rows after the head, each doing what it did", function()
            ReadCollection:addCollection(PLAYS)
            fm.libraryhome:openRow("collections")
            local p = fm.collections.coll_list._list_page
            local made = 0
            with(fm.collections, "addCollection", function() made = made + 1 end, function()
                p.page:onTap(nil, { pos = middle(p.page.dots_cell) })
                local menu = p.page.dots_menu
                assert.is_not_nil(menu)
                assert.are.equal(2, #menu.layers[1].head)
                local rows = menu.layers[1].item_table
                assert.are.equal("New collection…", rows[1].text)
                assert.are.equal("Arrange collections…", rows[2].text)
                assert.is_true(p.page.dots_open)
                local row = menu.layers[1]:rowRect(1)
                menu:onTap(nil, { pos = at(row.x + math.floor(row.w / 3), row.y + math.floor(row.h / 2)) })
                assert.are.equal(1, made)
                assert.is_nil(p.page.dots_menu)
                assert.is_false(p.page.dots_open)
            end)
        end)

        it("holds a list page's actions after the head", function()
            local Menu = require("ui/widget/menu")
            local held = 0
            local items = {}
            for i = 1, 3 do items[i] = { text = "Item " .. i } end
            local menu = Menu:new{ title = "Shortcuts", item_table = items, title_bar_left_icon = "plus",
                onLeftButtonTap = function() held = held + 1 end, covers_fullscreen = true, is_borderless = true }
            UIManager:show(menu)
            local p = menu._list_page
            p.page:onTap(nil, { pos = middle(p.page.dots_cell) })
            local dots_menu = p.page.dots_menu
            assert.are.equal(2, #dots_menu.layers[1].head)
            assert.are.equal("Add…", dots_menu.layers[1].item_table[1].text)
            local row = dots_menu.layers[1]:rowRect(1)
            dots_menu:onTap(nil, { pos = at(row.x + math.floor(row.w / 3), row.y + math.floor(row.h / 2)) })
            assert.are.equal(1, held)
            UIManager:close(menu)
        end)

        it("lights a head cell at the tap, closes, then opens the light popover from the dots", function()
            local menu, list = openListDots()
            local screen = list
            local layer = menu.layers[1]
            local lit
            with(UIManager, "forceRePaint", function() lit = lit or layer.head_lit end, function()
                menu:onTap(nil, { pos = middle(layer:headCellRect(1)) })
            end)
            assert.are.equal(1, lit)
            assert.is_true(menu.closed)
            local popover = fm.libraryhome.light_popover
            assert.is_not_nil(popover)
            assert.are.equal("Screen appearance", popover.title)
            -- Hung from the dots, which stay open while it is up.
            local dots = screen.top_bar.cells.dots
            assert.are.equal(dots.x + math.floor(dots.w / 2), popover.layers[1].caret.x)
            assert.is_true(screen.top_bar.active.dots)
            popover:closeAll()
            assert.is_nil(screen.top_bar.active.dots)
        end)

        it("falls back to the stock dialog when the light popover fails", function()
            local menu, screen = openListDots()
            BarDotsMenu.fail_light_for_test = true
            local stock = 0
            with(Device, "showLightDialog", function() stock = stock + 1 end, function()
                menu:onTap(nil, { pos = middle(menu.layers[1]:headCellRect(1)) })
            end)
            assert.are.equal(1, stock)
            assert.is_nil(fm.libraryhome.light_popover)
            assert.is_nil(screen.top_bar.active.dots)
        end)

        it("draws Light dim and does nothing with it on a device without a light", function()
            with(Device, "hasFrontlight", function() return false end, function()
                local menu = openListDots()
                assert.is_false(menu.layers[1].head[1].enabled)
                menu:onTap(nil, { pos = middle(menu.layers[1]:headCellRect(1)) })
                assert.is_false(menu.closed or false)
                assert.is_nil(fm.libraryhome.light_popover)
                menu:closeAll()
            end)
        end)

        it("opens the library's book search from Search, on a book list and a page", function()
            local searched = 0
            with(fm.filesearcher, "onShowFileSearch", function() searched = searched + 1 end, function()
                local menu, list = openListDots()
                menu:onTap(nil, { pos = middle(menu.layers[1]:headCellRect(2)) })
                assert.are.equal(1, searched)
                assert.is_true(fm.filesearcher.include_metadata)
                assert.is_nil(fm.libraryhome.layered_menu)
                list:onTap(nil, { pos = middle(list.top_bar.cells.dots) })
                menu = fm.libraryhome.layered_menu
                menu:onTap(nil, { pos = middle(menu.layers[1]:headCellRect(2)) })
                assert.are.equal(2, searched)
                UIManager:close(list)
                local p = page()
                UIManager:show(p)
                p:onTap(nil, { pos = middle(p.dots_cell) })
                p.dots_menu:onTap(nil, { pos = middle(p.dots_menu.layers[1]:headCellRect(2)) })
                assert.are.equal(3, searched)
                assert.is_false(p.dots_open)
                p:close()
            end)
        end)

        it("opens the light popover from Light on a page, the page's dots open while it is up", function()
            local p = page()
            UIManager:show(p)
            p:onTap(nil, { pos = middle(p.dots_cell) })
            assert.is_true(p.dots_open)
            p.dots_menu:onTap(nil, { pos = middle(p.dots_menu.layers[1]:headCellRect(1)) })
            assert.is_nil(p.dots_menu)
            local popover = topWidget()
            assert.are.equal("Screen appearance", popover.title)
            assert.is_true(p.dots_open)
            popover:closeAll()
            assert.is_false(p.dots_open)
            p:close()
        end)
    end)

    describe("from a page opened in a book", function()
        local readerui
        setup(function()
            UnifiedInterface.setEnabled(true)
            readerui = ReaderUI:new{ dimen = Screen:getSize(), document = DocumentRegistry:openDocument(sample_epub) }
            readerui:paintTo(Screen.bb, 0, 0)
        end)
        teardown(function()
            readerui:closeDocument()
            readerui:onClose()
            G_reader_settings:delSetting("unified_interface")
            G_reader_settings:delSetting("reading_bars_on_tap")
        end)

        it("has the head alone on the contents page, and searches the library with the reader's searcher", function()
            local p = ContentsPage.show(readerui)
            p:onTap(nil, { pos = middle(p.dots_cell) })
            local menu = p.dots_menu
            assert.are.equal(0, #menu.layers[1].item_table)
            local searched = 0
            with(readerui.filesearcher, "onShowFileSearch", function() searched = searched + 1 end, function()
                menu:onTap(nil, { pos = middle(menu.layers[1]:headCellRect(2)) })
            end)
            assert.are.equal(1, searched)
            p:onTap(nil, { pos = middle(p.dots_cell) })
            p.dots_menu:onTap(nil, { pos = middle(p.dots_menu.layers[1]:headCellRect(1)) })
            local popover = topWidget()
            assert.are.equal("Screen appearance", popover.title)
            popover:closeAll()
            p:close()
        end)
    end)

    describe("the minute's tick on a page", function()
        it("repaints the clock and battery each minute while the page is up, and stops when it closes", function()
            local p = page()
            UIManager:show(p)
            local tick = p.right_end.clock_tick
            assert.is_not_nil(tick)
            local dirty = {}
            with(UIManager, "setDirty", function(_, widget, _, rect) table.insert(dirty, { widget, rect }) end, function()
                tick()
            end)
            assert.are.equal(p, dirty[1][1])
            assert.are.same(p.right_end:statusRegion(), dirty[1][2])
            assert.is_not_nil(p.right_end.clock_tick)
            p:close()
            assert.is_nil(p.right_end)
        end)

        it("keeps time on a list page and on a book list too", function()
            local Menu = require("ui/widget/menu")
            UnifiedInterface.setEnabled(true)
            local menu = Menu:new{ title = "Plain", item_table = { { text = "One" } }, covers_fullscreen = true,
                is_borderless = true }
            UIManager:show(menu)
            assert.is_not_nil(menu._list_page.page.right_end.clock_tick)
            UIManager:close(menu)
            local LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
            local list = LibraryBookListScreen:new{ books = {}, title = "All books", back_home = true,
                actions = { back = function() end, cover = function() end } }
            UIManager:show(list)
            assert.is_not_nil(list.top_bar.right_end.clock_tick)
            UIManager:close(list)
            G_reader_settings:delSetting("unified_interface")
            G_reader_settings:delSetting("reading_bars_on_tap")
        end)
    end)

    describe("with the new interface off", function()
        it("leaves the stock list and the stock text viewer as they were", function()
            assert.is_false(UnifiedInterface.isEnabled())
            local Menu = require("ui/widget/menu")
            local menu = Menu:new{ title = "Plain", item_table = { { text = "One" } } }
            assert.is_nil(menu._list_page)
            assert.is_nil(menu.dots_cell)
            local viewer = TextViewer:new{ title = "A Christmas Carol", text = "Marley was dead." }
            assert.are.equal(TextViewer, getmetatable(viewer))
            assert.is_nil(viewer.dots_cell)
            viewer:onCloseWidget()
        end)
    end)

    describe("the head layer of the layered menu", function()
        it("is no different for a menu without a head", function()
            local items = { { text = "One", callback = function() end } }
            local menu = LayeredMenu:new{ title = "Menu", item_table = items, design_w = 250 }
            local layer = menu.layers[1]
            assert.is_nil(layer.head)
            assert.are.equal(px(MenuLayer.D.rows_top), layer.rows_top)
            assert.are.equal(MenuLayer.heightFor(1), layer.h)
            menu:onCloseWidget()
        end)

        it("draws the line under the head only when rows follow", function()
            local function headMenu(items)
                return LayeredMenu:new{ item_table = items, design_w = 250, head = {
                    { icon = "resources/icons/readingbars/sun.svg", text = "Light" },
                    { icon = "resources/icons/library/search.svg", text = "Search" } } }
            end
            local function lineInk(menu)
                local layer = menu.layers[1]
                local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
                bb:fill(Blitbuffer.COLOR_WHITE)
                menu:paintTo(bb)
                local y = layer.y + px(56)
                return bb:getPixel(layer.x + math.floor(layer.w / 2), y):getColor8().a
            end
            local with_rows = headMenu({ { text = "One", callback = function() end } })
            assert.are.equal(0, lineInk(with_rows))
            with_rows:onCloseWidget()
            local alone = headMenu({})
            -- The border closes it there instead: the box ends at the line.
            assert.are.equal(px(56) + line(1), alone.layers[1].h)
            alone:onCloseWidget()
        end)
    end)
end)
