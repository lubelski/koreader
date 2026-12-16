describe("Search, the page for the library's file search", function()
    local Blitbuffer, FileChooser, FileManager, FileSearcher, Geom, SearchPage, Trapper, UIManager, UnifiedInterface
    local lfs, px
    local spec_data = "spec/front/unit/data"
    local root, home_dir

    -- A made-up library: a book, a plain file and a folder whose names hold "pride".
    local function copy(from, to)
        local src = assert(io.open(from, "rb"))
        local dst = assert(io.open(to, "wb"))
        dst:write(src:read("*a"))
        src:close()
        dst:close()
    end
    local function makeLibrary()
        root = os.tmpname()
        os.remove(root)
        assert(lfs.mkdir(root))
        home_dir = root .. "/Books"
        for _, dir in ipairs({ "", "/Austen, Jane", "/Pride, various editions" }) do
            assert(lfs.mkdir(home_dir .. dir))
        end
        copy(spec_data .. "/juliet.epub", home_dir .. "/Austen, Jane/Pride and Prejudice.epub")
        copy(spec_data .. "/leaves.epub", home_dir .. "/Leaves of Grass.epub")
        local f = assert(io.open(home_dir .. "/pride-notes.xyz", "w"))
        f:write("notes")
        f:close()
        home_dir = require("ffi/util").realpath(home_dir)
    end
    local function removeTree(path)
        for name in lfs.dir(path) do
            if name ~= "." and name ~= ".." then
                local full = path .. "/" .. name
                if lfs.attributes(full, "mode") == "directory" then removeTree(full) else os.remove(full) end
            end
        end
        lfs.rmdir(path)
    end

    local runInSubprocess
    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        FileChooser = require("ui/widget/filechooser")
        FileManager = require("apps/filemanager/filemanager")
        FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
        Geom = require("ui/geometry")
        SearchPage = require("apps/filemanager/searchpage")
        Trapper = require("ui/trapper")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        lfs = require("libs/libkoreader-lfs")
        px = require("ui/designtokens").px
        makeLibrary()
        G_reader_settings:saveSetting("home_dir", home_dir)
        -- Stock's search runs its matching in a subprocess: here, in this one.
        runInSubprocess = Trapper.dismissableRunInSubprocess
        Trapper.dismissableRunInSubprocess = function(_, task) return true, task() end
    end)

    teardown(function()
        Trapper.dismissableRunInSubprocess = runInSubprocess
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        removeTree(root)
    end)

    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end

    local fm
    before_each(function()
        UnifiedInterface.setEnabled(true)
        FileChooser.show_unsupported = true
        FileSearcher.search_string, FileSearcher.search_results, FileSearcher.search_hash = nil, nil, nil
        SearchPage.kept = nil
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        fm = FileManager.instance
    end)

    after_each(function()
        SearchPage.fail_for_test = nil
        SearchPage.return_to = nil
        FileChooser.show_unsupported = false
        local page = fm.filesearcher.search_page
        if page and page.menu then page.menu:closeAll() end
        if page then page:close() end
        while topWidget() and topWidget() ~= fm do UIManager:close(topWidget()) end
        fm.libraryhome:close()
        fm:onClose()
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function page() return fm.filesearcher.search_page end
    local function centre(rect) return Geom:new{ x = rect.x + math.floor(rect.w / 2), y = rect.y + math.floor(rect.h / 2), w = 0, h = 0 } end
    local function openFromSpyglass()
        fm.libraryhome:show()
        fm.libraryhome:showSearch()
        return page()
    end
    local function typeWords(words)
        page().input:delAll()
        page().input:addChars(words)
    end
    local function search(words)
        if words then typeWords(words) end
        page():runSearch()
        fastforward_ui_events()
    end
    local function names()
        local out = {}
        for i, entry in ipairs(page().entries) do
            page():fill(entry)
            out[i] = entry.kind .. " " .. entry.name
        end
        table.sort(out)
        return out
    end
    local function entryNamed(name)
        for i, entry in ipairs(page().entries) do
            page():fill(entry)
            if entry.name == name then return i, entry end
        end
    end
    local function rowTexts(menu, layer)
        local texts = {}
        for i, item in ipairs(menu.layers[layer or 1].item_table) do texts[i] = item.text end
        return texts
    end
    local function contains(list, value)
        for _, v in ipairs(list) do if v == value then return true end end
        return false
    end
    local function itemNamed(menu, text)
        for _, item in ipairs(menu.layers[1].item_table) do
            if item.text == text then return item end
        end
    end

    it("opens from Home's spyglass and from the dots' Search, as a page titled Search", function()
        local p = openFromSpyglass()
        assert.is_not_nil(p)
        assert.is_true(UIManager:isWidgetShown(p.screen))
        assert.are.equal("Search", p.screen.title)
        assert.is_true(p.screen.back_home)
        p:close()
        require("ui/widget/bardotsmenu").search(fm)
        assert.is_true(page():isShown())
    end)

    it("is what stock's callers get: the menu's file search and last results", function()
        fm.filesearcher:onShowFileSearch()
        assert.is_true(page():isShown())
        page():close()
        fm.filesearcher:onShowSearchResults()
        assert.is_true(page():isShown())
    end)

    it("opens with the field, the cursor, the keyboard up, and the last words", function()
        local p = openFromSpyglass()
        assert.is_true(p.input:isKeyboardVisible())
        assert.are.equal("", p.input:getText())
        assert.is_false(p:hasWords())
        typeWords("pride")
        assert.is_true(p:hasWords())
        assert.are.equal(#"pride" + 1, p.input.charpos)
        search()
        p:close()
        local again = openFromSpyglass()
        assert.are.equal("pride", again.input:getText())
        assert.are.equal(#"pride" + 1, again.input.charpos)
        assert.is_true(again.input:isKeyboardVisible())
        -- The clear mark empties the field.
        again:tap(centre(again.clear_rect))
        assert.are.equal("", again.input:getText())
    end)

    local function openOptions(p)
        p.screen:onTap(nil, { pos = centre(p.screen:barControlCell()) })
    end

    it("has the options' control on the bar from the start, and its menu leaves the keyboard up", function()
        local p = openFromSpyglass()
        assert.is_nil(p.entries)
        local cell = p.screen:barControlCell()
        assert.are.equal(px(44), cell.w)
        assert.are.equal(px(40), cell.h)
        -- Just left of the dots, at the pitch Home's bar keeps; the field runs the margins' width.
        assert.are.equal(p.screen.dots_cell.x - px(47), cell.x)
        assert.are.equal(px(516) - px(20), p.field_rect.w)
        openOptions(p)
        assert.is_true(p.screen.bar_control_open)
        assert.is_not_nil(p.menu)
        assert.is_true(p.options_open)
        assert.is_true(p.input:isKeyboardVisible())
        local texts = rowTexts(p.menu)
        assert.are.same({ "Titles and authors", "Inside the books", "Match case", "Patterns", "Subfolders too" }, texts)
        p.menu:closeAll()
        assert.is_false(p.options_open)
        assert.is_false(p.screen.bar_control_open)
    end)

    it("takes the taps the keyboard leaves, as stock's box does", function()
        local p = openFromSpyglass()
        assert.is_true(p.screen.is_always_active)
        assert.is_true(p.input:isKeyboardVisible())
        UIManager:sendEvent(require("ui/event"):new("Gesture", { ges = "tap", pos = centre(p.screen:barControlCell()),
            time = require("ui/time").now() }))
        assert.is_not_nil(p.menu)
        assert.is_true(p.menu.is_always_active)
        p.menu:closeAll()
    end)

    it("dims the dots' Search on its own page", function()
        local p = openFromSpyglass()
        p.screen:openDotsMenu()
        local head = p.screen.dots_menu.layers[1].head
        assert.are.equal("search", head[2].id)
        assert.is_false(head[2].enabled)
        p.screen.dots_menu:closeAll()
    end)

    it("sets what stock's check boxes set, and searches with them at Return", function()
        local p = openFromSpyglass()
        openOptions(p)
        for _, text in ipairs({ "Titles and authors", "Inside the books", "Match case", "Patterns", "Subfolders too" }) do
            itemNamed(p.menu, text).callback()
        end
        p.menu:closeAll()
        typeWords("Pride")
        p:applyOptions()
        local s = fm.filesearcher
        assert.is_false(s.include_metadata)
        assert.is_true(s.include_content)
        assert.is_true(s.case_sensitive)
        assert.is_true(s.use_patterns)
        assert.is_false(s.include_subfolders)
        assert.are.equal(home_dir, FileSearcher.search_path)
        -- Kept for the next search.
        assert.is_true(SearchPage.options().case)
        SearchPage.kept = nil
        local doSearch = s.doSearch
        local ran
        s.doSearch = function(this) ran = { this.case_sensitive, FileSearcher.search_string } end
        search("Pride")
        s.doSearch = doSearch
        assert.are.same({ false, "Pride" }, ran)
        assert.is_false(p.input:isKeyboardVisible())
    end)

    it("shows the count and a row 64 units tall for a book, a file and a folder", function()
        local p = openFromSpyglass()
        search("pride")
        assert.are.same({ "book Pride and Prejudice.epub", "file pride-notes.xyz", "folder Pride, various editions/" }, names())
        assert.are.equal("3 results", SearchPage.countText(#p.entries))
        assert.are.equal("1 result", SearchPage.countText(1))
        assert.are.equal("0 results", SearchPage.countText(0))
        assert.are.equal(px(64), p.list.row_h)
        local _, folder = entryNamed("Pride, various editions/")
        assert.are.equal("Folder · 0 items", folder.detail)
        local _, file = entryNamed("pride-notes.xyz")
        assert.is_truthy(file.detail:match("^xyz · "))
        -- Painted with its box and its two lines, without failing.
        local bb = Blitbuffer.new(fm.dimen.w, fm.dimen.h)
        p.screen:paintTo(bb, 0, 0)
        bb:free()
    end)

    it("says a book's author and its progress, or its status word", function()
        local p = openFromSpyglass()
        local LibraryBooks = require("apps/filemanager/librarybooks")
        local describe_book = LibraryBooks.describe
        local entry = { kind = "book", path = home_dir .. "/Austen, Jane/Pride and Prejudice.epub", item = { text = "x" } }
        LibraryBooks.describe = function(file)
            return { file = file, title = "Pride and Prejudice", authors = "Jane Austen", status = "reading", percent = 0.29 }
        end
        p:fill(entry)
        local on_hold = { kind = "book", path = entry.path, item = { text = "x" } }
        LibraryBooks.describe = function(file)
            return { file = file, title = "Pride and Prejudice", authors = "Jane Austen", status = "abandoned" }
        end
        p:fill(on_hold)
        LibraryBooks.describe = describe_book
        assert.are.equal("Pride and Prejudice", entry.name)
        assert.are.equal("Jane Austen · 29%", entry.detail)
        assert.are.equal("Jane Austen · On hold", on_hold.detail)
    end)

    it("opens a book at a tap, and comes back to Search with its results", function()
        local p = openFromSpyglass()
        search("pride")
        local i = entryNamed("Pride and Prejudice.epub") or entryNamed("Pride and Prejudice")
        local home = fm.libraryhome
        local startOpening = home.startOpening
        local opened
        home.startOpening = function(_, book) opened = book.file end
        p:tapRow(i, centre(p.list:rowRect(i)))
        home.startOpening = startOpening
        assert.are.equal(home_dir .. "/Austen, Jane/Pride and Prejudice.epub", opened)
        assert.are.same({ first = 1 }, SearchPage.return_to)
        p:close()
        fm.filesearcher:onShow()
        fastforward_ui_events()
        fastforward_ui_events()
        assert.is_true(page():isShown())
        assert.are.equal(3, #page().entries)
        assert.is_nil(SearchPage.return_to)
    end)

    it("opens another file as stock does, and goes to Files at a folder", function()
        local p = openFromSpyglass()
        search("pride")
        local filemanagerutil = require("apps/filemanager/filemanagerutil")
        local openFile = filemanagerutil.openFile
        local opened
        filemanagerutil.openFile = function(_, file) opened = file end
        local i = entryNamed("pride-notes.xyz")
        p:tapRow(i, centre(p.list:rowRect(i)))
        filemanagerutil.openFile = openFile
        assert.are.equal(home_dir .. "/pride-notes.xyz", opened)
        i = entryNamed("Pride, various editions/")
        p:tapRow(i, centre(p.list:rowRect(i)))
        assert.is_false(p:isShown())
        assert.is_true(fm.libraryhome.files:isShown())
        assert.are.equal(home_dir .. "/Pride, various editions", fm.file_chooser.path)
    end)

    it("opens a row's dots as Files does, for each kind", function()
        local p = openFromSpyglass()
        search("pride")
        local function dots(name)
            local i = entryNamed(name)
            p:tapRow(i, centre(SearchPage.dotsRect(p.list:rowRect(i))))
            local texts = rowTexts(p.menu)
            assert.are.equal(i, p.dots_open)
            p.menu:closeAll()
            assert.is_nil(p.dots_open)
            return texts
        end
        local book_name = select(2, entryNamed("Pride and Prejudice.epub")) and "Pride and Prejudice.epub" or "Pride and Prejudice"
        local book = dots(book_name)
        for _, text in ipairs({ "Open", "Status", "Collections", "Information", "Remove from device", "More" }) do
            assert.is_true(contains(book, text), text)
        end
        local file = dots("pride-notes.xyz")
        assert.is_true(contains(file, "Rename"))
        assert.is_false(contains(file, "Select"))
        local folder = dots("Pride, various editions/")
        assert.is_true(contains(folder, "Set as HOME folder"))
    end)

    it("says when nothing is found, and when a pattern is incorrect", function()
        local p = openFromSpyglass()
        search("zzqx")
        assert.are.equal(0, #p.entries)
        local bb = Blitbuffer.new(fm.dimen.w, fm.dimen.h)
        p.screen:paintTo(bb, 0, 0)
        bb:free()
        SearchPage.options().patterns = true
        search("pride[")
        assert.is_true(p:isShown())
        assert.are.equal("pride[", p.input:getText())
        local found
        for i = #UIManager._window_stack, 1, -1 do
            local w = UIManager._window_stack[i].widget
            local text = w.text or (w.message and w.message.text) or ""
            if type(text) == "string" and text:find("Incorrect pattern", 1, true) then found = true end
        end
        assert.is_true(found)
    end)

    it("searches again when an option changes with results showing", function()
        local p = openFromSpyglass()
        search("pride")
        assert.are.equal(3, #p.entries)
        openOptions(p)
        itemNamed(p.menu, "Subfolders too").callback()
        p.menu:closeAll()
        fastforward_ui_events()
        assert.are.equal(2, #p.entries) -- the book in Austen, Jane/ is out of reach
    end)

    it("falls back to stock's box when the page throws, and with the new interface off", function()
        SearchPage.fail_for_test = true
        fm.filesearcher:onShowFileSearch()
        assert.is_nil(page())
        assert.are.equal(require("ui/widget/inputdialog"), getmetatable(topWidget()))
        UIManager:close(topWidget())
        SearchPage.fail_for_test = nil
        UnifiedInterface.setEnabled(false)
        fm.filesearcher:onShowFileSearch()
        assert.is_nil(page())
        assert.are.equal(require("ui/widget/inputdialog"), getmetatable(topWidget()))
    end)
end)
