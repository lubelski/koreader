describe("Reading bars", function()
    local DocumentRegistry, Event, Geom, ReaderUI, UIManager, Screen
    local sample_epub = "spec/front/unit/data/juliet.epub"
    local readerui, plugin

    setup(function()
        require("commonrequire")
        disable_plugins()
        DocumentRegistry = require("document/documentregistry")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        ReaderUI = require("apps/reader/readerui")
        UIManager = require("ui/uimanager")
        Screen = require("device").screen
        readerui = ReaderUI:new{
            dimen = Screen:getSize(),
            document = DocumentRegistry:openDocument(sample_epub),
        }
        plugin = readerui.readingbars
        -- Lay out the page once, as the first screen paint would.
        readerui:paintTo(Screen.bb, 0, 0)
    end)

    teardown(function()
        G_reader_settings:delSetting("reading_bars_on_tap")
        G_reader_settings:delSetting("unified_interface")
        readerui:closeDocument()
        readerui:onClose()
    end)

    local function tapAt(x, y)
        return Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
    end
    local function tapTopOfPage()
        readerui:handleEvent(tapAt(Screen:getWidth() / 2, Screen:getHeight() / 20))
    end
    local function closeOldScreens()
        readerui.menu:onCloseReaderMenu()
        readerui.config:onCloseConfigMenu()
    end

    after_each(function()
        closeOldScreens()
        plugin:closeLayeredMenu()
        plugin:dismiss(true)
    end)

    it("is loaded, and off by default", function()
        assert.is_not_nil(plugin)
        assert.is_false(plugin.isEnabled())
    end)

    it("leaves the old tap alone while off", function()
        tapTopOfPage()
        assert.is_nil(plugin.bars)
        assert.is_not_nil(readerui.menu.menu_container)
        assert.is_not_nil(readerui.config.config_dialog)
    end)

    it("shows the bars instead of the old screens while on", function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        tapTopOfPage()
        assert.is_not_nil(plugin.bars)
        assert.is_true(UIManager:isWidgetShown(plugin.bars))
        assert.is_nil(readerui.menu.menu_container)
        assert.is_nil(readerui.config.config_dialog)
    end)

    it("hides the bars on a tap on the page", function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        tapTopOfPage()
        local bars = plugin.bars
        bars:handleEvent(tapAt(Screen:getWidth() / 2, Screen:getHeight() / 2))
        assert.is_nil(plugin.bars)
        assert.is_false(UIManager:isWidgetShown(bars))
    end)

    it("opens the Text menu from Aa for a reflowable book, and draws Aa as open until it closes", function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        tapTopOfPage()
        local bars = plugin.bars
        local cell = bars.cells.text
        bars:handleEvent(tapAt(cell.x + cell.w / 2, cell.y + cell.h / 2))
        assert.is_not_nil(plugin.text_menu)
        assert.is_nil(readerui.config.config_dialog)
        assert.is_true(bars:isActive("text"))
        plugin.text_menu:closeAll()
        assert.is_false(bars:isActive("text"))
        assert.is_nil(bars.active.text)
        assert.is_true(UIManager:isWidgetShown(bars))
    end)

    it("opens the reader menu as a layered menu from the dots", function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        tapTopOfPage()
        local cell = plugin.bars.cells.menu
        plugin.bars:handleEvent(tapAt(cell.x + cell.w / 2, cell.y + cell.h / 2))
        assert.is_not_nil(plugin.layered_menu)
        assert.is_true(UIManager:isWidgetShown(plugin.layered_menu))
        assert.is_nil(readerui.menu.menu_container)
        assert.is_true(plugin.bars:isActive("menu"))
        -- One row per tab of the old menu, then the ways out after a separator.
        local ways = #require("ui/waysout").items()
        local rows = plugin.layered_menu.layers[1].item_table
        assert.are.equal(#readerui.menu.tab_item_table + ways, #rows)
        assert.is_true(rows[#rows - ways].separator)
        -- Old code that closes the reader menu closes the layered menu too.
        readerui.menu:onTapCloseMenu()
        assert.is_nil(plugin.layered_menu)
    end)

    it("opens the developer menu from the DEV mark, only while developer mode is on", function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        local DeveloperMode = require("ui/developermode")
        local hold, watch = DeveloperMode.setHold, DeveloperMode.setWatching
        DeveloperMode.setHold, DeveloperMode.setWatching = function() end, function() end
        tapTopOfPage()
        local cell = plugin.bars.cells.dev
        -- Off: no mark, and a tap there opens nothing.
        plugin.bars:handleEvent(tapAt(cell.x + cell.w / 2, cell.y + cell.h / 2))
        assert.is_nil(plugin.developer_menu)
        G_reader_settings:makeTrue("developer_mode")
        plugin.bars:handleEvent(tapAt(cell.x + cell.w / 2, cell.y + cell.h / 2))
        assert.is_not_nil(plugin.developer_menu)
        assert.is_true(UIManager:isWidgetShown(plugin.developer_menu))
        assert.is_true(plugin.bars:isActive("dev"))
        local rows = plugin.developer_menu.layers[1].item_table
        assert.are.equal("Developer mode", rows[#rows].text)
        -- Switching developer mode off there closes the menu.
        plugin.developer_menu:activate(plugin.developer_menu.layers[1], #rows, rows[#rows], { kind = "switch" })
        assert.is_false(DeveloperMode.isEnabled())
        assert.is_nil(plugin.developer_menu)
        G_reader_settings:delSetting("developer_mode")
        DeveloperMode.setHold, DeveloperMode.setWatching = hold, watch
    end)

    it("still opens the old menu on a swipe down", function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        readerui:handleEvent(Event:new("Gesture", {
            ges = "swipe", direction = "south", distance = 100,
            pos = Geom:new{ x = Screen:getWidth() / 2, y = 10, w = 0, h = 0 }, time = require("ui/time").now(),
        }))
        assert.is_not_nil(readerui.menu.menu_container)
    end)

    it("keeps the page count and chapter true when the page moves under the bars", function()
        G_reader_settings:makeTrue("reading_bars_on_tap")
        tapTopOfPage()
        readerui:handleEvent(Event:new("GotoPage", 20))
        assert.are.equal(20, plugin.bars.page)
        assert.truthy(plugin.bars.pages_widget.text:match("^20 / "))
    end)
end)
