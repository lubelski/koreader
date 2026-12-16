describe("Library home", function()
    local FileManager, FileManagerLibraryHome, UIManager, UnifiedInterface, WaysOut
    local home_dir = "spec/front/unit/data"

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        FileManager = require("apps/filemanager/filemanager")
        FileManagerLibraryHome = require("apps/filemanager/filemanagerlibraryhome")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        WaysOut = require("ui/waysout")
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
    end)

    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end

    local function startFileBrowser()
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        return FileManager.instance
    end

    after_each(function()
        FileManagerLibraryHome.fail_for_test = nil
        if FileManager.instance then
            FileManager.instance.libraryhome:close()
            FileManager.instance:onClose()
        end
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    describe("the switch", function()
        it("is off by default", function()
            assert.is_false(UnifiedInterface.isEnabled())
        end)
        it("honours the reading bars' old switch until the new one is set", function()
            G_reader_settings:makeTrue("reading_bars_on_tap")
            assert.is_true(UnifiedInterface.isEnabled())
            G_reader_settings:saveSetting("unified_interface", false)
            assert.is_false(UnifiedInterface.isEnabled())
        end)
        it("keeps both keys in step", function()
            UnifiedInterface.setEnabled(true)
            assert.is_true(G_reader_settings:isTrue("unified_interface"))
            assert.is_true(G_reader_settings:isTrue("reading_bars_on_tap"))
        end)
        it("falls back and logs when a step fails", function()
            local result = UnifiedInterface.try("a test", function() error("boom") end, function() return "old" end)
            assert.are.equal("old", result)
        end)
    end)

    it("does not appear when the new interface is off", function()
        local fm = startFileBrowser()
        assert.is_nil(fm.libraryhome.screen)
        assert.are.equal(fm, topWidget())
    end)

    it("appears over the file browser when the new interface is on", function()
        UnifiedInterface.setEnabled(true)
        local fm = startFileBrowser()
        assert.is_not_nil(fm.libraryhome.screen)
        assert.are.equal(fm.libraryhome.screen, topWidget())
    end)

    it("leaves the old file browser when it fails", function()
        UnifiedInterface.setEnabled(true)
        FileManagerLibraryHome.fail_for_test = true
        local fm = startFileBrowser()
        assert.is_nil(fm.libraryhome.screen)
        assert.are.equal(fm, topWidget())
    end)

    it("comes back from the file browser's house icon", function()
        UnifiedInterface.setEnabled(true)
        local fm = startFileBrowser()
        fm.libraryhome:openRow("folders")
        -- Files is the house page over the file browser (spec/unit/filespage_spec.lua).
        assert.are.equal(fm.libraryhome.files.screen, topWidget())
        fm:onHome()
        assert.are.equal(fm.libraryhome.screen, topWidget())
        assert.is_false(fm.libraryhome.files:isShown())
    end)

    it("is called Home, with search, the sun, the dots, a battery and a clock in a bar with no shadow", function()
        UnifiedInterface.setEnabled(true)
        local fm = startFileBrowser()
        local bar = fm.libraryhome.screen.top_bar
        assert.are.equal("Home", bar.title)
        assert.is_true(bar.cells.search.x + bar.cells.search.w <= bar.cells.light.x)
        assert.is_true(bar.cells.light.x + bar.cells.light.w <= bar.cells.dots.x)
        local region = bar:statusRegion()
        assert.is_true(bar.cells.dots.x + bar.cells.dots.w <= region.x)
        local LibraryTopBar = require("ui/widget/librarytopbar")
        assert.are.equal(LibraryTopBar.lineBottom(), LibraryTopBar.height())
    end)

    it("opens the light popover from the sun, and marks the sun while it is open", function()
        UnifiedInterface.setEnabled(true)
        local fm = startFileBrowser()
        local screen = fm.libraryhome.screen
        local cell = screen.top_bar.cells.light
        local Geom = require("ui/geometry")
        screen:onTap(nil, { pos = Geom:new{ x = cell.x + 5, y = cell.y + 5, w = 0, h = 0 } })
        local popover = fm.libraryhome.light_popover
        assert.is_not_nil(popover)
        assert.are.equal(popover, topWidget())
        assert.is_true(screen.top_bar.active.light)
        local rows = popover.layers[1].item_table
        assert.are.equal("Screen appearance", popover.title)
        assert.are.equal("Screen light", rows[1].text)
        assert.are.equal("Night mode", rows[#rows].text)
        popover:closeAll()
        assert.is_nil(fm.libraryhome.light_popover)
        assert.is_nil(screen.top_bar.active.light)
    end)

    it("puts the ways out in System's layer, with no Settings or Tools row: both are Home's", function()
        UnifiedInterface.setEnabled(true)
        local fm = startFileBrowser()
        local items = fm.libraryhome:menuItems()
        local system
        for _, item in ipairs(items) do
            assert.are_not.equal("Settings", item.text)
            assert.are_not.equal("Tools", item.text)
            if item.text == "System" then system = item.sub_item_table end
        end
        assert.is_not_nil(system)
        local texts = {}
        for _, row in ipairs(system) do texts[row.text] = true end
        assert.is_true(texts["Exit KOReader"])
        if WaysOut.rows().sleep then assert.is_true(texts["Sleep"]) end
    end)
end)
