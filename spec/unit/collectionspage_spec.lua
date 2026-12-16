describe("The Collections page", function()
    local Blitbuffer, CollectionsPage, FileManager, Geom, ListTakeovers, ReadCollection, UIManager, UnifiedInterface
    local realpath
    local home_dir = "spec/front/unit/data"
    local PLAYS, POEMS, EMPTY = "Plays for a spec", "Poems for a spec", "Empty for a spec"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        CollectionsPage = require("apps/filemanager/collectionspage")
        FileManager = require("apps/filemanager/filemanager")
        Geom = require("ui/geometry")
        ListTakeovers = require("ui/widget/listtakeovers")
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
    end)

    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end

    local function file(name) return realpath(home_dir .. "/" .. name) end

    local fm, made
    local function make(name, files)
        ReadCollection:addCollection(name)
        for _, f in ipairs(files) do ReadCollection:addItem(file(f), name) end
        made[name] = true
    end

    before_each(function()
        made = {}
        make(PLAYS, { "juliet.epub", "leaves.epub", "2col.pdf", "sample.pdf" })
        make(POEMS, { "leaves.epub" })
        make(EMPTY, {})
        UnifiedInterface.setEnabled(true)
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        fm = FileManager.instance
    end)

    after_each(function()
        CollectionsPage.fail_for_test = nil
        ReadCollection.coll_default = nil
        local lh = fm.libraryhome
        if lh.layered_menu then lh.layered_menu:closeAll() end
        if lh.list then UIManager:close(lh.list) end
        local coll_list = fm.collections.coll_list
        if coll_list and coll_list._list_page and coll_list._list_page.page.dots_menu then
            coll_list._list_page.page.dots_menu:closeAll()
        end
        while topWidget() ~= fm and topWidget() ~= lh.screen and topWidget() do UIManager:close(topWidget()) end
        fm.collections.coll_list = nil
        lh:close()
        fm:onClose()
        for name in pairs(ReadCollection.coll) do
            if name:find("for a spec", 1, true) or made[name] then ReadCollection:removeCollection(name) end
        end
        ReadCollection:write()
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function page() return fm.collections.coll_list._list_page end

    local function rowOf(name)
        local list = page().list
        for i, row in ipairs(list.rows) do
            if row.item.name == name then return i, row end
        end
    end

    local function openFromHome()
        fm.libraryhome:openRow("collections")
        return page()
    end

    -- The page as it paints, into a fresh buffer.
    local function paint()
        local menu = fm.collections.coll_list
        local bb = Blitbuffer.new(menu.dimen.w, menu.dimen.h)
        bb:fill(Blitbuffer.COLOR_WHITE)
        menu:paintTo(bb, 0, 0)
        return bb
    end

    local function samePixels(a, b)
        if a:getWidth() ~= b:getWidth() or a:getHeight() ~= b:getHeight() then return false end
        for y = 0, a:getHeight() - 1 do
            for x = 0, a:getWidth() - 1 do
                if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then return false end
            end
        end
        return true
    end

    it("opens from Home's Collections row with a tall row for each collection", function()
        local p = openFromHome()
        assert.is_not_nil(p)
        assert.is_not_nil(p.style)
        assert.are.equal(fm.collections.coll_list, topWidget())
        assert.are.equal(require("ui/designtokens").px(82), p.list.row_h)
        local count = 0
        for _ in pairs(ReadCollection.coll) do count = count + 1 end
        assert.are.equal(count, #p.list.rows)
        assert.is_truthy(rowOf(PLAYS))
        assert.is_truthy(rowOf(EMPTY))
        -- Every row has dots, as on the generic page.
        for _, row in ipairs(p.list.rows) do assert.is_true(row.dots) end
    end)

    it("says how many books: 1 book, N books, No books", function()
        assert.are.equal("1 book", CollectionsPage.countText(1))
        assert.are.equal("4 books", CollectionsPage.countText(4))
        assert.are.equal("No books", CollectionsPage.countText(0))
    end)

    it("piles the first three covers in the collection's order, fewer for a small one, none for an empty one", function()
        assert.are.same({ file("juliet.epub"), file("leaves.epub"), file("2col.pdf") },
            CollectionsPage.pileFiles(PLAYS, fm))
        assert.are.same({ file("leaves.epub") }, CollectionsPage.pileFiles(POEMS, fm))
        assert.are.same({}, CollectionsPage.pileFiles(EMPTY, fm))
        -- The collection's own sort, when it has one, as its book list shows it.
        ReadCollection.coll_settings[PLAYS].collate = "strcoll"
        assert.are.same({ file("2col.pdf"), file("juliet.epub"), file("leaves.epub") },
            CollectionsPage.pileFiles(PLAYS, fm))
        ReadCollection.coll_settings[PLAYS].collate = nil
        -- The pile keeps its front cover in one place, whatever it holds.
        local px = require("ui/designtokens").px
        local rect = Geom:new{ x = 0, y = px(65), w = px(536), h = px(82) }
        assert.are.equal(CollectionsPage.pileRect(rect, 3).x, CollectionsPage.pileRect(rect, 1).x)
        assert.are.equal(CollectionsPage.pileRect(rect, 3).y, CollectionsPage.pileRect(rect, 1).y)
        assert.is_true(CollectionsPage.pileRect(rect, 3).w > CollectionsPage.pileRect(rect, 2).w)
        assert.is_nil(CollectionsPage.pileRect(rect, 0))
    end)

    it("paints each row, with and without covers", function()
        openFromHome()
        local bb = paint()
        bb:free()
        local _, row = rowOf(PLAYS)
        assert.are.equal(3, #page().style.piles[row.item.name].boxes)
        local _, empty = rowOf(EMPTY)
        assert.are.equal(0, #page().style.piles[empty.item.name].boxes)
    end)

    it("opens a collection's books at a tap on its row", function()
        local p = openFromHome()
        local i = rowOf(PLAYS)
        local rect = p.list:rowRect(i)
        p:tapRow(i, Geom:new{ x = rect.x + 40, y = rect.y + 20, w = 0, h = 0 })
        assert.is_not_nil(fm.libraryhome.list)
        assert.are.equal(PLAYS, fm.libraryhome.list.top_bar.title)
    end)

    describe("a row's dots", function()
        local function openDots(name)
            local p = openFromHome()
            local i = rowOf(name)
            local dots = p:dotsRect(p.list:rowRect(i))
            p:tapRow(i, Geom:new{ x = dots.x + 5, y = dots.y + 5, w = 0, h = 0 })
            return topWidget()
        end
        local function button(dialog, text)
            for _, row in ipairs(dialog.buttons) do
                for _, b in ipairs(row) do
                    if b.text == text then return b end
                end
            end
        end

        it("open the collection's actions, as the generic page's do", function()
            local dialog = openDots(PLAYS)
            assert.are.equal(PLAYS, dialog.title)
            for _, text in ipairs({ "Connect folders", "Filter by type", "Filter by status", "Set default",
                                    "Remove collection", "Rename collection" }) do
                assert.is_not_nil(button(dialog, text), text)
            end
        end)

        it("rename the collection, and the row follows", function()
            local dialog = openDots(PLAYS)
            local manager = fm.collections
            local edit = manager.editCollectionName
            manager.editCollectionName = function(_, callback) callback("Plays renamed for a spec") end
            button(dialog, "Rename collection").callback()
            manager.editCollectionName = edit
            assert.is_nil(rowOf(PLAYS))
            assert.is_truthy(rowOf("Plays renamed for a spec"))
            local bb = paint()
            bb:free()
        end)

        it("remove the collection after asking, and its row goes", function()
            local dialog = openDots(EMPTY)
            button(dialog, "Remove collection").callback()
            local box = topWidget()
            assert.is_truthy(rowOf(EMPTY)) -- it asks first
            box.ok_callback()
            UIManager:close(box)
            assert.is_nil(rowOf(EMPTY))
        end)

        it("set the default collection", function()
            local dialog = openDots(POEMS)
            button(dialog, "Set default").callback()
            assert.are.equal(POEMS, ReadCollection.coll_default)
            ReadCollection.coll_settings[POEMS].default = nil
        end)
    end)

    describe("the page's dots", function()
        local function texts(actions)
            local t = {}
            for i, action in ipairs(actions) do t[i] = action.text end
            return t
        end

        it("hold New collection…, Arranging and the collections search, and Find… once the list scrolls", function()
            local p = openFromHome()
            assert.are.same({ "New collection…", "Arrange collections…", "Search in collections…" }, texts(p:actions()))
            for k = 1, 12 do make("Shelf " .. k .. " for a spec", {}) end
            fm.collections:updateCollListItemTable(true)
            assert.are.same({ "New collection…", "Arrange collections…", "Search in collections…", "Find…" },
                texts(p:actions()))
        end)

        it("open the dots' menu from the page's dots: Light and Search, then them", function()
            local p = openFromHome()
            local menu = p:openActions()
            assert.is_not_nil(menu)
            assert.are.equal(menu, p.page.dots_menu)
            assert.are.equal(menu, topWidget())
            assert.are.equal("light", menu.layers[1].head[1].id)
            assert.are.equal("search", menu.layers[1].head[2].id)
            assert.are.equal("New collection…", menu.layers[1].item_table[1].text)
        end)

        it("make a new collection with New collection…, which appears as a row in view, not marked", function()
            local p = openFromHome()
            local manager = fm.collections
            local edit = manager.editCollectionName
            manager.editCollectionName = function(_, callback) callback("Sea stories for a spec") end
            p:actions()[1].callback()
            manager.editCollectionName = edit
            made["Sea stories for a spec"] = true
            local i = rowOf("Sea stories for a spec")
            assert.is_truthy(i)
            assert.is_true(i >= p.list.first and i < p.list.first + p.list.per_page)
            assert.is_not_nil(ReadCollection.coll["Sea stories for a spec"])
        end)

        it("arrange the collections with Arrange collections…", function()
            local p = openFromHome()
            p:actions()[2].callback()
            local arrange = topWidget()
            assert.are_not.equal(fm.collections.coll_list, arrange)
            assert.are.equal(fm.collections.coll_list.item_table, arrange.item_table)
        end)
    end)

    it("comes back from a collection's books with that row in view and nothing marked", function()
        local p = openFromHome()
        local before = paint()
        local i = rowOf(POEMS)
        local rect = p.list:rowRect(i)
        p:tapRow(i, Geom:new{ x = rect.x + 40, y = rect.y + 20, w = 0, h = 0 })
        assert.are.equal(POEMS, fm.libraryhome.list.top_bar.title)
        fm.libraryhome.list.actions.back()
        assert.is_nil(fm.libraryhome.list)
        assert.are.equal(fm.collections.coll_list, topWidget())
        local back = page()
        assert.is_not_nil(back.style)
        assert.are.equal(rowOf(POEMS), back.found) -- brought into view
        local after = paint()
        assert.is_true(samePixels(before, after)) -- and drawn as it was: no fill on it
        -- (A row lit at a tap does change it: the comparison sees a fill.)
        back.lit = back.found
        local lit = paint()
        back.lit = nil
        assert.is_false(samePixels(before, lit))
        before:free()
        after:free()
        lit:free()
    end)

    it("is the stock list with the new interface off", function()
        G_reader_settings:saveSetting("unified_interface", false)
        G_reader_settings:saveSetting("reading_bars_on_tap", false)
        fm.collections:onShowCollList()
        local menu = fm.collections.coll_list
        assert.is_not_nil(menu)
        assert.is_nil(menu._list_page)
        assert.is_nil(menu.list_page_style)
    end)

    it("is the stock list when the page fails", function()
        CollectionsPage.fail_for_test = true
        fm.collections:onShowCollList()
        local menu = fm.collections.coll_list
        assert.is_not_nil(menu)
        assert.is_nil(menu._list_page)
        assert.are.equal(menu, topWidget())
    end)

    it("leaves the list that asks for a choice as it was", function()
        fm.collections:onShowCollList({}, function() end, true)
        local menu = fm.collections.coll_list
        assert.is_nil(menu.list_page_style)
        assert.is_nil(menu._list_page) -- a multi-select list keeps the stock list
        menu.close_callback(true)
        fm.collections:onShowCollList(file("juliet.epub"), function() end)
        assert.is_nil(fm.collections.coll_list.list_page_style)
    end)

    it("has no style outside the file browser", function()
        assert.is_nil(CollectionsPage.styleFor({ ui = {} }))
        assert.is_not_nil(CollectionsPage.styleFor({ ui = { libraryhome = {} } }))
        G_reader_settings:saveSetting("unified_interface", false)
        G_reader_settings:saveSetting("reading_bars_on_tap", false)
        assert.is_nil(CollectionsPage.styleFor({ ui = { libraryhome = {} } }))
    end)

    it("leaves every other list on the generic page", function()
        local Menu = require("ui/widget/menu")
        local menu = Menu:new{ title = "A list", item_table = { { text = "One" }, { text = "Two" } },
            covers_fullscreen = true, is_borderless = true }
        assert.is_not_nil(menu._list_page)
        assert.is_nil(menu._list_page.style)
        assert.are.equal(ListTakeovers.ListPage.rowHeight(1), menu._list_page.list.row_h)
    end)
end)
