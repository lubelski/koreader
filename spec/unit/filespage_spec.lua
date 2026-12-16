describe("Files, the house page for folders and files", function()
    local Blitbuffer, FilesListing, FilesPage, FileManager, FolderChooserPage, Geom, UIManager, UnifiedInterface
    local lfs, px
    local spec_data = "spec/front/unit/data"
    local root, home_dir

    -- A made-up library: folders with public-domain books, a plain file, a hidden folder.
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
        for _, dir in ipairs({ "", "/Austen, Jane", "/Dickens, Charles", "/To read", "/.hidden folder" }) do
            assert(lfs.mkdir(home_dir .. dir))
        end
        copy(spec_data .. "/juliet.epub", home_dir .. "/Romeo and Juliet.epub")
        copy(spec_data .. "/leaves.epub", home_dir .. "/Leaves of Grass.epub")
        copy(spec_data .. "/juliet.epub", home_dir .. "/Dickens, Charles/A Christmas Carol.epub")
        copy(spec_data .. "/sample.txt", home_dir .. "/Austen, Jane/Notes.txt")
        local f = assert(io.open(home_dir .. "/catalogue.xyz", "w"))
        f:write("not a book")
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

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        FilesListing = require("ui/widget/fileslisting")
        FilesPage = require("apps/filemanager/filespage")
        FileManager = require("apps/filemanager/filemanager")
        FolderChooserPage = require("ui/widget/folderchooserpage")
        Geom = require("ui/geometry")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        lfs = require("libs/libkoreader-lfs")
        px = require("ui/designtokens").px
        makeLibrary()
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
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
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        fm = FileManager.instance
    end)

    after_each(function()
        FilesPage.fail_for_test = nil
        FolderChooserPage.fail_for_test = nil
        FilesPage.return_to = nil
        for _, key in ipairs({ "reverse_collate", "collate_mixed", "lock_home_folder", "show_hidden" }) do
            G_reader_settings:delSetting(key)
        end
        require("ui/widget/filechooser").show_hidden = false
        local files = fm.libraryhome.files
        if files and files.menu then files.menu:closeAll() end
        while topWidget() and topWidget() ~= fm do UIManager:close(topWidget()) end
        if fm.selected_files then fm:onToggleSelectMode() end
        fm.libraryhome:close()
        fm:onClose()
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function files() return fm.libraryhome.files end
    local function listing() return files().listing end
    local function openFiles()
        fm.libraryhome:openRow("folders")
        return files()
    end
    local function kinds()
        local out = {}
        for i, entry in ipairs(listing().entries) do out[i] = entry.kind .. " " .. entry.name end
        return out
    end
    local function indexNamed(name)
        for i, entry in ipairs(listing().entries) do
            if entry.name == name then return i end
        end
    end
    local function centre(rect) return Geom:new{ x = rect.x + math.floor(rect.w / 2), y = rect.y + math.floor(rect.h / 2), w = 0, h = 0 } end
    local function tapEntry(name)
        local i = indexNamed(name)
        local rect = listing():entryRect(i)
        listing():onTap(Geom:new{ x = rect.x + px(40), y = rect.y + math.floor(rect.h / 2), w = 0, h = 0 })
    end
    local function tapDots(name)
        local i = indexNamed(name)
        listing():onTap(centre(FilesListing.dotsRect(listing():entryRect(i))))
        return files().menu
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
    local function itemNamed(menu, text, layer)
        for _, item in ipairs(menu.layers[layer or 1].item_table) do
            if item.text == text then return item end
        end
    end

    it("opens from Home's Files row as the house page, titled Files, at the Home folder", function()
        local p = openFiles()
        assert.is_true(p:isShown())
        assert.are.equal(p.screen, topWidget())
        assert.are.equal("Files", p.screen.title)
        assert.are.equal("Home", p.screen.back_text)
        assert.is_true(p.screen.back_home) -- a bare chevron: back goes to Home
        assert.is_nil(fm.libraryhome.screen)
        assert.are.equal(home_dir, fm.file_chooser.path)
    end)

    it("says the folder's path, with a slash at its end, and how many things it holds", function()
        openFiles()
        assert.are.equal(home_dir .. "/", listing().path_text)
        -- Three folders, two books and a plain file shown? The plain file only with
        -- unsupported files shown: two books and three folders, the hidden one left out.
        assert.are.equal("5 items", listing().count_text)
        assert.are.equal("1 item", FilesListing.countText(1))
        assert.are.equal("0 items", FilesListing.countText(0))
        assert.are.equal("/", FilesListing.pathText("/"))
        assert.are.equal("/mnt/onboard/", FilesListing.pathText("/mnt/onboard"))
    end)

    it("starts with ../ where stock lets the reader go up, and not where it does not", function()
        openFiles()
        assert.are.equal("up ../", kinds()[1])
        files():close()
        G_reader_settings:makeTrue("lock_home_folder")
        openFiles()
        assert.are_not.equal("up ../", kinds()[1])
    end)

    it("lists folders, then books, each as its kind of row, at its height", function()
        openFiles()
        assert.are.same({ "up ../", "folder Austen, Jane/", "folder Dickens, Charles/", "folder To read/",
            "book Leaves of Grass.epub", "book Romeo and Juliet.epub" }, kinds())
        for _, entry in ipairs(listing().entries) do
            assert.are.equal(entry.kind == "book" and px(82) or px(40), FilesListing.heightOf(entry))
        end
        -- A plain file, with unsupported files shown, is a plain row 40 tall.
        local entries = FilesListing.entriesFrom({ { text = "catalogue.xyz", path = home_dir .. "/catalogue.xyz",
            is_file = true, attr = { mode = "file", size = 10 } } })
        assert.are.equal("file", entries[1].kind)
        assert.are.equal(px(40), FilesListing.heightOf(entries[1]))
    end)

    it("fills each row as it is drawn: a folder's count, a book's title, type and size", function()
        openFiles()
        local bb = Blitbuffer.new(fm.dimen.w, fm.dimen.h)
        files().screen:paintTo(bb, 0, 0)
        bb:free()
        local dickens = listing().entries[indexNamed("Dickens, Charles/")]
        assert.are.equal("1", dickens.value)
        local to_read = listing().entries[indexNamed("To read/")]
        assert.are.equal("0", to_read.value)
        local romeo = listing().entries[indexNamed("Romeo and Juliet.epub")]
        assert.is_truthy(romeo.detail:match("^epub  %d"))
        -- Nothing known of it here (no cover cache in a spec): no title line.
        assert.is_nil(romeo.title_line)
        local LibraryBooks = require("apps/filemanager/librarybooks")
        local describeBook = LibraryBooks.describe
        LibraryBooks.describe = function(file)
            return { file = file, title = "Romeo and Juliet", authors = "William Shakespeare" }
        end
        local entry = { kind = "book", path = romeo.path, item = romeo.item }
        files():fill(entry)
        LibraryBooks.describe = function(file) return { file = file, title = "The Tragedy of Romeo and Juliet" } end
        local untitled = { kind = "book", path = romeo.path, item = romeo.item }
        files():fill(untitled)
        LibraryBooks.describe = describeBook
        assert.are.equal("Romeo and Juliet · William Shakespeare", entry.title_line)
        assert.are.equal("The Tragedy of Romeo and Juliet", untitled.title_line)
    end)

    it("pages by whole rows only, so pages hold different numbers of rows", function()
        local entries = {}
        for i = 1, 30 do entries[i] = { kind = i % 3 == 0 and "book" or "folder", name = "x" } end
        local room = px(620)
        local pages = FilesListing.paginate(entries, room)
        assert.is_true(#pages > 1)
        local counts = {}
        for k, page in ipairs(pages) do
            local used = 0
            for i = page.first, page.last do used = used + FilesListing.heightOf(entries[i]) end
            assert.is_true(used <= room)
            local nxt = entries[page.last + 1]
            if nxt then assert.is_true(used + FilesListing.heightOf(nxt) > room) end
            if k > 1 then assert.are.equal(pages[k - 1].last + 1, page.first) end
            counts[page.last - page.first + 1] = true
        end
        assert.are.equal(30, pages[#pages].last)
        local n = 0
        for _ in pairs(counts) do n = n + 1 end
        assert.is_true(n > 1)
        assert.are.same({ { first = 1, last = 0 } }, FilesListing.paginate({}, room))
    end)

    it("follows the stock browser's sort and hidden files settings", function()
        G_reader_settings:makeTrue("reverse_collate")
        openFiles()
        -- Reversed: the books in reverse, folders still by name (stock keeps them so).
        assert.are.equal("book Romeo and Juliet.epub", kinds()[5])
        files():close()
        G_reader_settings:delSetting("reverse_collate")
        require("ui/widget/filechooser").show_hidden = true
        openFiles()
        assert.is_truthy(indexNamed(".hidden folder/"))
    end)

    it("goes into a folder at a tap, up at ../, and shows the folder it came out of", function()
        openFiles()
        tapEntry("Dickens, Charles/")
        assert.are.equal(home_dir .. "/Dickens, Charles", fm.file_chooser.path)
        assert.are.equal(home_dir .. "/Dickens, Charles/", listing().path_text)
        assert.are.equal("1 item", listing().count_text)
        tapEntry("../")
        assert.are.equal(home_dir, fm.file_chooser.path)
        local i = indexNamed("Dickens, Charles/")
        assert.are.equal(listing():pageOf(i), listing():pageIndex())
    end)

    it("opens a book at a tap, and comes back to Files at that folder and page", function()
        openFiles()
        local home = fm.libraryhome
        local opened
        local startOpening = home.startOpening
        home.startOpening = function(this, book)
            FilesPage.return_to = nil
            opened = book.file
        end
        tapEntry("Romeo and Juliet.epub")
        home.startOpening = startOpening
        assert.are.equal(home_dir .. "/Romeo and Juliet.epub", opened)
        assert.are.same({ path = home_dir, first = 1 }, FilesPage.return_to)
        -- The file browser starts again after the book: Files, not Home.
        files():close()
        home:onShow()
        fastforward_ui_events()
        assert.is_true(files():isShown())
        assert.is_nil(home.screen)
        assert.are.equal(home_dir, fm.file_chooser.path)
        assert.is_nil(FilesPage.return_to)
        -- And with no book from Files, Home.
        files():close()
        home:onShow()
        fastforward_ui_events()
        assert.is_not_nil(home.screen)
    end)

    it("opens another file as the stock browser opens it", function()
        openFiles()
        local entries = FilesListing.entriesFrom({ { text = "catalogue.xyz", path = home_dir .. "/catalogue.xyz",
            is_file = true, attr = { mode = "file", size = 10 } } })
        listing():setEntries(entries, home_dir .. "/", "1 item", 1)
        local filemanagerutil = require("apps/filemanager/filemanagerutil")
        local openFile = filemanagerutil.openFile
        local opened
        filemanagerutil.openFile = function(_, file) opened = file end
        tapEntry("catalogue.xyz")
        filemanagerutil.openFile = openFile
        assert.are.equal(home_dir .. "/catalogue.xyz", opened)
    end)

    it("goes back to Home from any folder", function()
        openFiles()
        tapEntry("Dickens, Charles/")
        files().screen:goBack()
        fastforward_ui_events()
        assert.is_false(files():isShown())
        assert.is_not_nil(fm.libraryhome.screen)
    end)

    describe("a row's dots", function()
        it("open a folder's stock actions as rows", function()
            openFiles()
            local menu = tapDots("To read/")
            assert.is_not_nil(menu)
            assert.are.equal(indexNamed("To read/"), listing().dots_open)
            local texts = rowTexts(menu)
            for _, text in ipairs({ "Paste", "Select", "Rename", "Delete", "Cut", "Copy", "Set as HOME folder" }) do
                assert.is_true(contains(texts, text), text)
            end
            assert.is_false(itemNamed(menu, "Paste").enabled)
            menu:closeAll()
            assert.is_nil(listing().dots_open)
        end)

        it("open a book's actions as the book list's, with the rest of the stock sheet under More", function()
            openFiles()
            local menu = tapDots("Romeo and Juliet.epub")
            local texts = rowTexts(menu)
            for _, text in ipairs({ "Open", "Status", "Collections", "Information", "Remove from device", "More" }) do
                assert.is_true(contains(texts, text), text)
            end
            local more = itemNamed(menu, "More").sub_item_table
            local more_texts = {}
            for i, item in ipairs(more) do more_texts[i] = item.text end
            for _, text in ipairs({ "Rename", "Cut", "Copy", "Open with…" }) do
                assert.is_true(contains(more_texts, text), text)
            end
            -- What the book's own rows already hold is not there twice.
            for _, text in ipairs({ "Delete", "Reading", "Finished", "Book information" }) do
                assert.is_false(contains(more_texts, text), text)
            end
            menu:closeAll()
        end)

        it("run the stock action: Cut puts the folder on the clipboard", function()
            openFiles()
            local menu = tapDots("To read/")
            itemNamed(menu, "Cut").callback()
            assert.are.equal(home_dir .. "/To read", fm.clipboard)
            fm.clipboard = nil
            menu:closeAll()
        end)

        it("Select leaves Files for the stock browser in its select mode", function()
            openFiles()
            local menu = tapDots("Romeo and Juliet.epub")
            local more = itemNamed(menu, "More").sub_item_table
            for _, item in ipairs(more) do
                if item.text == "Select" then item.callback() end
            end
            assert.is_false(files():isShown())
            assert.is_not_nil(fm.selected_files)
            assert.is_true(fm.selected_files[home_dir .. "/Romeo and Juliet.epub"])
        end)
    end)

    describe("the page's dots", function()
        it("hold Light and Search, then the stock plus button's actions", function()
            local p = openFiles()
            p.screen:onTap(nil, { pos = centre(p.screen.dots_cell) })
            local menu = p.screen.dots_menu
            assert.are.equal("light", menu.layers[1].head[1].id)
            assert.are.equal("search", menu.layers[1].head[2].id)
            assert.is_true(p.screen.dots_open)
            local texts = rowTexts(menu)
            for _, text in ipairs({ "Select files", "New folder", "Paste", "Set as HOME folder", "Go to HOME folder",
                                    "Open random document", "Folder shortcuts" }) do
                assert.is_true(contains(texts, text), text)
            end
            assert.is_false(itemNamed(menu, "Paste").enabled)
            menu:closeAll()
            assert.is_false(p.screen.dots_open)
        end)

        it("go to the Home folder in Files", function()
            local p = openFiles()
            tapEntry("Dickens, Charles/")
            p.screen:onTap(nil, { pos = centre(p.screen.dots_cell) })
            itemNamed(p.screen.dots_menu, "Go to HOME folder").callback()
            assert.are.equal(home_dir, fm.file_chooser.path)
            assert.is_true(p:isShown())
            p.screen.dots_menu:closeAll()
        end)

        it("show what a stock action changed: a new folder", function()
            openFiles()
            assert(lfs.mkdir(home_dir .. "/Poetry"))
            fm.file_chooser:refreshPath()
            assert.is_truthy(indexNamed("Poetry/"))
            assert.are.equal("6 items", listing().count_text)
            lfs.rmdir(home_dir .. "/Poetry")
        end)
    end)

    describe("choosing a folder", function()
        local PathChooser
        setup(function() PathChooser = require("ui/widget/pathchooser") end)

        it("is the same listing, folders only, no dots, with Choose at the foot", function()
            local chosen
            local chooser = PathChooser:new{ select_file = false, path = home_dir,
                onConfirm = function(path) chosen = path end }
            UIManager:show(chooser)
            local page = chooser._folder_page
            assert.is_not_nil(page)
            local l = page.listing
            assert.is_false(l.options.dots)
            assert.are.equal("Choose a folder", page.page.title)
            for _, entry in ipairs(l.entries) do assert.is_true(entry.kind == "up" or entry.kind == "folder") end
            assert.is_nil(l:dotsAt(centre(FilesListing.dotsRect(l:entryRect(2)))))
            -- Into a folder, then Choose.
            local i
            for k, entry in ipairs(l.entries) do if entry.name == "Austen, Jane/" then i = k end end
            l:onTap(centre(l:entryRect(i)))
            assert.are.equal(home_dir .. "/Austen, Jane", chooser.path)
            l:onTap(centre(l.foot_rect))
            assert.are.equal(home_dir .. "/Austen, Jane", chosen)
            assert.is_false(UIManager:isWidgetShown(chooser))
        end)

        it("cancels from its way back, and keeps the caller's title", function()
            local chosen
            local chooser = PathChooser:new{ select_file = false, path = home_dir, title = "Screenshot folder",
                onConfirm = function(path) chosen = path end }
            UIManager:show(chooser)
            assert.are.equal("Screenshot folder", chooser._folder_page.page.title)
            chooser._folder_page.page:goBack()
            assert.is_nil(chosen)
            assert.is_false(UIManager:isWidgetShown(chooser))
        end)

        it("leaves a chooser that can choose a file stock, and the stock one when the page throws", function()
            local chooser = PathChooser:new{ select_directory = false, path = home_dir }
            assert.is_nil(chooser._folder_page)
            FolderChooserPage.fail_for_test = true
            local failed = PathChooser:new{ select_file = false, path = home_dir }
            assert.is_nil(failed._folder_page)
            assert.is_not_nil(failed.item_table[1])
        end)
    end)

    describe("with the new interface off, or when the page throws", function()
        it("opens the stock browser from Home's Files row when the page throws", function()
            FilesPage.fail_for_test = true
            openFiles()
            assert.is_false(files() ~= nil and files():isShown())
            assert.are.equal(fm, topWidget())
            assert.are.equal(home_dir, fm.file_chooser.path)
        end)

        it("leaves the stock browser and the stock chooser alone", function()
            UnifiedInterface.setEnabled(false)
            fm.file_chooser:changeToPath(home_dir .. "/Dickens, Charles")
            assert.is_nil(files())
            local chooser = require("ui/widget/pathchooser"):new{ select_file = false, path = home_dir }
            assert.is_nil(chooser._folder_page)
        end)
    end)
end)
