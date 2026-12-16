describe("Settings page", function()
    local FileManager, UIManager, UnifiedInterface
    local SettingsPage, SettingsModel, SettingsSort, SettingsRow, Geom, Device, px
    local home_dir = "spec/front/unit/data"
    -- The plug-ins add rows to the menus, so this spec loads them; it puts back what they
    -- change for the specs that run after it in the same process.
    local saved_path, saved_cpath, saved_loaded

    setup(function()
        saved_path, saved_cpath = package.path, package.cpath
        saved_loaded = {}
        for name in pairs(package.loaded) do saved_loaded[name] = true end
        require("commonrequire")
        require("document/canvascontext"):init(require("device"))
        FileManager = require("apps/filemanager/filemanager")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
        SettingsPage = require("ui/settingspage")
        SettingsModel = require("ui/settingsmodel")
        SettingsSort = require("ui/settingssort")
        SettingsRow = require("ui/widget/settingsrow")
        Geom = require("ui/geometry")
        Device = require("device")
        px = require("ui/designtokens").px
        G_reader_settings:saveSetting("home_dir", home_dir)
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
        local ok, manager = pcall(require, "bookinfomanager")
        if ok and manager and manager.closeDbConnection then manager:closeDbConnection() end
        -- The modules the plug-ins brought, found on the paths they added.
        local added = {}
        local before = {}
        for entry in saved_path:gmatch("[^;]+") do before[entry] = true end
        for entry in package.path:gmatch("[^;]+") do
            if not before[entry] then table.insert(added, entry) end
        end
        local added_path = table.concat(added, ";")
        for name in pairs(package.loaded) do
            if not saved_loaded[name] and added_path ~= "" and package.searchpath(name, added_path) then
                package.loaded[name] = nil
            end
        end
        package.path, package.cpath = saved_path, saved_cpath
    end)

    local function topWidget()
        local stack = UIManager._window_stack
        return stack[#stack] and stack[#stack].widget
    end

    local function startHome()
        UnifiedInterface.setEnabled(true)
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        return FileManager.instance
    end

    local function texts(items)
        local out = {}
        for i, item in ipairs(items) do out[i] = SettingsModel.labelOf(item) end
        return out
    end

    local function itemNamed(items, text)
        for _, item in ipairs(items) do
            if SettingsModel.labelOf(item) == text then return item end
        end
    end

    local function tapAt(page, x, y)
        page:onTap(nil, { pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
    end

    -- Tap row `i` of a page of rows, a third of the way across it.
    local function tapRow(rows_page, i)
        local rect = rows_page.list:rowRect(i)
        tapAt(rows_page.page, rect.x + math.floor(rect.w / 3), rect.y + math.floor(rect.h / 2))
    end

    local function rowIndex(rows_page, address)
        for i, row in ipairs(rows_page.rows) do
            if row.node.address == address then return i end
        end
    end

    -- The Settings page, from Home's Settings row.
    local function openPage(fm)
        fm.libraryhome:openRow("settings")
        return fm.libraryhome.settings_page
    end

    local function openSection(settings, id)
        for i, entry in ipairs(settings.entries) do
            if entry.section.id == id then
                settings:openSection(i)
                return settings.section_page
            end
        end
    end

    local function entryOf(settings, id)
        for _, entry in ipairs(settings.entries) do
            if entry.section.id == id then return entry end
        end
    end

    local function closeAll()
        for _ = 1, 20 do
            local top = topWidget()
            local fm = FileManager.instance
            if not top or top == fm or (fm and top == fm.libraryhome.screen) then break end
            UIManager:close(top)
        end
    end

    after_each(function()
        SettingsPage.fail_for_test = nil
        SettingsPage.fail_place_for_test = nil
        closeAll()
        if FileManager.instance then
            FileManager.instance.libraryhome:close()
            FileManager.instance:onClose()
        end
        for _, key in ipairs({ "unified_interface", "reading_bars_on_tap", "list_paging", "back_to_exit", "reverse_collate" }) do
            G_reader_settings:delSetting(key)
        end
        fastforward_ui_events()
    end)

    describe("Home's menu", function()
        it("is Search, Bookmark browser, Help, System, with no thick line: Tools and Settings are on Home", function()
            local fm = startHome()
            local items = fm.libraryhome:menuItems()
            assert.are.same({ "Search", "Bookmark browser", "Help", "System" }, texts(items))
            for _, item in ipairs(items) do assert.is_falsy(item.separator) end
            assert.is_nil(itemNamed(items, "Settings"))
            assert.is_nil(itemNamed(items, "Tools"))
        end)

        it("leaves Search all its rows but its Settings, and the stock Search tab as it was", function()
            local fm = startHome()
            local search = itemNamed(fm.libraryhome:menuItems(), "Search").sub_item_table
            local stock
            for _, tab in ipairs(fm.menu.tab_item_table) do
                if tab.id == "search" then stock = tab end
            end
            assert.are.equal(#stock - 1, #search)
            for _, entry in ipairs(search) do assert.are_not.equal("search_settings", entry.id) end
            local found = false
            for _, entry in ipairs(stock) do
                if entry.id == "search_settings" then found = true end
            end
            assert.is_true(found)
        end)

        it("leaves the Settings page to Home's Settings row, which opens it over Home, with a bare chevron", function()
            local fm = startHome()
            local settings = openPage(fm)
            assert.is_not_nil(settings)
            local page = topWidget()
            assert.are.equal(settings.page, page)
            assert.are.equal("Settings", page.title)
            assert.is_true(page.back_home)
            page:goBack()
            assert.is_nil(fm.libraryhome.settings_page)
        end)
    end)

    describe("the sections", function()
        it("are the ten, in order, with their hints, 109 tall", function()
            local fm = startHome()
            local settings = openPage(fm)
            local want = {
                { "General", "Start-up, language, lists" }, { "Display", "Night mode, rotation, sleep screen" },
                { "Light", "Brightness, warmth, timing" }, { "Library", "Listing, sorting, hidden files" },
                { "Reading", "New books, end of book, saving" }, { "Lookup", "Dictionary, Wikipedia" },
                { "Typing", "Keys, keyboard layouts" }, { "Touch", "Taps, gestures, corners" },
                { "Network", "Wi-Fi, when to connect" }, { "Device", "Time, sleep, storage" },
            }
            assert.are.equal(#want, #settings.entries)
            for i, entry in ipairs(settings.entries) do
                assert.are.equal(want[i][1], entry.section.title)
                assert.are.equal(want[i][2], entry.section.hint)
            end
            assert.are.equal(px(109), settings.list.row_h)
        end)

        it("each holds what the sort places there, in the sort's order", function()
            local fm = startHome()
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            for _, section in ipairs(model:allSections()) do
                local want = {}
                for _, place in ipairs(SettingsSort.PLACES) do
                    if place[2] == section.id and model:find(place[1]) then table.insert(want, place[1]) end
                end
                local got = {}
                for k = 1, #want do got[k] = section.rows[k] and section.rows[k].address end
                assert.are.same(want, got)
            end
        end)

        it("names, in every address of the sort, a row this build has, or one some devices hide", function()
            local fm = startHome()
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            -- Rows that only some devices build (stock's own conditions), and plug-ins
            -- that need what the emulator lacks.
            local device_only = {
                frontlight = true, autowarmth = true, ssh = true, autostandby = true, charging_led = true,
                ignore_sleepcover = true, ignore_open_sleepcover = true, cover_events = true, pageturn_power = true,
                mass_storage_settings = true, file_ext_assoc = true, screen_timeout = true,
                ignore_battery_optimizations = true, android_volume_keys = true, android_haptic_feedback = true,
                android_back_button = true, external_keyboard = true, color_rendering = true,
                network_powersave = true, network_wifi = true, network_proxy = true, network_restore = true,
                network_info = true, network_before_wifi_action = true, network_after_wifi_action = true,
                network_dismiss_scan = true,
            }
            local missing = {}
            local function check(address)
                local root = address:match("^[^ ]+")
                if device_only[address] or device_only[root] then return end
                if not model:find(address) then table.insert(missing, address) end
            end
            for _, place in ipairs(SettingsSort.PLACES) do check(place[1]) end
            for _, left in ipairs(SettingsSort.LEFT_OFF) do check(left[1]) end
            for address in pairs(SettingsSort.DEFAULTS) do check(address) end
            -- PLACES and LEFT_OFF are lists: a line written as `[address] = ...` there is lost.
            for _, list in ipairs({ SettingsSort.PLACES, SettingsSort.LEFT_OFF }) do
                for k in pairs(list) do assert.are.equal("number", type(k)) end
            end
            for address in pairs(SettingsSort.COUNTS) do check(address) end
            assert.are.same({}, missing)
        end)

        it("loses nothing a reader can reach under Display, Settings and Search's Settings", function()
            local fm = startHome()
            local function lostRows(change)
                local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
                if change then change(model) end
                local reached, left = model:reachable(), model:leftOffItems()
                local lost = {}
                local stock = model:stockItems()
                for _, entry in ipairs(stock) do
                    if not reached[entry.item] and not left[entry.item] then table.insert(lost, entry.path) end
                end
                return lost, #stock
            end
            local function walk()
                local lost, n = lostRows()
                assert.are.same({}, lost)
                return n
            end
            -- As this build's device has them.
            assert.is_true(walk() > 100)
            -- The walk sees a loss: a page that drops a row loses it.
            local lost = lostRows(function(model)
                local pageRows = model.pageRows
                model.pageRows = function(this, node)
                    local rows = pageRows(this, node)
                    for k = #rows, 1, -1 do
                        if SettingsModel.labelOf(rows[k].item) == "Lock home folder" then table.remove(rows, k) end
                    end
                    return rows
                end
            end)
            assert.are.equal(1, #lost)
            assert.is_truthy(lost[1]:match("Lock home folder$"))
            -- And as a Kobo Clara BW has them: touch only, no keys, a grey screen, a front
            -- light with warmth, Wi-Fi, USB storage, a charging light.
            local yes, no = function() return true end, function() return false end
            local clara = {
                hasKeys = no, hasKeyboard = no, hasDPad = no, hasColorScreen = no, hasFrontlight = yes,
                hasNaturalLight = yes, hasWifiToggle = yes, canToggleMassStorage = yes, canToggleChargingLED = yes,
                isDesktop = no, isEmulator = no, isAlwaysFullscreen = yes, isTouchDevice = yes,
            }
            local saved = {}
            for k, v in pairs(clara) do
                saved[k] = Device[k]
                Device[k] = v
            end
            fm.menu.tab_item_table = nil
            local ok, err = pcall(function()
                fm.menu:setUpdateItemTable()
                walk()
            end)
            for k, v in pairs(saved) do Device[k] = v end
            fm.menu.tab_item_table = nil
            assert.is_true(ok, err)
        end)

        it("shows a stock row the sort does not name, at the end of its group's section", function()
            local fm = startHome()
            fm.menu:setUpdateItemTable()
            local network, display
            for _, tab in ipairs(fm.menu.tab_item_table) do
                if tab.id == "filemanager_settings" then display = tab end
                if tab.id == "setting" then
                    for _, item in ipairs(tab) do
                        if item.id == "network" then network = item.sub_item_table end
                    end
                end
            end
            local added = { text = "A plug-in's row", checked_func = function() return false end, callback = function() end }
            local orphan = { text = "NEW: Another plug-in's row", callback = function() end }
            table.insert(network, added)
            table.insert(display, orphan)
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            local net = model:section("network").rows
            assert.are.equal(added, net[#net].item)
            local general = model:section("general").rows
            assert.are.equal(orphan, general[#general].item)
            fm.menu.tab_item_table = nil
        end)

        it("ends Device with Developer mode, the way to turn it on", function()
            local fm = startHome()
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            local rows = model:section("device").rows
            assert.are.equal("unified_interface_developer_mode", rows[#rows].address)
            assert.are.equal("switch", SettingsModel.describe(rows[#rows].item).kind)
            for _, left in ipairs(SettingsSort.LEFT_OFF) do
                assert.are_not.equal("unified_interface_developer_mode", left[1])
            end
        end)

        it("leaves off what the sort leaves off, each with its reason", function()
            local fm = startHome()
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            local reached = model:reachable()
            for _, left in ipairs(SettingsSort.LEFT_OFF) do
                assert.is_truthy(left[2] and #left[2] > 0)
                local item = model:find(left[1])
                if item then assert.is_nil(reached[item], left[1]) end
            end
            -- What it places from under a left-off row is still reached.
            local cache = model:find("filebrowser_settings > Mosaic and detailed list settings > Book info cache management")
            assert.is_true(reached[cache])
        end)
    end)

    describe("a section's rows", function()
        it("are titled with the section, Settings small above, 52 tall", function()
            local fm = startHome()
            local settings = openPage(fm)
            local library = openSection(settings, "library")
            assert.are.equal(library.page, topWidget())
            assert.are.equal("Library", library.page.title)
            assert.are.equal("Settings", library.page.back_text)
            assert.is_false(library.page.back_home)
            assert.are.equal(px(52), library.list.row_h)
            library.page:goBack()
            assert.are.equal(settings.page, topWidget())
        end)

        it("a switch: a tap runs its item and the row shows the new state", function()
            local fm = startHome()
            local settings = openPage(fm)
            local library = openSection(settings, "library")
            local i = rowIndex(library, "reverse_sorting")
            assert.are.equal("switch", library.rows[i].kind)
            assert.are.equal("Off", library.rows[i].value)
            tapRow(library, i)
            assert.is_true(G_reader_settings:isTrue("reverse_collate"))
            assert.are.equal("On", library.rows[i].value)
            tapRow(library, i)
            assert.is_false(G_reader_settings:isTrue("reverse_collate"))
            assert.are.equal("Off", library.rows[i].value)
        end)

        it("a row of cells: a tap on a cell sets it", function()
            local fm = startHome()
            local settings = openPage(fm)
            local general = openSection(settings, "general")
            local i = rowIndex(general, "house > lists")
            local row = general.rows[i]
            assert.are.equal("cells", row.kind)
            local cell = SettingsRow.cellRect(row, general.list:rowRect(i), 2)
            tapAt(general.page, cell.x + 4, cell.y + 4)
            assert.are.equal("foot_row", G_reader_settings:readSetting("list_paging"))
            assert.are.equal("foot_row", general.rows[i].chosen)
        end)

        it("a select: opens the house's menu of its choices from its value, and a choice closes it", function()
            local fm = startHome()
            local settings = openPage(fm)
            local reading = openSection(settings, "reading")
            local i = rowIndex(reading, "back_to_exit")
            local row = reading.rows[i]
            assert.are.equal("select", row.kind)
            assert.are.equal("Back to exit", row.label)
            assert.are.equal(3, #row.choices)
            tapRow(reading, i)
            local menu = reading.select_menu
            assert.is_not_nil(menu)
            assert.are.equal(menu, topWidget())
            assert.is_true(menu.layers[1].untitled)
            assert.are.equal(3, #menu.layers[1].item_table)
            -- Hung from the open control at the row's right end, under it where it fits.
            local control = SettingsRow.selectRect(row, reading.list:rowRect(i))
            assert.are.same(control, menu.anchor)
            local layer = menu.layers[1]
            if control.y + control.h + px(SettingsPage.D.select_menu.anchor_gap) + layer.h
                    <= menu.bounds.y + menu.bounds.h then
                assert.are.equal("up", layer.caret.direction)
                assert.is_true(layer.y >= control.y + control.h)
            end
            local always
            for k, item in ipairs(menu.layers[1].item_table) do
                if item.text == "Always" then always = k end
            end
            local rect = menu.layers[1]:rowRect(always)
            menu:onTap(nil, { pos = Geom:new{ x = rect.x + 10, y = rect.y + 10, w = 0, h = 0 } })
            assert.are.equal("always", G_reader_settings:readSetting("back_to_exit"))
            -- Open, its value is in ink; at rest, in the values' grey.
            local colour = require("ui/designtokens").colour
            assert.are.equal(colour.ink, SettingsRow.valueColour(row, true))
            assert.are.equal(colour.value, SettingsRow.valueColour(row, false))
            assert.is_nil(reading.select_menu)
            assert.are.equal(reading.page, topWidget())
            assert.are.equal("Always", reading.rows[i].value)
        end)

        it("a select's list hangs below its value where it fits, and above only where it does not", function()
            local LayeredMenu = require("ui/widget/layeredmenu")
            local bounds = Geom:new{ x = 0, y = px(80), w = px(536), h = px(600) }
            local height = px(126)
            -- Two thirds down, with room under it: below, though the old rule put it above.
            local low = Geom:new{ x = px(400), y = px(440), w = px(100), h = px(30) }
            local _, y, _, caret = LayeredMenu.placeFirstLayer(low, px(230), height, bounds, 10, true)
            assert.are.equal("up", caret.direction)
            assert.is_true(y >= low.y + low.h)
            assert.are.equal("down", select(4, LayeredMenu.placeFirstLayer(low, px(230), height, bounds, 10)).direction)
            -- At the foot, with no room under it: above.
            local foot = Geom:new{ x = px(400), y = px(640), w = px(100), h = px(30) }
            assert.are.equal("down", select(4, LayeredMenu.placeFirstLayer(foot, px(230), height, bounds, 10, true)).direction)
        end)

        it("a select opens with nothing moving: only its control changes on the page", function()
            local fm = startHome()
            local settings = openPage(fm)
            local reading = openSection(settings, "reading")
            local i = rowIndex(reading, "back_to_exit")
            local Blitbuffer = require("ffi/blitbuffer")
            local Screen = Device.screen
            local function frame()
                local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Blitbuffer.TYPE_BB8)
                reading.page:paintTo(bb)
                return bb
            end
            local before = frame()
            reading.open_select = i
            local after = frame()
            reading.open_select = nil
            local control = SettingsRow.selectRect(reading.rows[i], reading.list:rowRect(i))
            local outside, inside = 0, 0
            for y = 0, Screen:getHeight() - 1 do
                for x = 0, Screen:getWidth() - 1 do
                    if before:getPixel(x, y):getColor8().a ~= after:getPixel(x, y):getColor8().a then
                        if control:contains(Geom:new{ x = x, y = y, w = 0, h = 0 }) then
                            inside = inside + 1
                        else
                            outside = outside + 1
                        end
                    end
                end
            end
            before:free()
            after:free()
            assert.are.equal(0, outside)
            assert.is_true(inside > 0)
            -- The control runs to the row's right end, 14 units past the chevron.
            assert.are.equal(px(SettingsRow.D.right), control.x + control.w)
        end)

        it("a row that opens a box: the box opens, and the row stays lit until it closes", function()
            local fm = startHome()
            local settings = openPage(fm)
            local general = openSection(settings, "general")
            local i = rowIndex(general, "filebrowser_settings > Info lists items per page: %1")
            assert.are.equal("action", general.rows[i].kind)
            assert.is_truthy(general.rows[i].value)
            tapRow(general, i)
            local box = topWidget()
            assert.are_not.equal(general.page, box)
            assert.are.equal(i, general.lit)
            UIManager:close(box)
            fastforward_ui_events()
            assert.is_nil(general.lit)
        end)

        it("a deeper row: a page titled with its label, the section named above, and back", function()
            local fm = startHome()
            local settings = openPage(fm)
            local library = openSection(settings, "library")
            local i = rowIndex(library, "filebrowser_settings > Home folder settings")
            assert.are.equal("deeper", library.rows[i].kind)
            tapRow(library, i)
            local deeper = library.child
            assert.are.equal(deeper.page, topWidget())
            assert.are.equal("Home folder settings", deeper.page.title)
            assert.are.equal("Library", deeper.page.back_text)
            assert.are.same({ "Set home folder", "Shorten home folder", "Lock home folder" }, texts(deeper.touchmenu_items))
            deeper.page:goBack()
            assert.are.equal(library.page, topWidget())
        end)

        it("a deeper page holds its stock rows less those placed elsewhere", function()
            local fm = startHome()
            local settings = openPage(fm)
            local touch = openSection(settings, "touch")
            tapRow(touch, rowIndex(touch, "menu_activate"))
            assert.are.same({ "With a tap", "With a swipe" }, texts(touch.child.touchmenu_items))
            touch.child.page:goBack()
            tapRow(touch, rowIndex(touch, "gesture_intervals"))
            assert.is_nil(itemNamed(touch.child.touchmenu_items, "Tap interval on keyboard"))
            assert.is_not_nil(itemNamed(touch.child.touchmenu_items, "Tap interval"))
        end)

        it("an action runs its item", function()
            local fm = startHome()
            local settings = openPage(fm)
            local touch = openSection(settings, "touch")
            local before = topWidget()
            tapRow(touch, rowIndex(touch, "gesture_overview"))
            assert.are_not.equal(before, topWidget())
        end)
    end)

    describe("the counts", function()
        it("count what a person sets, and follow a change and its undoing", function()
            local fm = startHome()
            local settings = openPage(fm)
            local general = entryOf(settings, "general")
            local settings_n, changed_n = general.count.settings, general.count.changed
            assert.is_true(settings_n > 5)
            local page = openSection(settings, "general")
            local i = rowIndex(page, "house > lists")
            local cell = SettingsRow.cellRect(page.rows[i], page.list:rowRect(i), 2)
            tapAt(page.page, cell.x + 4, cell.y + 4)
            page.page:goBack()
            assert.are.equal(settings_n, entryOf(settings, "general").count.settings)
            assert.are.equal(changed_n + 1, entryOf(settings, "general").count.changed)
            page = openSection(settings, "general")
            cell = SettingsRow.cellRect(page.rows[i], page.list:rowRect(i), 1)
            tapAt(page.page, cell.x + 4, cell.y + 4)
            page.page:goBack()
            assert.are.equal(changed_n, entryOf(settings, "general").count.changed)
        end)

        it("follow a row that moves", function()
            local fm = startHome()
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            local general = model:countSection(model:section("general")).settings
            local display = model:countSection(model:section("display")).settings
            local place
            for _, p in ipairs(SettingsSort.PLACES) do
                if p[1] == "night_mode" then place = p end
            end
            place[2] = "general"
            local moved = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            place[2] = "display"
            assert.are.equal(general + 1, moved:countSection(moved:section("general")).settings)
            assert.are.equal(display - 1, moved:countSection(moved:section("display")).settings)
        end)
    end)

    describe("when the page cannot be built", function()
        it("Home's menu shows its Display and Settings layers, as before", function()
            local fm = startHome()
            SettingsPage.fail_for_test = true
            local items = fm.libraryhome:menuItems()
            local names = texts(items)
            assert.are.equal("Display", names[1])
            assert.are.equal("Settings", names[2])
            assert.are.equal("Lists", items[1].sub_item_table[1].text)
        end)

        it("a tap on Home's Settings row that fails opens Home's dots' menu, with those layers", function()
            local fm = startHome()
            local screen = fm.libraryhome.screen
            SettingsPage.fail_for_test = true
            fm.libraryhome:openRow("settings")
            assert.is_nil(fm.libraryhome.settings_page)
            local again = fm.libraryhome.layered_menu
            assert.is_not_nil(again)
            assert.are.equal("Display", again.layers[1].item_table[1].text)
            -- Hung from Home's dots, drawn open.
            local dots = screen.top_bar.cells.dots
            assert.are.equal(dots.x + math.floor(dots.w / 2), again.layers[1].caret.x)
            assert.is_true(screen.top_bar.active.dots)
            again:closeAll()
        end)
    end)

    describe("the Tools page", function()
        local function toolsTab(fm)
            if not fm.menu.tab_item_table then fm.menu:setUpdateItemTable() end
            for _, tab in ipairs(fm.menu.tab_item_table) do
                if tab.id == "tools" then return tab end
            end
        end

        local function openTools(fm)
            fm.libraryhome:openRow("tools")
            return fm.libraryhome.tools_page
        end

        it("is a row of Home, after History and before Settings, and not in Home's dots' menu", function()
            local fm = startHome()
            local ids = {}
            for i, row in ipairs(require("ui/widget/libraryhomescreen").ROWS) do ids[i] = row.id end
            assert.are.same({ "all_books", "collections", "folders", "history", "tools", "settings" }, ids)
            assert.is_nil(itemNamed(fm.libraryhome:menuItems(), "Tools"))
            -- The stock tab is as it was.
            assert.is_true(#toolsTab(fm) > 0)
        end)

        it("opens over Home, titled Tools, with a bare chevron, and goes back", function()
            local fm = startHome()
            local tools = openTools(fm)
            assert.is_not_nil(tools)
            assert.are.equal(tools.page, topWidget())
            assert.are.equal("Tools", tools.page.title)
            assert.is_true(tools.page.back_home)
            tools.page:goBack()
            assert.is_nil(fm.libraryhome.tools_page)
            assert.are.equal(fm.libraryhome.screen, topWidget())
        end)

        it("has big rows on its first page, 73 tall, eight to a screen, and a second screen", function()
            local fm = startHome()
            local tools = openTools(fm)
            local list = tools.rows_page.list
            assert.are.equal(px(73), list.row_h)
            assert.are.equal(8, list.per_page)
            assert.is_nil(list.options.cut_row)
            local n = #toolsTab(fm)
            assert.is_true(n > 8)
            list:turn(1)
            assert.are.equal(9, list.first)
            assert.are.equal(n - 8, math.min(n, list.first + list.per_page - 1) - list.first + 1)
        end)

        it("gives each of the twelve tools its line, kept by the stock item's id", function()
            local lines = require("ui/toolslines")
            local ids = { "read_timer", "calibre", "exporter", "statistics", "cloudstorage", "move_to_archive",
                "wallabag", "news_downloader", "text_editor", "profiles", "qrclipboard", "more_tools" }
            for _, id in ipairs(ids) do
                assert.is_truthy(type(lines[id]) == "string" and #lines[id] > 0, id)
            end
            local fm = startHome()
            local tools = openTools(fm)
            -- Every tool this build has is one of the twelve, and its row's item carries the id.
            for _, row in ipairs(tools.rows_page.rows) do
                assert.is_not_nil(lines[row.item.id], row.label)
            end
        end)

        it("draws a tool with no line as its name alone, on the row's middle", function()
            local Blitbuffer = require("ffi/blitbuffer")
            local RowsPage = SettingsPage.RowsPage
            local h, w = px(73), Device.screen:getWidth()
            -- The rows of ink inside the text column (left of the chevron, above the rule).
            local function inkRows(line_text)
                local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
                bb:fill(Blitbuffer.COLOR_WHITE)
                RowsPage.paintBig(bb, { label = "A plug-in's tool", enabled = true, item = {} },
                    Geom:new{ x = 0, y = 0, w = w, h = h }, false, line_text)
                local top, bottom
                for y = 0, h - 3 do
                    for x = px(20), px(400) do
                        if bb:getPixel(x, y):getColor8().a < 0x80 then
                            top = top or y
                            bottom = y
                            break
                        end
                    end
                end
                bb:free()
                return top, bottom
            end
            local top, bottom = inkRows(nil)
            assert.is_true(math.abs((top + bottom) / 2 - h / 2) <= px(4))
            local top2, bottom2 = inkRows("A line under it")
            assert.is_true(top2 < top)
            assert.is_true(bottom2 > bottom)
        end)

        it("holds the Tools tab's entries, in stock's order, with stock's separators", function()
            local fm = startHome()
            local tools = openTools(fm)
            local tab = toolsTab(fm)
            assert.are.equal(#tab, #tools.rows_page.rows)
            for i, item in ipairs(tab) do
                assert.are.equal(item, tools.rows_page.rows[i].item)
                assert.are.equal(item.separator and true or false, tools.rows_page.rows[i].separator)
            end
        end)

        it("loses nothing a reader can reach under Tools", function()
            local fm = startHome()
            local tools = openTools(fm)
            local model = tools.model
            local function lost(change)
                if change then change() end
                local nodes = {}
                for i, row in ipairs(tools.rows_page.rows) do nodes[i] = row.node end
                local reached = model:reachableFrom(nodes)
                local out = {}
                local stock = model:stockItemsUnder({ sub_item_table = toolsTab(fm) })
                for _, entry in ipairs(stock) do
                    if not reached[entry.item] then table.insert(out, entry.path) end
                end
                return out, #stock
            end
            local out, n = lost()
            assert.are.same({}, out)
            assert.is_true(n > 50)
            -- The walk sees a loss: a page that drops a row loses it.
            local pageRows = model.pageRows
            local dropped = lost(function()
                model.pageRows = function(this, node)
                    local rows = pageRows(this, node)
                    if SettingsModel.labelOf(node.item) == "More tools" then table.remove(rows, 1) end
                    return rows
                end
            end)
            model.pageRows = pageRows
            assert.is_true(#dropped >= 1)
            assert.is_truthy(dropped[1]:match("^ > More tools > "))
        end)

        it("shows a row a plug-in adds to Tools", function()
            local fm = startHome()
            local tab = toolsTab(fm)
            local added = { text = "A plug-in's tool", callback = function() end }
            table.insert(tab, added)
            local tools = openTools(fm)
            local rows = tools.rows_page.rows
            assert.are.equal(added, rows[#rows].item)
            table.remove(tab)
        end)

        it("an action row runs its item", function()
            local fm = startHome()
            local tab = toolsTab(fm)
            local ran
            table.insert(tab, 1, { text = "An action", callback = function(touchmenu_instance)
                ran = touchmenu_instance
            end })
            local tools = openTools(fm)
            tapRow(tools.rows_page, 1)
            table.remove(tab, 1)
            assert.is_not_nil(ran)
            assert.is_function(ran.updateItems)
            assert.are.equal(tools.page, topWidget())
        end)

        it("opens a deeper page and one two levels down, each named for its row, and back", function()
            local fm = startHome()
            local tools = openTools(fm)
            local page = tools.rows_page
            local more
            for i, row in ipairs(page.rows) do
                if row.label == "More tools" then more = i end
            end
            -- More tools is on the first page's second screen.
            page.list:goToRow(more)
            tapRow(page, more)
            local first = page.child
            assert.are.equal(first.page, topWidget())
            assert.are.equal("More tools", first.page.title)
            assert.are.equal("Tools", first.page.back_text)
            -- The pages under the first keep the usual full-width rows.
            assert.are.equal(px(52), first.list.row_h)
            assert.is_nil(first.big)
            local deeper
            for i, row in ipairs(first.rows) do
                if row.kind == "deeper" and not deeper then deeper = i end
            end
            assert.is_not_nil(deeper)
            local label = first.rows[deeper].label
            tapRow(first, deeper)
            local second = first.child
            assert.are.equal(second.page, topWidget())
            assert.are.equal(label, second.page.title)
            assert.are.equal("More tools", second.page.back_text)
            second.page:goBack()
            assert.are.equal(first.page, topWidget())
            first.page:goBack()
            assert.are.equal(page.page, topWidget())
        end)

        it("puts the stock Tools layer back in Home's dots' menu when the page cannot be built", function()
            local fm = startHome()
            SettingsPage.fail_place_for_test = true
            local items = fm.libraryhome:menuItems()
            assert.are.same({ "Search", "Bookmark browser", "Tools", "Help", "System" }, texts(items))
            assert.are.equal(toolsTab(fm), itemNamed(items, "Tools").sub_item_table)
        end)

        it("a tap on Home's Tools row that fails opens Home's dots' menu, with the Tools layer", function()
            local fm = startHome()
            local screen = fm.libraryhome.screen
            SettingsPage.fail_place_for_test = true
            fm.libraryhome:openRow("tools")
            assert.is_nil(fm.libraryhome.tools_page)
            local again = fm.libraryhome.layered_menu
            assert.is_not_nil(again)
            assert.are.equal(toolsTab(fm), itemNamed(again.layers[1].item_table, "Tools").sub_item_table)
            -- Hung from Home's dots, drawn open; and it stays so once the test switch is off.
            local dots = screen.top_bar.cells.dots
            assert.are.equal(dots.x + math.floor(dots.w / 2), again.layers[1].caret.x)
            again:closeAll()
            SettingsPage.fail_place_for_test = nil
            assert.is_not_nil(itemNamed(fm.libraryhome:menuItems(), "Tools"))
        end)
    end)

    describe("with the new interface off", function()
        it("leaves the stock menu as it was", function()
            UnifiedInterface.setEnabled(false)
            FileManager:showFiles(home_dir)
            fastforward_ui_events()
            local fm = FileManager.instance
            fm.menu:setUpdateItemTable()
            local function snapshot()
                local out = {}
                local function walk(items, depth)
                    if depth > 3 then return end
                    for _, item in ipairs(items) do
                        table.insert(out, tostring(item.id) .. "|" .. tostring(item.text) .. "|" .. tostring(item.separator))
                        if item.sub_item_table then walk(item.sub_item_table, depth + 1) end
                    end
                end
                for _, tab in ipairs(fm.menu.tab_item_table) do walk(tab, 1) end
                return out
            end
            local before = snapshot()
            local model = SettingsModel.new(fm.menu, fm.libraryhome:houseRows())
            model:reachable()
            for _, section in ipairs(model:allSections()) do model:countSection(section) end
            -- And the Tools tab, walked as the Tools page walks it.
            local unsorted = SettingsModel.unsorted()
            for _, tab in ipairs(fm.menu.tab_item_table) do
                if tab.id == "tools" then
                    local nodes = {}
                    for i, item in ipairs(tab) do nodes[i] = { item = item } end
                    unsorted:reachableFrom(nodes)
                end
            end
            assert.are.same(before, snapshot())
            assert.is_nil(fm.libraryhome.screen)
        end)
    end)
end)
