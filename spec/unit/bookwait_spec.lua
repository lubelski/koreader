describe("Book wait", function()
    local BookWait, ReaderUI, UIManager, UnifiedInterface
    local sample_epub = "spec/front/unit/data/juliet.epub"

    setup(function()
        require("commonrequire")
        disable_plugins()
        BookWait = require("ui/bookwait")
        ReaderUI = require("apps/reader/readerui")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
    end)

    after_each(function()
        BookWait.finish()
        BookWait.THRESHOLD_SECONDS = 1
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    it("does nothing while the new interface is off", function()
        BookWait.begin("opening", { file = sample_epub, title = "A book" })
        assert.is_false(BookWait.isActive())
        assert.is_false(BookWait.progress(0.5))
    end)

    it("takes the engine's progress, drawing nothing before the threshold", function()
        UnifiedInterface.setEnabled(true)
        BookWait.begin("opening", { file = sample_epub, title = "A book" })
        local painted = false
        BookWait.on_painted = function() painted = true end
        assert.is_true(BookWait.progress(0.1))
        assert.is_false(painted)
        assert.is_false(BookWait.finish())
        BookWait.on_painted = nil
    end)

    it("draws the wait screen once the threshold has passed", function()
        UnifiedInterface.setEnabled(true)
        BookWait.THRESHOLD_SECONDS = 0
        BookWait.begin("opening", { file = sample_epub, title = "A book", authors = "An author" })
        local painted
        BookWait.on_painted = function(kind) painted = kind end
        assert.is_true(BookWait.progress(0.2))
        assert.are.equal("opening", painted)
        assert.is_true(BookWait.progress(0.6))
        assert.is_true(BookWait.finish())
        BookWait.on_painted = nil
    end)

    it("keeps a window open while a book opens, without the old notice box", function()
        UnifiedInterface.setEnabled(true)
        local shown = {}
        local show, nextTick = UIManager.show, UIManager.nextTick
        UIManager.show = function(_, widget) table.insert(shown, widget) end
        UIManager.nextTick = function() end
        ReaderUI:showReaderCoroutine(sample_epub, nil, false)
        UIManager.show, UIManager.nextTick = show, nextTick
        assert.are.equal(1, #shown)
        assert.is_true(shown[1].invisible) -- a window, so the event loop does not quit
        assert.is_true(BookWait.isActive())
    end)

    it("shows the old notice box while the new interface is off", function()
        local shown = {}
        local show, nextTick = UIManager.show, UIManager.nextTick
        UIManager.show = function(_, widget) table.insert(shown, widget) end
        UIManager.nextTick = function() end
        ReaderUI:showReaderCoroutine(sample_epub, nil, false)
        UIManager.show, UIManager.nextTick = show, nextTick
        assert.are.equal(1, #shown)
        assert.is_falsy(shown[1].invisible)
    end)

    describe("its mark", function()
        local Blitbuffer, Screen
        setup(function()
            Blitbuffer = require("ffi/blitbuffer")
            Screen = require("device").screen
        end)
        after_each(function() BookWait.FILL_FROM = "left" end)

        -- How far the fill reaches along the mark's middle row: { first, last } ink column.
        local function fillSpan(fraction)
            local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
            bb:fill(Blitbuffer.COLOR_WHITE)
            local r = BookWait.paintMark(fraction, bb)
            local y = r.y + math.floor(r.h / 2)
            local first, last
            for x = r.x + 2, r.x + r.w - 3 do -- inside the border
                if bb:getPixel(x, y):getColor8().a < 128 then
                    first = first or x
                    last = x
                end
            end
            bb:free()
            return first, last, r
        end

        it("is an open rectangle that fills from the left by default", function()
            assert.is_nil((fillSpan(0)))
            local first, last, r = fillSpan(0.5)
            assert.is_true(first < r.x + r.w / 4)
            assert.is_true(last < r.x + r.w * 3 / 4)
        end)

        it("fills from the right when set to", function()
            BookWait.FILL_FROM = "right"
            local first, last, r = fillSpan(0.5)
            assert.is_true(first > r.x + r.w / 4)
            assert.is_true(last > r.x + r.w * 3 / 4)
        end)
    end)

    it("reads a book's place as last saved, and knows none for a book never opened", function()
        local BookList = require("ui/widget/booklist")
        local file = "/nonexistent/never-opened.epub"
        assert.is_nil(BookWait.savedPosition(file))
        BookList.book_info_cache[file] = { been_opened = true, status = "reading", percent_finished = 0.5, pages = 200 }
        assert.are.same({ page = 100, total = 200 }, BookWait.savedPosition(file))
        BookList.book_info_cache[file] = nil
    end)
end)
