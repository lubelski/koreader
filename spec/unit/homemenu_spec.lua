-- Home's dots' menu, put in order (FileManagerLibraryHome:menuItems): Search, Bookmark
-- browser, Tools, a thick line, System, Sleep. Every row the menu and More held before
-- is accounted for here: where it is now, or why it is gone.
describe("Home's dots' menu", function()
    local FileManager, FileManagerLibraryHome, SettingsPage, UIManager, UnifiedInterface, WaysOut
    local home_dir = "spec/front/unit/data"
    local fm

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        FileManager = require("apps/filemanager/filemanager")
        FileManagerLibraryHome = require("apps/filemanager/filemanagerlibraryhome")
        SettingsPage = require("ui/settingspage")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        WaysOut = require("ui/waysout")
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
    end)

    before_each(function()
        UnifiedInterface.setEnabled(true)
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        fm = FileManager.instance
        fm.menu:setUpdateItemTable()
    end)

    after_each(function()
        SettingsPage.fail_for_test = nil
        local lh = fm.libraryhome
        if lh.layered_menu then lh.layered_menu:closeAll() end
        lh:close()
        fm:onClose()
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function tab(id)
        for _, t in ipairs(fm.menu.tab_item_table) do
            if t.id == id then return t end
        end
    end

    local function entry(t, id)
        for _, e in ipairs(t or {}) do
            if e.id == id then return e end
        end
    end

    local function named(items, text)
        for i, item in ipairs(items) do
            if item.text == text then return item, i end
        end
    end

    local function texts(items)
        local out = {}
        for i, item in ipairs(items) do out[i] = item.text end
        return out
    end

    local function system(items) return named(items, "System").sub_item_table end

    it("is Search, Bookmark browser, Tools, a thick line, System, then Sleep where the device sleeps", function()
        local items = fm.libraryhome:menuItems()
        local want = { "Search", "Bookmark browser", "Tools", "System" }
        if WaysOut.rows().sleep then table.insert(want, "Sleep") end
        assert.are.same(want, texts(items))
        assert.is_falsy(items[1].separator)
        assert.is_falsy(items[2].separator)
        assert.is_true(items[3].separator)
        assert.is_falsy(items[4].separator)
        -- Search, Tools and System go deeper; Bookmark browser and Sleep act.
        assert.is_not_nil(items[1].sub_item_table)
        assert.is_not_nil(items[3].sub_item_table)
        assert.is_not_nil(items[4].sub_item_table)
    end)

    it("holds System's rows in order: USB storage, Update, Help, a thick line, Restart, Exit, Power off, Reboot", function()
        local rows = system(fm.libraryhome:menuItems())
        local ways = WaysOut.rows()
        local more = tab("main")
        local exit_menu = entry(more, "exit_menu")
        local want = {}
        if ways.usb then table.insert(want, ways.usb.text) end
        if entry(more, "ota_update") then table.insert(want, entry(more, "ota_update").text) end
        if entry(more, "help") then table.insert(want, entry(more, "help").text) end
        local before_line = #want
        if ways.restart then table.insert(want, ways.restart.text) end
        table.insert(want, ways.exit.text)
        for _, id in ipairs({ "poweroff", "reboot", "start_bq" }) do
            local e = entry(exit_menu and exit_menu.sub_item_table, id)
            if e then table.insert(want, e.text) end
        end
        assert.are.same(want, texts(rows))
        for i, row in ipairs(rows) do
            assert.are.equal(i == before_line and true or nil, row.separator or nil, row.text)
        end
    end)

    it("moves stock's own rows, not rewritten: the same callbacks and layers", function()
        local items = fm.libraryhome:menuItems()
        local rows = system(items)
        local more = tab("main")
        local bookmarks = entry(more, "bookmark_browser")
        assert.are.equal(bookmarks.callback, named(items, "Bookmark browser").callback)
        -- The copy drops More's thick line under it; More keeps it.
        assert.is_falsy(named(items, "Bookmark browser").separator)
        assert.is_true(bookmarks.separator)
        for _, id in ipairs({ "ota_update", "help" }) do
            local stock = entry(more, id)
            if stock then
                local row = named(rows, stock.text)
                assert.is_not_nil(row, id)
                assert.are.equal(stock.sub_item_table, row.sub_item_table)
                assert.are.equal(stock.callback, row.callback)
            end
        end
        local exit_menu = entry(more, "exit_menu")
        for _, id in ipairs({ "poweroff", "reboot" }) do
            local stock = entry(exit_menu and exit_menu.sub_item_table, id)
            if stock then
                local row = named(rows, stock.text)
                assert.are.equal(stock.callback, row.callback)
                assert.are.equal(stock.keep_menu_open, row.keep_menu_open)
            end
        end
        -- Tools and Search are the tabs themselves.
        assert.are.equal(tab("tools"), named(items, "Tools").sub_item_table)
    end)

    it("accounts for every row the menu and More held before", function()
        local items = fm.libraryhome:menuItems()
        local rows = system(items)
        -- The old menu's rows: the file browser menu's tabs, then the ways out.
        local tabs_now = {
            filemanager_settings = "the Settings page", setting = "the Settings page",
            tools = "Tools", search = "Search", reader = "dropped: the book at the top of Home",
            main = "dropped: More, its rows below", plus_menu = "not a row",
        }
        for _, t in ipairs(fm.menu.tab_item_table) do
            assert.is_not_nil(tabs_now[t.id], "a tab no one placed: " .. tostring(t.id))
        end
        assert.is_nil(named(items, "Last book"))
        assert.is_nil(named(items, "More"))
        assert.is_nil(named(items, "Display"))
        assert.is_nil(named(items, "Settings"))
        -- The ways out: Sleep last, the rest in System.
        local ways = WaysOut.rows()
        if ways.sleep then assert.are.equal(ways.sleep.text, items[#items].text) end
        for _, name in ipairs({ "usb", "restart", "exit" }) do
            if ways[name] then assert.is_not_nil(named(rows, ways[name].text), name) end
        end
        -- More's rows: each is named in MORE_ROWS, and those kept are where it says.
        for _, e in ipairs(tab("main")) do
            local where = FileManagerLibraryHome.MORE_ROWS[e.id]
            assert.is_not_nil(where, "a row of More no one placed: " .. tostring(e.id))
            if where:find("^dropped") then
                assert.is_nil(named(items, e.text), e.id)
                assert.is_nil(named(rows, e.text), e.id)
            elseif where == "System" then
                assert.is_not_nil(named(rows, e.text), e.id)
            elseif e.id == "bookmark_browser" then
                assert.are.equal(2, select(2, named(items, e.text)))
            end
        end
        -- More > Exit: Restart and Exit are the ways out's; Sleep is Home's last row;
        -- Power off, Reboot and start_bq are in System as stock has them.
        local exit_menu = entry(tab("main"), "exit_menu")
        for _, e in ipairs(exit_menu and exit_menu.sub_item_table or {}) do
            if e.id == "sleep" then
                assert.is_not_nil(named(items, "Sleep"))
            elseif e.id == "restart_koreader" then
                assert.is_not_nil(named(rows, ways.restart.text))
            elseif e.id == "exit" then
                assert.is_not_nil(named(rows, ways.exit.text))
            else
                assert.is_not_nil(named(rows, e.text), e.id)
            end
        end
    end)

    it("puts a row a plug-in adds to More in System, after Help", function()
        local more = tab("main")
        local plugin = { id = "a_plugins_row", text = "A plug-in's row", callback = function() end }
        table.insert(more, plugin)
        local ok, err = pcall(function()
            local rows = system(fm.libraryhome:menuItems())
            local row, i = named(rows, "A plug-in's row")
            assert.is_not_nil(row)
            assert.are.equal(plugin.callback, row.callback)
            local _, help_i = named(rows, entry(more, "help").text)
            assert.are.equal(help_i + 1, i)
            assert.is_true(row.separator) -- the thick line now comes after it
        end)
        table.remove(more)
        if not ok then error(err, 0) end
    end)

    it("leaves the file browser's own menu as it was", function()
        local more = tab("main")
        local before = {}
        for i, e in ipairs(more) do before[i] = { e.id, e.separator } end
        fm.libraryhome:menuItems()
        for i, e in ipairs(more) do assert.are.same(before[i], { e.id, e.separator }) end
    end)

    it("puts Display and the stock Settings first again when the Settings page cannot be built", function()
        SettingsPage.fail_for_test = true
        local items = fm.libraryhome:menuItems()
        local want = { "Display", "Settings", "Search", "Bookmark browser", "Tools", "System" }
        if WaysOut.rows().sleep then table.insert(want, "Sleep") end
        assert.are.same(want, texts(items))
        assert.are.equal("Lists", items[1].sub_item_table[1].text)
    end)

    it("opens from Home's dots with System as a layer", function()
        local screen = fm.libraryhome.screen
        fm.libraryhome:showMenu(screen.top_bar.cells.dots)
        local menu = fm.libraryhome.layered_menu
        local layer = menu.layers[1]
        local _, i = named(layer.item_table, "System")
        menu:openSubLayer(layer, i, layer.item_table[i])
        assert.are.equal(2, #menu.layers)
        assert.are.equal("System", menu.layers[2].title)
        menu:closeAll()
        UIManager:nextTick(function() end)
    end)
end)
