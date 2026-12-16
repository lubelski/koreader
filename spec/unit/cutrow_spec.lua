describe("The cut of the next row", function()
    local Blitbuffer, DesignTokens, Geom, ScrollList, UIManager, Screen, px

    setup(function()
        require("commonrequire")
        disable_plugins()
        Blitbuffer = require("ffi/blitbuffer")
        DesignTokens = require("ui/designtokens")
        Geom = require("ui/geometry")
        ScrollList = require("ui/widget/scrolllist")
        UIManager = require("ui/uimanager")
        Screen = require("device").screen
        px = DesignTokens.px
    end)

    after_each(function()
        G_reader_settings:delSetting(ScrollList.PAGING_SETTING)
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function middle(rect) return at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end
    local function inkAt(bb, x, y) return bb:getPixel(x, y):getColor8().a ~= 0xFF end

    describe("on the scroll list", function()
        -- Rows that fill their whole rect with ink, so what is drawn of a row shows.
        local painted
        local function list(n, row_h, o)
            painted = {}
            o = o or {}
            o.row_h, o.top_pad = row_h, 0
            o.paint_row = function(bb, _, rect, i, cut)
                painted[i] = cut and "cut" or "whole"
                bb:paintRect(rect.x, rect.y, rect.w, rect.h, Blitbuffer.COLOR_BLACK)
            end
            local rows = {}
            for i = 1, n do rows[i] = { text = "Row " .. i } end
            local l = ScrollList.new(rows, nil, o)
            -- A list 500 tall in a bigger screen: rows of 120 leave 20 under four, rows of 90 leave 50 under five.
            l:layout(Geom:new{ x = 0, y = 0, w = px(536), h = px(500) })
            return l
        end
        local function paint(l)
            local bb = Blitbuffer.new(px(536), px(724), Blitbuffer.TYPE_BB8)
            bb:fill(Blitbuffer.COLOR_WHITE)
            l:paintTo(bb)
            return bb
        end

        it("draws the next page's first row in the room under the last whole row, cut at the list's foot", function()
            local l = list(20, px(90), { cut_row = 1 })
            assert.are.equal(5, l.per_page)
            assert.are.same({ 6 }, l:cutItems())
            local bb = paint(l)
            assert.are.equal("cut", painted[6])
            assert.is_nil(painted[7])
            assert.is_true(inkAt(bb, px(100), px(460)))       -- in the room under row 5
            assert.is_false(inkAt(bb, px(100), px(500) + 2))  -- past the list's foot: cut off
            bb:free()
            -- The page still holds five whole rows and turns by them.
            l:turn(1)
            assert.are.equal(6, l.first)
            assert.are.same({ 11 }, l:cutItems())
        end)

        it("leaves the room white on the last page", function()
            local l = list(20, px(90), { cut_row = 1 })
            l:goToRow(20)
            assert.are.same({}, l:cutItems())
            local bb = paint(l)
            assert.is_false(inkAt(bb, px(100), px(460)))
            bb:free()
        end)

        it("leaves a sliver white: less than the least room", function()
            local l = list(20, px(120), { cut_row = 1 }) -- 20 left under four rows
            assert.is_true(px(500) - 4 * px(120) < px(ScrollList.D.cut.min_room))
            assert.are.same({}, l:cutItems())
        end)

        it("is not drawn unless asked for", function()
            local l = list(20, px(90))
            assert.are.same({}, l:cutItems())
            paint(l):free()
            assert.is_nil(painted[6])
        end)

        it("turns to the next page at a tap on the cut row, and a tap on the white room does nothing", function()
            local l = list(20, px(90), { cut_row = 1 })
            local selected
            l.on_select = function(i) selected = i end
            l:onTap(at(px(100), px(470)))
            assert.are.equal(6, l.first)
            assert.is_nil(selected)
            l:goToRow(20)
            local first = l.first
            l:onTap(at(px(100), px(470)))
            assert.are.equal(first, l.first)
        end)

        it("is cut at the top of the foot row, which is drawn over it", function()
            local l = list(20, px(80), { cut_row = 1, foot_row = true }) -- 460 above it: five rows of 80, 60 left
            assert.are.equal(5, l.per_page)
            assert.are.same({ 6 }, l:cutItems())
            local bb = paint(l)
            assert.is_true(inkAt(bb, px(100), l.foot.y - 2))
            -- Inside the foot row, between the words and the rail, nothing of the row shows.
            assert.is_false(inkAt(bb, px(124), l.foot.y + px(20)))
            bb:free()
        end)
    end)

    describe("on the book list", function()
        local LibraryBookListScreen
        local screen, real_h
        setup(function() LibraryBookListScreen = require("ui/widget/librarybooklistscreen") end)
        -- A screen of the design's shape, as the Clara BW's: the spec's own is shorter.
        before_each(function()
            real_h = Screen.getHeight
            local h = px(724) -- worked out first: px() itself asks the screen its size
            Screen.getHeight = function() return h end
        end)
        after_each(function()
            if screen then UIManager:close(screen) end
            screen = nil
            Screen.getHeight = real_h
        end)
        local function books(n)
            local t = {}
            for i = 1, n do t[i] = { file = "book" .. i, title = "Book " .. i, authors = "An Author", status = "reading", percent = 0.5 } end
            return t
        end
        local opened, acted
        local function show(n, layout)
            opened, acted = nil, nil
            screen = LibraryBookListScreen:new{ books = books(n), filter = "all", layout = layout,
                actions = { actions = function(book) acted = book end, open = function(book) opened = book end } }
            UIManager:show(screen)
            return screen
        end

        it("shows the next book, cut, under the list's seven, without dots", function()
            show(21)
            assert.are.equal(7, screen.list.per_page)
            local cut = screen:cutBooks()
            assert.are.equal(1, #cut)
            assert.are.equal("Book 8", cut[1].title)
            assert.are.equal(8, #screen.covers) -- its cover loaded with the page's
            local dots = {}
            local paintDots = screen.paintDots
            screen.paintDots = function(this, bb, slot, book) dots[slot] = true return paintDots(this, bb, slot, book) end
            local bb = Blitbuffer.new(screen.dimen.w, screen.dimen.h, Blitbuffer.TYPE_BB8)
            screen:paintTo(bb, 0, 0)
            bb:free()
            screen.paintDots = paintDots
            assert.is_true(dots[7])
            assert.is_nil(dots[8])
        end)

        it("shows the tops of the next four covers under the grid's eight", function()
            show(21, "grid")
            local cut = screen:cutBooks()
            assert.are.equal(4, #cut)
            assert.are.equal("Book 9", cut[1].title)
            assert.are.equal("Book 12", cut[4].title)
            assert.are.equal(12, #screen.covers)
        end)

        it("leaves the last page white", function()
            show(21, "grid")
            screen.list:goToRow(21)
            assert.are.same({}, screen:cutBooks())
            show(21)
            screen.list:goToRow(21)
            assert.are.same({}, screen:cutBooks())
        end)

        it("turns the page at a tap on the cut row, and opens nothing", function()
            show(21)
            local rect = screen.list:cutRect(8)
            screen:onTap(nil, { pos = middle(rect) })
            assert.are.equal(8, screen.list.first)
            assert.is_nil(opened)
            assert.is_nil(acted)
            show(21, "grid")
            screen:onTap(nil, { pos = middle(screen.list:cutRect(12)) })
            assert.are.equal(9, screen.list.first)
            assert.is_nil(opened)
        end)

        it("shows above the foot row in the grid; the list's rows of 80 leave too little", function()
            G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, "foot_row")
            show(21, "grid")
            assert.are.equal(4, #screen:cutBooks())
            local rect = screen.list:cutRect(9)
            assert.are.equal(screen.list.foot.y, rect.y + rect.h)
            show(21)
            -- On the Clara BW seven rows of 80 leave 2 units above the foot row: no cut row. Here
            -- px() rounds, so a seventh row does not fit, and the room under six holds one.
            local left = screen.list.foot.y - screen:rowRect(screen.list.per_page).y - screen.list.row_h
            assert.are.equal(left >= px(ScrollList.D.cut.min_room) and 1 or 0, #screen:cutBooks())
        end)
    end)
end)
