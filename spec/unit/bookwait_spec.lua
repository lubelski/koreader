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
end)
