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
        for _, name in ipairs({ "execute", "hasSSHServer", "isOnPower", "startSSH", "setHold", "setWatching",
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
        DeveloperMode.isOnPower = function() return true end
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
        G_reader_settings:delSetting("unified_interface")
        for _, name in ipairs({ "status", "shot", "restart", "screen.png", "ssh-started-by-developer-mode" }) do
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
        it("starts nothing, even on power", function()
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

        it("on battery, does not prevent standby or pause autosuspend", function()
            DeveloperMode.isOnPower = function() return false end
            DeveloperMode.update()
            assert.are.equal(0, UIManager._prevent_standby_count)
            assert.is_nil(PluginShare.pause_auto_suspend)
            assert.is_false(scheduled(DeveloperMode.checkRequests))
            assert.is_false(DeveloperMode.state().watching)
        end)

        it("on power, keeps the device awake, and lets go when unplugged", function()
            DeveloperMode.update()
            assert.are.equal(1, UIManager._prevent_standby_count)
            assert.is_true(PluginShare.pause_auto_suspend)
            assert.is_true(scheduled(DeveloperMode.checkRequests))
            DeveloperMode.update() -- a second Charging event changes nothing
            assert.are.equal(1, UIManager._prevent_standby_count)

            DeveloperMode.isOnPower = function() return false end
            DeveloperMode:onNotCharging()
            assert.are.equal(0, UIManager._prevent_standby_count)
            assert.is_nil(PluginShare.pause_auto_suspend)
            assert.is_false(scheduled(DeveloperMode.checkRequests))
            assert.is_false(scheduled(DeveloperMode.checkWifi))
        end)

        it("gives back a pause another plugin had set", function()
            PluginShare.pause_auto_suspend = true
            DeveloperMode.update()
            DeveloperMode.isOnPower = function() return false end
            DeveloperMode.update()
            assert.is_true(PluginShare.pause_auto_suspend)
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
            for _, step in ipairs({ "startSSH", "setHold", "setWatching", "isOnPower" }) do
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
            assert.is_true(#errors >= 4)
        end)
    end)
end)
