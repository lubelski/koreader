describe("Reader taps with the new interface", function()
    local DocumentRegistry, Event, Geom, ReaderUI, UIManager, Screen, UnifiedInterface
    local readerui, bars, path, links_page
    local W, H

    -- A book with a page of full-width links (page 2) to sections further on.
    local function writeBook()
        local file = os.tmpname() .. ".html"
        local parts = { "<html><body><p>The first page.</p><h2 style='page-break-before: always'>Contents</h2>" }
        for i = 1, 8 do
            table.insert(parts, string.format(
                "<p><a href='#t%d'>Part %d, a long link that runs across the whole width of the page and on</a></p>", i, i))
        end
        table.insert(parts, "<p style='page-break-before: always'>Between.</p>")
        for i = 1, 8 do
            table.insert(parts, string.format("<h2 id='t%d' style='page-break-before: always'>Part %d</h2><p>Text.</p>", i, i))
        end
        table.insert(parts, "</body></html>")
        local f = io.open(file, "w")
        f:write(table.concat(parts))
        f:close()
        return file
    end

    setup(function()
        require("commonrequire")
        disable_plugins()
        DocumentRegistry = require("document/documentregistry")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        ReaderUI = require("apps/reader/readerui")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        Screen = require("device").screen
        W, H = Screen:getWidth(), Screen:getHeight()
        path = writeBook()
        readerui = ReaderUI:new{ dimen = Screen:getSize(), document = DocumentRegistry:openDocument(path) }
        bars = readerui.readingbars
        readerui:paintTo(Screen.bb, 0, 0)
        links_page = 2
    end)

    teardown(function()
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
        readerui:closeDocument()
        readerui:onClose()
        os.remove(path)
    end)

    local function page() return readerui:getCurrentPage() end
    local function tap(x, y)
        readerui:handleEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 } }))
    end
    -- The middle of the first link's line on the page of links.
    local function linkY()
        local link = readerui.document:getPageLinks(true)[1]
        return math.floor((link.start_y + link.end_y) / 2)
    end
    local function rail() return require("ui/designtokens").px(bars.RAIL_W) end
    local function stackSize() return #readerui.link.location_stack end
    local function settle()
        -- Let the reading bars start following the history, as after opening.
        bars.stack_seen, bars.page_seen = stackSize(), page()
    end

    before_each(function()
        UnifiedInterface.setEnabled(true)
        bars:dismiss(true)
        bars.way_back = nil
        readerui.link:onClearLocationStack()
        readerui.rolling:onGotoPage(links_page)
        settle()
    end)

    it("turns forward in the right rail, even on a link", function()
        local y = linkY()
        assert.is_not_nil(readerui.link:getLinkFromGes({ pos = Geom:new{ x = W - math.floor(rail() / 2), y = y, w = 0, h = 0 } }))
        tap(W - math.floor(rail() / 2), y)
        assert.are.equal(links_page + 1, page())
        assert.are.equal(0, stackSize())
        assert.is_nil(bars.bars)
    end)

    it("turns back in the left rail, even on a link", function()
        local y = linkY()
        local x = math.floor(rail() * 3 / 4)
        assert.is_not_nil(readerui.link:getLinkFromGes({ pos = Geom:new{ x = x, y = y, w = 0, h = 0 } }))
        tap(x, y)
        assert.are.equal(links_page - 1, page())
        assert.are.equal(0, stackSize())
    end)

    it("mirrors the rails when page turns are inverted", function()
        readerui.view.inverse_reading_order = true
        tap(W - math.floor(rail() / 2), linkY())
        readerui.view.inverse_reading_order = false
        assert.are.equal(links_page - 1, page())
    end)

    it("follows a link tapped in the middle, brings the bars up with the way back", function()
        tap(math.floor(W / 2), linkY())
        assert.are.equal(1, stackSize())
        assert.is_true(page() > links_page + 1)
        -- The bars come up on the next tick, over the new page.
        UIManager:_checkTasks()
        assert.is_not_nil(bars.bars)
        assert.are.equal(links_page, bars.way_back.page)
        assert.is_not_nil(bars.bars.way_back_rect)
    end)

    it("toggles the bars on a tap in the middle off a link", function()
        readerui.rolling:onGotoPage(1)
        settle()
        tap(math.floor(W / 2), math.floor(H / 2))
        assert.is_not_nil(bars.bars)
        bars.bars:handleEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = math.floor(W / 2), y = math.floor(H / 2), w = 0, h = 0 } }))
        assert.is_nil(bars.bars)
        assert.are.equal(1, page())
    end)

    it("only puts the bars away for a tap on the page while they are up, even in a rail", function()
        readerui.rolling:onGotoPage(1)
        settle()
        bars:show()
        bars.bars:handleEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = W - 5, y = math.floor(H / 2), w = 0, h = 0 } }))
        assert.are.equal(1, page())
        assert.is_nil(bars.bars)
    end)

    it("goes back to the exact page from the way back", function()
        tap(math.floor(W / 2), linkY())
        local jumped_to = page()
        assert.is_true(jumped_to ~= links_page)
        UIManager:_checkTasks()
        local rect = bars.bars.way_back_rect
        bars.bars:handleEvent(Event:new("Gesture", { ges = "tap",
            pos = Geom:new{ x = rect.x + 4, y = rect.y + 4, w = 0, h = 0 } }))
        assert.are.equal(links_page, page())
        assert.is_nil(bars.way_back)
    end)

    it("drops the way back after the set number of page turns", function()
        tap(math.floor(W / 2), linkY())
        UIManager:_checkTasks()
        bars:dismiss(true)
        for i = 1, bars.WAY_BACK_TURNS do
            assert.is_not_nil(bars.way_back, "still there before turn " .. i)
            tap(W - 2, math.floor(H / 2))
        end
        assert.is_nil(bars.way_back)
    end)

    it("leaves the stock zones alone with the new interface off", function()
        UnifiedInterface.setEnabled(false)
        -- In the stock right-hand forward zone, a tap on a link follows it.
        tap(W - math.floor(rail() / 2), linkY())
        assert.are.equal(1, stackSize())
        assert.is_nil(bars.bars)
        assert.is_nil(bars.way_back)
        -- Off a link, the stock zones turn the page.
        readerui.rolling:onGotoPage(1)
        tap(math.floor(W / 2), math.floor(H / 2))
        assert.are.equal(2, page())
        assert.is_nil(bars.bars)
    end)
end)
