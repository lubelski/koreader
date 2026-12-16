describe("A collection's strip: the funnel, with Status and Sort", function()
    local Blitbuffer, DesignTokens, FileManager, Geom, LayeredMenu, LibraryBookListScreen, LibraryBookSources
    local LibraryBooks, LuaSettings, ReadCollection, UIManager, UnifiedInterface, realpath
    local home_dir = "spec/front/unit/data"
    local COLLECTION = "Plays and poems for a spec"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        FileManager = require("apps/filemanager/filemanager")
        Geom = require("ui/geometry")
        LayeredMenu = require("ui/widget/layeredmenu")
        LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
        LibraryBookSources = require("apps/filemanager/librarybooksources")
        LibraryBooks = require("apps/filemanager/librarybooks")
        LuaSettings = require("luasettings")
        ReadCollection = require("readcollection")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        realpath = require("ffi/util").realpath
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        G_reader_settings:delSetting("library_collection_filters")
        G_reader_settings:delSetting("library_book_list_layout")
    end)

    local px = function(v) return DesignTokens.px(v) end
    local function file(name) return realpath(home_dir .. "/" .. name) end
    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function centre(rect) return at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end
    local function shownFiles(list)
        local t = {}
        for i, book in ipairs(list.shown) do t[i] = book.file end
        return t
    end
    local function texts(items)
        local t = {}
        for i, item in ipairs(items) do t[i] = item.text end
        return t
    end

    -- The three books: arranged Juliet, 2col, Leaves. By title: 2col, Leaves of Grass,
    -- Romeo and Juliet. By author: Walt Whitman, William Shakespeare, then 2col (none).
    -- Last read: Juliet, Leaves, 2col. Modified: Leaves, 2col, Juliet.
    local ARRANGED = { "juliet.epub", "2col.pdf", "leaves.epub" }
    local ORDERS = {
        arranged = ARRANGED,
        title = { "2col.pdf", "leaves.epub", "juliet.epub" },
        authors = { "leaves.epub", "juliet.epub", "2col.pdf" },
        access = { "juliet.epub", "leaves.epub", "2col.pdf" },
        date = { "leaves.epub", "2col.pdf", "juliet.epub" },
    }
    local ACCESS = { ["juliet.epub"] = 300, ["leaves.epub"] = 200, ["2col.pdf"] = 100 }
    local MODIFIED = { ["leaves.epub"] = 300, ["2col.pdf"] = 200, ["juliet.epub"] = 100 }
    local function files(names)
        local t = {}
        for i, name in ipairs(names) do t[i] = file(name) end
        return t
    end

    local fm, home
    before_each(function()
        ReadCollection:addCollection(COLLECTION)
        for _, name in ipairs(ARRANGED) do ReadCollection:addItem(file(name), COLLECTION) end
        for _, item in pairs(ReadCollection.coll[COLLECTION]) do
            local name = item.file:match("[^/]+$")
            item.attr.access, item.attr.modification = ACCESS[name], MODIFIED[name]
        end
        ReadCollection:write({ [COLLECTION] = true })
        UnifiedInterface.setEnabled(true)
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        fm = FileManager.instance
        home = fm.libraryhome
    end)

    after_each(function()
        if home.layered_menu then home.layered_menu:closeAll() end
        if home.list then UIManager:close(home.list) end
        if fm.collections.booklist_menu then fm.collections.booklist_menu.close_callback() end
        home:close()
        fm:onClose()
        if ReadCollection.coll[COLLECTION] then ReadCollection:removeCollection(COLLECTION) end
        ReadCollection:write()
        G_reader_settings:delSetting("library_collection_filters")
        G_reader_settings:delSetting("library_book_list_layout")
        LibraryBooks.forget()
    end)

    local function open()
        fm.collections:onShowColl(COLLECTION)
        return home.list
    end
    local function openMenu(list)
        list:onTap(nil, { pos = centre(list:funnelCell()) })
        return home.layered_menu
    end
    -- A tap on the row of the menu's top layer whose label is `text`.
    local function tapRow(menu, text)
        local layer = menu.layers[#menu.layers]
        for i, item in ipairs(layer.item_table) do
            if item.text == text then
                local rect = layer:rowRect(i)
                menu:onTap(nil, { pos = at(rect.x + px(20), rect.y + math.floor(rect.h / 2)) })
                return
            end
        end
        error("no row " .. text)
    end
    local function rowValue(menu, text)
        for _, item in ipairs(menu.layers[1].item_table) do
            if item.text == text then return item.value_func() end
        end
    end
    local function checkedTexts(layer)
        local t = {}
        for _, item in ipairs(layer.item_table) do
            if item.checked_func() then table.insert(t, item.text) end
        end
        return t
    end
    local function paint(list)
        local bb = Blitbuffer.new(list.dimen.w, list.dimen.h, Blitbuffer.TYPE_BB8)
        list:paintTo(bb, 0, 0)
        return bb
    end
    local function inkIn(bb, rect)
        local n = 0
        for y = rect.y, rect.y + rect.h - 1 do
            for x = rect.x, rect.x + rect.w - 1 do
                if bb:getPixel(x, y):getColor8().a < 128 then n = n + 1 end
            end
        end
        return n
    end
    local function sameIn(a, b, rect)
        for y = rect.y, rect.y + rect.h - 1 do
            for x = rect.x, rect.x + rect.w - 1 do
                if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then return false end
            end
        end
        return true
    end

    describe("the strip", function()
        it("has the funnel and the count, and no status words or chevron", function()
            local list = open()
            assert.are.equal("funnel", list.strip)
            assert.are.equal(0, #list.filter_words)
            assert.is_nil(list.chevron)
            assert.are.equal("all", list.filter)
            local status, count = list:funnelWords()
            assert.is_nil(status)
            assert.are.equal("3 books", count)
        end)

        it("words a count as the Collections page does", function()
            local CollectionsPage = require("apps/filemanager/collectionspage")
            for _, n in ipairs({ 0, 1, 2, 3, 12 }) do
                assert.are.equal(CollectionsPage.countText(n), LibraryBookListScreen.countText(n))
            end
            assert.are.equal("1 book", LibraryBookListScreen.countText(1))
            assert.are.equal("No books", LibraryBookListScreen.countText(0))
        end)

        it("puts the funnel's cell at x 10, 44 by 40, level with the strip's dots", function()
            local list = open()
            local cell, D = list:funnelCell(), LibraryBookListScreen.D
            assert.are.equal(px(10), cell.x)
            assert.are.equal(px(54) - px(10), cell.w)
            local dots = list:viewDotsCell()
            assert.are.equal(dots.y + math.floor(dots.h / 2), cell.y + math.floor(cell.h / 2))
            -- Its tap target: the strip's band, from the screen's left edge to the thin line.
            local rect = list:funnelRect()
            assert.are.equal(0, rect.x)
            assert.are.equal(px(D.filters.top), rect.y)
            assert.are.equal(px(D.filters.bottom) - px(D.filters.top), rect.h)
            assert.are.equal(px(D.strip.line_x), rect.x + rect.w)
            assert.is_false(rect:intersectWith(list:viewDotsRect()))
        end)

        it("opens the funnel's menu from anywhere on its tap target, and the View menu from the dots", function()
            local list = open()
            local rect = list:funnelRect()
            for _, pos in ipairs({ at(1, rect.y + 1), at(px(62) + 4, px(92)), at(rect.x + rect.w - 1, rect.y + rect.h - 1) }) do
                list:onTap(nil, { pos = pos })
                assert.is_not_nil(home.layered_menu)
                assert.are.equal("Filter and sort", home.layered_menu.title)
                home.layered_menu:closeAll()
            end
            list:onTap(nil, { pos = centre(list:viewDotsRect()) })
            assert.are.equal("View", home.layered_menu.title)
        end)
    end)

    describe("the funnel's menu", function()
        it("has Status and Sort, each showing what is chosen; the funnel is open while it is up", function()
            local list = open()
            local menu = openMenu(list)
            assert.are.equal(menu, topWidget())
            assert.is_true(list.funnel_open)
            assert.are.same({ "Status", "Sort" }, texts(menu.layers[1].item_table))
            assert.are.equal("All", rowValue(menu, "Status"))
            assert.are.equal("Arranged", rowValue(menu, "Sort"))
            -- It hangs from the funnel, at the screen's left margin.
            assert.are.equal(px(12), menu.layers[1].x)
            menu:closeAll()
            assert.is_nil(list.funnel_open)
            assert.is_nil(home.layered_menu)
        end)

        it("opens Status as a layer to choose one of five", function()
            local menu = openMenu(open())
            tapRow(menu, "Status")
            assert.are.equal(2, #menu.layers)
            local layer = menu.layers[2]
            assert.are.equal("Status", layer.title)
            assert.are.same({ "All", "Reading", "New", "On hold", "Finished" }, texts(layer.item_table))
            assert.are.same({ "All" }, checkedTexts(layer))
            -- It steps right of its parent: there is no room to its left.
            assert.are.equal(menu.layers[1].x + px(84), layer.x)
        end)

        it("opens Sort as a layer to choose one of five", function()
            local menu = openMenu(open())
            tapRow(menu, "Sort")
            local layer = menu.layers[2]
            assert.are.equal("Sort", layer.title)
            assert.are.same({ "Arranged", "Title", "Author", "Recently read", "Date added" }, texts(layer.item_table))
            assert.are.same({ "Arranged" }, checkedTexts(layer))
        end)
    end)

    describe("a status", function()
        it("filters the list, fills the funnel, words the strip and shows Clear filter", function()
            local list = open()
            local before = paint(list)
            local menu = openMenu(list)
            tapRow(menu, "Status")
            tapRow(menu, "New")
            -- Every book here is new (none has been opened).
            assert.are.equal("new", list.filter)
            assert.are.equal(3, #list.shown)
            assert.are.equal(1, list.list.first)
            local status, count = list:funnelWords()
            assert.are.equal("New", status)
            assert.are.equal("3 books", count)
            assert.are.same({ [COLLECTION] = "new" }, G_reader_settings:readSetting("library_collection_filters"))
            -- The first layer gained a row, so it was laid out again and the layer above it closed.
            assert.are.equal(1, #menu.layers)
            assert.are.same({ "Status", "Sort", "Clear filter" }, texts(menu.layers[1].item_table))
            assert.is_true(menu.layers[1].item_table[2].separator)
            assert.are.equal("New", rowValue(menu, "Status"))
            menu:closeAll()
            -- The funnel is filled: more ink in its cell than the outline.
            local after = paint(list)
            assert.is_true(inkIn(after, list:funnelCell()) > inkIn(before, list:funnelCell()) + 20)
            before:free()
            after:free()
        end)

        it("shows only the books with that status, and says how many it shows", function()
            local list = open()
            local menu = openMenu(list)
            tapRow(menu, "Status")
            tapRow(menu, "Finished")
            assert.are.equal(0, #list.shown)
            local status, count = list:funnelWords()
            assert.are.equal("Finished", status)
            assert.are.equal("No books", count)
        end)

        it("is cleared by Clear filter, which sets All and closes the menu", function()
            local list = open()
            local menu = openMenu(list)
            tapRow(menu, "Status")
            tapRow(menu, "On hold")
            assert.are.equal("abandoned", list.filter)
            tapRow(menu, "Clear filter")
            assert.are.equal("all", list.filter)
            assert.are.equal(3, #list.shown)
            assert.is_nil(home.layered_menu)
            assert.are.same({ [COLLECTION] = "all" }, G_reader_settings:readSetting("library_collection_filters"))
            menu = openMenu(list)
            assert.are.same({ "Status", "Sort" }, texts(menu.layers[1].item_table))
        end)

        it("is remembered for the collection", function()
            local list = open()
            local menu = openMenu(list)
            tapRow(menu, "Status")
            tapRow(menu, "New")
            menu:closeAll()
            UIManager:close(list)
            list = open()
            assert.are.equal("new", list.filter)
            menu = openMenu(list)
            assert.are.same({ "Status", "Sort", "Clear filter" }, texts(menu.layers[1].item_table))
        end)
    end)

    describe("a sort", function()
        it("orders the list as named, keeps the menu open, and is written where the stock screen reads it", function()
            local list = open()
            assert.are.same(files(ARRANGED), shownFiles(list))
            local menu = openMenu(list)
            tapRow(menu, "Sort")
            for _, sort in ipairs(LibraryBookSources.SORTS) do
                if sort.id ~= "arranged" then
                    tapRow(menu, sort.text)
                    assert.are.equal(2, #menu.layers)
                    assert.are.same({ sort.text }, checkedTexts(menu.layers[2]))
                    assert.are.equal(sort.text, rowValue(menu, "Sort"))
                    assert.are.same(files(ORDERS[sort.id]), shownFiles(list))
                    assert.are.equal(1, list.list.first)
                    local settings = ReadCollection.coll_settings[COLLECTION]
                    assert.are.equal(sort.id, settings.collate)
                    assert.is_nil(settings.collate_reverse)
                    -- On disk, as the stock collection file has it.
                    local data = LuaSettings:open(require("datastorage"):getSettingsDir() .. "/collection.lua")
                    assert.are.equal(sort.id, data:readSetting(COLLECTION).settings.collate)
                end
            end
            tapRow(menu, "Arranged")
            assert.are.same(files(ARRANGED), shownFiles(list))
            assert.is_nil(ReadCollection.coll_settings[COLLECTION].collate)
        end)

        it("is the order the stock screen shows", function()
            local list = open()
            local menu = openMenu(list)
            tapRow(menu, "Sort")
            tapRow(menu, "Author")
            menu:closeAll()
            UIManager:close(list)
            G_reader_settings:saveSetting("unified_interface", false)
            G_reader_settings:saveSetting("reading_bars_on_tap", false)
            fm.collections:onShowColl(COLLECTION)
            local stock = fm.collections.booklist_menu
            assert.is_not_nil(stock)
            local t = {}
            for _, item in ipairs(stock.item_table) do
                if item.file then table.insert(t, item.file) end
            end
            assert.are.same(files(ORDERS.authors), t)
            UnifiedInterface.setEnabled(true)
        end)

        it("shows a sort set in the stock screen as chosen", function()
            ReadCollection.coll_settings[COLLECTION].collate = "title"
            local list = open()
            assert.are.same(files(ORDERS.title), shownFiles(list))
            local menu = openMenu(list)
            assert.are.equal("Title", rowValue(menu, "Sort"))
            tapRow(menu, "Sort")
            assert.are.same({ "Title" }, checkedTexts(menu.layers[2]))
        end)

        it("names a stock sort the menu does not offer as the stock screen does, with none chosen", function()
            ReadCollection.coll_settings[COLLECTION].collate = "title"
            ReadCollection.coll_settings[COLLECTION].collate_reverse = true
            local list = open()
            local reversed = files(ORDERS.title)
            assert.are.same({ reversed[3], reversed[2], reversed[1] }, shownFiles(list))
            local menu = openMenu(list)
            assert.are.equal("Title, reversed", rowValue(menu, "Sort"))
            tapRow(menu, "Sort")
            assert.are.same({}, checkedTexts(menu.layers[2]))
            -- Choosing one of the five replaces it, the right way round.
            tapRow(menu, "Title")
            assert.are.same(files(ORDERS.title), shownFiles(list))
            assert.is_nil(ReadCollection.coll_settings[COLLECTION].collate_reverse)
            menu:closeAll()
            ReadCollection.coll_settings[COLLECTION].collate = "size"
            assert.are.equal("Size", LibraryBookSources.collectionSortText(COLLECTION))
            assert.is_nil(LibraryBookSources.collectionSort(COLLECTION))
        end)

        it("brings back the arranged order; a book with no place in it comes after the rest", function()
            local list = open()
            local menu = openMenu(list)
            tapRow(menu, "Sort")
            tapRow(menu, "Title")
            -- A book added under a sort gets no place in the arranged order.
            ReadCollection:addItem(file("sample.pdf"), COLLECTION)
            assert.is_nil(ReadCollection.coll[COLLECTION][file("sample.pdf")].order)
            tapRow(menu, "Arranged")
            assert.are.same(files({ "juliet.epub", "2col.pdf", "leaves.epub", "sample.pdf" }), shownFiles(list))
            for _, item in pairs(ReadCollection.coll[COLLECTION]) do assert.is_not_nil(item.order) end
        end)

        it("leaves the arranged order in the collection file under a sort", function()
            ReadCollection.coll_settings[COLLECTION].collate = "title"
            ReadCollection:write({ [COLLECTION] = true })
            local data = LuaSettings:open(require("datastorage"):getSettingsDir() .. "/collection.lua")
            local orders = {}
            for _, entry in ipairs(data:readSetting(COLLECTION)) do orders[entry.file] = entry.order end
            assert.are.same({ [file("juliet.epub")] = 1, [file("2col.pdf")] = 2, [file("leaves.epub")] = 3 }, orders)
        end)
    end)

    describe("what stays", function()
        it("keeps the strip's right end and the View menu", function()
            local list = open()
            local mine = paint(list)
            local D = LibraryBookListScreen.D
            local right_end = Geom:new{ x = px(D.strip.line_x), y = px(D.filters.top), w = list.dimen.w - px(D.strip.line_x),
                h = px(D.rule_y) - px(D.filters.top) }
            UIManager:close(list)
            home:showBookList()
            local all = paint(home.list)
            assert.is_true(sameIn(mine, all, right_end))
            mine:free()
            all:free()
            UIManager:close(home.list)
            list = open()
            list:onTap(nil, { pos = centre(list:viewDotsRect()) })
            assert.are.same({ "Layout" }, texts(home.layered_menu.layers[1].item_table))
        end)

        it("leaves All books and History with their status words", function()
            home:showBookList()
            assert.is_nil(home.list.strip)
            assert.are.equal(#LibraryBookListScreen.FILTERS, #home.list.filter_words)
            assert.is_nil(home.list:funnelRect())
            UIManager:close(home.list)
            fm.history:onShowHist()
            assert.is_nil(home.list.strip)
            assert.are.equal(#LibraryBookListScreen.FILTERS, #home.list.filter_words)
            assert.is_nil(home.list.sorts)
        end)

        it("paints the funnel's strip in the grid too", function()
            local list = open()
            list:setLayout("grid")
            local bb = paint(list)
            assert.is_true(inkIn(bb, list:funnelCell()) > 0)
            bb:free()
        end)

        it("steps a deeper layer left as before when no step right is asked for", function()
            local parent = Geom:new{ x = px(12), y = px(100), w = px(230), h = px(120) }
            local row = Geom:new{ x = px(12), y = px(128), w = px(230), h = px(40) }
            local bounds = Geom:new{ x = px(12), y = px(60), w = px(512), h = px(640) }
            assert.are.equal(px(12), (LayeredMenu.placeSubLayer(parent, row, px(200), bounds)))
            assert.are.equal(px(12) + px(84), (LayeredMenu.placeSubLayer(parent, row, px(200), bounds, nil, 84)))
            -- With room to its left, a layer steps left whatever is asked.
            parent.x = px(200)
            assert.are.equal(px(200) - px(LayeredMenu.SUB_LAYER_STEP_LEFT),
                (LayeredMenu.placeSubLayer(parent, row, px(200), bounds, nil, 84)))
        end)
    end)
end)
