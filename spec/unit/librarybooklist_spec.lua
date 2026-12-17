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
        G_reader_settings:delSetting("library_book_list_layout")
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

    it("has five filters, On hold among them, named as the library names the statuses", function()
        local ids, texts = {}, {}
        for i, filter in ipairs(LibraryBookListScreen.FILTERS) do ids[i], texts[i] = filter.id, filter.text end
        assert.are.same({ "all", "reading", "new", "abandoned", "complete" }, ids)
        assert.are.same({ "All", "Reading", "New", "On hold", "Finished" }, texts)
        -- On hold shows the books whose status is abandoned, and only those.
        local books = {
            { file = "a", status = "reading" }, { file = "b", status = "abandoned" },
            { file = "c", status = "complete" }, { file = "d", status = "abandoned" },
        }
        local held = LibraryBookListScreen.matching(books, "abandoned")
        assert.are.equal(2, #held)
        assert.are.equal("b", held[1].file)
        assert.are.equal("d", held[2].file)
    end)

    it("restores a saved filter of any of the five, and falls back to Reading on any other", function()
        local books = {
            { file = "a", status = "reading" }, { file = "b", status = "new" }, { file = "c", status = "abandoned" },
            { file = "d", status = "complete" },
        }
        for _, filter in ipairs(LibraryBookListScreen.FILTERS) do
            assert.are.equal(filter.id, FileManagerLibraryHome.listFilter(filter.id, books))
        end
        assert.are.equal("reading", FileManagerLibraryHome.listFilter(nil, books))
        assert.are.equal("reading", FileManagerLibraryHome.listFilter("unknown", books))
        assert.are.equal("reading", FileManagerLibraryHome.listFilter("deleted", books)) -- a status, not a filter
        -- A filter that would show nothing opens on All, as before.
        assert.are.equal("all", FileManagerLibraryHome.listFilter("abandoned", { { file = "a", status = "new" } }))
        assert.are.equal("all", FileManagerLibraryHome.listFilter("unknown", { { file = "a", status = "new" } }))
    end)

    it("filters by a collection, from the books' own collections", function()
        local books = {
            { file = "a", status = "reading", collections = { Plays = true } },
            { file = "b", status = "new", collections = {} },
            { file = "c", status = "complete", collections = { Plays = true, Poetry = true } },
            { file = "d", status = "abandoned" },
        }
        local plays = LibraryBookListScreen.matching(books, LibraryBookListScreen.collectionFilter("Plays"))
        assert.are.same({ "a", "c" }, { plays[1].file, plays[2].file })
        assert.are.equal(1, #LibraryBookListScreen.matching(books, LibraryBookListScreen.collectionFilter("Poetry")))
        assert.are.equal(0, #LibraryBookListScreen.matching(books, LibraryBookListScreen.collectionFilter("Empty")))
        assert.are.equal("Plays", LibraryBookListScreen.collectionOf(LibraryBookListScreen.collectionFilter("Plays")))
        assert.is_nil(LibraryBookListScreen.collectionOf("reading"))
    end)

    it("restores a saved collection, and falls back to Reading when it is gone", function()
        local books = { { file = "a", status = "reading", collections = { Plays = true } } }
        local collections = { { id = "favorites", text = "Favorites" }, { id = "Plays", text = "Plays" } }
        local plays = LibraryBookListScreen.collectionFilter("Plays")
        assert.are.equal(plays, FileManagerLibraryHome.listFilter(plays, books, collections))
        -- A collection with no books stays chosen: the list says "No books here."
        local favorites = LibraryBookListScreen.collectionFilter("favorites")
        assert.are.equal(favorites, FileManagerLibraryHome.listFilter(favorites, books, collections))
        local gone = LibraryBookListScreen.collectionFilter("Gone")
        assert.are.equal("reading", FileManagerLibraryHome.listFilter(gone, books, collections))
        assert.are.equal("reading", FileManagerLibraryHome.listFilter(plays, books, {}))
    end)

    it("lists the collections Favorites first, then by name", function()
        local ReadCollection = require("readcollection")
        local saved = ReadCollection.coll
        ReadCollection.coll = { Poetry = {}, favorites = {}, ["Holiday reading"] = {}, Plays = {} }
        local collections = FileManagerLibraryHome.listCollections()
        ReadCollection.coll = saved
        local texts = {}
        for i, collection in ipairs(collections) do texts[i] = collection.text end
        assert.are.same({ "Favorites", "Holiday reading", "Plays", "Poetry" }, texts)
        assert.are.equal("favorites", collections[1].id)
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
        local Blitbuffer, DesignTokens, Geom, ScrollList, ffi
        setup(function()
            ScrollList = require("ui/widget/scrolllist")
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
        local function show(n, layout)
            screen = LibraryBookListScreen:new{ books = books(n), filter = "all", layout = layout,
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

        it("asks once for covers not in the cache, then draws them", function()
            local nextTick = UIManager.nextTick
            local ticks = {}
            UIManager.nextTick = function(_, fn) table.insert(ticks, fn) end
            local cached, asked = {}, {}
            screen = LibraryBookListScreen:new{ books = books(3), filter = "all",
                actions = { actions = function() end, open = function() end,
                    cover = function(file) return cached[file] end,
                    not_in_cache = function(file) return not cached[file] end,
                    fill_cache = function(files, done) table.insert(asked, { files = files, done = done }) end } }
            UIManager:show(screen)
            for _, fn in ipairs(ticks) do fn() end
            assert.are.equal(1, #asked)
            assert.are.same({ "book1", "book2", "book3" }, asked[1].files)
            -- Loading the page again does not ask for the same books again.
            ticks = {}
            screen:loadCovers()
            assert.are.equal(0, #ticks)
            -- When the cache is filled, the page's covers are loaded again.
            cached.book2 = Blitbuffer.new(10, 10, Blitbuffer.TYPE_BB8)
            asked[1].done()
            UIManager.nextTick = nextTick
            assert.are.equal(cached.book2, screen.covers[2].bb)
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

        it("sets the filters' words by their own widths, 30 units apart, from x 20", function()
            show(3)
            local px = DesignTokens.px
            local words = screen.filter_words
            assert.are.equal(5, #words)
            assert.are.equal(px(20), words[1].x)
            for i = 2, #words do
                assert.are.equal(words[i - 1].x + words[i - 1].w + px(30), words[i].x)
            end
        end)

        it("draws the bar under the chosen filter: 3 units on the rule, the word plus 8 each end, never under 40", function()
            show(3)
            local px = DesignTokens.px
            local words = screen.filter_words
            -- All, the first word, is a short one: its bar is the least width.
            assert.is_true(words[1].w + 2 * px(8) < px(40))
            local short = screen:barRect(1)
            assert.are.equal(px(40), short.w)
            -- Finished, the last, is a long one: its bar is the word plus 8 at each end.
            assert.is_true(words[5].w + 2 * px(8) > px(40))
            local long = screen:barRect(5)
            assert.are.equal(words[5].w + 2 * px(8), long.w)
            for i, bar in pairs({ [5] = long, [1] = short }) do
                assert.are.equal(px(3), bar.h)
                assert.are.equal(px(116), bar.y + bar.h) -- its foot on the rule
                -- Centred on its word, to a pixel.
                local mid_bar, mid_word = 2 * bar.x + bar.w, 2 * words[i].x + words[i].w
                assert.is_true(math.abs(mid_bar - mid_word) <= 1)
            end
        end)

        it("paints the bar in ink, and nothing else on the strip but the words and the rule", function()
            show(3)
            local bar = screen:barRect(1) -- All
            local bb = paint()
            for y = bar.y, bar.y + bar.h - 1 do
                for x = bar.x, bar.x + bar.w - 1 do
                    assert.are.equal(0, bb:getPixel(x, y):getColor8().a)
                end
            end
            -- Outside the words' own boxes and the bar, the band is white: no fill, no border.
            -- (Up to the thin line at the strip's right end; the View menu's dots are after it.)
            local band_top, band_bottom = DesignTokens.px(70), bar.y - 1
            local f = screen.filter_words
            local line_x = DesignTokens.px(LibraryBookListScreen.D.strip.line_x)
            for y = band_top, band_bottom do
                for x = 0, line_x - 1 do
                    local in_word = false
                    for _, word in ipairs(f) do
                        if x >= word.x - 2 and x < word.x + word.w + 2 then in_word = true end
                    end
                    if not in_word then assert.are.equal(0xFF, bb:getPixel(x, y):getColor8().a) end
                end
            end
            bb:free()
        end)

        it("moves no word when the filter changes: only the two bars", function()
            show(3)
            local before = paint()
            screen:onTap(nil, { pos = at(screen.filter_words[2].x + 2, DesignTokens.px(90)) }) -- Reading
            assert.are.equal("reading", screen.filter)
            local after = paint()
            local old, new = screen:barRect(1), screen:barRect(2)
            local moved = 0
            for y = 0, screen.list.rect.y - 1 do
                for x = 0, screen.dimen.w - 1 do
                    if not old:contains(at(x, y)) and not new:contains(at(x, y))
                            and before:getPixel(x, y):getColor8().a ~= after:getPixel(x, y):getColor8().a then
                        moved = moved + 1
                    end
                end
            end
            assert.are.equal(0, moved)
            before:free()
            after:free()
        end)

        it("gives each filter a tap target over the band, meeting its neighbours, none narrower than its bar", function()
            show(3)
            local px = DesignTokens.px
            local chosen
            screen.actions.filterChanged = function(id) chosen = id end
            local filters = LibraryBookListScreen.FILTERS
            assert.are.equal(0, screen:filterRect(1).x) -- the first from the screen's edge
            for i, filter in ipairs(filters) do
                local rect, word = screen:filterRect(i), screen.filter_words[i]
                assert.are.equal(px(70), rect.y)
                assert.are.equal(px(116) - px(70), rect.h)
                assert.is_true(rect.w >= screen:barRect(i).w)
                assert.is_true(rect.x <= word.x and rect.x + rect.w >= word.x + word.w)
                if i < #filters then
                    assert.are.equal(rect.x + rect.w, screen:filterRect(i + 1).x) -- they meet, never overlap
                else
                    assert.are.equal(word.x + word.w + math.floor(px(30) / 2), rect.x + rect.w)
                end
            end
            -- A tap on each word chooses it. All, the first, is chosen at the start, so the
            -- words are tapped from the last back to it and each tap is a change.
            for i = #filters, 1, -1 do
                local filter = filters[i]
                local word = screen.filter_words[i]
                chosen = nil
                screen:onTap(nil, { pos = at(word.x + math.floor(word.w / 2), px(90)) })
                assert.are.equal(filter.id, screen.filter)
                assert.are.equal(filter.id, chosen)
            end
            -- A tap a hair inside a target's edge chooses that filter, not its neighbour.
            local edge = screen:filterRect(4) -- On hold
            screen:onTap(nil, { pos = at(edge.x + 1, px(75)) })
            assert.are.equal("abandoned", screen.filter)
            screen:onTap(nil, { pos = at(edge.x + edge.w - 1, px(110)) })
            assert.are.equal("abandoned", screen.filter)
        end)

        describe("collections behind the chevron", function()
            local CollectionFilterMenu
            setup(function() CollectionFilterMenu = require("ui/widget/collectionfiltermenu") end)
            local function collections(n)
                local names = { "Favorites", "Holiday reading", "Plays", "Poetry", "Read aloud", "Science fiction",
                    "Sea stories", "Short reads", "Travel", "Winter evenings" }
                local t = {}
                for i = 1, n do t[i] = { id = names[i], text = names[i] } end
                return t
            end
            local function showWith(n, filter)
                local list = books(3)
                list[1].collections = { Plays = true }
                screen = LibraryBookListScreen:new{ books = list, filter = filter or "all", collections = collections(n),
                    actions = { actions = function() end, open = function() end } }
                UIManager:show(screen)
                return screen
            end
            local function tapAt(rect) screen:onTap(nil, { pos = at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) }) end
            local function menu() return screen.collection_menu end
            local function tapName(text)
                local m = menu()
                local page = m.pages[m.page]
                for i = page.first, page.last do
                    if m.names[i].text == text then
                        local row = m:rowRect(i - page.first + 1)
                        m:onTap(nil, { pos = at(row.x + 20, row.y + math.floor(row.h / 2)) })
                        return
                    end
                end
                error("no " .. text .. " on this page")
            end
            after_each(function()
                if screen and screen.collection_menu then screen.collection_menu:close() end
            end)

            it("shows the chevron only while a collection is off the strip", function()
                local px = DesignTokens.px
                showWith(0)
                assert.is_nil(screen:chevronMark())
                UIManager:close(screen)
                showWith(1)
                local mark = screen:chevronMark()
                assert.is_not_nil(mark)
                local last = screen.filter_words[5]
                assert.are.equal(last.x + last.w + px(30), mark.x) -- 30 after the last word
                local target = screen:chevronRect()
                assert.are.equal(last.x + last.w + math.floor(px(30) / 2), target.x)
                assert.are.equal(px(484), target.x + target.w)
                -- With the one collection chosen, none is off the strip: no chevron, and the
                -- name does nothing.
                screen:chooseFilter(LibraryBookListScreen.collectionFilter("Favorites"))
                assert.is_nil(screen:chevronMark())
                tapAt(screen:filterRect(6))
                assert.is_nil(menu())
            end)

            it("opens its menu under the chevron: top at 106, right edge 14 past the chevron, in order", function()
                local px = DesignTokens.px
                showWith(7)
                tapAt(screen:chevronRect())
                local m = menu()
                assert.is_not_nil(m)
                local mark = screen:chevronMark()
                assert.are.equal(px(106), m.box.y)
                assert.are.equal(mark.x + mark.w + px(14), m.box.x + m.box.w)
                local longest = 0
                for _, c in ipairs(collections(7)) do
                    longest = math.max(longest, require("ui/widget/librarypieces").widthOf(c.text,
                        DesignTokens.face(DesignTokens.font.regular, 14)))
                end
                assert.are.equal(longest + px(32), m.box.w)
                local texts = {}
                for i, entry in ipairs(m.names) do texts[i] = entry.text end
                assert.are.same({ "Favorites", "Holiday reading", "Plays", "Poetry", "Read aloud", "Science fiction",
                    "Sea stories" }, texts)
                -- The caret points at the chevron's middle.
                local caret = m:caretRect()
                assert.are.equal(mark.x + math.floor(mark.w / 2), caret.x + math.floor(caret.w / 2))
                assert.are.equal(m.box.y, caret.y + caret.h)
            end)

            it("leaves the strip as it was while the menu is open, and a tap outside closes it, changing nothing", function()
                showWith(3)
                local before = paint()
                tapAt(screen:chevronRect())
                assert.is_not_nil(menu())
                local open = paint()
                assert.is_nil(changed(before, open)) -- the chevron and the strip do not change
                menu():onTap(nil, { pos = at(100, screen:rowRect(5).y) })
                assert.is_nil(menu())
                assert.are.equal("all", screen.filter)
                open:free()
                local after = paint()
                assert.is_nil(changed(before, after))
                before:free()
                after:free()
            end)

            it("puts a picked collection's name on the strip with the bar, and lists the others next time", function()
                local px = DesignTokens.px
                showWith(3)
                local chosen
                screen.actions.filterChanged = function(id) chosen = id end
                local status_words = {}
                for i = 1, 5 do status_words[i] = { x = screen.filter_words[i].x, w = screen.filter_words[i].w } end
                tapAt(screen:chevronRect())
                tapName("Plays")
                assert.is_nil(menu())
                local plays = LibraryBookListScreen.collectionFilter("Plays")
                assert.are.equal(plays, screen.filter)
                assert.are.equal(plays, chosen)
                assert.are.equal(1, #screen.shown) -- the one book in Plays
                -- The name stands where the chevron stood, the chevron after it; no status word moved.
                local last = screen.filter_words[5]
                local name = screen.filter_words[6]
                assert.are.equal(last.x + last.w + px(30), name.x)
                assert.are.equal(name.x + name.w + px(30), screen:chevronMark().x)
                for i = 1, 5 do assert.are.same(status_words[i], { x = screen.filter_words[i].x, w = screen.filter_words[i].w }) end
                -- The bar is under the name, by the same rule, and under no status.
                local bb = paint()
                local bar = screen:barRect(6)
                assert.are.equal(math.max(name.w + 2 * px(8), px(40)), bar.w)
                assert.are.equal(0, bb:getPixel(bar.x + 1, bar.y + 1):getColor8().a)
                for i = 1, 5 do
                    local other = screen:barRect(i)
                    assert.are.equal(0xFF, bb:getPixel(other.x + 1, other.y + 1):getColor8().a)
                end
                bb:free()
                -- A tap on the name opens the menu again, with the others only.
                tapAt(screen:filterRect(6))
                local texts = {}
                for i, entry in ipairs(menu().names) do texts[i] = entry.text end
                assert.are.same({ "Favorites", "Holiday reading" }, texts)
                -- So does a tap on its chevron (the menu closes first, as any tap outside it).
                menu():close()
                tapAt(screen:chevronRect())
                assert.is_not_nil(menu())
                menu():close()
                -- A status tap goes back to the status, and the name leaves the strip.
                tapAt(screen:filterRect(2))
                assert.are.equal("reading", screen.filter)
                assert.is_nil(screen.filter_words[6])
                assert.are.equal(last.x + last.w + px(30), screen:chevronMark().x)
            end)

            it("cuts a long name on the strip, keeping it and the chevron short of the line at 484", function()
                local px = DesignTokens.px
                screen = LibraryBookListScreen:new{ books = books(2), filter = "all",
                    collections = { { id = "long", text = "A very long collection name indeed" }, { id = "b", text = "B" } },
                    actions = { actions = function() end, open = function() end } }
                screen:chooseFilter(LibraryBookListScreen.collectionFilter("long"))
                local name = screen.filter_words[6]
                assert.is_true(name.w <= name.room)
                local mark = screen:chevronMark()
                assert.is_true(mark.x + mark.w <= px(484))
                assert.is_true(name.w < require("ui/widget/librarypieces").widthOf("A very long collection name indeed",
                    DesignTokens.face(DesignTokens.font.regular, 14)))
            end)

            it("keeps a collection in the grid, with its name and bar, and keeps clear of the strip's dots", function()
                showWith(3)
                tapAt(screen:chevronRect())
                local m = menu()
                local dots = screen:viewDotsRect()
                assert.is_false(m:outerRegion():intersectWith(dots)) -- the open menu leaves the dots alone
                tapName("Plays")
                local name = screen.filter_words[6]
                local bar = screen:barRect(6)
                assert.is_false(screen:filterRect(6):intersectWith(dots))
                assert.is_false(screen:chevronRect():intersectWith(dots))
                screen:setLayout("grid")
                assert.are.equal("grid", screen.layout)
                assert.are.equal(LibraryBookListScreen.collectionFilter("Plays"), screen.filter)
                assert.are.equal(1, #screen.shown)
                assert.are.equal(1, #screen:pageBooks())
                assert.are.same(name, screen.filter_words[6])
                assert.are.same(bar, screen:barRect(6))
                local bb = paint()
                assert.are.equal(0, bb:getPixel(bar.x + 1, bar.y + 1):getColor8().a)
                bb:free()
            end)

            it("pages past eight names, one size from page to page, by its strips and by a swipe", function()
                showWith(10)
                tapAt(screen:chevronRect())
                local m = menu()
                assert.are.same({ { first = 1, last = 8, foot = true }, { first = 9, last = 10, head = true } }, m.pages)
                local box = m.box:copy()
                local strip = m:footStrip()
                assert.are.equal(DesignTokens.px(24), strip.h)
                m:onTap(nil, { pos = at(strip.x + math.floor(strip.w / 2), strip.y + math.floor(strip.h / 2)) })
                assert.are.equal(2, m.page)
                assert.are.same(box, m.box)
                tapName("Winter evenings")
                assert.are.equal(LibraryBookListScreen.collectionFilter("Winter evenings"), screen.filter)
                -- Nine others now: open again and swipe up, then down.
                tapAt(screen:chevronRect())
                m = menu()
                m:onSwipe(nil, { direction = "north", pos = at(m.box.x + 10, m.box.y + 40) })
                assert.are.equal(2, m.page)
                local head = m:headStrip()
                m:onTap(nil, { pos = at(head.x + math.floor(head.w / 2), head.y + math.floor(head.h / 2)) })
                assert.are.equal(1, m.page)
                m:onSwipe(nil, { direction = "south", pos = at(m.box.x + 10, m.box.y + 40) })
                assert.are.equal(1, m.page)
                -- Longer lists: a page between has both strips and seven names.
                assert.are.same({ { first = 1, last = 8, foot = true }, { first = 9, last = 15, head = true, foot = true },
                    { first = 16, last = 20, head = true } }, CollectionFilterMenu.pagesFor(20))
            end)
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

        it("opens a book's actions from the dots' right edge, where the bar's strip overlaps them", function()
            show(20)
            local acted
            screen.actions.actions = function(book) acted = book end
            local dots = screen:dotsRect(2)
            local pos = at(dots.x + dots.w - 1, dots.y + math.floor(dots.h / 2))
            -- The point is inside the bar's touch strip at the right edge.
            assert.is_true(pos.x >= screen.list.rect.x + screen.list.rect.w - DesignTokens.px(ScrollList.D.rest.touch_w))
            screen:onTap(nil, { pos = pos })
            assert.are.equal("Book 2", acted and acted.title)
            assert.is_false(screen.list.control_shown)
            -- Outside the dots cells, the strip still shows the control.
            local gap = screen:rowRect(2)
            screen:onTap(nil, { pos = at(screen.dimen.w - 3, gap.y + 4) })
            assert.is_true(screen.list.control_shown)
            -- With the control showing, a tap where the dots are goes to the control.
            acted = nil
            screen:onTap(nil, { pos = pos })
            assert.is_nil(acted)
            assert.is_true(screen.list.control_shown)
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

        -- The middle of a rect, as a tap's place.
        local function middle(rect) return at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
        local function inside(inner, outer)
            return inner.x >= outer.x and inner.y >= outer.y
                and inner.x + inner.w <= outer.x + outer.w and inner.y + inner.h <= outer.y + outer.h
        end

        it("keeps the strip's dots clear of every filter's tap target", function()
            show(20)
            local dots = screen:viewDotsRect()
            local line_x = DesignTokens.px(LibraryBookListScreen.D.strip.line_x)
            for i in ipairs(LibraryBookListScreen.FILTERS) do
                local filter = screen:filterRect(i)
                assert.is_false(filter:intersectWith(dots))
                assert.is_true(filter.x + filter.w <= line_x)
            end
            -- From the line to the right edge, the strip's full height.
            assert.are.equal(screen.dimen.w, dots.x + dots.w)
            assert.is_true(dots.x > line_x)
            local viewed
            screen.actions.view = function(cell) viewed = cell end
            screen:onTap(nil, { pos = at(dots.x + 1, dots.y + 1) })
            assert.are.same(screen:viewDotsCell(), viewed)
            assert.are.equal("all", screen.filter)
        end)

        it("marks the strip's dots open, changing nothing outside their open control", function()
            show(20)
            local before = paint()
            screen:setViewActive(true)
            local open = paint()
            local cell = DesignTokens.openControlRect(screen:viewDotsCell())
            local box = changed(before, open)
            assert.is_not_nil(box)
            assert.is_true(inside(box, cell))
            screen:setViewActive(false)
            local closed = paint()
            assert.is_nil(changed(before, closed))
            before:free()
            open:free()
            closed:free()
        end)

        it("pages the grid by eight, four across, with no wrap, books keeping their places", function()
            show(20, "grid")
            assert.are.equal(8, screen.list.per_page)
            local first = screen.list:rowRect(1)
            local fifth = screen.list:rowRect(5)
            assert.are.equal(first.y, screen.list:rowRect(4).y) -- four across
            assert.are.equal(first.x, fifth.x)                   -- then the next row
            swipe("south")
            assert.are.equal(1, screen.list.first)
            swipe("north")
            assert.are.equal(9, screen.list.first)
            assert.are.equal("Book 9", screen:pageBooks()[1].title)
            assert.are.same(first, screen.list:rowRect(9))
            swipe("north")
            assert.are.equal(17, screen.list.first)
            assert.are.equal(4, #screen:pageBooks()) -- the last page is part empty
            swipe("north")
            assert.are.equal(17, screen.list.first)
            assert.is_true(screen.list:scrolls())
        end)

        it("draws a grid cover at the design's size, its dots clear of the next book's place", function()
            show(8, "grid")
            local px = DesignTokens.px
            assert.are.equal(px(107), screen.covers[1].box.w)
            assert.are.equal(px(158), screen.covers[1].box.h)
            for slot = 1, 8 do
                local cell, dots = screen:cellRect(slot), screen:dotsRect(slot)
                assert.is_true(dots.w >= px(44) - 1 and dots.h >= px(40) - 1) -- (edges rounded where the design puts them)
                assert.is_true(inside(dots, cell))
                assert.is_true(inside(screen:bookRect(slot), cell))
                if slot > 1 then assert.is_false(cell:intersectWith(screen:cellRect(slot - 1))) end
            end
        end)

        it("opens a book from its cover or its title, and its actions from its dots", function()
            show(20, "grid")
            local opened, acted, anchor
            screen.actions.open = function(book) opened = book end
            screen.actions.actions = function(book, rect) acted, anchor = book, rect end
            local cover = screen:bookRect(3)
            screen:onTap(nil, { pos = at(cover.x + math.floor(cover.w / 2), cover.y + DesignTokens.px(80)) })
            assert.are.equal("Book 3", opened and opened.title)
            opened = nil
            -- The title, under the cover.
            screen:onTap(nil, { pos = at(cover.x + DesignTokens.px(20), cover.y + DesignTokens.px(6 + 158 + 15)) })
            assert.are.equal("Book 3", opened and opened.title)
            opened = nil
            screen:onTap(nil, { pos = middle(screen:dotsRect(6)) })
            assert.are.equal("Book 6", acted and acted.title)
            assert.are.same(screen:dotsRect(6), anchor)
            assert.is_nil(opened)
            -- The fourth column's dots win over the bar's strip at the right edge.
            acted = nil
            local dots = screen:dotsRect(4)
            screen:onTap(nil, { pos = at(dots.x + dots.w - 1, dots.y + 2) })
            assert.are.equal("Book 4", acted and acted.title)
            assert.is_false(screen.list.control_shown)
        end)

        it("opens a book's actions on a long press anywhere on it in the grid", function()
            show(20, "grid")
            local acted
            screen.actions.actions = function(book) acted = book end
            screen:onHold(nil, { pos = middle(screen:bookRect(7)) })
            assert.are.equal("Book 7", acted and acted.title)
        end)

        it("marks only a grid book's dots while its actions are open", function()
            show(20, "grid")
            local before = paint()
            local dirty
            local setDirty = UIManager.setDirty
            UIManager.setDirty = function(this, widget, mode, region)
                if widget == screen then dirty = region end
                return setDirty(this, widget, mode, region)
            end
            screen:setActive("book6", 6)
            UIManager.setDirty = setDirty
            local open = paint()
            local cell = screen:openDotsRect(6)
            local box = changed(before, open)
            assert.is_not_nil(box)
            assert.is_true(inside(box, cell))
            assert.are.same(cell, dirty)
            screen:setActive(nil, 6)
            local closed = paint()
            assert.is_nil(changed(before, closed))
            before:free()
            open:free()
            closed:free()
        end)

        it("marks a grid book opening all round, as the home marks a recent cover", function()
            show(20, "grid")
            local before = paint()
            local region = screen:showOpening(screen:pageBooks()[2], 2)
            assert.are.same(screen:bookRect(2), region)
            local after = paint()
            local box = changed(before, after)
            assert.is_not_nil(box)
            assert.is_true(inside(box, region))
            before:free()
            after:free()
        end)

        it("keeps the filter and the first book on screen when the layout changes, and nothing above the books moves", function()
            show(20)
            swipe("north")
            assert.are.equal(8, screen.list.first)
            local list_page = paint()
            screen:setLayout("grid")
            assert.are.equal("grid", screen.layout)
            assert.are.equal("all", screen.filter)
            assert.are.equal(1, screen.list.first) -- the page of eight that holds Book 8
            assert.are.equal("Book 8", screen:pageBooks()[8].title)
            local grid = paint()
            local box = changed(list_page, grid)
            assert.is_not_nil(box)
            assert.is_true(box.y >= screen.list.rect.y)
            swipe("north")
            swipe("north")
            assert.are.equal(17, screen.list.first)
            screen:setLayout("list")
            assert.are.equal(15, screen.list.first) -- the page of seven that holds Book 17
            screen:setFilter("reading")
            screen:setLayout("grid")
            assert.are.equal("reading", screen.filter)
            list_page:free()
            grid:free()
        end)

        it("comes back to the list as it was, and says No books here the same in both layouts", function()
            show(20)
            local before = paint()
            screen:setLayout("grid")
            screen:setLayout("list")
            local after = paint()
            assert.is_nil(changed(before, after))
            before:free()
            after:free()
            UIManager:close(screen)
            show(0)
            local empty_list = paint()
            screen:setLayout("grid")
            local empty_grid = paint()
            assert.is_nil(changed(empty_list, empty_grid))
            empty_list:free()
            empty_grid:free()
        end)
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

    describe("a book's Information", function()
        local BookInformationBox, KeyValuePage
        setup(function()
            BookInformationBox = require("apps/filemanager/bookinformationbox")
            KeyValuePage = require("ui/widget/keyvaluepage")
        end)
        after_each(function() BookInformationBox.fail_for_test = nil end)

        local function information(file)
            local items = LibraryBookActions.items(fm, { file = file, title = "Romeo and Juliet" },
                { open = function() end, changed = function() end })
            for _, item in ipairs(items) do
                if item.text == "Information" then return item end
            end
        end

        it("opens as a box with the new interface on", function()
            local file, done = bookCopy()
            information(file).callback()
            local box = topWidget()
            assert.are.equal("bookinformation", box.name)
            assert.are.equal(require("ui/widget/modalbox"), getmetatable(box))
            assert.are.equal(0, #box.buttons)
            assert.are.equal(file, box.content.facts.file)
            box:onClose()
            done()
        end)

        it("opens the stock page with the new interface off", function()
            local file, done = bookCopy()
            UnifiedInterface.setEnabled(false)
            information(file).callback()
            local page = topWidget()
            assert.are.equal(KeyValuePage, getmetatable(page))
            UIManager:close(page)
            done()
        end)

        it("falls back to the stock page when the box fails", function()
            local file, done = bookCopy()
            BookInformationBox.fail_for_test = true
            information(file).callback()
            local page = topWidget()
            assert.are.equal(KeyValuePage, getmetatable(page))
            UIManager:close(page)
            done()
        end)
    end)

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

    it("saves the layout and restores it, the list when none is saved", function()
        G_reader_settings:delSetting("library_book_list_layout")
        local home = fm.libraryhome
        home:openRow("all_books")
        local list = home.list
        assert.are.equal("list", list.layout)
        -- The strip's dots open the View menu, with a Layout row of two cells.
        list.actions.view(list:viewDotsCell())
        local menu = home.layered_menu
        assert.is_not_nil(menu)
        assert.is_true(list.view_open)
        local layer = menu.layers[1]
        assert.are.equal("cells", layer.rows[1].kind)
        assert.are.equal("list", layer.rows[1].chosen)
        local rect, cell = layer:rowRect(1), layer.rows[1]:cellRect(2)
        menu:handleEvent(require("ui/event"):new("Gesture", { ges = "tap", pos = require("ui/geometry"):new{
            x = rect.x + cell.x + math.floor(cell.w / 2), y = rect.y + cell.y + math.floor(cell.h / 2), w = 0, h = 0 } }))
        assert.are.equal("grid", list.layout)
        assert.are.equal("grid", G_reader_settings:readSetting("library_book_list_layout"))
        assert.is_falsy(menu.closed) -- the menu stays open
        assert.are.equal("grid", layer.rows[1].chosen)
        menu:closeAll()
        assert.is_nil(list.view_open)
        UIManager:close(list)
        home:openRow("all_books")
        assert.are.equal("grid", home.list.layout)
        G_reader_settings:delSetting("library_book_list_layout")
    end)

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

    it("leaves a book marked New off the home's books, and brings it back when it is Reading", function()
        local ReadHistory = require("readhistory")
        local copy, done = bookCopy()
        -- History keeps a book by its real path, so use that path throughout.
        local file = require("ffi/util").realpath(copy)
        local doc_settings = DocSettings:open(file)
        doc_settings:saveSetting("summary", { status = "reading" })
        doc_settings:saveSetting("percent_finished", 0.42)
        doc_settings:flush()
        require("ui/widget/booklist").resetBookInfoCache(file)
        ReadHistory:addItem(file, os.time() + 60) -- the most recent book
        assert.are.equal(file, LibraryBooks.recent(5)[1]) -- the home's "reading now"
        LibraryBookActions.setStatus(file, "new")
        for _, shown in ipairs(LibraryBooks.recent(5)) do assert.are_not.equal(file, shown) end
        -- It is still in history: only the home leaves it out.
        local in_history = false
        for _, entry in ipairs(ReadHistory.hist) do in_history = in_history or entry.file == file end
        assert.is_true(in_history)
        LibraryBookActions.setStatus(file, "reading")
        assert.are.equal(file, LibraryBooks.recent(5)[1])
        ReadHistory:removeItemByPath(file)
        LibraryBooks.forget(file)
        DocSettings:open(file):purge()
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
