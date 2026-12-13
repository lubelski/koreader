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
        assert.are.equal(fm, topWidget())
        fm:onHome()
        assert.are.equal(fm.libraryhome.screen, topWidget())
    end)

    it("puts the ways out after the file browser menu's tabs", function()
        UnifiedInterface.setEnabled(true)
        local fm = startFileBrowser()
        local items = fm.libraryhome:menuItems()
        local ways = WaysOut.items()
        assert.are.equal("Exit KOReader", items[#items].text)
        assert.is_true(items[#items - #ways].separator)
    end)
end)
