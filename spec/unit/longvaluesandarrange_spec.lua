-- Long key-value pages and long sort lists, taken over by pages
-- (ui/widget/pagetakeovers).
describe("Long values and long arrange lists", function()
    local Geom, KeyValuePage, ModalBox, PageScreen, PageTakeovers, SortWidget, UIManager, UnifiedInterface

    setup(function()
        require("commonrequire")
        disable_plugins()
        Geom = require("ui/geometry")
        KeyValuePage = require("ui/widget/keyvaluepage")
        ModalBox = require("ui/widget/modalbox")
        PageScreen = require("ui/widget/pagescreen")
        PageTakeovers = require("ui/widget/pagetakeovers")
        SortWidget = require("ui/widget/sortwidget")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
    end)

    before_each(function()
        UnifiedInterface.setEnabled(true)
    end)

    after_each(function()
        PageTakeovers.fail_for_test = nil
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        -- Close whatever a test left open.
        while UIManager._window_stack[1] do UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget) end
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function pairsOf(n, extra)
        local kv = {}
        for i = 1, n do
            kv[i] = { "Key " .. i, "Value " .. i }
            for k, v in pairs(extra or {}) do kv[i][k] = v end
        end
        return kv
    end
    -- The middle of entry `n` (by its place in kv_pairs) on the page showing.
    local function entryCentre(page, idx)
        local body = page.body
        for i, entries in ipairs(body.pages) do
            for _, e in ipairs(entries) do
                if e.idx == idx then
                    body.list:goToRow(i)
                    local r = body:entryRect(e, body.list:rowRect(i))
                    return r.x + 60, r.y + math.floor(r.h / 2), e, r
                end
            end
        end
        error("no entry " .. idx)
    end
    local function tapEntry(page, idx)
        local x, y = entryCentre(page, idx)
        page:onTap(nil, { pos = at(x, y) })
    end

    describe("a key-value page", function()
        it("is the stock page while the new interface is off", function()
            UnifiedInterface.setEnabled(false)
            local kvp = KeyValuePage:new{ title = "Statistics", kv_pairs = pairsOf(30) }
            assert.are.equal(KeyValuePage, getmetatable(kvp))
        end)

        it("stays a box when short and plain, and becomes a page when long", function()
            assert.are.equal(ModalBox, getmetatable(KeyValuePage:new{ title = "Short", kv_pairs = pairsOf(3) }))
            local kvp = KeyValuePage:new{ title = "Long", kv_pairs = pairsOf(30) }
            assert.are.equal(PageScreen, getmetatable(kvp))
            assert.are.equal("Long", kvp.title)
        end)

        it("becomes a page when its rows can be tapped, however few", function()
            local kvp = KeyValuePage:new{ title = "Time range", kv_pairs = pairsOf(3, { callback = function() end }) }
            assert.are.equal(PageScreen, getmetatable(kvp))
        end)

        it("falls back to the stock page, and logs, when the page fails", function()
            PageTakeovers.fail_for_test = true
            local kvp = KeyValuePage:new{ title = "Long", kv_pairs = pairsOf(30) }
            assert.are.equal(KeyValuePage, getmetatable(kvp))
            assert.is_not_nil(kvp.title_bar)
            assert.are.equal("Long", kvp.title)
        end)

        it("leaves stock what asks to stay, has a title icon, or has no rows", function()
            assert.are.equal(KeyValuePage, getmetatable(KeyValuePage:new{ title = "Info", keep_stock = true,
                kv_pairs = pairsOf(30) }))
            assert.are.equal(KeyValuePage, getmetatable(KeyValuePage:new{ title = "x", title_bar_left_icon = "plus",
                kv_pairs = pairsOf(30) }))
            assert.are.equal(KeyValuePage, getmetatable(KeyValuePage:new{ title = "Empty", kv_pairs = {} }))
        end)

        it("pages its entries without splitting one, and a swipe turns the page", function()
            local kvp = KeyValuePage:new{ title = "Long", kv_pairs = pairsOf(60) }
            UIManager:show(kvp)
            local body = kvp.body
            assert.is_true(#body.pages > 1)
            local count = 0
            for _, entries in ipairs(body.pages) do
                local last = entries[#entries]
                assert.is_true(last.y + last.h <= body.list:rowRect(body.list.first).h)
                count = count + #entries
            end
            assert.are.equal(60, count)
            kvp:onSwipe(nil, { direction = "north", pos = at(100, 300) })
            assert.are.equal(2, body.list.first)
        end)

        it("puts a value too wide beside its key on a second line, and shows a cut one whole on a tap", function()
            local long = string.rep("a long value ", 6)
            local longest = string.rep("a much longer value ", 30)
            local kvp = KeyValuePage:new{ title = "Gestures", kv_pairs = {
                { "Short", "1" }, { "Left edge down", long }, { "Right edge down", longest },
                { "Key", "Value" }, "----", { "After", "the separator" },
            } }
            UIManager:show(kvp)
            local entries = kvp.body.pages[1]
            assert.is_false(entries[1].two_lines)
            assert.is_true(entries[2].two_lines)
            assert.is_false(entries[2].truncated)
            assert.is_true(entries[2].h > entries[1].h)
            assert.is_true(entries[3].truncated)
            assert.is_true(entries[4].separator) -- the "----" string is a separator under the entry before it
            tapEntry(kvp, 3)
            -- The whole value opens in the text viewer, which is itself a page while the new
            -- interface is on (ui/widget/texttakeovers).
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            -- The stock text viewer, or the page it becomes with the new interface on.
            assert.are_not.equal(kvp, top)
            assert.are.equal("Right edge down", top.title)
            UIManager:close(top)
        end)

        it("makes the keys the stock page left bold headings, as the gestures overview does", function()
            local entries = PageTakeovers.Values.new{ kv_pairs = {
                { "Tap corner", " " }, { "Top left", "Toggle bookmark", key_bold = false },
                { "Top right", "Toggle page flipping", key_bold = false },
            } }:entries()
            assert.is_true(entries[1].heading)
            assert.is_false(entries[2].heading)
            assert.are.equal("", entries[1].value)
        end)

        it("gives a row's callback the page and the row, as the stock page did", function()
            local got_page, got_item
            local kv = pairsOf(20)
            kv[5].callback = function(page, item) got_page, got_item = page, item end
            local kvp = KeyValuePage:new{ title = "Books", kv_pairs = kv }
            UIManager:show(kvp)
            tapEntry(kvp, 5)
            assert.are.equal(kvp, got_page)
            assert.are.equal(5, got_item.kv_pairs_idx)
            assert.are.equal("Key 5", got_item.key)
            assert.are.equal("Value 5", got_item.value)
            assert.is_nil(kvp.body.lit) -- lit at the tap, cleared after
        end)

        it("runs a row's hold action from its dots and from a long press, and removes a row as asked", function()
            local held = 0
            local kv = pairsOf(20)
            for i = 1, 20 do
                kv[i].callback = function() end
                kv[i].hold_callback = function(page, item)
                    held = held + 1
                    page:removeKeyValueItem(item)
                end
            end
            local kvp = KeyValuePage:new{ title = "Books", kv_pairs = kv }
            UIManager:show(kvp)
            local e, r = select(3, entryCentre(kvp, 2))
            local dots = kvp.body:dotsRect(e, kvp.body.list:rowRect(kvp.body.list.first))
            assert.are.equal(r.y, dots.y)
            kvp:onTap(nil, { pos = at(dots.x + math.floor(dots.w / 2), dots.y + math.floor(dots.h / 2)) })
            assert.are.equal(1, held)
            assert.are.equal(19, #kvp.kv_pairs)
            assert.are.equal("Key 3", kvp.kv_pairs[2][1])
            local x, y = entryCentre(kvp, 2)
            kvp:onHold(nil, { pos = at(x, y) })
            kvp:onHoldRelease(nil, { pos = at(x, y) })
            assert.are.equal(2, held)
            assert.are.equal(18, #kvp.kv_pairs)
        end)

        it("goes back with its close callback, or to the page a return names", function()
            local closed, returned = 0, 0
            local first = KeyValuePage:new{ title = "Time range statistics", kv_pairs = pairsOf(3, { callback = function() end }),
                close_callback = function() closed = closed + 1 end }
            UIManager:show(first)
            UIManager:close(first) -- as the statistics' callbacks do, before opening the next page
            local second = KeyValuePage:new{ title = "Books by week", kv_pairs = pairsOf(30),
                callback_return = function() returned = returned + 1; UIManager:show(first) end,
                close_callback = function() closed = closed + 1 end }
            assert.are.equal("Time range statistics", second.back_text)
            UIManager:show(second)
            second:onTap(nil, { pos = at(second.back_cell.x + 5, second.back_cell.y + 5) })
            assert.are.equal(1, returned)
            assert.are.equal(0, closed)
            assert.is_false(UIManager:isWidgetShown(second))
            -- The first page, shown again after it was closed, is whole again.
            assert.is_true(UIManager:isWidgetShown(first))
            assert.is_not_nil(first.chevron)
            first:paintTo(require("device").screen.bb)
            first:onTap(nil, { pos = at(first.back_cell.x + 5, first.back_cell.y + 5) })
            assert.are.equal(1, closed)
        end)
    end)

    describe("a sort list", function()
        local function items(n)
            local t = {}
            for i = 1, n do t[i] = { text = "Item " .. i } end
            return t
        end

        it("is the stock screen while the new interface is off", function()
            UnifiedInterface.setEnabled(false)
            assert.are.equal(SortWidget, getmetatable(SortWidget:new{ title = "Arrange", item_table = items(20) }))
        end)

        it("is the arrange box when short and a page when long", function()
            assert.are.equal(ModalBox, getmetatable(SortWidget:new{ title = "Arrange", item_table = items(4) }))
            assert.are.equal(PageScreen, getmetatable(SortWidget:new{ title = "Arrange", item_table = items(20) }))
        end)

        it("falls back to the stock screen when the page fails", function()
            PageTakeovers.fail_for_test = true
            assert.are.equal(SortWidget, getmetatable(SortWidget:new{ title = "Arrange", item_table = items(20) }))
        end)

        it("leaves stock a list that toggles its items or is a pick, short or long", function()
            local toggles = items(4)
            toggles[1].checked_func = function() return true end
            assert.are.equal(SortWidget, getmetatable(SortWidget:new{ title = "Dictionaries", item_table = toggles }))
            toggles = items(20)
            toggles[1].checked_func = function() return true end
            assert.are.equal(SortWidget, getmetatable(SortWidget:new{ title = "Dictionaries", item_table = toggles }))
            assert.are.equal(SortWidget, getmetatable(SortWidget:new{ title = "Move to", item_table = items(20),
                sort_disabled = true }))
        end)

        it("applies each move at once, in order, and follows a move off the page", function()
            local saved, given = 0, nil
            local list = items(30)
            local sort
            sort = SortWidget:new{ title = "Arrange", item_table = list,
                callback = function(this) saved = saved + 1; given = this end }
            UIManager:show(sort)
            local body = sort.body
            body:move(2, 1)
            assert.are.equal("Item 2", list[1].text)
            assert.are.equal(1, saved)
            assert.are.equal(sort, given)
            body:move(1, 2)
            assert.are.equal("Item 1", list[1].text)
            assert.are.equal(2, saved)
            -- Down from the last row of the first page: the page turns to follow it.
            local per_page = body.list.per_page
            body:move(per_page, per_page + 1)
            assert.are.equal("Item " .. per_page, list[per_page + 1].text)
            assert.are.equal(per_page + 1, body.list.first)
            assert.are.equal(per_page + 1, body.moved)
        end)

        it("moves by a tap on a row's up or down, and the way back leaves the page", function()
            local list = items(20)
            local sort = SortWidget:new{ title = "Arrange", item_table = list, callback = function() end }
            UIManager:show(sort)
            local a = PageTakeovers.D.arrange
            local px = require("ui/designtokens").px
            local r = sort.body.list:rowRect(3)
            sort:onTap(nil, { pos = at(px(a.up_x) + px(a.arrow_w) / 2, r.y + math.floor(r.h / 2)) })
            assert.are.equal("Item 3", list[2].text)
            sort:onTap(nil, { pos = at(px(a.down_x) + px(a.arrow_w) / 2, r.y + math.floor(r.h / 2)) })
            assert.are.equal("Item 2", list[4].text) -- row 3 then held Item 2: down took it to row 4
            assert.are.equal("Item 4", list[3].text)
            sort:onTap(nil, { pos = at(sort.back_cell.x + 5, sort.back_cell.y + 5) })
            assert.is_false(UIManager:isWidgetShown(sort))
        end)
    end)
end)
