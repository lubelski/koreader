describe("The layout mark", function()
    local Blitbuffer, DeveloperMode, Event, Geom, LayoutMark, ReaderUI, UIManager, Screen
    local sample_epub = "spec/front/unit/data/juliet.epub"
    local readerui, plugin, rolling, flipping
    local hold, watch

    setup(function()
        require("commonrequire")
        disable_plugins()
        Blitbuffer = require("ffi/blitbuffer")
        DeveloperMode = require("ui/developermode")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        LayoutMark = require("ui/layoutmark")
        ReaderUI = require("apps/reader/readerui")
        UIManager = require("ui/uimanager")
        Screen = require("device").screen
        readerui = ReaderUI:new{
            dimen = Screen:getSize(),
            document = require("document/documentregistry"):openDocument(sample_epub),
        }
        plugin = readerui.readingbars
        rolling = readerui.rolling
        flipping = readerui.view.flipping
        readerui:paintTo(Screen.bb, 0, 0)
        -- Developer mode's mark without its SSH, standby hold or request watch.
        hold, watch = DeveloperMode.setHold, DeveloperMode.setWatching
        DeveloperMode.setHold, DeveloperMode.setWatching = function() end, function() end
    end)

    teardown(function()
        DeveloperMode.setHold, DeveloperMode.setWatching = hold, watch
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("developer_mode")
        readerui:closeDocument()
        readerui:onClose()
    end)

    local function setState(name)
        rolling.rendering_state = name and rolling.RENDERING_STATE[name] or nil
    end

    after_each(function()
        LayoutMark.fail_for_test = nil
        plugin:closeLayeredMenu()
        plugin:dismiss(true)
        rolling:tearDownRerenderingAutomation()
        setState(nil)
        readerui.highlight.long_hold_reached = nil
        readerui.highlight.select_mode = nil
        G_reader_settings:delSetting("developer_mode")
        G_reader_settings:saveSetting("unified_interface", true)
    end)

    before_each(function()
        G_reader_settings:saveSetting("unified_interface", true)
    end)

    local function tapAt(x, y)
        return Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
    end
    local function tapIn(widget, rect)
        widget:handleEvent(tapAt(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)))
    end
    local function showBars()
        plugin:show()
        return plugin.bars
    end

    -- Ink in the rect where the bars draw the mark's icon, painted on white.
    local function inkInIcon(bars)
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        bb:fill(Blitbuffer.COLOR_WHITE)
        bars:paintTo(bb, 0, 0)
        local cell = bars:layoutMarkCell()
        local w, h = bars.px(24), bars.px(24)
        local x0, y0 = cell.x + math.floor((cell.w - w) / 2), cell.y + math.floor((cell.h - h) / 2)
        local n = 0
        for y = y0, y0 + h - 1 do
            for x = x0, x0 + w - 1 do
                if bb:getPixel(x, y):getColor8().a < 0x80 then n = n + 1 end
            end
        end
        bb:free()
        return n
    end

    local function paintBars(bars)
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
        bb:fill(Blitbuffer.COLOR_WHITE)
        bars:paintTo(bb, 0, 0)
        return bb
    end
    local function same(a, b)
        for y = 0, a:getHeight() - 1 do
            for x = 0, a:getWidth() - 1 do
                if a:getPixel(x, y):getColor8().a ~= b:getPixel(x, y):getColor8().a then return false end
            end
        end
        return true
    end

    it("paints nothing in the corner and shows each step's stock icon in the bar's cell", function()
        local bars = showBars()
        for _, name in ipairs(LayoutMark.STATES) do
            setState(name)
            assert.is_false(flipping:showsRenderingState())
            assert.is_nil(flipping:cornerWidget())
            assert.are.equal(name, bars:layoutState())
            assert.are.equal(flipping.rolling_rendering_state_icons[name], bars:layoutMarkIcon(name).icon)
            assert.is_true(inkInIcon(bars) > 0)
        end
    end)

    it("sits in DEV's cell with developer mode off, and one cell to its right with it on", function()
        local bars = showBars()
        setState("PARTIALLY_RERENDERED")
        local dev = bars.cells.dev
        local cell = bars:layoutMarkCell()
        assert.are.same({ dev.x, dev.y, dev.w, dev.h }, { cell.x, cell.y, cell.w, cell.h })
        G_reader_settings:makeTrue("developer_mode")
        cell = bars:layoutMarkCell()
        assert.are.same({ dev.x + dev.w, dev.y, dev.w, dev.h }, { cell.x, cell.y, cell.w, cell.h })
        -- DEV keeps its own place.
        assert.are.equal(dev, bars.cells.dev)
        assert.is_true(inkInIcon(bars) > 0)
    end)

    it("shows no mark and takes no tap with no step, nor while about to reload", function()
        local bars = showBars()
        for _, value in ipairs({ false, "DO_RELOAD_DOCUMENT" }) do
            setState(value or nil)
            assert.is_nil(bars:layoutState())
            assert.are.equal(0, inkInIcon(bars))
            local cell = bars:layoutMarkCell()
            assert.is_false(bars:hit("layout", Geom:new{ x = cell.x + 1, y = cell.y + 1, w = 0, h = 0 }))
            tapIn(bars, cell)
            assert.is_nil(plugin.layout_box)
            assert.is_false(bars:isActive("layout"))
        end
    end)

    it("repaints the mark's cell, and nothing else, when the step changes with the bars up", function()
        local bars = showBars()
        setState("PARTIALLY_RERENDERED")
        rolling:setupRerenderingAutomation()
        local dirty = {}
        local set_dirty = UIManager.setDirty
        UIManager.setDirty = function(this, widget, mode, region)
            table.insert(dirty, { widget = widget, mode = mode, region = region })
            return set_dirty(this, widget, mode, region)
        end
        rolling._stepRerenderingAutomation(rolling.RENDERING_STATE.FULL_RENDERING_READY)
        UIManager.setDirty = set_dirty
        assert.are.equal("FULL_RENDERING_READY", bars:layoutState())
        assert.are.equal(1, #dirty)
        local cell = bars:layoutMarkCell()
        assert.are.same({ cell.x, cell.y, cell.w, cell.h },
            { dirty[1].region.x, dirty[1].region.y, dirty[1].region.w, dirty[1].region.h })
        assert.are.equal("ui", dirty[1].mode)
    end)

    it("asks for nothing on the page when the step changes with the bars down", function()
        setState("PARTIALLY_RERENDERED")
        rolling:setupRerenderingAutomation()
        local dirty = 0
        local set_dirty = UIManager.setDirty
        UIManager.setDirty = function(this, ...)
            dirty = dirty + 1
            return set_dirty(this, ...)
        end
        rolling._stepRerenderingAutomation(rolling.RENDERING_STATE.FULL_RENDERING_READY)
        UIManager.setDirty = set_dirty
        assert.are.equal(0, dirty)
    end)

    it("opens a box with the step's words and no footer, and closing it leaves the bars as they were", function()
        for _, name in ipairs(LayoutMark.STATES) do
            local bars = showBars()
            setState(name)
            local before = paintBars(bars)
            tapIn(bars, bars:layoutMarkCell())
            local box = plugin.layout_box
            assert.is_not_nil(box)
            assert.is_true(UIManager:isWidgetShown(box))
            assert.is_true(bars:isActive("layout"))
            assert.are.equal("Laying out the book", box.title)
            assert.is_false(box.footer)
            assert.are.equal(0, #box.buttons)
            assert.are.same({ LayoutMark.WORDS[name], LayoutMark.CAVEAT }, box.content.paragraphs)
            -- The bars are up: the box brings no shade of its own.
            assert.is_false(box:bringsShade())
            -- The close mark closes the box only.
            tapIn(box, box.close_rect)
            assert.is_nil(plugin.layout_box)
            assert.is_false(UIManager:isWidgetShown(box))
            assert.is_false(bars:isActive("layout"))
            assert.is_true(UIManager:isWidgetShown(bars))
            local after = paintBars(bars)
            assert.is_true(same(before, after))
            before:free()
            after:free()
            plugin:dismiss(true)
        end
    end)

    it("keeps the step it was opened in while the layout steps on", function()
        local bars = showBars()
        setState("FULL_RENDERING_IN_BACKGROUND")
        tapIn(bars, bars:layoutMarkCell())
        local box = plugin.layout_box
        setState("FULL_RENDERING_READY")
        plugin:onRenderingStateChanged()
        assert.are.equal(LayoutMark.WORDS.FULL_RENDERING_IN_BACKGROUND, box.content.paragraphs[1])
        assert.is_true(bars:isActive("layout"))
        assert.are.equal("FULL_RENDERING_READY", bars:layoutState())
    end)

    it("goes back to the book in one tap on the shade, as the bars' menus do", function()
        local bars = showBars()
        setState("PARTIALLY_RERENDERED")
        tapIn(bars, bars:layoutMarkCell())
        local box = plugin.layout_box
        local page = bars:pageRegion()
        box:handleEvent(tapAt(page.x + 4, page.y + 4))
        assert.is_false(UIManager:isWidgetShown(box))
        fastforward_ui_events()
        assert.is_nil(plugin.bars)
    end)

    it("closes the box with the book", function()
        local bars = showBars()
        setState("RELOADING_DOCUMENT")
        tapIn(bars, bars:layoutMarkCell())
        local box = plugin.layout_box
        plugin:closeLayeredMenu()
        assert.is_false(UIManager:isWidgetShown(box))
        assert.is_nil(plugin.layout_box)
    end)

    it("opens nothing, and the mark goes out again, if the box fails", function()
        local bars = showBars()
        setState("PARTIALLY_RERENDERED")
        LayoutMark.fail_for_test = true
        tapIn(bars, bars:layoutMarkCell())
        assert.is_nil(plugin.layout_box)
        assert.is_false(bars:isActive("layout"))
        assert.is_true(UIManager:isWidgetShown(bars))
    end)

    it("still paints the corner's other three marks", function()
        setState("PARTIALLY_RERENDERED")
        readerui.highlight.long_hold_reached = true
        assert.are.equal(flipping.long_hold_widget, flipping:cornerWidget())
        readerui.highlight.long_hold_reached = nil
        readerui.highlight.select_mode = true
        assert.are.equal(flipping.select_mode_widget, flipping:cornerWidget())
        readerui.highlight.select_mode = nil
        -- Page flipping in a fixed-layout book (stood in for: this book is an EPUB).
        local paging, visible = readerui.paging, readerui.view.flipping_visible
        readerui.paging, readerui.view.flipping_visible = { bookmark_flipping_mode = false }, true
        local widget = flipping:cornerWidget()
        readerui.paging, readerui.view.flipping_visible = paging, visible
        assert.are.equal(flipping.flipping_widget, widget)
    end)

    it("leaves the stock corner icon, and its refresh, with the new interface off", function()
        G_reader_settings:saveSetting("unified_interface", false)
        for _, name in ipairs(LayoutMark.STATES) do
            setState(name)
            assert.is_true(flipping:showsRenderingState())
            assert.are.equal(flipping.rolling_rendering_state_icons[name], flipping:cornerWidget().icon)
        end
        setState("PARTIALLY_RERENDERED")
        rolling:setupRerenderingAutomation()
        local dirty = {}
        local set_dirty = UIManager.setDirty
        UIManager.setDirty = function(this, widget, mode, region)
            table.insert(dirty, { widget = widget, mode = mode, region = region })
            return set_dirty(this, widget, mode, region)
        end
        rolling._stepRerenderingAutomation(rolling.RENDERING_STATE.FULL_RENDERING_READY)
        UIManager.setDirty = set_dirty
        assert.are.equal(1, #dirty)
        assert.are.equal(readerui, dirty[1].widget)
        assert.are.equal("ui", dirty[1].mode)
        assert.are.equal(flipping:getRefreshRegion(), dirty[1].region)
    end)
end)
