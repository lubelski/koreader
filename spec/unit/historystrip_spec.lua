describe("History's strip: the funnel, with Status and Sort", function()
    local Blitbuffer, DesignTokens, DocSettings, FileManager, Geom, LibraryBookListScreen, LibraryBookSources
    local LibraryBooks, ReadHistory, UIManager, UnifiedInterface, realpath
    local home_dir = "spec/front/unit/data"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        DocSettings = require("docsettings")
        FileManager = require("apps/filemanager/filemanager")
        Geom = require("ui/geometry")
        LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
        LibraryBookSources = require("apps/filemanager/librarybooksources")
        LibraryBooks = require("apps/filemanager/librarybooks")
        ReadHistory = require("readhistory")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        realpath = require("ffi/util").realpath
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("library_history_filter")
        G_reader_settings:delSetting("library_history_sort")
        G_reader_settings:delSetting("library_book_list_layout")
    end)

    local px = function(v) return DesignTokens.px(v) end
    local function file(name) return realpath(home_dir .. "/" .. name) end
    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function centre(rect) return at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
    local function shownFiles(list)
        local t = {}
        for i, book in ipairs(list.shown) do t[i] = book.file end
        return t
    end
    local function files(names)
        local t = {}
        for i, name in ipairs(names) do t[i] = file(name) end
        return t
    end
    local function texts(items)
        local t = {}
        for i, item in ipairs(items) do t[i] = item.text end
        return t
    end

    -- A copy of a public-domain book in a folder of its own, so it can be deleted.
    local function bookCopy()
        local lfs = require("libs/libkoreader-lfs")
        local dir = os.tmpname()
        os.remove(dir)
        assert(lfs.mkdir(dir))
        local path = dir .. "/juliet.epub"
        local from = assert(io.open(home_dir .. "/juliet.epub", "rb"))
        local to = assert(io.open(path, "wb"))
        to:write(from:read("*a"))
        from:close()
        to:close()
        return realpath(path), function()
            DocSettings:open(path):purge()
            os.remove(path)
            lfs.rmdir(dir)
        end
    end

    -- The history, most recent first: Juliet, 2col, Leaves. Their titles here are their
    -- file names (no cover cache): 2col, juliet, leaves.
    local RECENT = { "juliet.epub", "2col.pdf", "leaves.epub" }
    local fm, home, saved_hist
    before_each(function()
        saved_hist = ReadHistory.hist
        ReadHistory.hist = {}
        local now = os.time()
        ReadHistory:addItem(file("leaves.epub"), now - 300, true)
        ReadHistory:addItem(file("2col.pdf"), now - 200, true)
        ReadHistory:addItem(file("juliet.epub"), now - 100, true)
        UnifiedInterface.setEnabled(true)
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        fm = FileManager.instance
        home = fm.libraryhome
    end)

    after_each(function()
        if home.layered_menu then home.layered_menu:closeAll() end
        if home.list then UIManager:close(home.list) end
        home:close()
        fm:onClose()
        ReadHistory.hist = saved_hist
        ReadHistory:_flush()
        G_reader_settings:delSetting("library_history_filter")
        G_reader_settings:delSetting("library_history_sort")
        G_reader_settings:delSetting("library_book_list_layout")
        LibraryBooks.forget()
    end)

    local function open()
        home:openRow("history")
        return home.list
    end
    local function openMenu(list)
        list:onTap(nil, { pos = centre(list:funnelCell()) })
        return home.layered_menu
    end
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

    it("has the funnel and the count, no status words and no chevron", function()
        local list = open()
        assert.are.equal("funnel", list.strip)
        assert.are.equal(0, #list.filter_words)
        assert.is_nil(list.chevron)
        assert.are.same({}, list.collections)
        assert.are.equal("all", list.filter)
        local status, count = list:funnelWords()
        assert.is_nil(status)
        assert.are.equal("3 books", count)
        assert.are.same(files(RECENT), shownFiles(list))
    end)

    it("opens a saved collection filter on All, as there are no collections on its strip", function()
        G_reader_settings:saveSetting("library_history_filter", LibraryBookListScreen.collectionFilter("Gothic"))
        assert.are.equal("all", open().filter)
    end)

    it("has the funnel's menu, with its own order first and in force", function()
        local list = open()
        local menu = openMenu(list)
        assert.are.equal("Filter and sort", menu.title)
        assert.is_true(list.funnel_open)
        assert.are.same({ "Status", "Sort" }, texts(menu.layers[1].item_table))
        assert.are.equal("All", rowValue(menu, "Status"))
        assert.are.equal("Recently read", rowValue(menu, "Sort"))
        tapRow(menu, "Sort")
        assert.are.same({ "Recently read", "Title", "Author" }, texts(menu.layers[2].item_table))
        assert.are.same({ "Recently read" }, checkedTexts(menu.layers[2]))
        menu:closeAll()
        assert.is_nil(list.funnel_open)
    end)

    it("sorts by title and back to its own order, keeps the choice in its own setting, and remembers it", function()
        local list = open()
        local menu = openMenu(list)
        tapRow(menu, "Sort")
        tapRow(menu, "Title")
        assert.are.equal(2, #menu.layers)
        assert.are.same({ "Title" }, checkedTexts(menu.layers[2]))
        assert.are.equal("Title", rowValue(menu, "Sort"))
        assert.are.same(files({ "2col.pdf", "juliet.epub", "leaves.epub" }), shownFiles(list))
        assert.are.equal("title", G_reader_settings:readSetting("library_history_sort"))
        menu:closeAll()
        UIManager:close(list)
        list = open()
        assert.are.same(files({ "2col.pdf", "juliet.epub", "leaves.epub" }), shownFiles(list))
        menu = openMenu(list)
        tapRow(menu, "Sort")
        tapRow(menu, "Recently read")
        assert.are.same(files(RECENT), shownFiles(list))
        assert.are.equal("recent", G_reader_settings:readSetting("library_history_sort"))
    end)

    it("sorts by author, a book with none after, then by title, then by its place in the history", function()
        local function book(title, authors, place) return { title = title, authors = authors, place = place } end
        local books = {
            book("Romeo and Juliet", "William Shakespeare", 1), book("Sample", nil, 2),
            book("Leaves of Grass", "Walt Whitman", 3), book("Hamlet", "William Shakespeare", 4),
            book("Paper", "", 5), book("Leaves of Grass", "Walt Whitman", 6),
        }
        local function places(ordered)
            local t = {}
            for i, b in ipairs(ordered) do t[i] = b.place end
            return t
        end
        assert.are.same({ 3, 6, 4, 1, 5, 2 }, places(LibraryBookSources.historyOrder(books, "authors")))
        assert.are.same({ 4, 3, 6, 5, 1, 2 }, places(LibraryBookSources.historyOrder(books, "title")))
        assert.are.equal(books, LibraryBookSources.historyOrder(books, "recent"))
        -- An unknown saved sort is its own order.
        G_reader_settings:saveSetting("library_history_sort", "date")
        assert.are.equal("recent", LibraryBookSources.historySort())
    end)

    it("filters by status, fills the funnel, words the strip and clears", function()
        local list = open()
        local menu = openMenu(list)
        tapRow(menu, "Status")
        tapRow(menu, "Finished")
        assert.are.equal("complete", list.filter)
        assert.are.equal(0, #list.shown)
        local status, count = list:funnelWords()
        assert.are.equal("Finished", status)
        assert.are.equal("No books", count)
        assert.are.same({ "Status", "Sort", "Clear filter" }, texts(menu.layers[1].item_table))
        assert.are.equal("complete", G_reader_settings:readSetting("library_history_filter"))
        tapRow(menu, "Clear filter")
        assert.are.equal("all", list.filter)
        assert.are.equal(3, #list.shown)
        assert.is_nil(home.layered_menu)
        assert.are.equal("all", G_reader_settings:readSetting("library_history_filter"))
    end)

    it("shows and counts a book whose file is gone, under All only", function()
        local copy, done = bookCopy()
        ReadHistory:addItem(copy, os.time(), true)
        done()
        local list = open()
        assert.are.equal(4, #list.shown)
        assert.is_true(list.shown[1].missing)
        assert.are.equal("Not on device", LibraryBookListScreen.progressText(list.shown[1]))
        local _, count = list:funnelWords()
        assert.are.equal("4 books", count)
        local menu = openMenu(list)
        tapRow(menu, "Status")
        tapRow(menu, "New")
        assert.are.equal(3, #list.shown)
        tapRow(menu, "Clear filter")
        assert.are.equal(4, #list.shown)
    end)

    it("keeps History's View menu, with Clear history…", function()
        local list = open()
        list:onTap(nil, { pos = centre(list:viewDotsRect()) })
        assert.are.equal("View", home.layered_menu.title)
        assert.are.same({ "Layout", "Clear history…" }, texts(home.layered_menu.layers[1].item_table))
    end)

    it("paints the funnel's strip in the grid too", function()
        local list = open()
        list:setLayout("grid")
        local bb = Blitbuffer.new(list.dimen.w, list.dimen.h, Blitbuffer.TYPE_BB8)
        list:paintTo(bb, 0, 0)
        local cell, ink = list:funnelCell(), 0
        for y = cell.y, cell.y + cell.h - 1 do
            for x = cell.x, cell.x + cell.w - 1 do
                if bb:getPixel(x, y):getColor8().a < 128 then ink = ink + 1 end
            end
        end
        bb:free()
        assert.is_true(ink > 0)
    end)
end)
