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
end)
