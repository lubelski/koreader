describe("Library book list sources: History and a collection's books", function()
    local DocSettings, FileManager, LibraryBookListScreen, LibraryBookSources
    local LibraryBooks, LibraryHomeScreen, BookListTakeovers, ReadCollection, ReadHistory, UIManager
    local UnifiedInterface, realpath
    local home_dir = "spec/front/unit/data"
    local COLLECTION = "Plays for a spec"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        DocSettings = require("docsettings")
        FileManager = require("apps/filemanager/filemanager")
        LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
        LibraryBookSources = require("apps/filemanager/librarybooksources")
        LibraryBooks = require("apps/filemanager/librarybooks")
        LibraryHomeScreen = require("ui/widget/libraryhomescreen")
        BookListTakeovers = require("apps/filemanager/booklisttakeovers")
        ReadCollection = require("readcollection")
        ReadHistory = require("readhistory")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        realpath = require("ffi/util").realpath
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        G_reader_settings:delSetting("library_history_filter")
        G_reader_settings:delSetting("library_collection_filters")
    end)

    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end

    local function file(name) return realpath(home_dir .. "/" .. name) end

    local function titles(list)
        local t = {}
        for i, book in ipairs(list.shown) do t[i] = book.file end
        return t
    end

    local function itemTexts(items)
        local t = {}
        for i, item in ipairs(items) do t[i] = item.text end
        return t
    end

    local function itemNamed(items, text)
        for _, item in ipairs(items) do
            if item.text == text then return item end
        end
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

    local fm, saved_hist
    before_each(function()
        -- Three books in the history, Juliet the most recent.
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
    end)

    after_each(function()
        BookListTakeovers.fail_for_test = nil
        if fm.libraryhome.layered_menu then fm.libraryhome.layered_menu:closeAll() end
        if fm.libraryhome.list then UIManager:close(fm.libraryhome.list) end
        if fm.collections.coll_list then UIManager:close(fm.collections.coll_list) end
        if fm.collections.booklist_menu then fm.collections.booklist_menu.close_callback() end
        if fm.history.booklist_menu then fm.history.booklist_menu.close_callback() end
        fm.libraryhome:close()
        fm:onClose()
        ReadHistory.hist = saved_hist
        ReadHistory:_flush()
        G_reader_settings:delSetting("library_history_filter")
        G_reader_settings:delSetting("library_collection_filters")
        LibraryBooks.forget()
    end)

    it("calls Home's file browser row Files", function()
        local ids, texts = {}, {}
        for i, row in ipairs(LibraryHomeScreen.ROWS) do ids[i], texts[i] = row.id, row.text end
        assert.are.same({ "all_books", "collections", "folders", "history", "tools", "settings" }, ids)
        assert.are.same({ "All books", "Collections", "Files", "History", "Tools", "Settings" }, texts)
    end)

    describe("History", function()
        it("opens from Home's History row as the book list, titled History, most recently opened first", function()
            fm.libraryhome:openRow("history")
            local list = fm.libraryhome.list
            assert.is_not_nil(list)
            assert.are.equal(list, topWidget())
            assert.are.equal("librarybooklist", list.name)
            assert.are.equal("History", list.top_bar.title)
            assert.are.equal("all", list.filter)
            assert.are.same({ file("juliet.epub"), file("2col.pdf"), file("leaves.epub") }, titles(list))
            -- The funnel's strip, as a collection's: no status words and no chevron.
            assert.are.equal("funnel", list.strip)
            assert.are.equal(0, #list.filter_words)
            assert.is_nil(list.chevron)
        end)

        it("puts a book that is opened at the top", function()
            ReadHistory:addItem(file("leaves.epub"), nil, true)
            fm.libraryhome:openRow("history")
            assert.are.equal(file("leaves.epub"), titles(fm.libraryhome.list)[1])
        end)

        it("keeps a book marked New, which the home leaves out", function()
            local copy, done = bookCopy()
            local doc_settings = DocSettings:open(copy)
            doc_settings:saveSetting("summary", { status = "new" })
            doc_settings:flush()
            require("ui/widget/booklist").resetBookInfoCache(copy)
            ReadHistory:addItem(copy, nil, true)
            for _, shown in ipairs(LibraryBooks.recent(5)) do assert.are_not.equal(copy, shown) end
            fm.libraryhome:openRow("history")
            assert.are.equal(copy, titles(fm.libraryhome.list)[1])
            UIManager:close(fm.libraryhome.list)
            ReadHistory:removeItemByPath(copy)
            done()
        end)

        it("saves its own filter, apart from All books'", function()
            G_reader_settings:saveSetting("library_book_list_filter", "complete")
            fm.libraryhome:openRow("history")
            local list = fm.libraryhome.list
            assert.are.equal("all", list.filter)
            list:chooseFilter("new")
            assert.are.equal("new", G_reader_settings:readSetting("library_history_filter"))
            assert.are.equal("complete", G_reader_settings:readSetting("library_book_list_filter"))
            G_reader_settings:delSetting("library_book_list_filter")
        end)

        it("goes back to Home", function()
            fm.libraryhome:openRow("history")
            local list = fm.libraryhome.list
            local back = list.top_bar.cells.back
            list:onTap(nil, { pos = require("ui/geometry"):new{ x = back.x + 5, y = back.y + 5, w = 0, h = 0 } })
            assert.is_nil(fm.libraryhome.list)
            assert.are.equal(fm.libraryhome.screen, topWidget())
        end)

        it("adds Remove from history to a book's actions, before Remove from device, and it takes the row out", function()
            fm.libraryhome:openRow("history")
            local list = fm.libraryhome.list
            local book = list.shown[2]
            fm.libraryhome:showBookActions(book, list:dotsRect(2), 2)
            local items = fm.libraryhome.layered_menu.item_table
            assert.are.same({ "Open", "Status", "Collections", "Information", "Remove from history",
                "Remove from device" }, itemTexts(items))
            itemNamed(items, "Remove from history").callback()
            fm.libraryhome.layered_menu:closeAll()
            assert.is_true(fm.libraryhome.list_stale)
            list.on_before_paint()
            assert.are.same({ file("juliet.epub"), file("leaves.epub") }, titles(list))
            assert.is_nil(ReadHistory:getIndexByFile(book.file))
            -- The book itself stays.
            assert.are.equal("file", require("libs/libkoreader-lfs").attributes(book.file, "mode"))
        end)

        it("adds Clear history… behind the strip's dots, which asks first and then empties the list", function()
            fm.libraryhome:openRow("history")
            local list = fm.libraryhome.list
            local items = fm.libraryhome:viewItems(list)
            assert.are.same({ "Layout", "Clear history…" }, itemTexts(items))
            itemNamed(items, "Clear history…").callback()
            local box = topWidget()
            assert.are_not.equal(list, box)
            assert.are.equal(3, #ReadHistory.hist) -- nothing yet: it asks first
            box.ok_callback()
            UIManager:close(box)
            assert.are.equal(0, #ReadHistory.hist)
            list.on_before_paint()
            assert.are.equal(0, #list.shown)
        end)

        it("has no Clear history… in All books", function()
            fm.libraryhome:openRow("all_books")
            assert.are.same({ "Layout" }, itemTexts(fm.libraryhome:viewItems(fm.libraryhome.list)))
        end)

        describe("a book whose file is gone", function()
            local copy, done
            before_each(function()
                copy, done = bookCopy()
                ReadHistory:addItem(copy, nil, true)
                os.remove(copy) -- gone, as from another device or a card taken out
                fm.libraryhome:openRow("history")
            end)
            after_each(function()
                ReadHistory:removeItemByPath(copy)
                done()
            end)

            it("stays in the list under All only, saying Not on device where the meter would be", function()
                local list = fm.libraryhome.list
                local book = list.shown[1]
                assert.are.equal(copy, book.file)
                assert.is_true(book.missing)
                assert.are.equal("Not on device", LibraryBookListScreen.progressText(book))
                for _, filter in ipairs(LibraryBookListScreen.FILTERS) do
                    if filter.id ~= "all" then
                        assert.are.equal(0, #LibraryBookListScreen.matching({ book }, filter.id))
                    end
                end
            end)

            it("opens its actions at a tap, not the book, and they are Remove from history alone", function()
                local list = fm.libraryhome.list
                list.actions.open(list.shown[1], 1)
                local menu = fm.libraryhome.layered_menu
                assert.is_not_nil(menu)
                assert.is_nil(list.shown[1].opening)
                assert.are.same({ "Remove from history" }, itemTexts(menu.item_table))
                menu.item_table[1].callback()
                menu:closeAll()
                list.on_before_paint()
                assert.are_not.equal(copy, list.shown[1].file)
                assert.is_nil(ReadHistory:getIndexByFile(copy))
            end)

            it("paints in both layouts", function()
                local list = fm.libraryhome.list
                local Blitbuffer = require("ffi/blitbuffer")
                local bb = Blitbuffer.new(list.dimen.w, list.dimen.h)
                list:paintTo(bb, 0, 0)
                list:setLayout("grid")
                list:paintTo(bb, 0, 0)
                list:setLayout("list")
                bb:free()
            end)
        end)

        it("is the stock History with the new interface off", function()
            G_reader_settings:saveSetting("unified_interface", false)
            G_reader_settings:saveSetting("reading_bars_on_tap", false)
            fm.history:onShowHist()
            assert.is_nil(fm.libraryhome.list)
            assert.is_not_nil(fm.history.booklist_menu)
            assert.are.equal(fm.history.booklist_menu, topWidget())
        end)

        it("is the stock History for a search of the history", function()
            fm.history:onShowHist({ search_string = "juliet" })
            assert.is_nil(fm.libraryhome.list)
            assert.is_not_nil(fm.history.booklist_menu)
        end)

        it("falls back to the stock History when the book list fails", function()
            BookListTakeovers.fail_for_test = true
            fm.history:onShowHist()
            assert.is_nil(fm.libraryhome.list)
            assert.is_not_nil(fm.history.booklist_menu)
        end)
    end)

    describe("a collection's books", function()
        before_each(function()
            ReadCollection:addCollection(COLLECTION)
            ReadCollection:addItem(file("leaves.epub"), COLLECTION)
            ReadCollection:addItem(file("juliet.epub"), COLLECTION)
            ReadCollection:write({ [COLLECTION] = true })
        end)
        after_each(function()
            if ReadCollection.coll[COLLECTION] then ReadCollection:removeCollection(COLLECTION) end
            ReadCollection:write()
        end)

        it("opens as the book list, titled with the collection's name, in the collection's order", function()
            fm.collections:onShowColl(COLLECTION)
            local list = fm.libraryhome.list
            assert.is_not_nil(list)
            assert.are.equal(list, topWidget())
            assert.is_nil(fm.collections.booklist_menu)
            assert.are.equal(COLLECTION, list.top_bar.title)
            assert.are.equal("all", list.filter)
            assert.are.same({ file("leaves.epub"), file("juliet.epub") }, titles(list))
        end)

        it("names Favorites as the library does", function()
            fm.collections:onShowColl()
            assert.are.equal("Favorites", fm.libraryhome.list.top_bar.title)
        end)

        it("has the funnel on its strip, no status words and no chevron", function()
            fm.collections:onShowColl(COLLECTION)
            local list = fm.libraryhome.list
            assert.are.same({}, list.collections)
            assert.is_nil(list.chevron)
            assert.is_nil(list:chevronRect())
            assert.are.equal("funnel", list.strip)
            assert.are.equal(0, #list.filter_words)
            -- The statuses filter inside the collection, and the choice is kept for it.
            list:chooseFilter("complete")
            assert.are.equal(0, #list.shown)
            assert.are.same({ [COLLECTION] = "complete" }, G_reader_settings:readSetting("library_collection_filters"))
            list:chooseFilter("all")
            assert.are.equal(2, #list.shown)
        end)

        it("takes a book's row out when the book is taken out of the collection", function()
            fm.collections:onShowColl(COLLECTION)
            local list = fm.libraryhome.list
            fm.libraryhome:showBookActions(list.shown[1], list:dotsRect(1), 1)
            local items = fm.libraryhome.layered_menu.item_table
            assert.is_nil(itemNamed(items, "Remove from history"))
            local layer = itemNamed(items, "Collections").sub_item_table_func()
            local row = itemNamed(layer, COLLECTION)
            assert.is_true(row.checked_func())
            row.callback()
            fm.libraryhome.layered_menu:closeAll()
            list.on_before_paint()
            assert.are.same({ file("juliet.epub") }, titles(list))
        end)

        it("goes back to the list of collections", function()
            fm.libraryhome:openRow("collections")
            local coll_list = fm.collections.coll_list
            assert.is_not_nil(coll_list)
            fm.collections:onShowColl(COLLECTION)
            local list = fm.libraryhome.list
            list.actions.back()
            assert.is_nil(fm.libraryhome.list)
            assert.is_not_nil(fm.collections.coll_list)
            assert.are.equal(fm.collections.coll_list, topWidget())
        end)

        it("goes back to the list of collections when a default collection is set", function()
            ReadCollection.coll_default = COLLECTION
            fm.collections:onShowCollList() -- straight to the default collection, as the stock list does
            local list = fm.libraryhome.list
            assert.is_not_nil(list)
            assert.are.equal(COLLECTION, list.top_bar.title)
            list.actions.back()
            ReadCollection.coll_default = nil
            assert.is_nil(fm.libraryhome.list)
            assert.are.equal(fm.collections.coll_list, topWidget())
        end)

        it("is the stock list with the new interface off", function()
            G_reader_settings:saveSetting("unified_interface", false)
            G_reader_settings:saveSetting("reading_bars_on_tap", false)
            fm.collections:onShowColl(COLLECTION)
            assert.is_nil(fm.libraryhome.list)
            assert.is_not_nil(fm.collections.booklist_menu)
        end)

        it("is the stock list for a collection of search results", function()
            ReadCollection.coll_settings[COLLECTION].find_results = { "juliet" }
            fm.collections:onShowColl(COLLECTION)
            ReadCollection.coll_settings[COLLECTION].find_results = nil
            assert.is_nil(fm.libraryhome.list)
            assert.is_not_nil(fm.collections.booklist_menu)
        end)

        it("falls back to the stock list when the book list fails", function()
            BookListTakeovers.fail_for_test = true
            fm.collections:onShowColl(COLLECTION)
            assert.is_nil(fm.libraryhome.list)
            assert.is_not_nil(fm.collections.booklist_menu)
        end)
    end)

    it("orders a collection by the sort it was given in the stock screen", function()
        ReadCollection:addCollection(COLLECTION)
        ReadCollection:addItem(file("leaves.epub"), COLLECTION)
        ReadCollection:addItem(file("juliet.epub"), COLLECTION)
        local function names()
            local t = {}
            for i, entry in ipairs(LibraryBookSources.collectionFiles(COLLECTION, fm)) do t[i] = entry.file end
            return t
        end
        assert.are.same({ file("leaves.epub"), file("juliet.epub") }, names())
        ReadCollection.coll_settings[COLLECTION].collate = "strcoll"
        assert.are.same({ file("juliet.epub"), file("leaves.epub") }, names())
        ReadCollection.coll_settings[COLLECTION].collate_reverse = true
        assert.are.same({ file("leaves.epub"), file("juliet.epub") }, names())
        ReadCollection:removeCollection(COLLECTION)
        ReadCollection:write()
    end)
end)
