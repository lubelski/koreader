describe("List pages", function()
    local Blitbuffer, BookList, Geom, ListTakeovers, Menu, PageScreen, UIManager, UnifiedInterface, Screen

    setup(function()
        require("commonrequire")
        disable_plugins()
        Blitbuffer = require("ffi/blitbuffer")
        BookList = require("ui/widget/booklist")
        Geom = require("ui/geometry")
        ListTakeovers = require("ui/widget/listtakeovers")
        Menu = require("ui/widget/menu")
        PageScreen = require("ui/widget/pagescreen")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        Screen = require("device").screen
    end)

    before_each(function()
        UnifiedInterface.setEnabled(true)
    end)

    after_each(function()
        ListTakeovers.fail_for_test = nil
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function items(n, extra)
        local t = {}
        for i = 1, n do
            t[i] = { text = "Item " .. i, mandatory = tostring(i * 7) }
            for k, v in pairs(extra or {}) do t[i][k] = v end
        end
        return t
    end
    local function menuWith(o)
        o.covers_fullscreen = true
        o.is_borderless = true
        o.is_popout = false
        return Menu:new(o)
    end
    -- The middle of row `i` on screen, and of its dots.
    local function rowPos(menu, i)
        local rect = menu._list_page.list:rowRect(i)
        return at(rect.x + math.floor(rect.w / 3), rect.y + math.floor(rect.h / 2))
    end
    local function dotsPos(menu, i)
        local page = menu._list_page
        local rect = page:dotsRect(page.list:rowRect(i))
        return at(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2))
    end
    local function tap(menu, pos)
        menu[1]:onTap(nil, { pos = pos })
    end
    local function paint(widget)
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        widget:paintTo(bb, 0, 0)
        bb:free()
    end

    describe("taking over", function()
        it("is the stock menu while the new interface is off", function()
            UnifiedInterface.setEnabled(false)
            local menu = menuWith{ title = "Plain", item_table = items(3) }
            assert.is_nil(menu._list_page)
            assert.is_not_nil(menu.page_info_text)
        end)

        it("turns a full-screen menu into the page, keeping it a Menu", function()
            local menu = menuWith{ title = "Plain", item_table = items(3) }
            assert.is_not_nil(menu._list_page)
            assert.are.equal(Menu, getmetatable(menu))
            assert.is_true(getmetatable(menu[1]) == PageScreen)
            assert.are.equal("Plain", menu[1].title)
            assert.are.equal(3, #menu._list_page.list.rows)
            paint(menu)
        end)

        it("falls back to the stock menu, and logs, when the page fails", function()
            ListTakeovers.fail_for_test = true
            local menu = menuWith{ title = "Plain", item_table = items(3) }
            assert.is_nil(menu._list_page)
            assert.is_not_nil(menu.page_info_text)
            paint(menu)
        end)

        it("leaves book lists, pop-ups, multi-select lists and asked-for stock lists stock", function()
            local W, H = Screen:getWidth(), Screen:getHeight()
            local cases = {
                BookList:new{ title = "Books", item_table = items(2), is_borderless = true, is_popout = false },
                Menu:new{ title = "Small", item_table = items(2), width = math.floor(W / 2), height = math.floor(H / 2) },
                menuWith{ title = "Pick", item_table = items(2), title_bar_left_icon = "check" },
                menuWith{ title = "Contents", item_table = items(2), stock_list = true },
                menuWith{ title = "No bar", item_table = items(2), no_title = true },
            }
            for _, menu in ipairs(cases) do
                assert.is_nil(menu._list_page, menu.title)
            end
        end)

        it("takes a menu a little short of the screen, as Advanced settings is", function()
            local W, H = Screen:getWidth(), Screen:getHeight()
            local menu = Menu:new{ title = "Defaults", item_table = items(3), width = W - 20, height = H - 20 }
            assert.is_not_nil(menu._list_page)
        end)
    end)

    describe("rows", function()
        it("shows each item's text, its value and its states", function()
            local t = items(3)
            t[2].dim = true
            t[3].bold = true
            t.current = 1
            t[2].sub_item_table = items(2)
            local menu = menuWith{ title = "States", item_table = t }
            local rows = menu._list_page.list.rows
            assert.are.equal("Item 1", rows[1].text)
            assert.are.equal("7", rows[1].value)
            assert.is_true(rows[1].current)
            assert.is_true(rows[2].dim)
            assert.is_true(rows[2].deeper)
            assert.is_false(rows[1].deeper)
            assert.is_true(rows[3].bold)
            paint(menu)
        end)

        it("runs an item's callback on a tap, as the stock menu does", function()
            local chosen, closed
            local t = items(3)
            t[2].callback = function() chosen = 2 end
            local menu = menuWith{ title = "Tap", item_table = t, close_callback = function() closed = true end }
            UIManager:show(menu)
            tap(menu, rowPos(menu, 2))
            assert.are.equal(2, chosen)
            assert.is_true(closed)
            UIManager:close(menu)
        end)

        it("gives rows of several lines to a menu that asks for them", function()
            local one = menuWith{ title = "One", item_table = items(3) }
            local two = menuWith{ title = "Two", item_table = items(3), items_max_lines = 2 }
            assert.is_true(two._list_page.list.row_h > one._list_page.list.row_h)
            assert.is_nil(two.items_max_lines)
            paint(two)
        end)
    end)

    describe("going deeper and back", function()
        it("opens a deeper level on the same page, and back goes up one, naming it", function()
            local closed = false
            local t = items(3)
            t[1].text = "Shelf"
            t[1].sub_item_table = items(4)
            local menu = menuWith{ title = "Top", item_table = t, close_callback = function() closed = true end }
            UIManager:show(menu)
            local page = menu[1]
            tap(menu, rowPos(menu, 1))
            assert.are.equal("Shelf", page.title)
            assert.are.equal(4, #menu._list_page.list.rows)
            assert.are.equal("Top", page.back_text)
            page:onTap(nil, { pos = at(page.back_x + 2, math.floor(page.bar_bottom / 2)) })
            assert.are.equal("Top", page.title)
            assert.are.equal(3, #menu._list_page.list.rows)
            assert.is_false(closed)
            page:onTap(nil, { pos = at(page.back_x + 2, math.floor(page.bar_bottom / 2)) })
            assert.is_true(closed)
            assert.is_false(UIManager:isWidgetShown(menu))
        end)

        it("goes back up a menu that keeps its own path, naming the level", function()
            local menu = menuWith{ title = "Catalogs", item_table = items(2) }
            menu.onReturn = function(this)
                table.remove(this.paths)
                this:switchItemTable("Catalogs", items(2))
            end
            table.insert(menu.paths, { title = "Gutenberg" })
            menu:switchItemTable("Gutenberg", items(5))
            UIManager:show(menu)
            local page = menu[1]
            assert.are.equal("Gutenberg", page.title)
            assert.are.equal("Catalogs", page.back_text)
            page:onTap(nil, { pos = at(page.back_x + 2, math.floor(page.bar_bottom / 2)) })
            assert.are.equal(0, #menu.paths)
            assert.are.equal("Catalogs", page.title)
            assert.is_true(UIManager:isWidgetShown(menu))
            UIManager:close(menu)
        end)

        it("starts again at its top when its caller inits it again, as the OPDS browser does", function()
            local menu = menuWith{ title = "Catalogs", item_table = items(2) }
            local page = menu[1]
            table.insert(menu.paths, { title = "Gutenberg" })
            menu:switchItemTable("Gutenberg", items(5))
            menu.item_table = items(3)
            menu:init()
            assert.is_not_nil(menu._list_page)
            assert.are_not.equal(page, menu[1])
            assert.are.equal("Catalogs", menu[1].title)
            assert.are.equal(0, #menu.paths)
            assert.are.equal(3, #menu._list_page.list.rows)
        end)

        it("names what is under it, at the top", function()
            local under = menuWith{ title = "Collections", item_table = items(2) }
            UIManager:show(under)
            local menu = menuWith{ title = "Folders", item_table = items(2) }
            UIManager:show(menu)
            assert.are.equal("Collections", menu[1].back_text)
            UIManager:close(menu)
            UIManager:close(under)
        end)
    end)

    describe("long presses", function()
        it("ends each row in dots that do what the long press did", function()
            local held
            local menu = menuWith{ title = "Hold", item_table = items(3),
                onMenuHold = function(_, item) held = item.text end }
            UIManager:show(menu)
            assert.is_true(menu._list_page.list.rows[2].dots)
            tap(menu, dotsPos(menu, 2))
            assert.are.equal("Item 2", held)
            held = nil
            menu[1]:onHold(nil, { pos = rowPos(menu, 3) })
            assert.are.equal("Item 3", held)
            paint(menu)
            UIManager:close(menu)
        end)

        it("has no dots where a long press does nothing", function()
            local menu = menuWith{ title = "No hold", item_table = items(3) }
            assert.is_false(menu._list_page.list.rows[1].dots)
        end)

        it("puts dots only on items with their own hold action, where some have one", function()
            local t = items(3)
            t[2].hold_callback = function() end
            local menu = menuWith{ title = "Some", item_table = t, onMenuHold = function() end }
            local rows = menu._list_page.list.rows
            assert.is_false(rows[1].dots)
            assert.is_true(rows[2].dots)
        end)
    end)

    describe("paging", function()
        it("scrolls by whole pages with no wrap, keeping the menu's page fields true", function()
            local menu = menuWith{ title = "Long", item_table = items(60) }
            local list = menu._list_page.list
            assert.is_true(list:scrolls())
            assert.are.equal(list.per_page, menu.perpage)
            assert.are.equal(list:pageCount(), menu.page_num)
            menu:onPrevPage()
            assert.are.equal(1, menu.page)
            menu:onNextPage()
            assert.are.equal(2, menu.page)
            assert.are.equal(1 + list.per_page, menu:getFirstVisibleItemIndex())
            menu:onGotoPage(menu.page_num)
            menu:onNextPage()
            assert.are.equal(menu.page_num, menu.page)
            menu:switchItemTable(nil, menu.item_table, 1)
            assert.are.equal(1, menu.page)
        end)

        it("pages forward through a menu that loads more as it pages", function()
            local menu = menuWith{ title = "Feed", item_table = items(3) }
            local loads = 0
            menu.onNextPage = function(this)
                loads = loads + 1
                for _, item in ipairs(items(40)) do table.insert(this.item_table, item) end
                this:switchItemTable(nil, this.item_table, -1)
                return Menu.onNextPage(this)
            end
            menu._list_page.list:turn(1)
            assert.are.equal(1, loads)
            assert.are.equal(43, #menu._list_page.list.rows)
            assert.are.equal(2, menu.page)
        end)
    end)

    describe("the page's dots", function()
        it("hold the left button's tap and hold, and find in a long list", function()
            local menu = menuWith{ title = "Shortcuts", item_table = items(60), title_bar_left_icon = "plus",
                onLeftButtonTap = function() end, onLeftButtonHold = function() end }
            local texts = {}
            for _, action in ipairs(menu._list_page:actions()) do table.insert(texts, action.text) end
            assert.are.same({ "Add…", "More…", "Find…" }, texts)
            assert.is_not_nil(menu[1].dots_cell)
        end)

        it("open the caller's own menu from its row in the dots' menu, hung from the dots", function()
            local opened = false
            local menu = menuWith{ title = "Results", item_table = items(3), title_bar_left_icon = "appbar.menu",
                onLeftButtonTap = function() opened = true end }
            UIManager:show(menu)
            local cell = menu[1].dots_cell
            menu[1]:onTap(nil, { pos = at(cell.x + 2, cell.y + 2) })
            local dots_menu = menu[1].dots_menu
            assert.is_not_nil(dots_menu)
            local layer = dots_menu.layers[1]
            assert.are.equal(2, #layer.head)
            assert.are.equal("Actions…", layer.item_table[1].text)
            local row = layer:rowRect(1)
            dots_menu:onTap(nil, { pos = at(row.x + math.floor(row.w / 3), row.y + math.floor(row.h / 2)) })
            assert.is_true(opened)
            -- A caller hangs its menu from the old left button: it is the dots now.
            assert.are.equal(cell, menu.title_bar.left_button.image.dimen)
            UIManager:close(menu)
        end)

        it("are not there when the page has no actions", function()
            local menu = menuWith{ title = "Plain", item_table = items(3) }
            assert.are.equal(0, #menu._list_page:actions())
        end)

        it("are on a page made without rows of its own too, holding the head alone", function()
            local page = PageScreen:new{ title = "Contents", back_text = "A book" }
            assert.is_not_nil(page.dots_cell)
            assert.are.same({}, page:dotsRows())
            page:onCloseWidget()
        end)
    end)
end)
