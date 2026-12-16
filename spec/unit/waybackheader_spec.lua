-- The header of every bar with a way back (ui/widget/waybackheader): the name of the
-- place the way back goes to small above the title, on a page and on a book list, or a
-- bare chevron where the way back goes to Home.
describe("The way back header", function()
    local Blitbuffer, DesignTokens, FileManager, Geom, LibraryBookListScreen, LibraryBookSources
    local LibraryPieces, LibraryTopBar, PageScreen, ReadCollection, ScrollList, UIManager, UnifiedInterface
    local WayBackHeader, Screen, px, realpath
    local home_dir = "spec/front/unit/data"
    local COLLECTION = "Plays for a header spec"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        FileManager = require("apps/filemanager/filemanager")
        Geom = require("ui/geometry")
        LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
        LibraryBookSources = require("apps/filemanager/librarybooksources")
        LibraryPieces = require("ui/widget/librarypieces")
        LibraryTopBar = require("ui/widget/librarytopbar")
        PageScreen = require("ui/widget/pagescreen")
        ReadCollection = require("readcollection")
        ScrollList = require("ui/widget/scrolllist")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        WayBackHeader = require("ui/widget/waybackheader")
        Screen = require("device").screen
        px = DesignTokens.px
        realpath = require("ffi/util").realpath
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    after_each(function()
        G_reader_settings:delSetting("developer_mode")
        G_reader_settings:delSetting("developer_header_small_line_capitals")
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end

    local function rows(n)
        local r = {}
        for i = 1, n do r[i] = { text = "Row " .. i } end
        return r
    end

    local function page(o)
        o = o or {}
        o.body = o.body or ScrollList.new(rows(3))
        o.title = o.title or "Contents"
        o.back_text = o.back_text or "Frankenstein"
        return PageScreen:new(o)
    end

    local function bookList(o)
        o = o or {}
        o.books = o.books or {}
        o.actions = o.actions or { back = function() end, cover = function() end }
        o.title = o.title or "Contents"
        o.back_text = o.back_text or "Frankenstein"
        return LibraryBookListScreen:new(o)
    end

    -- A widget's paint into a fresh white buffer the size of the screen.
    local function paint(widget)
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
        bb:fill(Blitbuffer.COLOR_WHITE)
        widget:paintTo(bb, 0, 0)
        return bb
    end

    -- Whether two buffers agree in a rect.
    local function sameIn(a, b, r)
        for y = r.y, r.y + r.h - 1 do
            for x = r.x, r.x + r.w - 1 do
                if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then return false end
            end
        end
        return true
    end

    -- The first and last rows with ink in a rect, or nil.
    local function inkRows(bb, r)
        local first, last
        for y = r.y, r.y + r.h - 1 do
            for x = r.x, r.x + r.w - 1 do
                if bb:getPixel(x, y):getColor8().a < 0x80 then
                    first = first or y
                    last = y
                    break
                end
            end
        end
        return first, last
    end

    local function width(text, font, size)
        return LibraryPieces.widthOf(text, DesignTokens.face(font, size))
    end

    describe("on a page", function()
        it("puts the name small above the title, both from x 44, the chevron where it was", function()
            local p = page()
            assert.are.equal(px(44), p.back_x)
            assert.are.equal(px(44), p.title_x)
            local back_baseline, title_baseline = WayBackHeader.baselines()
            assert.are.equal(px(DesignTokens.baselineOf(11, 12)), back_baseline)
            assert.are.equal(px(DesignTokens.baselineOf(27, 18)), title_baseline)
            -- Regular 12 above, bold 18 below.
            assert.are.equal(DesignTokens.face(DesignTokens.font.regular, 12), p.back_widget.face)
            assert.are.equal(DesignTokens.face(DesignTokens.font.bold, 18), p.title_widget.face)
            -- The chevron: 9 by 16 at x 17, centred on the bar's height.
            local bb = paint(p)
            local top, bottom = inkRows(bb, Geom:new{ x = 0, y = 0, w = px(40), h = px(64) })
            assert.is_true(math.abs((top + bottom + 1) / 2 - px(64) / 2) <= 1)
            assert.is_true(math.abs((bottom - top + 1) - px(16)) <= 2)
            p:onCloseWidget()
        end)

        it("keeps the title in the same place for a short and a long name above it", function()
            local short = page{ back_text = "Home" }
            local long = page{ back_text = string.rep("Frankenstein; or, The modern Prometheus ", 3) }
            local a, b = paint(short), paint(long)
            -- Everything from the title's top down is the same, to the pixel.
            assert.is_true(sameIn(a, b, Geom:new{ x = 0, y = px(27), w = Screen:getWidth(), h = Screen:getHeight() - px(27) }))
            assert.is_false(sameIn(a, b, Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = px(27) }))
            short:onCloseWidget()
            long:onCloseWidget()
        end)

        it("cuts each line on its own: a long name never squeezes the title, nor a long title the name", function()
            local long_name = string.rep("Frankenstein; or, The modern Prometheus ", 3)
            local long_title = string.rep("Holiday reading for the long winter ", 3)
            local p = page{ back_text = long_name, title = "Contents" }
            assert.are.equal(width("Contents", DesignTokens.font.bold, 18), p.title_widget:getWidth())
            assert.is_true(p.back_x + p.back_widget:getWidth() <= px(516))
            assert.is_true(p.back_widget:getWidth() > px(400))
            p:onCloseWidget()
            p = page{ back_text = "Collections", title = long_title }
            assert.are.equal(width("Collections", DesignTokens.font.regular, 12), p.back_widget:getWidth())
            assert.is_true(p.title_x + p.title_widget:getWidth() <= px(516))
            assert.is_true(p.title_widget:getWidth() > px(400))
            p:onCloseWidget()
        end)

        it("cuts both lines short of its dots, less the library bar's gap, and keeps the dots where they were", function()
            local p = page{ title = string.rep("Holiday reading for the long winter ", 3),
                back_text = string.rep("Frankenstein ", 10), on_dots = function() end }
            local d = PageScreen.D.dots
            assert.are.same(Geom:new{ x = px(d.cx - d.w / 2), y = math.floor(px(64) / 2) - math.floor(px(d.h) / 2),
                w = px(d.w), h = px(d.h) }, p.dots_cell)
            assert.are.same(Geom:new{ x = px(486), y = px(32) - px(20), w = px(44), h = px(40) }, p.dots_cell)
            assert.is_true(p.title_x + p.title_widget:getWidth() <= p.dots_cell.x - px(8))
            assert.is_true(p.back_x + p.back_widget:getWidth() <= p.dots_cell.x - px(8))
            assert.is_true(p.back_cell.x + p.back_cell.w <= p.dots_cell.x)
            p:onCloseWidget()
        end)

        it("goes back from the bar's full height, from the left edge to a little past the name", function()
            local back = 0
            local p = page{ back_text = "Frankenstein", on_back = function() back = back + 1 end }
            assert.are.same(Geom:new{ x = 0, y = 0, w = px(44) + p.back_widget:getWidth() + px(12), h = px(64) },
                p.back_cell)
            UIManager:show(p)
            p:onTap(nil, { pos = at(1, 1) })
            assert.are.equal(1, back)
            p = page{ back_text = "Frankenstein", on_back = function() back = back + 1 end }
            UIManager:show(p)
            -- Under the name, at the title's left end, and just past the name.
            p:onTap(nil, { pos = at(p.back_cell.w - 1, px(60)) })
            assert.are.equal(2, back)
            -- Past it, nothing.
            p = page{ back_text = "Frankenstein", on_back = function() back = back + 1 end }
            UIManager:show(p)
            p:onTap(nil, { pos = at(p.back_cell.w + 2, px(20)) })
            assert.are.equal(2, back)
            p:close()
        end)

        it("never makes the way back narrower than the library bar's chevron cell was", function()
            local p = page{ back_text = "" }
            assert.is_true(p.back_cell.w >= px(40))
            assert.are.equal(px(44) + px(12), p.back_cell.w)
            assert.are.equal(px(64), p.back_cell.h)
            p:onCloseWidget()
        end)
    end)

    describe("on a book list", function()
        it("draws the same left part as a page, to the pixel", function()
            local p = page{ title = "Gothic", back_text = "Collections" }
            local list = bookList{ title = "Gothic", back_text = "Collections" }
            local a = paint(p)
            local b = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
            b:fill(Blitbuffer.COLOR_WHITE)
            list.top_bar:paintTo(b)
            assert.is_true(sameIn(a, b, Geom:new{ x = 0, y = 0, w = px(270), h = px(64) + 1 }))
            assert.are.equal(px(44), list.top_bar.title_x)
            p:onCloseWidget()
            list:onCloseWidget()
        end)

        it("cuts each line short of search, and keeps every cell of the right end where it was", function()
            local list = bookList{ title = string.rep("Holiday reading for the long winter ", 3),
                back_text = string.rep("Frankenstein ", 10) }
            local bar = list.top_bar
            local header = bar.header
            local shift = bar.shift
            local cell = function(x) return Geom:new{ x = px(x) - shift, y = px(12), w = px(46), h = px(40) } end
            assert.are.same(cell(287), bar.cells.search)
            assert.are.same(cell(334), bar.cells.light)
            assert.are.same(cell(381), bar.cells.dots)
            assert.are.same(Geom:new{ x = px(438) - shift, y = 0, w = Screen:getWidth() - (px(438) - shift), h = px(64) },
                bar:statusRegion())
            local right = px(287) - shift - px(8)
            assert.is_true(header.x + header.title_widget:getWidth() <= right)
            assert.is_true(header.x + header.back_widget:getWidth() <= right)
            assert.is_true(header.title_widget:getWidth() > right - header.x - px(18))
            -- The way back stops at search.
            assert.is_true(bar.cells.back.w <= bar.cells.search.x)
            list:onCloseWidget()
        end)

        it("cuts short of developer mode's mark, and its cell stays where it was", function()
            G_reader_settings:makeTrue("developer_mode")
            local list = bookList{ title = string.rep("Holiday reading for the long winter ", 3) }
            local bar = list.top_bar
            assert.is_not_nil(bar.cells.dev)
            local mark_w = width("DEV", DesignTokens.font.bold, 11)
            local mark_x = px(271) - bar.shift - mark_w
            assert.are.equal(mark_x + math.floor(mark_w / 2) - math.floor(px(46) / 2), bar.cells.dev.x)
            assert.is_true(bar.header.x + bar.header.title_widget:getWidth() <= bar.cells.dev.x - px(4))
            list:onCloseWidget()
        end)

        it("leaves Home's bar as it was: the title alone at x 20, no way back", function()
            local bar = LibraryTopBar.new{ title = "Home", width = Screen:getWidth() }
            assert.is_nil(bar.header)
            assert.is_nil(bar.cells.back)
            assert.are.equal(px(20), bar.title_x)
            assert.are.equal(DesignTokens.face(DesignTokens.font.bold, 18), bar.title_widget.face)
            local shift = bar.shift
            assert.are.same(Geom:new{ x = px(287) - shift, y = px(12), w = px(46), h = px(40) }, bar.cells.search)
            -- Its title sits on the baseline it always had.
            local bb = Blitbuffer.new(Screen:getWidth(), px(65))
            bb:fill(Blitbuffer.COLOR_WHITE)
            bar:paintTo(bb)
            local _, last = inkRows(bb, Geom:new{ x = px(20), y = 0, w = px(60), h = px(64) })
            assert.are.equal(px(DesignTokens.baselineOf(21, 18)) - 1, last)
            bar:free()
        end)
    end)

    describe("the names", function()
        it("goes Home from All books and History, a bare chevron, and names Collections for a collection", function()
            assert.is_true(LibraryBookSources.all().back_home)
            assert.is_true(LibraryBookSources.history().back_home)
            assert.is_nil(LibraryBookSources.collection("Gothic").back_home)
            assert.are.equal("Collections", LibraryBookSources.collection("Gothic").back_text)
            -- A collection called Home still goes back to Collections, and says so.
            assert.is_nil(LibraryBookSources.collection("Home").back_home)
            assert.are.equal("Collections", LibraryBookSources.collection("Home").back_text)
        end)

        describe("in the file browser", function()
            local fm
            before_each(function()
                ReadCollection:addCollection(COLLECTION)
                ReadCollection:addItem(realpath(home_dir .. "/juliet.epub"), COLLECTION)
                UnifiedInterface.setEnabled(true)
                FileManager:showFiles(home_dir)
                fastforward_ui_events()
                fm = FileManager.instance
            end)

            after_each(function()
                local lh = fm.libraryhome
                if lh.list then UIManager:close(lh.list) end
                local stack = UIManager._window_stack
                while stack[#stack] and stack[#stack].widget ~= fm and stack[#stack].widget ~= lh.screen do
                    UIManager:close(stack[#stack].widget)
                end
                fm.collections.coll_list = nil
                lh:close()
                fm:onClose()
                ReadCollection:removeCollection(COLLECTION)
                ReadCollection:write()
            end)

            it("has a bare chevron on History, and a tap on it goes back to Home", function()
                fm.libraryhome:openRow("history")
                local list = fm.libraryhome.list
                assert.is_true(list.top_bar.header.back_home)
                assert.are.equal("", list.top_bar.header.back_widget.text)
                assert.are.equal("History", list.top_bar.header.title_widget.text)
                local back = list.top_bar.cells.back
                assert.are.same(Geom:new{ x = 0, y = 0, w = px(40), h = px(64) }, back)
                list:onTap(nil, { pos = at(back.w - 1, px(60)) })
                assert.is_nil(fm.libraryhome.list)
            end)

            it("keeps the small line for a page over a collection called Home, and drops it over Home", function()
                local TextViewer = require("ui/widget/textviewer")
                local viewer = TextViewer:new{ title = "Letter 1", text = "To Mrs. Saville, England." }
                assert.is_true(viewer.back_home)
                UIManager:close(viewer)
                ReadCollection:addCollection("Home")
                ReadCollection:addItem(realpath(home_dir .. "/juliet.epub"), "Home")
                fm.libraryhome:showSource(LibraryBookSources.collection("Home"))
                local list = fm.libraryhome.list
                assert.is_falsy(list.top_bar.header.back_home)
                assert.are.equal("Collections", list.top_bar.header.back_widget.text)
                assert.are.equal("Home", list.top_bar.header.title_widget.text)
                viewer = TextViewer:new{ title = "Letter 1", text = "To Mrs. Saville, England." }
                assert.is_false(viewer.back_home)
                assert.are.equal("Home", viewer.back_text)
                UIManager:close(viewer)
                UIManager:close(list)
                ReadCollection:removeCollection("Home")
            end)

            it("drops the small line on a list over Home, and names the level above one level down", function()
                local Menu = require("ui/widget/menu")
                local menu = Menu:new{ title = "Shelves", is_borderless = true, is_popout = false, covers_fullscreen = true,
                    item_table = { { text = "Poetry", sub_item_table = { { text = "Leaves of Grass" } } } } }
                UIManager:show(menu)
                fastforward_ui_events()
                local p = menu._list_page.page
                assert.is_true(p.back_home)
                assert.are.same(Geom:new{ x = 0, y = 0, w = px(40), h = px(64) }, p.back_cell)
                menu:onMenuSelect(menu.item_table[1])
                p = menu._list_page.page
                assert.is_false(p.back_home)
                assert.are.equal("Shelves", p.back_text)
                assert.are.equal("Shelves", p.back_widget.text)
                UIManager:close(menu)
            end)

            it("titles the Collections page Collections, under Home, and a collection's books name it", function()
                fm.libraryhome:openRow("collections")
                local menu = fm.collections.coll_list
                local p = menu._list_page.page
                assert.are.equal("Collections", p.title)
                assert.is_true(p.back_home)
                assert.are.equal("", p.back_widget.text)
                assert.are.equal("Collections", p.title_widget.text)
                -- A collection's books.
                local list_page = menu._list_page
                local i
                for k, row in ipairs(list_page.list.rows) do
                    if row.item.name == COLLECTION then i = k end
                end
                local rect = list_page.list:rowRect(i)
                list_page:tapRow(i, at(rect.x + 40, rect.y + 20))
                local list = fm.libraryhome.list
                assert.are.equal("Collections", list.top_bar.header.back_widget.text)
                assert.are.equal(COLLECTION, list.top_bar.header.title_widget.text)
                -- Its way back goes to the Collections page.
                local back = list.top_bar.cells.back
                list:onTap(nil, { pos = at(2, 2) })
                assert.is_nil(fm.libraryhome.list)
                assert.is_not_nil(fm.collections.coll_list)
                assert.is_true(back.h == px(64))
            end)
        end)
    end)

    describe("a bare chevron, where the way back goes to Home", function()
        it("has no small line, and the title stands alone at x 44 on Home's title's baseline", function()
            local bare = page{ back_text = "Home", back_home = true, title = "Contents" }
            local named = page{ back_text = "Frankenstein", title = "Contents" }
            assert.are.equal(px(44), bare.title_x)
            local a = paint(bare)
            -- Nothing above the title: the band where the small line was is empty after the chevron.
            assert.is_nil(inkRows(a, Geom:new{ x = px(44), y = 0, w = px(200), h = px(18) }))
            -- The title's last ink row (no descenders) is Home's title's baseline.
            local _, last = inkRows(a, Geom:new{ x = px(44), y = 0, w = px(10), h = px(64) })
            assert.are.equal(px(DesignTokens.baselineOf(21, 18)) - 1, last)
            -- With a small line, the title stands lower, on its two-line baseline.
            local _, named_last = inkRows(paint(named), Geom:new{ x = px(44), y = px(27), w = px(10), h = px(37) })
            assert.are.equal(px(DesignTokens.baselineOf(27, 18)) - 1, named_last)
            assert.is_true(named_last > last)
            bare:onCloseWidget()
            named:onCloseWidget()
        end)

        it("draws a book list's bare bar the same as a page's, to the pixel", function()
            local p = page{ title = "History", back_home = true }
            local list = bookList{ title = "History", back_home = true }
            local a = paint(p)
            local b = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
            b:fill(Blitbuffer.COLOR_WHITE)
            list.top_bar:paintTo(b)
            assert.is_true(sameIn(a, b, Geom:new{ x = 0, y = 0, w = px(270), h = px(64) + 1 }))
            p:onCloseWidget()
            list:onCloseWidget()
        end)

        it("makes the way back the chevron's cell, to x 40, the bar's full height, and it goes back", function()
            local back = 0
            local p = page{ back_text = "Home", back_home = true, on_back = function() back = back + 1 end }
            assert.are.same(Geom:new{ x = 0, y = 0, w = px(40), h = px(64) }, p.back_cell)
            UIManager:show(p)
            p:onTap(nil, { pos = at(px(40) - 1, px(63)) })
            assert.are.equal(1, back)
        end)

        it("stays bare with capitals on", function()
            G_reader_settings:makeTrue("developer_mode")
            G_reader_settings:makeTrue("developer_header_small_line_capitals")
            local p = page{ back_text = "Home", back_home = true }
            assert.is_nil(inkRows(paint(p), Geom:new{ x = px(44), y = 0, w = px(200), h = px(18) }))
            p:onCloseWidget()
        end)
    end)

    describe("developer mode's small line in capitals", function()
        it("is not in capitals while developer mode is off, whatever is saved", function()
            G_reader_settings:makeTrue("developer_header_small_line_capitals")
            local p = page{ back_text = "Collections" }
            assert.are.equal(DesignTokens.face(DesignTokens.font.regular, 12), p.back_widget.face)
            assert.are.equal("Collections", p.back_widget.text)
            p:onCloseWidget()
        end)

        it("upper-cases the name in the semibold face, on the same baseline, and the title stays", function()
            local plain = page{ back_text = "Frankenstein; or, the modern Prometheus" }
            local a = paint(plain)
            G_reader_settings:makeTrue("developer_mode")
            G_reader_settings:makeTrue("developer_header_small_line_capitals")
            local p = page{ back_text = "Frankenstein; or, the modern Prometheus" }
            assert.are.equal("FRANKENSTEIN; OR, THE MODERN PROMETHEUS", p.back_widget.text)
            assert.are.equal(DesignTokens.face(DesignTokens.font.semibold, 12), p.back_widget.face)
            assert.are.equal("Contents", p.title_widget.text)
            local b = paint(p)
            -- "F" has no descender: its last ink row is the baseline, in both.
            local f = Geom:new{ x = px(44), y = 0, w = px(5), h = px(27) }
            assert.are.equal(select(2, inkRows(a, f)), select(2, inkRows(b, f)))
            assert.is_true(sameIn(a, b, Geom:new{ x = 0, y = px(27), w = Screen:getWidth(), h = px(64) - px(27) }))
            plain:onCloseWidget()
            p:onCloseWidget()
            local list = bookList{ back_text = "Collections" }
            assert.are.equal("COLLECTIONS", list.top_bar.header.back_widget.text)
            list:onCloseWidget()
        end)

        it("is a switch in the developer menu after Dither menus, saved at once", function()
            G_reader_settings:makeTrue("developer_mode")
            local DeveloperMenu = require("ui/developermenu")
            local MenuLayerRow = require("ui/widget/menulayerrow")
            local items = DeveloperMenu.items(nil)
            local caps_row
            for k, item in ipairs(items) do
                if item.text == "Dither menus" then caps_row = items[k + 1] end
            end
            assert.are.equal("Small line in capitals", caps_row.text)
            assert.are.equal("switch", MenuLayerRow.kindOf(caps_row))
            assert.is_false(caps_row.checked_func())
            caps_row.callback()
            assert.is_true(caps_row.checked_func())
            assert.is_true(G_reader_settings:isTrue("developer_header_small_line_capitals"))
        end)
    end)
end)
