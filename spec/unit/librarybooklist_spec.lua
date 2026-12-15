describe("Library book list", function()
    local DocSettings, FileManager, FileManagerLibraryHome, LibraryBookActions, LibraryBookListScreen
    local LibraryBooks, UIManager, UnifiedInterface
    local home_dir = "spec/front/unit/data"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        DocSettings = require("docsettings")
        FileManager = require("apps/filemanager/filemanager")
        FileManagerLibraryHome = require("apps/filemanager/filemanagerlibraryhome")
        LibraryBookActions = require("apps/filemanager/librarybookactions")
        LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
        LibraryBooks = require("apps/filemanager/librarybooks")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("library_book_list_filter")
    end)

    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end

    local fm
    before_each(function()
        UnifiedInterface.setEnabled(true)
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        fm = FileManager.instance
    end)

    after_each(function()
        FileManagerLibraryHome.fail_list_for_test = nil
        if fm.libraryhome.list then UIManager:close(fm.libraryhome.list) end
        fm.libraryhome:close()
        fm:onClose()
    end)

    it("finds every book under the Home folder, without opening them", function()
        local files = LibraryBooks.scan(home_dir)
        assert.is_true(#files > 0)
        for _, file in ipairs(files) do
            assert.is_falsy(file:match("%.sdr/"))
        end
    end)

    it("names a book by its title, or by its file name when it has none", function()
        local book = LibraryBooks.describe(home_dir .. "/2col.pdf", fm)
        assert.is_truthy(book.title)
        assert.is_not.equal("", book.title)
    end)

    it("filters by status", function()
        local books = {
            { file = "a", status = "reading" }, { file = "b", status = "new" },
            { file = "c", status = "complete" }, { file = "d", status = "abandoned" },
        }
        assert.are.equal(1, #LibraryBookListScreen.matching(books, "reading"))
        assert.are.equal(1, #LibraryBookListScreen.matching(books, "new"))
        assert.are.equal(1, #LibraryBookListScreen.matching(books, "complete"))
        assert.are.equal(4, #LibraryBookListScreen.matching(books, "all"))
    end)

    it("says New or a percentage, never a mark that needs a legend", function()
        assert.are.equal("New", LibraryBookListScreen.progressText{ status = "new" })
        assert.are.equal("42%", LibraryBookListScreen.progressText{ status = "reading", percent = 0.42 })
        assert.are.equal("Opening", LibraryBookListScreen.progressText{ status = "reading", opening = true })
    end)

    it("opens from All books, over the home", function()
        fm.libraryhome:openRow("all_books")
        assert.is_not_nil(fm.libraryhome.list)
        assert.are.equal(fm.libraryhome.list, topWidget())
        assert.is_not_nil(fm.libraryhome.last_load)
    end)

    it("falls back to the file browser when it fails", function()
        FileManagerLibraryHome.fail_list_for_test = true
        fm.libraryhome:openRow("all_books")
        assert.is_nil(fm.libraryhome.list)
        assert.are.equal(fm, topWidget())
    end)

    it("offers a book's actions: open, status, collections, information, remove", function()
        local book = { file = home_dir .. "/2col.pdf", title = "2col" }
        local items = LibraryBookActions.items(fm, book, { open = function() end, changed = function() end })
        local texts = {}
        for _, item in ipairs(items) do table.insert(texts, item.text) end
        assert.are.same({ "Open", "Status", "Collections", "Information", "Remove from device" }, texts)
        assert.are.equal("dialog", items[5].row_kind)
    end)

    it("keeps the rest of a book's summary when its status changes", function()
        local file = home_dir .. "/2col.pdf"
        local doc_settings = DocSettings:open(file)
        doc_settings:saveSetting("summary", { status = "reading", note = "a note" })
        doc_settings:flush()
        LibraryBookActions.setStatus(file, "complete")
        local summary = DocSettings:open(file):readSetting("summary")
        assert.are.equal("complete", summary.status)
        assert.are.equal("a note", summary.note)
        DocSettings:open(file):purge()
    end)

    -- A copy of a public-domain book in a folder of its own, so its settings file
    -- starts absent and goes with the folder.
    local function bookCopy()
        local lfs = require("libs/libkoreader-lfs")
        local dir = os.tmpname()
        os.remove(dir)
        assert(lfs.mkdir(dir))
        local file = dir .. "/juliet.epub"
        local from = assert(io.open(home_dir .. "/juliet.epub", "rb"))
        local to = assert(io.open(file, "wb"))
        to:write(from:read("*a"))
        from:close()
        to:close()
        return file, function()
            DocSettings:open(file):purge()
            os.remove(file)
            lfs.rmdir(dir)
            require("ui/widget/booklist").resetBookInfoCache(file)
        end
    end

    local function layerOf(items, text)
        for _, item in ipairs(items) do
            if item.text == text then return item.sub_item_table or item.sub_item_table_func() end
        end
    end

    -- The prompt for a collection's name (the stock keyboard sits over it), and a press
    -- of one of its buttons.
    local function namePrompt()
        for _, window in ipairs(UIManager._window_stack) do
            if window.widget.title == "Enter collection name" then return window.widget end
        end
    end
    local function press(dialog, text)
        for _, row in ipairs(dialog.buttons) do
            for _, button in ipairs(row) do
                if button.text == text then return button.callback() end
            end
        end
        error("no button " .. text)
    end

    local function texts(items)
        local t = {}
        for _, item in ipairs(items) do table.insert(t, item.text) end
        return t
    end

    it("offers four statuses, with New checked on a book never opened", function()
        local file, done = bookCopy()
        local changed = 0
        local items = LibraryBookActions.items(fm, { file = file, title = "Romeo and Juliet" },
            { open = function() end, changed = function() changed = changed + 1 end })
        local statuses = layerOf(items, "Status")
        assert.are.same({ "New", "Reading", "On hold", "Finished" }, texts(statuses))
        assert.are.same({ true, false, false, false }, {
            statuses[1].checked_func(), statuses[2].checked_func(),
            statuses[3].checked_func(), statuses[4].checked_func() })
        assert.are.equal("New", items[2].value_func())
        -- Choosing New again changes nothing and makes no settings file.
        statuses[1].callback()
        assert.is_false(DocSettings:hasSidecarFile(file))
        assert.are.equal(0, changed)
        done()
    end)

    it("marks an opened book New, keeping its place, its notes and its settings", function()
        local file, done = bookCopy()
        local doc_settings = DocSettings:open(file)
        doc_settings:saveSetting("summary", { status = "reading", note = "a note", rating = 4 })
        doc_settings:saveSetting("percent_finished", 0.42)
        doc_settings:saveSetting("last_xpointer", "/body/DocFragment[3]/body/p[2]/text().0")
        doc_settings:saveSetting("annotations", { { text = "a highlight", note = "a thought" } })
        doc_settings:saveSetting("font_size", 23)
        doc_settings:flush()
        require("ui/widget/booklist").resetBookInfoCache(file)
        local changed = 0
        local items = LibraryBookActions.items(fm, { file = file, title = "Romeo and Juliet" },
            { open = function() end, changed = function() changed = changed + 1 end })
        local statuses = layerOf(items, "Status")
        assert.is_true(statuses[2].checked_func()) -- Reading
        statuses[1].callback() -- New
        assert.are.equal(1, changed)
        assert.is_true(statuses[1].checked_func())
        assert.are.equal("new", require("ui/widget/booklist").getBookStatus(file))
        local kept = DocSettings:open(file)
        local summary = kept:readSetting("summary")
        assert.are.equal("new", summary.status)
        assert.are.equal("a note", summary.note)
        assert.are.equal(4, summary.rating)
        assert.are.equal(0.42, kept:readSetting("percent_finished"))
        assert.are.equal("/body/DocFragment[3]/body/p[2]/text().0", kept:readSetting("last_xpointer"))
        assert.are.equal("a thought", kept:readSetting("annotations")[1].note)
        assert.are.equal(23, kept:readSetting("font_size"))
        -- The list reads it as New, and its New filter shows it.
        LibraryBooks.forget(file)
        local book = LibraryBooks.describe(file, fm)
        assert.are.equal("new", book.status)
        assert.are.equal("New", LibraryBookListScreen.progressText(book))
        assert.are.equal(1, #LibraryBookListScreen.matching({ book }, "new"))
        LibraryBooks.forget(file)
        done()
    end)

    it("turns a book marked New back to Reading when it opens, at the place it kept", function()
        local DocumentRegistry = require("document/documentregistry")
        local ReaderUI = require("apps/reader/readerui")
        local Screen = require("device").screen
        local file, done = bookCopy()
        local reader = ReaderUI:new{ dimen = Screen:getSize(), document = DocumentRegistry:openDocument(file) }
        reader.rolling:onGotoPage(5)
        local page = reader:getCurrentPage()
        assert.is_true(page > 1)
        reader:onClose()
        assert.are.equal("reading", DocSettings:open(file):readSetting("summary").status)
        assert.is_true(LibraryBookActions.setStatus(file, "new"))
        assert.are.equal("new", require("ui/widget/booklist").getBookStatus(file))
        reader = ReaderUI:new{ dimen = Screen:getSize(), document = DocumentRegistry:openDocument(file) }
        assert.are.equal("reading", reader.doc_settings:readSetting("summary").status)
        assert.are.equal(page, reader:getCurrentPage())
        assert.are.equal("reading", require("ui/widget/booklist").getBookStatus(file))
        reader:onClose()
        done()
    end)

    describe("a new collection from a book", function()
        local ReadCollection
        local made = {}
        setup(function()
            ReadCollection = require("readcollection")
        end)
        after_each(function()
            for name in pairs(made) do
                if ReadCollection.coll[name] then ReadCollection:removeCollection(name) end
            end
            ReadCollection:write()
            made = {}
        end)

        it("ends the Collections layer with New…, set apart from the switches", function()
            local book = { file = home_dir .. "/juliet.epub", title = "Romeo and Juliet" }
            local items = LibraryBookActions.items(fm, book, { open = function() end, changed = function() end })
            local layer = layerOf(items, "Collections")
            assert.are.equal("New…", layer[#layer].text)
            assert.are.equal("dialog", layer[#layer].row_kind)
            assert.is_true(layer[#layer].keep_menu_open)
            assert.is_true(layer[#layer - 1].separator)
            assert.are.equal("Favorites", layer[1].text)
        end)

        it("makes a collection holding the book, saved, and shows it switched on", function()
            local file = home_dir .. "/juliet.epub"
            local changed = 0
            local items = LibraryBookActions.items(fm, { file = file, title = "Romeo and Juliet" },
                { open = function() end, changed = function() changed = changed + 1 end })
            local layer = layerOf(items, "Collections")
            local count = #layer
            local asked = 0
            layer[#layer].callback({ updateItems = function() asked = asked + 1 end })
            local dialog = namePrompt()
            assert.is_not_nil(dialog)
            dialog:setInputText("Plays in verse")
            made["Plays in verse"] = true
            press(dialog, "Create")
            fastforward_ui_events()
            assert.is_nil(namePrompt())
            assert.is_true(ReadCollection:isFileInCollection(file, "Plays in verse"))
            assert.are.equal(1, changed)
            assert.are.equal(1, asked) -- the open layer is asked to read its rows again
            -- The open layer (the same table) now has the new collection's row, switched on.
            assert.are.equal(count + 1, #layer)
            local row
            for _, item in ipairs(layer) do
                if item.text == "Plays in verse" then row = item end
            end
            assert.is_true(row.checked_func())
            assert.are.equal("New…", layer[#layer].text)
            assert.is_truthy(items[3].value_func():find("Plays in verse", 1, true))
            -- Saved to disk: read the collections file afresh.
            local saved = require("luasettings"):open(require("datastorage"):getSettingsDir() .. "/collection.lua")
            assert.is_not_nil(saved:readSetting("Plays in verse"))
        end)

        it("makes nothing from an empty name or a taken one, Favorites included", function()
            local file = home_dir .. "/juliet.epub"
            local before = 0
            for _ in pairs(ReadCollection.coll) do before = before + 1 end
            assert.is_false(LibraryBookActions.newCollection(file, ""))
            assert.is_false(LibraryBookActions.newCollection(file, "   "))
            assert.is_false(LibraryBookActions.newCollection(file, "Favorites"))
            assert.is_false(LibraryBookActions.newCollection(file, ReadCollection.default_collection_name))
            local after = 0
            for _ in pairs(ReadCollection.coll) do after = after + 1 end
            assert.are.equal(before, after)
            -- Through the prompt: a taken name gets the stock message, and the prompt stays.
            local items = LibraryBookActions.items(fm, { file = file, title = "Romeo and Juliet" },
                { open = function() end, changed = function() error("nothing changed") end })
            local layer = layerOf(items, "Collections")
            local count = #layer
            layer[#layer].callback()
            local dialog = namePrompt()
            dialog:setInputText("Favorites")
            local shown = {}
            local show = UIManager.show
            UIManager.show = function(this, widget, ...)
                table.insert(shown, widget)
                return show(this, widget, ...)
            end
            press(dialog, "Create")
            UIManager.show = show
            assert.are.equal(1, #shown)
            assert.is_truthy(tostring(shown[1].text):find("Collection already exists: Favorites", 1, true))
            UIManager:close(shown[1])
            assert.are.equal(dialog, namePrompt()) -- the prompt stays, to correct the name
            -- Closing the prompt without creating changes nothing.
            press(dialog, "Cancel")
            fastforward_ui_events()
            assert.is_nil(namePrompt())
            assert.are.equal(count, #layer)
            after = 0
            for _ in pairs(ReadCollection.coll) do after = after + 1 end
            assert.are.equal(before, after)
        end)
    end)
end)
