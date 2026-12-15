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

    describe("scrolling and the open dots", function()
        local Blitbuffer, DesignTokens, Geom, ffi
        setup(function()
            Blitbuffer = require("ffi/blitbuffer")
            DesignTokens = require("ui/designtokens")
            Geom = require("ui/geometry")
            ffi = require("ffi")
        end)

        local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
        local function books(n)
            local t = {}
            for i = 1, n do t[i] = { file = "book" .. i, title = "Book " .. i, authors = "An Author", status = "reading", percent = 0.5 } end
            return t
        end
        local screen
        local function show(n)
            screen = LibraryBookListScreen:new{ books = books(n), filter = "all",
                actions = { actions = function() end, open = function() end } }
            UIManager:show(screen)
            return screen
        end
        after_each(function()
            if screen then UIManager:close(screen) end
            screen = nil
        end)
        local function swipe(direction)
            local mid = screen:rowRect(4)
            local from, to = at(300, mid.y), at(300, mid.y)
            if direction == "north" then from.y = mid.y + 100 elseif direction == "south" then to.y = mid.y + 100
            elseif direction == "west" then from.x, to.x = 400, 100 else from.x, to.x = 100, 400 end
            screen:onSwipe(nil, { ges = "swipe", direction = direction, pos = from, end_pos = to })
        end
        local function paint()
            local bb = Blitbuffer.new(screen.dimen.w, screen.dimen.h, Blitbuffer.TYPE_BB8)
            screen:paintTo(bb, 0, 0)
            return bb
        end
        -- The bounding box of the pixels that differ between two paints, or nil.
        local function changed(a, b)
            local x0, y0, x1, y1
            local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
            for y = 0, a:getHeight() - 1 do
                local ra, rb = da + y * a.stride, db + y * b.stride
                for x = 0, a:getWidth() - 1 do
                    if ra[x] ~= rb[x] then
                        x0, y0 = math.min(x0 or x, x), math.min(y0 or y, y)
                        x1, y1 = math.max(x1 or x, x), math.max(y1 or y, y)
                    end
                end
            end
            return x0 and Geom:new{ x = x0, y = y0, w = x1 - x0 + 1, h = y1 - y0 + 1 }
        end

        it("turns the page with a swipe up or down, keeping seven rows to a page", function()
            show(20)
            assert.are.equal(7, screen.list.per_page)
            assert.are.equal(1, screen.list.first)
            swipe("north")
            assert.are.equal(8, screen.list.first)
            assert.are.equal("Book 8", screen:pageBooks()[1].title)
            swipe("north")
            assert.are.equal(15, screen.list.first)
            assert.are.equal(6, #screen:pageBooks()) -- the last page is part empty
            swipe("south")
            assert.are.equal(8, screen.list.first)
        end)

        it("does not wrap round at either end", function()
            show(20)
            swipe("south")
            assert.are.equal(1, screen.list.first)
            swipe("north")
            swipe("north")
            swipe("north")
            assert.are.equal(15, screen.list.first)
        end)

        it("does nothing on a swipe left or right", function()
            show(20)
            swipe("west")
            assert.are.equal(1, screen.list.first)
            swipe("north")
            swipe("east")
            assert.are.equal(8, screen.list.first)
            swipe("west")
            assert.are.equal(8, screen.list.first)
        end)

        it("has the rows at the same places on every page", function()
            show(20)
            local first = screen:rowRect(1)
            swipe("north")
            assert.are.same(first, screen:rowRect(1))
        end)

        it("goes to the first page on a change of filter, and keeps the page on a change to a book", function()
            show(20)
            swipe("north")
            screen:setBooks(books(20))
            assert.are.equal(8, screen.list.first)
            screen:setFilter("reading")
            assert.are.equal(1, screen.list.first)
        end)

        it("has the scroll bar only when the list is longer than a page", function()
            local function inkOnTheRail()
                local rail = screen.list:restRail()
                local bb = paint()
                local ink = false
                for y = rail.y, rail.y + rail.h - 1 do
                    for x = rail.x - 2, rail.x + rail.w + 1 do
                        if bb:getPixel(x, y):getColor8().a < 0x80 then ink = true end
                    end
                end
                bb:free()
                return ink
            end
            show(7)
            assert.is_false(screen.list:scrolls())
            assert.is_false(inkOnTheRail())
            screen:onTap(nil, { pos = at(screen.dimen.w - 3, screen:rowRect(3).y) }) -- the edge: no control
            assert.is_false(screen.list.control_shown)
            UIManager:close(screen)
            show(8)
            assert.is_true(screen.list:scrolls())
            assert.is_true(inkOnTheRail())
        end)

        it("shows the wider control from the edge, and a tap on the list hides it", function()
            show(20)
            screen:onTap(nil, { pos = at(screen.dimen.w - 3, screen:rowRect(3).y) })
            assert.is_true(screen.list.control_shown)
            local box = screen.list:controlBox()
            assert.are.equal(screen.list.rect.y, box.y) -- abuts the filters' rule
            screen:onTap(nil, { pos = at(box.x + 20, box.y + box.h - 10) }) -- the down arrow
            assert.are.equal(8, screen.list.first)
            local opened
            screen.actions.open = function(book) opened = book end
            screen:onTap(nil, { pos = at(100, screen:rowRect(1).y + 20) })
            assert.is_false(screen.list.control_shown)
            assert.are.equal("Book 8", opened and opened.title)
        end)

        it("marks only the dots while a book's actions are open, and repaints only them", function()
            show(20)
            local before = paint()
            local dirty
            local setDirty = UIManager.setDirty
            UIManager.setDirty = function(this, widget, mode, region)
                if widget == screen then dirty = region end
                return setDirty(this, widget, mode, region)
            end
            screen:setActive("book2", 2)
            UIManager.setDirty = setDirty
            local open = paint()
            local cell = screen:openDotsRect(2)
            local box = changed(before, open)
            assert.is_not_nil(box)
            -- Nothing outside the open control, which is 46 by 40, centred on the dots.
            assert.is_true(box.x >= cell.x and box.y >= cell.y)
            assert.is_true(box.x + box.w <= cell.x + cell.w and box.y + box.h <= cell.y + cell.h)
            assert.are.equal(DesignTokens.px(46), cell.w)
            assert.are.equal(DesignTokens.px(40), cell.h)
            local dots = screen:dotsRect(2)
            assert.is_true(math.abs((cell.x + cell.w / 2) - (dots.x + dots.w / 2)) <= 1)
            assert.are.same(cell, dirty)
            -- Square, with a 1 px ink border: its corners are ink.
            assert.is_true(open:getPixel(cell.x, cell.y):getColor8().a < 0x40)
            assert.is_true(open:getPixel(cell.x + cell.w - 1, cell.y + cell.h - 1):getColor8().a < 0x40)
            screen:setActive(nil, 2)
            local closed = paint()
            assert.is_nil(changed(before, closed))
            before:free()
            open:free()
            closed:free()
        end)
    end)
end)
