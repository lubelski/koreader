describe("Developer mode", function()
    local DeveloperMode, FileManager, PluginShare, UIManager, lfs, logger
    local home_dir = "spec/front/unit/data"
    local request_dir, pid_file
    local saved = {}
    local commands, broadcasts, errors

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        DeveloperMode = require("ui/developermode")
        FileManager = require("apps/filemanager/filemanager")
        PluginShare = require("pluginshare")
        UIManager = require("ui/uimanager")
        lfs = require("libs/libkoreader-lfs")
        logger = require("logger")
        G_reader_settings:saveSetting("home_dir", home_dir)
        for _, name in ipairs({ "execute", "hasSSHServer", "startSSH", "setHold", "setWatching",
                                "isAsleep", "isCharging", "skipsSleepOnCharger",
                                "REQUEST_DIR", "SSH_PID_FILE" }) do
            saved[name] = DeveloperMode[name]
        end
        saved.broadcastEvent = UIManager.broadcastEvent
        saved.err = logger.err
    end)

    teardown(function()
        G_reader_settings:delSetting("home_dir")
    end)

    local function exists(file) return lfs.attributes(file, "mode") ~= nil end
    local function touch(file) local f = assert(io.open(file, "w")) f:close() end

    local function scheduled(fn)
        for _, task in ipairs(UIManager._task_queue) do
            if task.action == fn then return true end
        end
        return false
    end

    before_each(function()
        request_dir = os.tmpname()
        os.remove(request_dir)
        pid_file = request_dir .. "-dropbear.pid"
        DeveloperMode.REQUEST_DIR = request_dir
        DeveloperMode.SSH_PID_FILE = pid_file
        commands, broadcasts, errors = {}, {}, {}
        -- Stand-ins: no shell, and an SSH server present, so that "nothing started" means
        -- developer mode chose not to start it.
        DeveloperMode.execute = function(cmd) table.insert(commands, cmd) return 0 end
        DeveloperMode.hasSSHServer = function() return true end
        UIManager.broadcastEvent = function(this, event)
            table.insert(broadcasts, event.handler)
        end
        logger.err = function(...) table.insert(errors, table.concat({ ... }, " ")) end
        DeveloperMode.resetForTest()
        PluginShare.pause_auto_suspend = nil
        UIManager._prevent_standby_count = 0
    end)

    after_each(function()
        if FileManager.instance then
            FileManager.instance.libraryhome:close()
            FileManager.instance:onClose()
        end
        for name, value in pairs(saved) do
            if name ~= "broadcastEvent" and name ~= "err" then DeveloperMode[name] = value end
        end
        DeveloperMode.setHold(false)
        DeveloperMode.resetForTest()
        UIManager.broadcastEvent = saved.broadcastEvent
        logger.err = saved.err
        G_reader_settings:delSetting("developer_mode")
        G_reader_settings:delSetting("developer_mode_keep_awake")
        G_reader_settings:delSetting("developer_mode_requests")
        G_reader_settings:delSetting("developer_mode_ssh")
        G_reader_settings:delSetting("unified_interface")
        for _, name in ipairs({ "status", "shot", "restart", "wake", "sleep", "screen.png", "ssh-started-by-developer-mode",
                                "refreshes", "refreshes.txt" }) do
            os.remove(request_dir .. "/" .. name)
        end
        lfs.rmdir(request_dir)
        os.remove(pid_file)
    end)

    local function startFileBrowser()
        FileManager:showFiles(home_dir)
        fastforward_ui_events()
        return FileManager.instance
    end

    describe("the switch", function()
        it("is off by default", function()
            assert.is_false(DeveloperMode.isEnabled())
            assert.is_nil(DeveloperMode.mark())
        end)

        it("shows the mark when on", function()
            G_reader_settings:makeTrue("developer_mode")
            assert.are.equal("DEV", DeveloperMode.mark())
        end)

        it("sits just after the new interface's switch in the Settings tab", function()
            local fm = startFileBrowser()
            fm.menu:setUpdateItemTable()
            local settings_tab
            for _, tab in ipairs(fm.menu.tab_item_table) do
                for _, item in ipairs(tab) do
                    if item.id == "unified_interface_developer_mode" then settings_tab = tab end
                end
            end
            assert.is_not_nil(settings_tab)
            local before, here
            for i, item in ipairs(settings_tab) do
                if item.id == "unified_interface_developer_mode" then here = i end
                if item.id == "unified_interface" then before = i end
            end
            assert.are.equal(before + 1, here)
            assert.are.equal("Developer mode", settings_tab[here].text)
        end)
    end)

    describe("when off", function()
        it("starts nothing", function()
            startFileBrowser()
            fastforward_ui_events()
            assert.are.same({}, commands)
            assert.are.equal(0, UIManager._prevent_standby_count)
            assert.is_nil(PluginShare.pause_auto_suspend)
            assert.is_false(scheduled(DeveloperMode.checkRequests))
            assert.is_false(scheduled(DeveloperMode.checkWifi))
            assert.is_false(exists(request_dir))
        end)

        it("stops an SSH server developer mode started, and only that", function()
            lfs.mkdir(request_dir)
            touch(request_dir .. "/ssh-started-by-developer-mode")
            DeveloperMode.update()
            assert.is_false(exists(request_dir .. "/ssh-started-by-developer-mode"))
            -- Its pid file named no live process, so there was nothing to kill.
            assert.are.same({}, commands)
        end)
    end)

    describe("when on", function()
        before_each(function()
            G_reader_settings:makeTrue("developer_mode")
        end)

        it("starts the SSH server with key login only", function()
            DeveloperMode.update()
            local dropbear
            for _, cmd in ipairs(commands) do
                if cmd:find("dropbear", 1, true) then dropbear = cmd end
            end
            assert.is_not_nil(dropbear)
            assert.is_truthy(dropbear:find(" %-s$"))
            assert.is_falsy(dropbear:find(" %-n"))
            assert.is_truthy(dropbear:find("-p 2222", 1, true))
            assert.is_true(exists(request_dir .. "/ssh-started-by-developer-mode"))
            -- Once per process, not on every power event.
            local count = #commands
            DeveloperMode.update()
            assert.are.equal(count, #commands)
        end)

        it("keeps the device awake by default, whatever the power", function()
            assert.is_true(DeveloperMode.keepsAwake())
            DeveloperMode.update()
            assert.are.equal(1, UIManager._prevent_standby_count)
            assert.is_true(PluginShare.pause_auto_suspend)
            assert.is_true(scheduled(DeveloperMode.checkWifi))
            DeveloperMode.update() -- a second update changes nothing
            assert.are.equal(1, UIManager._prevent_standby_count)
        end)

        it("with Keep awake off, does not prevent standby or pause autosuspend", function()
            DeveloperMode.setKeepAwake(false)
            assert.are.equal(0, UIManager._prevent_standby_count)
            assert.is_nil(PluginShare.pause_auto_suspend)
            assert.is_false(scheduled(DeveloperMode.checkWifi))
            DeveloperMode.setKeepAwake(true)
            assert.are.equal(1, UIManager._prevent_standby_count)
            DeveloperMode.setKeepAwake(false)
            assert.are.equal(0, UIManager._prevent_standby_count)
            assert.is_nil(PluginShare.pause_auto_suspend)
        end)

        it("holds off the Wi-Fi idle timer while awake, and gives it back", function()
            local NetworkListener = require("ui/network/networklistener")
            local NetworkMgr = require("ui/network/manager")
            local connected, tx = NetworkMgr.isConnected, NetworkListener._getTxPackets
            NetworkMgr.isConnected = function() return true end
            NetworkListener._getTxPackets = function() return 100 end
            G_reader_settings:makeTrue("auto_disable_wifi")
            finally(function()
                NetworkListener:_unscheduleActivityCheck()
                G_reader_settings:delSetting("auto_disable_wifi")
                NetworkMgr.isConnected, NetworkListener._getTxPackets = connected, tx
            end)
            UIManager:scheduleIn(300, NetworkListener._scheduleActivityCheck)
            NetworkListener._activity_check_scheduled = true
            DeveloperMode.update()
            assert.is_false(scheduled(NetworkListener._scheduleActivityCheck))
            -- Wi-Fi connects again: NetworkListener schedules its check, we take it off after.
            UIManager:scheduleIn(300, NetworkListener._scheduleActivityCheck)
            NetworkListener._activity_check_scheduled = true
            DeveloperMode:onNetworkConnected()
            fastforward_ui_events()
            assert.is_false(scheduled(NetworkListener._scheduleActivityCheck))
            DeveloperMode.setKeepAwake(false)
            assert.is_true(scheduled(NetworkListener._scheduleActivityCheck))
        end)

        it("puts the autosuspend pause back after something clears it", function()
            DeveloperMode.update()
            assert.is_true(scheduled(DeveloperMode.keepHold))
            -- What AutoTurn does each time a book closes, in use or not.
            PluginShare.pause_auto_suspend = false
            DeveloperMode.keepHold()
            assert.is_true(PluginShare.pause_auto_suspend)
            assert.is_true(scheduled(DeveloperMode.keepHold))
            -- And on the way back from a sleep.
            PluginShare.pause_auto_suspend = false
            DeveloperMode:onResume()
            assert.is_true(PluginShare.pause_auto_suspend)
            -- Letting go stops the timer and leaves the flag alone afterwards.
            DeveloperMode.setKeepAwake(false)
            assert.is_false(scheduled(DeveloperMode.keepHold))
            PluginShare.pause_auto_suspend = false
            DeveloperMode.keepHold()
            assert.is_false(PluginShare.pause_auto_suspend)
        end)

        it("gives back a pause another plugin had set", function()
            PluginShare.pause_auto_suspend = true
            DeveloperMode.update()
            DeveloperMode.setKeepAwake(false)
            assert.is_true(PluginShare.pause_auto_suspend)
        end)

        it("with Remote requests off, does not look for requests", function()
            DeveloperMode.update()
            assert.is_true(scheduled(DeveloperMode.checkRequests))
            DeveloperMode.setRequests(false)
            assert.is_false(scheduled(DeveloperMode.checkRequests))
            assert.is_false(DeveloperMode.state().watching)
        end)

        it("with its SSH switch off, does not start the SSH server", function()
            G_reader_settings:makeFalse("developer_mode_ssh")
            DeveloperMode.update()
            for _, cmd in ipairs(commands) do
                assert.is_falsy(cmd:find("dropbear", 1, true))
            end
        end)

        it("lets go of everything when switched off", function()
            DeveloperMode.update()
            DeveloperMode.setEnabled(false)
            assert.are.equal(0, UIManager._prevent_standby_count)
            assert.is_false(scheduled(DeveloperMode.checkRequests))
            assert.is_false(exists(request_dir .. "/ssh-started-by-developer-mode"))
        end)

        it("writes its state for the computer to read", function()
            DeveloperMode.update()
            local f = assert(io.open(request_dir .. "/status"))
            local text = f:read("*a")
            f:close()
            assert.is_truthy(text:find("pid=%d+\n"))
            assert.is_truthy(text:find("watching=yes", 1, true))
        end)

        it("drops a request made while nobody was looking", function()
            lfs.mkdir(request_dir)
            touch(request_dir .. "/restart")
            DeveloperMode.update()
            assert.is_false(exists(request_dir .. "/restart"))
            DeveloperMode.checkRequests()
            assert.are.same({}, broadcasts)
        end)

        it("restarts KOReader the way the menu does, once, when asked", function()
            DeveloperMode.update()
            touch(request_dir .. "/restart")
            DeveloperMode.checkRequests()
            assert.are.same({ "onRestart" }, broadcasts)
            assert.is_false(exists(request_dir .. "/restart"))
            DeveloperMode.checkRequests()
            assert.are.same({ "onRestart" }, broadcasts)
        end)

        it("writes the screen to a PNG when asked", function()
            DeveloperMode.update()
            touch(request_dir .. "/shot")
            DeveloperMode.checkRequests()
            assert.is_false(exists(request_dir .. "/shot"))
            local f = assert(io.open(request_dir .. "/screen.png", "rb"))
            local magic = f:read(4)
            f:close()
            assert.are.equal("\137PNG", magic)
        end)
    end)

    -- MENU DRAWING TRIAL: the record of the refreshes sent to the screen.
    describe("the record of refreshes", function()
        local MenuDrawingTrial, Mxcfb, Screen

        setup(function()
            MenuDrawingTrial = require("ui/menudrawingtrial")
            Mxcfb = require("ffi/framebuffer_mxcfb")
            Screen = require("device").screen
        end)

        -- A screen that looks like the Kobo MTK driver's: the real driver code's refresh
        -- methods (base/ffi/framebuffer_mxcfb.lua), and in place of the call into the
        -- panel's driver, one that leaves in `update_data` what that call would: the
        -- rectangle rounded out to 16 pixels, a new marker, and the numbers it was given.
        local function mtkScreen()
            local fake = {
                waveform_ui = 257, waveform_flashui = 257, waveform_fast = 1, waveform_a2 = 6,
                waveform_partial = 4, waveform_full = 2, marker = 0,
                update_data = { update_region = {} },
                debug = function() end,
            }
            for _, name in ipairs({ "refreshUIImp", "refreshFastImp", "refreshFullImp", "refreshPartialImp" }) do
                fake[name] = Mxcfb[name]
            end
            fake.mech_refresh = function(this, is_flashing, waveform, x, y, w, h, dither)
                if w <= 1 or h <= 1 then return end -- as the driver code drops a bogus rectangle
                this.marker = this.marker + 1
                local d = this.update_data
                d.waveform_mode, d.update_mode = waveform, is_flashing and 1 or 0
                d.flags, d.dither_mode = dither and 1 or 0, 0
                local x0, y0 = x - x % 16, y - y % 16
                d.update_region.left, d.update_region.top = x0, y0
                d.update_region.width = math.ceil((x + w) / 16) * 16 - x0
                d.update_region.height = math.ceil((y + h) / 16) * 16 - y0
                d.update_marker = this.marker
            end
            return fake
        end

        after_each(function()
            MenuDrawingTrial.resetForTest()
            G_reader_settings:delSetting("developer_menu_drawing")
        end)

        it("wraps nothing and records nothing with developer mode off", function()
            local fake = mtkScreen()
            local mech = fake.mech_refresh
            MenuDrawingTrial.screen = fake
            DeveloperMode.update()
            assert.is_false(MenuDrawingTrial.isRecording())
            assert.are.equal(Mxcfb.refreshUIImp, fake.refreshUIImp)
            assert.are.equal(mech, fake.mech_refresh)
            assert.is_nil(rawget(Screen, "refreshUIImp"))
            fake:refreshUIImp(0, 0, 100, 100)
            assert.are.same({}, MenuDrawingTrial.entries())
            assert.are.equal("# not recording: developer mode is off\n", MenuDrawingTrial.text())
        end)

        it("holds what the screen was sent, and on the MTK driver what its driver was given", function()
            G_reader_settings:makeTrue("developer_mode")
            G_reader_settings:saveSetting("developer_menu_drawing", "gl16")
            local fake = mtkScreen()
            MenuDrawingTrial.screen = fake
            DeveloperMode.update()
            assert.is_true(MenuDrawingTrial.isRecording())
            fake:refreshUIImp(10, 20, 30, 40)
            fake:refreshFastImp(100, 100, 1, 1) -- too small: the driver code drops it
            fake:refreshFullImp(0, 0, 1072, 1448)
            local entries = MenuDrawingTrial.entries()
            assert.are.equal(3, #entries)
            local ui = entries[1]
            assert.are.same({ "ui", 10, 20, 30, 40 }, { ui.mode, ui.x, ui.y, ui.w, ui.h })
            assert.are.equal(257, ui.asked_waveform)
            assert.is_false(ui.flashing)
            assert.are.same({ waveform = 257, update_mode = 0, flags = 0, dither_mode = 0,
                              left = 0, top = 16, width = 48, height = 48, marker = 1 }, ui.driver)
            assert.is_true(ui.took >= 0)
            assert.is_nil(ui.gap)
            assert.are.equal("gl16", ui.way)
            assert.is_true(entries[2].dropped)
            assert.is_nil(entries[2].driver)
            assert.are.same({ "full", 2, 1, 2 }, { entries[3].mode, entries[3].driver.waveform,
                                                   entries[3].driver.update_mode, entries[3].driver.marker })
            assert.is_true(entries[3].gap >= 0)
            -- As text: one line each, oldest first.
            local lines = {}
            for line in MenuDrawingTrial.text():gmatch("[^\n]+") do table.insert(lines, line) end
            assert.are.equal(3, #lines)
            assert.is_truthy(lines[1]:match("^%d%d:%d%d:%d%d%.%d%d%d +%+%- ui +10,20 30x40 "))
            assert.is_truthy(lines[1]:find("| asked wf 257 | sent wf 257 partial flags 0x0 dither 0x0 at 0,16 48x48 marker 1 | way gl16", 1, true))
            assert.is_truthy(lines[2]:find("| dropped (too small), not sent", 1, true))
            assert.is_truthy(lines[3]:find("full", 1, true))
            assert.is_truthy(lines[3]:find("sent wf 2 full", 1, true))
        end)

        it("ends a line with nodither when the menu open then had Dither menus off", function()
            local time = require("ui/time")
            local entry = { wall = time.realtime(), mode = "ui", x = 0, y = 0, w = 32, h = 32, took = 1,
                            way = "as_now", menu = "as_now", menu_dithering = false }
            assert.is_truthy(MenuDrawingTrial.formatEntry(entry):find("| way as_now menu as_now nodither$"))
            entry.menu_dithering = true
            assert.is_truthy(MenuDrawingTrial.formatEntry(entry):find("| way as_now menu as_now$"))
        end)

        it("keeps only the last 200", function()
            G_reader_settings:makeTrue("developer_mode")
            local fake = mtkScreen()
            MenuDrawingTrial.screen = fake
            DeveloperMode.update()
            for k = 1, 205 do fake:refreshUIImp(k, 0, 32, 32) end
            local entries = MenuDrawingTrial.entries()
            assert.are.equal(200, #entries)
            assert.are.equal(6, entries[1].x)
            assert.are.equal(205, entries[200].x)
        end)

        it("forgets the record and puts the screen back when developer mode goes off", function()
            G_reader_settings:makeTrue("developer_mode")
            local fake = mtkScreen()
            local mech = fake.mech_refresh
            MenuDrawingTrial.screen = fake
            DeveloperMode.update()
            assert.are_not.equal(Mxcfb.refreshUIImp, fake.refreshUIImp)
            fake:refreshUIImp(0, 0, 32, 32)
            DeveloperMode.setEnabled(false)
            assert.is_false(MenuDrawingTrial.isRecording())
            assert.are.equal(Mxcfb.refreshUIImp, fake.refreshUIImp)
            assert.are.equal(mech, fake.mech_refresh)
            assert.are.same({}, MenuDrawingTrial.entries())
        end)

        it("lets an error in a refresh through, and records the next one", function()
            G_reader_settings:makeTrue("developer_mode")
            local fake = mtkScreen()
            local mech = fake.mech_refresh
            fake.mech_refresh = function() error("no panel") end
            MenuDrawingTrial.screen = fake
            DeveloperMode.update()
            assert.has_error(function() fake:refreshUIImp(0, 0, 32, 32) end)
            rawset(fake, "mech_refresh", mech)
            DeveloperMode.setEnabled(false)
            G_reader_settings:makeTrue("developer_mode")
            DeveloperMode.update()
            fake:refreshUIImp(0, 0, 32, 32)
            local entries = MenuDrawingTrial.entries()
            assert.are.equal(1, #entries)
            assert.are.equal(1, entries[1].driver.marker)
        end)

        it("records what UIManager sends the emulator's screen, by mode, with no driver numbers", function()
            G_reader_settings:makeTrue("developer_mode")
            DeveloperMode.update()
            assert.is_true(MenuDrawingTrial.isRecording())
            local Geom = require("ui/geometry")
            local side = Screen:scaleBySize(100)
            local ground = require("ui/widget/widget"):new{ dimen = Geom:new{ x = 0, y = 0, w = side, h = side } }
            ground.paintTo = function() end
            UIManager:show(ground)
            UIManager._refresh_stack = {}
            local half = math.floor(side / 2)
            UIManager:setDirty(ground, "fast", Geom:new{ x = 0, y = 0, w = half, h = half })
            UIManager:forceRePaint()
            UIManager:close(ground)
            local entries = MenuDrawingTrial.entries()
            local last = entries[#entries]
            assert.are.same({ "fast", 0, 0, half, half }, { last.mode, last.x, last.y, last.w, last.h })
            assert.is_nil(last.driver)
            DeveloperMode.setEnabled(false)
            assert.is_nil(rawget(Screen, "refreshFastImp"))
        end)

        it("writes the record to the request folder when asked, and only then", function()
            G_reader_settings:makeTrue("developer_mode")
            local fake = mtkScreen()
            MenuDrawingTrial.screen = fake
            DeveloperMode.update()
            fake:refreshUIImp(0, 0, 32, 32)
            assert.is_false(exists(request_dir .. "/refreshes.txt"))
            touch(request_dir .. "/refreshes")
            DeveloperMode.checkRequests()
            assert.is_false(exists(request_dir .. "/refreshes"))
            local f = assert(io.open(request_dir .. "/refreshes.txt"))
            local text = f:read("*a")
            f:close()
            assert.are.equal(MenuDrawingTrial.text(), text)
            assert.is_truthy(text:find(" ui ", 1, true))
        end)
    end)

    describe("asleep on the charger", function()
        local Device, NetworkMgr
        local asleep, charging, skips
        local wifi_on, restores, disables
        local saved_net, saved_device, saved_handlers, saved_suspend
        local resumes, suspends

        local function readStatus()
            local f = assert(io.open(request_dir .. "/status"))
            local text = f:read("*a")
            f:close()
            return text
        end

        before_each(function()
            Device = require("device")
            NetworkMgr = require("ui/network/manager")
            G_reader_settings:makeTrue("developer_mode")
            G_reader_settings:makeTrue("wifi_was_on")
            -- A stand-in for an MTK Kobo whose Wi-Fi went down with the sleep.
            asleep, charging, skips = false, true, true
            wifi_on, restores, disables = false, 0, 0
            resumes, suspends = 0, 0
            DeveloperMode.isAsleep = function() return asleep end
            DeveloperMode.isCharging = function() return charging end
            DeveloperMode.skipsSleepOnCharger = function() return skips end
            saved_net = {
                isWifiOn = NetworkMgr.isWifiOn,
                restoreWifiAsync = NetworkMgr.restoreWifiAsync,
                scheduleConnectivityCheck = NetworkMgr.scheduleConnectivityCheck,
                disableWifi = NetworkMgr.disableWifi,
                pending = NetworkMgr.pending_connectivity_check,
            }
            NetworkMgr.isWifiOn = function() return wifi_on end
            NetworkMgr.restoreWifiAsync = function() restores = restores + 1 end
            NetworkMgr.scheduleConnectivityCheck = function(this) this.pending_connectivity_check = true end
            NetworkMgr.disableWifi = function(this)
                disables = disables + 1
                this.pending_connectivity_check = false
                wifi_on = false
            end
            NetworkMgr.pending_connectivity_check = false
            saved_device = Device.hasWifiRestore
            Device.hasWifiRestore = function() return true end
            saved_handlers = UIManager.event_handlers
            UIManager.event_handlers = setmetatable({ Resume = function() resumes = resumes + 1 end },
                                                    { __index = saved_handlers })
            saved_suspend = UIManager.suspend
            UIManager.suspend = function() suspends = suspends + 1 end
        end)

        after_each(function()
            for name, value in pairs(saved_net) do
                if name ~= "pending" then NetworkMgr[name] = value end
            end
            NetworkMgr.pending_connectivity_check = saved_net.pending
            Device.hasWifiRestore = saved_device
            UIManager.event_handlers = saved_handlers
            UIManager.suspend = saved_suspend
            G_reader_settings:delSetting("wifi_was_on")
        end)

        -- The sleep as KOReader runs it: Wi-Fi is already off when the Suspend event comes.
        local function goToSleep()
            asleep = true
            wifi_on = false
            DeveloperMode:onSuspend()
        end

        it("brings Wi-Fi back during a sleep that leaves KOReader running, once", function()
            DeveloperMode.update()
            goToSleep()
            assert.is_true(scheduled(DeveloperMode.watchSleep))
            DeveloperMode.watchSleep()
            assert.are.equal(1, restores)
            -- On its way up: not asked again.
            DeveloperMode.watchSleep()
            assert.are.equal(1, restores)
            -- Up: nothing to do, and still watching.
            NetworkMgr.pending_connectivity_check = false
            wifi_on = true
            DeveloperMode.watchSleep()
            assert.are.equal(1, restores)
            assert.is_true(scheduled(DeveloperMode.watchSleep))
            -- A charger or cover event while asleep turns it off again: it comes back.
            wifi_on = false
            DeveloperMode.watchSleep()
            assert.are.equal(2, restores)
        end)

        it("leaves Wi-Fi off with Keep awake off", function()
            G_reader_settings:makeFalse("developer_mode_keep_awake")
            DeveloperMode.update()
            goToSleep()
            assert.is_false(scheduled(DeveloperMode.watchSleep))
            DeveloperMode.watchSleep()
            assert.are.equal(0, restores)
        end)

        it("leaves Wi-Fi off in a real sleep: on battery, or on a device that sleeps on the charger", function()
            DeveloperMode.update()
            charging = false
            goToSleep()
            DeveloperMode.watchSleep()
            assert.are.equal(0, restores)
            charging, skips = true, false
            DeveloperMode.watchSleep()
            assert.are.equal(0, restores)
            -- Nothing runs during a real sleep, so the timer is not kept on such a device.
            assert.is_false(scheduled(DeveloperMode.watchSleep))
        end)

        it("leaves Wi-Fi off if it was not on before the sleep", function()
            G_reader_settings:makeFalse("wifi_was_on")
            DeveloperMode.update()
            goToSleep()
            DeveloperMode.watchSleep()
            assert.are.equal(0, restores)
        end)

        it("turns the Wi-Fi it brought back off again when the charger comes out", function()
            DeveloperMode.update()
            goToSleep()
            DeveloperMode.watchSleep()
            assert.are.equal(1, restores)
            -- The NotCharging event, before KOReader's own handler sends the device to sleep.
            charging = false
            DeveloperMode:onNotCharging()
            assert.are.equal(1, disables)
            DeveloperMode:onNotCharging()
            assert.are.equal(1, disables)
            -- Or, without the event, at the next look.
            charging = true
            DeveloperMode.watchSleep()
            assert.are.equal(2, restores)
            charging = false
            DeveloperMode.watchSleep()
            assert.are.equal(2, disables)
        end)

        it("leaves Wi-Fi it did not bring back to KOReader when the charger comes out", function()
            DeveloperMode.update()
            goToSleep()
            charging = false
            DeveloperMode:onNotCharging()
            DeveloperMode.watchSleep()
            assert.are.equal(0, disables)
        end)

        it("stops watching on waking, and Wi-Fi stays up", function()
            DeveloperMode.update()
            goToSleep()
            DeveloperMode.watchSleep()
            asleep = false
            wifi_on = true
            DeveloperMode:onResume()
            assert.is_false(scheduled(DeveloperMode.watchSleep))
            assert.are.equal(0, disables)
        end)

        it("wakes the device the way the power button does, only when asleep", function()
            DeveloperMode.update()
            touch(request_dir .. "/wake")
            DeveloperMode.checkRequests()
            fastforward_ui_events()
            assert.is_false(exists(request_dir .. "/wake"))
            assert.are.equal(0, resumes)
            asleep = true
            touch(request_dir .. "/wake")
            DeveloperMode.checkRequests()
            fastforward_ui_events()
            assert.is_false(exists(request_dir .. "/wake"))
            assert.are.equal(1, resumes)
        end)

        it("puts the device to sleep the way the power button does, only when awake", function()
            DeveloperMode.update()
            touch(request_dir .. "/sleep")
            DeveloperMode.checkRequests()
            assert.is_false(exists(request_dir .. "/sleep"))
            assert.are.equal(1, suspends)
            asleep = true
            touch(request_dir .. "/sleep")
            DeveloperMode.checkRequests()
            assert.are.equal(1, suspends)
        end)

        it("logs a wake that fails and carries on", function()
            DeveloperMode.update()
            UIManager.event_handlers = setmetatable({ Resume = function() error("made to fail by a test") end },
                                                    { __index = saved_handlers })
            asleep = true
            touch(request_dir .. "/wake")
            assert.has_no.errors(function() DeveloperMode.checkRequests() end)
            assert.is_true(scheduled(DeveloperMode.checkRequests))
            assert.has_no.errors(function() fastforward_ui_events() end)
            assert.is_truthy(errors[1]:find("waking the device", 1, true))
        end)

        it("drops wake and sleep requests made while nobody was looking", function()
            lfs.mkdir(request_dir)
            touch(request_dir .. "/wake")
            touch(request_dir .. "/sleep")
            asleep = true
            DeveloperMode.update()
            assert.is_false(exists(request_dir .. "/wake"))
            assert.is_false(exists(request_dir .. "/sleep"))
            DeveloperMode.checkRequests()
            fastforward_ui_events()
            assert.are.equal(0, resumes)
            assert.are.equal(0, suspends)
        end)

        it("says in the status file whether it is asleep and charging, as that changes", function()
            DeveloperMode.update()
            local text = readStatus()
            assert.is_truthy(text:find("asleep=no\n", 1, true))
            assert.is_truthy(text:find("charging=yes\n", 1, true))
            assert.is_truthy(text:find("remote_wake=yes\n", 1, true))
            asleep = true
            DeveloperMode.checkRequests()
            assert.is_truthy(readStatus():find("asleep=yes\n", 1, true))
            charging = false
            DeveloperMode.checkRequests()
            text = readStatus()
            assert.is_truthy(text:find("charging=no\n", 1, true))
            assert.is_truthy(text:find("remote_wake=no\n", 1, true))
            charging = nil
            DeveloperMode.checkRequests()
            assert.is_truthy(readStatus():find("charging=unknown\n", 1, true))
            -- With Keep awake off, a sleep is not kept reachable.
            charging = true
            DeveloperMode.setKeepAwake(false)
            DeveloperMode.checkRequests()
            assert.is_truthy(readStatus():find("remote_wake=no\n", 1, true))
        end)

        -- NetworkListener only has onResume on devices that restore Wi-Fi: load it as on one,
        -- with auto_restore_wifi on and Wi-Fi on before the sleep. Returns it, and a setter for
        -- whether Wi-Fi is connected.
        local function stockListener()
            local loaded = package.loaded["ui/network/networklistener"]
            local connected = NetworkMgr.isConnected
            local is_connected = false
            NetworkMgr.isConnected = function() return is_connected end
            package.loaded["ui/network/networklistener"] = nil
            local NetworkListener = require("ui/network/networklistener")
            package.loaded["ui/network/networklistener"] = loaded
            G_reader_settings:makeTrue("auto_restore_wifi")
            local was_on = NetworkMgr.wifi_was_on
            NetworkMgr.wifi_was_on = true
            finally(function()
                NetworkMgr.isConnected = connected
                NetworkMgr.wifi_was_on = was_on
                NetworkMgr.pending_connectivity_check = false
                G_reader_settings:delSetting("auto_restore_wifi")
            end)
            return NetworkListener, function(value) is_connected = value end
        end

        it("leaves a connected Wi-Fi alone on resume, and restores one that is down", function()
            local NetworkListener, setConnected = stockListener()
            setConnected(true)
            NetworkListener:onResume()
            assert.are.equal(0, restores)
            setConnected(false)
            NetworkListener:onResume()
            assert.are.equal(1, restores)
        end)

        it("starts no second restore on a wake by hand while Wi-Fi is still coming back", function()
            local NetworkListener, setConnected = stockListener()
            DeveloperMode.update()
            goToSleep()
            DeveloperMode.watchSleep()
            assert.are.equal(1, restores)
            assert.is_true(NetworkMgr.pending_connectivity_check)
            -- The power button, before the restore has an address: neither KOReader's
            -- resume nor developer mode's check after it starts another.
            asleep = false
            NetworkListener:onResume()
            DeveloperMode:onResume()
            DeveloperMode.checkWifi()
            assert.are.equal(1, restores)
            -- That restore gave up (its check is no longer pending): the next resume
            -- restores as before.
            NetworkMgr.pending_connectivity_check = false
            setConnected(false)
            NetworkListener:onResume()
            assert.are.equal(2, restores)
        end)
    end)

    describe("the developer menu", function()
        local DeveloperMenu, MenuLayerRow
        before_each(function()
            DeveloperMenu = require("ui/developermenu")
            MenuLayerRow = require("ui/widget/menulayerrow")
            G_reader_settings:makeTrue("developer_mode")
        end)

        local function row(items, text)
            for _, item in ipairs(items) do
                if item.text == text then return item end
            end
        end

        it("has the switches and actions, in order, with the switch to turn it all off last", function()
            local items = DeveloperMenu.items(nil)
            local shape = {}
            for _, item in ipairs(items) do table.insert(shape, item.text .. ":" .. MenuLayerRow.kindOf(item)) end
            -- ONE-BIT TRIAL: "1-bit menu:switch" is the trial's row (ui/onebit/onebitmenu).
            assert.are.same({ "Keep awake:switch", "Remote requests:switch", "SSH server:switch",
                              "Menu drawing:deeper", "Dither menus:switch",
                              "Small line in capitals:switch", "Black shadows:switch",
                              "Restart KOReader:action", "Take a screenshot:action",
                              "1-bit menu:switch", "Developer mode:switch" }, shape)
        end)

        it("switches Keep awake and Remote requests", function()
            DeveloperMode.update()
            local items = DeveloperMenu.items(nil)
            row(items, "Keep awake").callback()
            assert.is_false(DeveloperMode.keepsAwake())
            assert.are.equal(0, UIManager._prevent_standby_count)
            row(items, "Remote requests").callback()
            assert.is_false(DeveloperMode.takesRequests())
            assert.is_false(scheduled(DeveloperMode.checkRequests))
        end)

        it("shows the SSH server's address in place of On while it runs", function()
            local running = DeveloperMode.isSSHRunning
            local address = DeveloperMode.address
            DeveloperMode.isSSHRunning = function() return true end
            DeveloperMode.address = function() return "192.0.2.10:2222" end
            local ssh = row(DeveloperMenu.items(nil), "SSH server")
            local shown = MenuLayerRow.new(ssh, 600)
            assert.are.equal("192.0.2.10:2222", shown.value)
            shown:free()
            DeveloperMode.isSSHRunning = function() return false end
            shown = MenuLayerRow.new(ssh, 600)
            assert.are.equal("Off", shown.value)
            shown:free()
            DeveloperMode.isSSHRunning, DeveloperMode.address = running, address
        end)

        it("restarts the way the menu does", function()
            row(DeveloperMenu.items(nil), "Restart KOReader").callback()
            fastforward_ui_events()
            assert.are.same({ "onRestart" }, broadcasts)
        end)

        it("saves a screenshot to the screenshot folder", function()
            local dir = request_dir .. "-shots"
            local file = DeveloperMode.saveScreenshot({ screenshot = { getScreenshotDir = function() return dir end } })
            assert.is_truthy(file:find(dir, 1, true))
            assert.is_true(exists(file))
            os.remove(file)
            lfs.rmdir(dir)
        end)
    end)

    describe("when a step throws", function()
        before_each(function()
            G_reader_settings:makeTrue("developer_mode")
        end)

        it("logs it and carries on with the other steps", function()
            DeveloperMode.startSSH = function() error("made to fail by a test") end
            assert.has_no.errors(function() DeveloperMode.update() end)
            assert.is_true(#errors >= 1)
            assert.is_truthy(errors[1]:find("starting the SSH server", 1, true))
            -- The power steps still ran.
            assert.are.equal(1, UIManager._prevent_standby_count)
        end)

        it("still starts KOReader's file browser, old or new interface", function()
            for _, step in ipairs({ "startSSH", "setHold", "setWatching" }) do
                DeveloperMode[step] = function() error("made to fail by a test") end
            end
            for _, new_interface in ipairs({ false, true }) do
                G_reader_settings:saveSetting("unified_interface", new_interface)
                local fm
                assert.has_no.errors(function() fm = startFileBrowser() end)
                assert.is_not_nil(fm)
                assert.is_not_nil(fm.developermode)
                fm.menu:setUpdateItemTable()
                fm.libraryhome:close()
                fm:onClose()
            end
            assert.is_true(#errors >= 3)
        end)
    end)
end)
