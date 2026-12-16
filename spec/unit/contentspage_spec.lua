describe("Contents page", function()
    local DocumentRegistry, Geom, PageScreen, ScrollList, ContentsPage, ReaderUI, UIManager, Screen, px
    local sample_epub = "spec/front/unit/data/juliet.epub"

    setup(function()
        require("commonrequire")
        disable_plugins()
        DocumentRegistry = require("document/documentregistry")
        Geom = require("ui/geometry")
        PageScreen = require("ui/widget/pagescreen")
        ScrollList = require("ui/widget/scrolllist")
        ContentsPage = require("ui/contentspage")
        ReaderUI = require("apps/reader/readerui")
        UIManager = require("ui/uimanager")
        Screen = require("device").screen
        px = require("ui/designtokens").px
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function rows(n)
        local t = {}
        for i = 1, n do t[i] = { text = "Row " .. i, value = i * 3, depth = 1 } end
        return t
    end
    local function pageWith(list, o)
        o = o or {}
        o.body = list
        o.title = o.title or "Contents"
        o.back_text = o.back_text or "A book"
        return PageScreen:new(o)
    end

    describe("the page", function()
        it("goes back from the chevron and the name beside it, as one control", function()
            local back = false
            local page = pageWith(ScrollList.new(rows(3)), { on_back = function() back = true end })
            UIManager:show(page)
            assert.is_true(page.back_cell.x <= px(17))
            assert.is_true(page.back_cell.w >= page.back_x + page.back_widget:getWidth())
            page:onTap(nil, { pos = at(page.back_x + 4, px(32)) })
            assert.is_true(back)
            assert.is_false(UIManager:isWidgetShown(page))
        end)

        it("puts the back name small above the title, both at x 44, and cuts each on its own", function()
            local page = pageWith(ScrollList.new(rows(3)), { back_text = string.rep("A very long book title ", 6) })
            local w = Screen:getWidth()
            assert.are.equal(px(44), page.title_x)
            assert.are.equal(px(44), page.back_x)
            -- The long name is cut at the right margin; the title keeps its whole width.
            assert.is_true(page.back_x + page.back_widget:getWidth() <= px(516))
            assert.is_true(page.back_widget:getWidth() > w / 2)
            assert.are.equal(require("ui/widget/librarypieces").widthOf("Contents",
                require("ui/designtokens").face(require("ui/designtokens").font.bold, 18)), page.title_widget:getWidth())
            page:onCloseWidget()
        end)
    end)

    describe("the scroll list", function()
        local list, page
        before_each(function()
            list = ScrollList.new(rows(60))
            page = pageWith(list)
            UIManager:show(page)
        end)
        after_each(function() page:close() end)

        it("moves a page of rows at a time", function()
            local per_page = list.per_page
            assert.is_true(per_page > 3)
            assert.are.equal(1, list.first)
            assert.is_true(list:turn(1))
            assert.are.equal(1 + per_page, list.first)
            list:onSwipe({ pos = at(px(200), px(400)), end_pos = at(px(200), px(200)), direction = "north" })
            assert.are.equal(1 + 2 * per_page, list.first)
            list:onSwipe({ pos = at(px(200), px(200)), end_pos = at(px(200), px(400)), direction = "south" })
            assert.are.equal(1 + per_page, list.first)
        end)

        it("stays put at either end, and on a swipe left or right", function()
            assert.is_false(list:turn(-1))
            assert.are.equal(1, list.first)
            list:onSwipe({ pos = at(px(400), px(300)), end_pos = at(px(100), px(300)), direction = "west" })
            list:onSwipe({ pos = at(px(100), px(300)), end_pos = at(px(400), px(300)), direction = "east" })
            assert.are.equal(1, list.first)
            while list:turn(1) do end
            assert.are.equal(list:pageCount(), list:pageIndex())
            assert.is_false(list:turn(1))
        end)

        it("opens on the page holding a given row", function()
            list:goToRow(list.per_page * 2 + 3)
            assert.are.equal(list.per_page * 2 + 1, list.first)
        end)

        it("has a thumb at rest one pixel wider than its rail on each side", function()
            local rail = list:restRail()
            assert.is_true(ScrollList.thumbOverhang(rail) >= 1)
        end)

        it("shows the control on a touch at the edge, and moves by its arrows and rail", function()
            local w = Screen:getWidth()
            list:onTap(at(w - 3, px(300)))
            assert.is_true(list.control_shown)
            local box = list:controlBox()
            assert.are.equal(page.bar_bottom, box.y) -- abuts the bar, no gap
            list:onTap(at(box.x + px(30), box.y + box.h - px(10))) -- the down arrow
            assert.are.equal(1 + list.per_page, list.first)
            list:onTap(at(box.x + px(30), box.y + px(10))) -- the up arrow
            assert.are.equal(1, list.first)
            local handle = list:handleRect()
            list:onTap(at(box.x + px(30), handle.y + handle.h + px(20))) -- the rail under the handle
            assert.are.equal(1 + list.per_page, list.first)
            list:onTap(at(px(100), px(300))) -- the list: hides the control
            assert.is_false(list.control_shown)
        end)

        it("lands a dragged handle on the nearest page when the finger lifts", function()
            local w = Screen:getWidth()
            list:onTap(at(w - 3, px(300)))
            local handle, rail = list:handleRect(), list:controlRail()
            local start = at(handle.x + 5, handle.y + 5)
            list:onPan({ start_pos = start, pos = at(handle.x + 5, handle.y + 30) })
            assert.are.equal(1, list.first) -- not during the drag
            list:onPanRelease({ pos = at(handle.x + 5, rail.y + rail.h) })
            assert.are.equal((list:pageCount() - 1) * list.per_page + 1, list.first)
        end)

        it("selects a tapped row", function()
            local chosen
            list.on_select = function(i) chosen = i end
            local rect = list:rowRect(2)
            list:onTap(at(rect.x + px(40), rect.y + px(20)))
            assert.are.equal(2, chosen)
        end)
    end)

    describe("from a book", function()
        local readerui
        setup(function()
            readerui = ReaderUI:new{ dimen = Screen:getSize(), document = DocumentRegistry:openDocument(sample_epub) }
            readerui:paintTo(Screen.bb, 0, 0)
        end)
        teardown(function()
            readerui:closeDocument()
            readerui:onClose()
        end)

        it("lists the contents, opens on the chapter being read, and goes to a tapped entry", function()
            readerui.rolling:onGotoPage(100)
            local rows_, current = ContentsPage.rows(readerui)
            assert.is_true(#rows_ > 10)
            assert.is_true(rows_[current].current)
            local page = ContentsPage.show(readerui)
            local list = page.body
            assert.is_true(current >= list.first and current < list.first + list.per_page)
            local target = list.first == 1 and 2 or list.first
            local rect = list:rowRect(target)
            local stack = #readerui.link.location_stack
            list:onTap(at(rect.x + px(40), rect.y + px(20)))
            assert.is_false(UIManager:isWidgetShown(page))
            assert.are.equal(rows_[target].value, readerui:getCurrentPage())
            assert.are.equal(stack + 1, #readerui.link.location_stack)
        end)
    end)
end)
