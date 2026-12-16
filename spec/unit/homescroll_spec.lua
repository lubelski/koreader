-- Home as one body of blocks that turns by whole pages (ui/widget/libraryhomescreen), and
-- Settings as a row on it like the others.
describe("Home's body", function()
    local Blitbuffer, DesignTokens, FileManager, Geom, LibraryHomeScreen, ScrollList, UIManager, UnifiedInterface
    local Screen, px, line
    local home_dir = "spec/front/unit/data"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        FileManager = require("apps/filemanager/filemanager")
        Geom = require("ui/geometry")
        LibraryHomeScreen = require("ui/widget/libraryhomescreen")
        ScrollList = require("ui/widget/scrolllist")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        Screen = require("device").screen
        px, line = DesignTokens.px, DesignTokens.line
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function middle(rect) return at(rect.x + math.floor(rect.w / 3), rect.y + math.floor(rect.h / 2)) end

    local function book(n)
        return { file = "/books/book" .. n .. ".epub", title = "Book " .. n, authors = "A. Writer", percent = 0.5 }
    end

    -- A Home on its own, with placeholder books, that records what a tap asks for.
    local function home(o)
        o = o or {}
        local asked = {}
        local screen = LibraryHomeScreen:new{
            content = { now = book(1), recent = { book(2), book(3), book(4), book(5) }, counts = { all_books = 20 } },
            actions = {
                open = function(file, which) table.insert(asked, { "open", file, which }) end,
                row = function(id) table.insert(asked, { "row", id }) end,
                menu = function() table.insert(asked, { "menu" }) end,
                search = function() end, light = function() end,
            },
        }
        return screen, asked
    end

    local function paint(widget)
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
        bb:fill(Blitbuffer.COLOR_WHITE)
        widget:paintTo(bb, 0, 0)
        return bb
    end

    local function sameIn(a, b, r)
        for y = r.y, r.y + r.h - 1 do
            for x = r.x, r.x + r.w - 1 do
                if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then return false end
            end
        end
        return true
    end

    -- The kinds (and row ids) of the blocks on page `k`.
    local function kinds(screen, k)
        local out = {}
        for _, p in ipairs(screen:placed(k)) do
            table.insert(out, p.block.kind == "row" and p.block.row.id or p.block.kind)
        end
        return out
    end

    describe("its rows", function()
        it("are one table of five, in order: All books, Collections, Files, History, Settings", function()
            local ids, texts = {}, {}
            for i, row in ipairs(LibraryHomeScreen.ROWS) do ids[i], texts[i] = row.id, row.text end
            assert.are.same({ "all_books", "collections", "folders", "history", "settings" }, ids)
            assert.are.same({ "All books", "Collections", "Files", "History", "Settings" }, texts)
        end)

        it("are all the same kind of row: Settings has nothing the others have not", function()
            for _, row in ipairs(LibraryHomeScreen.ROWS) do
                local keys = {}
                for k in pairs(row) do table.insert(keys, k) end
                table.sort(keys)
                assert.are.same({ "id", "text" }, keys)
            end
            local blocks = LibraryHomeScreen.blocks()
            local h = LibraryHomeScreen.heightOf(blocks[3])
            for i = 3, #blocks do
                assert.are.equal("row", blocks[i].kind)
                assert.are.equal(h, LibraryHomeScreen.heightOf(blocks[i]))
            end
            assert.are.equal(px(44), h)
        end)

        it("draw Settings as History is drawn: the same rule above it, the same chevron, no mark of its own", function()
            local screen = home()
            -- A body tall enough for every block, so both rows are on one page.
            screen.body_rect.h = 4 * Screen:getHeight()
            screen:repage(1)
            local bb = Blitbuffer.new(Screen:getWidth(), 4 * Screen:getHeight())
            bb:fill(Blitbuffer.COLOR_WHITE)
            screen:paintPage(bb, 1)
            local history, settings = screen:rowRect(4), screen:rowRect(5)
            -- The rule above each, and the chevron's column, match.
            local function inkAt(x, y) return bb:getPixel(x, y):getColor8().a < 0x80 end
            local rule_x = px(300)
            assert.are.equal(bb:getPixel(rule_x, history.y - line(1)):getColor8().a,
                bb:getPixel(rule_x, settings.y - line(1)):getColor8().a)
            local chevron = Geom:new{ x = px(500), y = 0, w = px(16), h = px(44) }
            local h_ink, s_ink = 0, 0
            for y = 0, chevron.h - 1 do
                for x = chevron.x, chevron.x + chevron.w - 1 do
                    if inkAt(x, history.y + y) then h_ink = h_ink + 1 end
                    if inkAt(x, settings.y + y) then s_ink = s_ink + 1 end
                end
            end
            assert.is_true(h_ink > 0)
            assert.are.equal(h_ink, s_ink)
            -- And no thicker line above Settings: the rule is one line thick.
            assert.are.equal(0xFF, bb:getPixel(rule_x, settings.y - line(1) - 1):getColor8().a)
            screen:onCloseWidget()
        end)
    end)

    describe("its pages", function()
        it("hold, at the design's size (659 units under the bar), the book, the recent books and four rows, then Settings", function()
            local pages = LibraryHomeScreen.paginate(LibraryHomeScreen.blocks(), px(659))
            assert.are.same({ { first = 1, last = 6 }, { first = 7, last = 7 } }, pages)
        end)

        it("each hold whole blocks, as many as fit under the bar, every block once and in order", function()
            local screen = home()
            local room = screen.body_rect.h
            local seen = 0
            for k, page in ipairs(screen.pages) do
                local used = 0
                for i = page.first, page.last do
                    seen = seen + 1
                    assert.are.equal(seen, i)
                    used = used + LibraryHomeScreen.heightOf(screen.blocks[i])
                end
                assert.is_true(used <= room or page.first == page.last)
                local next_page = screen.pages[k + 1]
                if next_page then
                    assert.is_true(used + LibraryHomeScreen.heightOf(screen.blocks[next_page.first]) > room)
                end
            end
            assert.are.equal(#screen.blocks, seen)
            screen:onCloseWidget()
        end)

        it("start under the bar's line, the book being read first", function()
            local screen = home()
            local first = screen:placed(1)[1]
            assert.are.equal("now", first.block.kind)
            assert.are.equal(require("ui/widget/librarytopbar").height(), first.rect.y)
            screen:onCloseWidget()
        end)

        it("turn on a swipe, and the bar above does not change", function()
            local screen, asked = home()
            UIManager:show(screen)
            assert.is_true(screen:pageCount() > 1)
            local before = paint(screen)
            local body = screen.body_rect
            screen:onSwipe(nil, { pos = at(px(200), body.y + px(300)), end_pos = at(px(200), body.y + px(100)),
                direction = "north" })
            assert.are.equal(2, screen:pageIndex())
            local after = paint(screen)
            assert.is_true(sameIn(before, after, Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = body.y }))
            assert.is_false(sameIn(before, after, body))
            screen:onSwipe(nil, { pos = at(px(200), body.y + px(100)), end_pos = at(px(200), body.y + px(300)),
                direction = "south" })
            assert.are.equal(1, screen:pageIndex())
            assert.are.same({}, asked)
            UIManager:close(screen)
        end)

        it("show the house's scroll bar at rest when Home has more than one page", function()
            local screen = home()
            assert.is_true(screen.list:scrolls())
            local bb = paint(screen)
            local rail = screen.list:restRail()
            local inked = false
            for y = rail.y, rail.y + rail.h - 1 do
                if bb:getPixel(rail.x + 1, y):getColor8().a < 0x80 then inked = true end
            end
            assert.is_true(inked)
            screen:onCloseWidget()
        end)

        it("are one, with no bar, when Home is shorter", function()
            local rows = LibraryHomeScreen.ROWS
            LibraryHomeScreen.ROWS = { rows[1], rows[2] }
            local ok, err = pcall(function()
                local screen = home()
                assert.are.equal(1, screen:pageCount())
                assert.is_false(screen.list:scrolls())
                assert.is_nil(screen:cutBlock())
                local bb = paint(screen)
                local rail = screen.list:restRail()
                for y = rail.y, rail.y + rail.h - 1 do
                    assert.are.equal(0xFF, bb:getPixel(rail.x + 1, y):getColor8().a)
                end
                screen:onCloseWidget()
            end)
            LibraryHomeScreen.ROWS = rows
            if not ok then error(err, 0) end
        end)

        it("show the cut of the next block where the room under the last whole one is enough, and not where it is not", function()
            local screen = home()
            local blocks = LibraryHomeScreen.blocks()
            local first_six = 0
            for i = 1, 6 do first_six = first_six + LibraryHomeScreen.heightOf(blocks[i]) end
            -- Room for six blocks and a little more than the scroll list's least cut.
            screen.body_rect.h = first_six + px(ScrollList.D.cut.min_room) + px(4)
            screen.list:layout(screen.body_rect)
            screen:repage(1)
            local cut = screen:cutBlock()
            assert.is_not_nil(cut)
            assert.are.equal("settings", cut.block.row.id)
            -- A tap on it turns the page.
            screen:tapBody(middle(cut.rect))
            assert.are.equal(2, screen:pageIndex())
            assert.is_nil(screen:cutBlock()) -- the last page: white under it
            -- Less room than the least cut: none.
            screen.body_rect.h = first_six + px(ScrollList.D.cut.min_room) - px(4)
            screen.list:layout(screen.body_rect)
            screen:repage(1)
            assert.is_nil(screen:cutBlock())
            screen:onCloseWidget()
        end)
    end)

    describe("a tap", function()
        it("reaches each block on its page: the book, each recent book, each row", function()
            local screen, asked = home()
            UIManager:show(screen)
            local reached = {}
            for k = 1, screen:pageCount() do
                screen.list.first = k
                for name, rect in pairs(screen:targets()) do
                    screen:onTap(nil, { pos = middle(rect) })
                    local last = asked[#asked]
                    reached[name] = last
                end
            end
            assert.are.same({ "open", "/books/book1.epub", "now" }, reached.now)
            for i = 1, 4 do
                assert.are.same({ "open", "/books/book" .. (i + 1) .. ".epub", "recent" .. i }, reached["recent" .. i])
            end
            for _, row in ipairs(LibraryHomeScreen.ROWS) do
                assert.are.same({ "row", row.id }, reached["row_" .. row.id])
            end
            UIManager:close(screen)
        end)

        it("lights a row at the tap, before what it opens", function()
            local screen = home()
            UIManager:show(screen)
            local lit
            local forceRePaint = UIManager.forceRePaint
            UIManager.forceRePaint = function() lit = lit or screen.lit_row end
            local ok, err = pcall(function() screen:onTap(nil, { pos = middle(screen:rowRect(1)) }) end)
            UIManager.forceRePaint = forceRePaint
            if not ok then error(err, 0) end
            assert.are.equal("all_books", lit)
            assert.is_nil(screen.lit_row)
            UIManager:close(screen)
        end)

        it("finds a row only on its own page", function()
            local screen = home()
            local last = #LibraryHomeScreen.ROWS
            assert.is_not_nil(screen:rowRect(1))
            assert.is_nil(screen:rowRect(last))
            screen.list.first = screen:pageCount()
            assert.is_nil(screen:rowRect(1))
            assert.is_not_nil(screen:rowRect(last))
            assert.is_nil(screen:nowRegion())
            screen:onCloseWidget()
        end)
    end)

    describe("in the file browser", function()
        local fm

        before_each(function()
            UnifiedInterface.setEnabled(true)
            FileManager:showFiles(home_dir)
            fastforward_ui_events()
            fm = FileManager.instance
        end)

        after_each(function()
            local lh = fm.libraryhome
            if lh.settings_page then lh.settings_page:close() end
            if lh.layered_menu then lh.layered_menu:closeAll() end
            if lh.list then UIManager:close(lh.list) end
            lh:close()
            fm:onClose()
            G_reader_settings:delSetting("unified_interface")
            G_reader_settings:delSetting("reading_bars_on_tap")
        end)

        it("opens on Home's first page", function()
            assert.are.equal(1, fm.libraryhome.screen:pageIndex())
        end)

        it("comes back from a place on Home's first page", function()
            local screen = fm.libraryhome.screen
            screen.list.first = screen:pageCount()
            fm.libraryhome:openRow("all_books")
            assert.is_not_nil(fm.libraryhome.list)
            UIManager:close(fm.libraryhome.list)
            paint(screen) -- the home reads itself again as it is uncovered
            assert.are.equal(1, screen:pageIndex())
        end)

        it("keeps Home's page when only a cover came in behind it", function()
            local screen = fm.libraryhome.screen
            screen.list.first = screen:pageCount()
            fm.libraryhome.stale = true -- what a late cover does
            paint(screen)
            assert.are.equal(screen:pageCount(), screen:pageIndex())
        end)

        it("opens the Settings page from Home's Settings row, and comes back on the first page", function()
            local screen = fm.libraryhome.screen
            screen.list.first = screen:pageCount()
            local settings = screen:rowRect(#LibraryHomeScreen.ROWS)
            assert.is_not_nil(settings)
            screen:onTap(nil, { pos = middle(settings) })
            local page = fm.libraryhome.settings_page
            assert.is_not_nil(page)
            page.page:goBack()
            paint(screen)
            assert.are.equal(1, screen:pageIndex())
        end)

        it("comes back from a book on Home's first page: a new file browser makes a new Home", function()
            fm.libraryhome.screen.list.first = 2
            fm.libraryhome:close()
            fm.libraryhome:show()
            assert.are.equal(1, fm.libraryhome.screen:pageIndex())
        end)
    end)
end)
