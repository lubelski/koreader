--[[--
Developer mode: one switch, off by default, for working on the device from a computer.

When it is on:

- SSH server (`developer_mode_ssh`, on by default): the SSH server starts with
  KOReader, with key login only (dropbear's `-s`). It is the same server, port and pid
  file as the SSH plugin's, so that plugin's menu shows it and can stop it.
- Keep awake (`developer_mode_keep_awake`, on by default): the device does not go
  into standby or suspend on its own, on power or on battery, and KOReader's "turn
  Wi-Fi off when idle" timer is held off, so Wi-Fi stays up. If Wi-Fi was left on
  (`wifi_was_on`) but is down, it is brought back after going on and after a resume.
  The power button still puts it to sleep.
- Remote requests (`developer_mode_requests`, on by default): KOReader looks once a
  second for a request file in `REQUEST_DIR`, which an SSH session makes with `touch`:
  `restart` restarts KOReader the way the menu does, `shot` writes the screen to
  `screen.png` there. The running state is written to `status` there.
- A small "DEV" mark shows in the library's top bar and on the reading bars. A tap on
  it opens the developer menu (ui/developermenu), with the three switches above.

When it is off, none of that runs: no server started, no timer, no hold on standby,
no mark. If an SSH server that developer mode started is still running, it is stopped.

Every step is guarded: an error is logged and KOReader carries on, since this runs on
a reading device at start.

The setting is `developer_mode`. See doc/Working_in_this_fork.md for the computer side
(tools/kobo-dev.sh).

@module ui.developermode
]]

local DataStorage = require("datastorage")
local Device = require("device")
local Event = require("ui/event")
local PluginShare = require("pluginshare")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local C = require("ffi").C
require("ffi/posix_h")

local SETTING = "developer_mode"
local KEEP_AWAKE = "developer_mode_keep_awake"
local REQUESTS = "developer_mode_requests"
local SSH = "developer_mode_ssh"

local DeveloperMode = WidgetContainer:extend{
    name = "developermode",
}

-- Where requests from an SSH session go. /tmp is emptied at every boot, so a request
-- never outlives the boot it was made in.
DeveloperMode.REQUEST_DIR = "/tmp/koreader-developer-mode"
-- How often to look for a request, in seconds.
DeveloperMode.CHECK_SECONDS = 1
-- How long after the hold starts (or a resume) to check that Wi-Fi came up, in seconds. Long enough
-- for KOReader's own Wi-Fi restore at start or resume to go first.
DeveloperMode.WIFI_CHECK_SECONDS = 15
-- How often, while holding, to put the autosuspend pause back, in seconds. Well under the
-- shortest autosuspend time, so a cleared pause is back before autosuspend next looks.
DeveloperMode.HOLD_CHECK_SECONDS = 30

-- The SSH plugin's pid file: shared, so its menu and ours agree on whether it runs.
DeveloperMode.SSH_PID_FILE = "/tmp/dropbear_koreader.pid"
-- Present while an SSH server started by developer mode may be running.
local SSH_MARKER = "ssh-started-by-developer-mode"

-- State for the whole process: KOReader makes a new file browser or reader for every
-- book, but there is one SSH server, one hold on standby and one watch for requests.
local state = {
    ssh_checked = false,  -- the SSH server was started (or found running) since turning on
    holding = false,      -- standby prevented and autosuspend paused by us
    pause_before = nil,   -- PluginShare.pause_auto_suspend before we paused it
    watching = false,     -- looking for request files
    status_checked = false, -- a status file left by an earlier run was looked at
}

-- For specs: forget the process state.
function DeveloperMode.resetForTest()
    UIManager:unschedule(DeveloperMode.checkRequests)
    UIManager:unschedule(DeveloperMode.checkWifi)
    UIManager:unschedule(DeveloperMode.keepHold)
    state = { ssh_checked = false, holding = false, pause_before = nil, watching = false, status_checked = false }
end

function DeveloperMode.state()
    return state
end

--- Run `fn`; on an error, log it with `what` and carry on. Returns true if `fn` ran.
function DeveloperMode.guard(what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        logger.err("Developer mode:", what, "failed:", err)
    end
    return ok
end

function DeveloperMode.isEnabled()
    return G_reader_settings:isTrue(SETTING)
end

--- Turn developer mode on or off, and apply it now.
function DeveloperMode.setEnabled(on)
    G_reader_settings:saveSetting(SETTING, on and true or false)
    -- Write it now: on a device, the settings file is otherwise written at exit.
    G_reader_settings:flush()
    DeveloperMode.update()
end

--- Whether the device is kept awake while developer mode is on. On unless switched off.
function DeveloperMode.keepsAwake()
    return G_reader_settings:nilOrTrue(KEEP_AWAKE)
end

function DeveloperMode.setKeepAwake(on)
    G_reader_settings:saveSetting(KEEP_AWAKE, on and true or false)
    DeveloperMode.update()
end

--- Whether requests from an SSH session are looked for. On unless switched off.
function DeveloperMode.takesRequests()
    return G_reader_settings:nilOrTrue(REQUESTS)
end

function DeveloperMode.setRequests(on)
    G_reader_settings:saveSetting(REQUESTS, on and true or false)
    DeveloperMode.update()
end

--- Whether the SSH server starts with KOReader. On unless switched off.
function DeveloperMode.startsSSH()
    return G_reader_settings:nilOrTrue(SSH)
end

--- Runs a shell command; returns its status. A seam for specs.
function DeveloperMode.execute(cmd)
    return os.execute(cmd)
end

--- KOReader's dropbear is next to reader.lua, where the SSH plugin finds it. A seam for specs.
function DeveloperMode.hasSSHServer()
    return util.pathExists("dropbear")
end

local function path(name)
    return DeveloperMode.REQUEST_DIR .. "/" .. name
end

local function exists(file)
    return lfs.attributes(file, "mode") ~= nil
end

local function writeFile(file, text)
    local tmp = file .. ".part"
    local f = assert(io.open(tmp, "w"))
    f:write(text)
    f:close()
    assert(os.rename(tmp, file))
end

local function ensureRequestDir()
    if not exists(DeveloperMode.REQUEST_DIR) then
        assert(lfs.mkdir(DeveloperMode.REQUEST_DIR))
    end
end

--- Bring everything in line with the switch and the power state. Safe to call often:
-- it changes only what differs. Called at start, on each switch, and on resume.
function DeveloperMode.update()
    DeveloperMode.guard("applying the switch", function()
        local on = DeveloperMode.isEnabled()
        if on then
            if not state.ssh_checked and DeveloperMode.startsSSH() then
                state.ssh_checked = true
                DeveloperMode.guard("starting the SSH server", DeveloperMode.startSSH)
            end
        else
            state.ssh_checked = false
            DeveloperMode.guard("stopping the SSH server", DeveloperMode.stopSSHIfOurs)
        end
        DeveloperMode.guard("keeping the device awake", DeveloperMode.setHold, on and DeveloperMode.keepsAwake())
        DeveloperMode.guard("watching for requests", DeveloperMode.setWatching, on and DeveloperMode.takesRequests())
    end)
end

-- SSH ------------------------------------------------------------------------------

local function readPid()
    local f = io.open(DeveloperMode.SSH_PID_FILE, "r")
    if not f then return nil end
    local pid = tonumber(f:read("*l") or "")
    f:close()
    return pid
end

-- The pid of the running SSH server, or nil. A pid file whose process is gone is
-- removed, so neither we nor the plugin take a dead server for a running one.
local function runningSSHPid()
    local pid = readPid()
    if not pid then return nil end
    if util.pathExists("/proc/" .. pid) then return pid end
    os.remove(DeveloperMode.SSH_PID_FILE)
    return nil
end

local function sshPort()
    local port = tostring(G_reader_settings:readSetting("SSH_port") or "2222")
    if not port:match("^%d+$") then port = "2222" end
    return port
end

--- Start the SSH server with key login only, unless one is already running.
function DeveloperMode.startSSH()
    if not DeveloperMode.hasSSHServer() then
        logger.info("Developer mode: no dropbear here, so no SSH server")
        return
    end
    local pid = runningSSHPid()
    if pid then
        local f = io.open("/proc/" .. pid .. "/cmdline", "r")
        local cmdline = f and f:read("*a") or ""
        if f then f:close() end
        if not cmdline:find("%z%-s%z") and not cmdline:find("%z%-s$") then
            logger.warn("Developer mode: an SSH server started by hand is running, maybe with password login; leaving it alone")
        end
        return
    end
    local ssh_dir = DataStorage:getFullDataDir() .. "/settings/SSH"
    if not util.pathExists(ssh_dir) then
        lfs.mkdir(ssh_dir)
    end
    local keys = lfs.attributes(ssh_dir .. "/authorized_keys", "size")
    if not keys or keys == 0 then
        logger.warn("Developer mode: no keys in", ssh_dir .. "/authorized_keys", "- nobody can log in until one is added")
    end
    -- As the SSH plugin does: Kobo's init scripts do not set up pseudoterminals.
    if Device:isKobo() then
        DeveloperMode.execute([[if [ ! -d "/dev/pts" ] ; then mkdir -p /dev/pts; mount -t devpts devpts /dev/pts; fi]])
    end
    -- -s: no password login, whatever the SSH plugin's own settings say.
    local cmd = string.format("./dropbear -E -R -p %s -P %s -s", sshPort(), DeveloperMode.SSH_PID_FILE)
    logger.info("Developer mode: starting the SSH server:", cmd)
    if DeveloperMode.execute(cmd) == 0 then
        ensureRequestDir()
        writeFile(path(SSH_MARKER), "")
    else
        logger.err("Developer mode: the SSH server did not start")
    end
end

--- Whether an SSH server is running (ours or the plugin's: they share the pid file).
function DeveloperMode.isSSHRunning()
    return runningSSHPid() ~= nil
end

--- Stop the SSH server if developer mode started it.
function DeveloperMode.stopSSHIfOurs()
    if not exists(path(SSH_MARKER)) then return end
    DeveloperMode.stopSSH()
end

--- Stop the running SSH server, whoever started it. Sessions already open stay open.
function DeveloperMode.stopSSH()
    local pid = runningSSHPid()
    if pid then
        logger.info("Developer mode: stopping the SSH server, pid", pid)
        DeveloperMode.execute(string.format("kill -TERM %d", pid))
        for _ = 1, 20 do
            if not util.pathExists("/proc/" .. pid) then break end
            ffiutil.sleep(0.1)
        end
        if not util.pathExists("/proc/" .. pid) then
            os.remove(DeveloperMode.SSH_PID_FILE)
        end
    end
    os.remove(path(SSH_MARKER))
end

--- The developer menu's SSH switch: start or stop the server now, and remember it.
function DeveloperMode.setSSH(on)
    G_reader_settings:saveSetting(SSH, on and true or false)
    if on then
        state.ssh_checked = true
        DeveloperMode.guard("starting the SSH server", DeveloperMode.startSSH)
    else
        DeveloperMode.guard("stopping the SSH server", DeveloperMode.stopSSH)
    end
end

--- The address to reach the SSH server at, as "address:port", or nil.
-- A wireless interface's IPv4 address first, then any other but the loopback.
function DeveloperMode.address()
    local ok, address = pcall(function()
        local NetInfo = require("ffi/netinfo")
        local ni = NetInfo:new()
        local found, fallback
        for _, iface in ipairs(ni:retrieve()) do
            if iface.ipv4 and iface.name ~= "lo" then
                if iface.wireless and not found then found = iface.ipv4 end
                fallback = fallback or iface.ipv4
            end
        end
        ni:free()
        return found or fallback
    end)
    if ok and address then return address .. ":" .. sshPort() end
    return nil
end

-- Staying awake ---------------------------------------------------------------------

--- Hold standby and autosuspend off (true), or let go (false).
function DeveloperMode.setHold(hold)
    if hold and not state.holding then
        logger.info("Developer mode: keeping the device awake")
        UIManager:preventStandby()
        state.pause_before = PluginShare.pause_auto_suspend
        PluginShare.pause_auto_suspend = true
        state.holding = true
        DeveloperMode.guard("holding the Wi-Fi idle timer", DeveloperMode.holdWifiTimer)
        UIManager:scheduleIn(DeveloperMode.WIFI_CHECK_SECONDS, DeveloperMode.checkWifi)
        UIManager:scheduleIn(DeveloperMode.HOLD_CHECK_SECONDS, DeveloperMode.keepHold)
    elseif not hold and state.holding then
        logger.info("Developer mode: letting the device sleep again")
        UIManager:unschedule(DeveloperMode.checkWifi)
        UIManager:unschedule(DeveloperMode.keepHold)
        UIManager:allowStandby()
        -- Put back what was there, unless something else changed it meanwhile.
        if PluginShare.pause_auto_suspend == true then
            PluginShare.pause_auto_suspend = state.pause_before
        end
        state.pause_before = nil
        state.holding = false
        DeveloperMode.guard("giving back the Wi-Fi idle timer", DeveloperMode.releaseWifiTimer)
    end
end

--[[--
The pause is one shared flag, and setting it once does not last: KOReader's AutoTurn
plugin sets `PluginShare.pause_auto_suspend` to false each time a book closes and on
each suspend, whether or not AutoTurn is in use. So while the device is kept awake, the
pause is put back here on a timer, and again on resume.
]]
function DeveloperMode.keepHold()
    UIManager:unschedule(DeveloperMode.keepHold)
    if not state.holding then return end
    if PluginShare.pause_auto_suspend ~= true then
        logger.info("Developer mode: the autosuspend pause was cleared, putting it back")
        PluginShare.pause_auto_suspend = true
    end
    UIManager:scheduleIn(DeveloperMode.HOLD_CHECK_SECONDS, DeveloperMode.keepHold)
end

--[[--
KOReader's "Turn Wi-Fi off when idle" (`auto_disable_wifi`, in NetworkListener) turns
Wi-Fi off after five minutes with almost no traffic, which an idle SSH server is. While
the device is kept awake, its check is taken off the schedule, here and each time Wi-Fi
connects (NetworkListener schedules it again then). The setting itself is untouched.
]]
function DeveloperMode.holdWifiTimer()
    local NetworkListener = require("ui/network/networklistener")
    NetworkListener:_unscheduleActivityCheck()
end

-- Letting go: if the setting is on and Wi-Fi is up, its check starts again.
function DeveloperMode.releaseWifiTimer()
    if not G_reader_settings:isTrue("auto_disable_wifi") then return end
    local NetworkMgr = require("ui/network/manager")
    if not NetworkMgr:isConnected() then return end
    local NetworkListener = require("ui/network/networklistener")
    NetworkListener:_unscheduleActivityCheck()
    NetworkListener:_scheduleActivityCheck()
end

--- Once, after the hold starts or a resume: if Wi-Fi was left on but is down, bring it back.
function DeveloperMode.checkWifi()
    DeveloperMode.guard("bringing Wi-Fi back", function()
        if not state.holding or not Device:hasWifiRestore() then return end
        local NetworkMgr = require("ui/network/manager")
        if NetworkMgr:isWifiOn() or not G_reader_settings:isTrue("wifi_was_on") then return end
        logger.info("Developer mode: Wi-Fi was left on but is down, restoring it")
        NetworkMgr:restoreWifiAsync()
        NetworkMgr:scheduleConnectivityCheck()
    end)
end

-- Requests from an SSH session -------------------------------------------------------

local function writeStatus()
    if not exists(DeveloperMode.REQUEST_DIR) and not state.watching then return end
    ensureRequestDir()
    local pid = C.getpid()
    writeFile(path("status"), string.format("pid=%d\nwatching=%s\n", pid, state.watching and "yes" or "no"))
end

--- Look for requests (true) or stop looking (false).
function DeveloperMode.setWatching(watch)
    if watch and not state.watching then
        ensureRequestDir()
        -- A request made while nobody was looking is stale: drop it, do not act on it.
        os.remove(path("restart"))
        os.remove(path("shot"))
        state.watching = true
        writeStatus()
        UIManager:scheduleIn(DeveloperMode.CHECK_SECONDS, DeveloperMode.checkRequests)
    elseif not watch and state.watching then
        UIManager:unschedule(DeveloperMode.checkRequests)
        state.watching = false
        writeStatus()
    elseif not watch and not state.status_checked then
        -- A status file left by an earlier run would say it is still watching.
        state.status_checked = true
        if exists(path("status")) then writeStatus() end
    end
end

--- Write the screen to `screen.png` in the request folder; returns its path.
function DeveloperMode.writeScreen()
    local Screen = Device.screen
    local part, final = path("screen-part.png"), path("screen.png")
    os.remove(part)
    local ok, err = Screen:shot(part)
    if ok == false then error(err or "Screen:shot failed") end
    assert(os.rename(part, final))
    logger.info("Developer mode: wrote the screen to", final)
    return final
end

function DeveloperMode.checkRequests()
    if not state.watching then return end
    DeveloperMode.guard("handling a request", function()
        if exists(path("shot")) then
            -- Remove the request first: if that fails, do nothing rather than repeat.
            if os.remove(path("shot")) then
                DeveloperMode.guard("writing the screen", DeveloperMode.writeScreen)
            end
        end
        if exists(path("restart")) then
            if os.remove(path("restart")) then
                logger.info("Developer mode: restarting KOReader, as asked over SSH")
                -- As the menu's Restart does: close the book or the file browser, then exit 85.
                UIManager:broadcastEvent(Event:new("Restart"))
            else
                logger.err("Developer mode: could not remove the restart request, so not restarting")
            end
        end
    end)
    if state.watching then
        UIManager:scheduleIn(DeveloperMode.CHECK_SECONDS, DeveloperMode.checkRequests)
    end
end

-- The mark --------------------------------------------------------------------------

DeveloperMode.MARK = "DEV"

--- The mark's text, or nil when developer mode is off.
function DeveloperMode.mark()
    local ok, on = pcall(DeveloperMode.isEnabled)
    if ok and on then return DeveloperMode.MARK end
    return nil
end

--- Restart KOReader at once, the way the menu's Restart does (no question asked).
function DeveloperMode.restart()
    logger.info("Developer mode: restarting KOReader")
    UIManager:broadcastEvent(Event:new("Restart"))
end

--- Save the screen as it is to KOReader's screenshot folder; returns the file.
function DeveloperMode.saveScreenshot(ui)
    local dir = ui and ui.screenshot and ui.screenshot:getScreenshotDir()
        or DataStorage:getFullDataDir() .. "/screenshots"
    util.makePath(dir)
    local file = os.date(dir .. "/developer_%Y-%m-%d_%H%M%S.png")
    local ok, err = Device.screen:shot(file)
    if ok == false then error(err or "Screen:shot failed") end
    logger.info("Developer mode: saved the screen to", file)
    return file
end

-- The switch, and the module that hears resume and Wi-Fi events ---------------------

--- The switch, as a menu item for both the reader's and the file browser's menus.
function DeveloperMode.menuItem()
    return {
        text = _("Developer mode"),
        sorting_hint = "setting",
        help_text = _([[Starts the SSH server with key login only, keeps the device awake on Wi-Fi, and lets a computer restart KOReader and take screenshots over SSH. Leave it off for ordinary reading.]]),
        checked_func = function() return DeveloperMode.isEnabled() end,
        callback = function()
            DeveloperMode.setEnabled(not DeveloperMode.isEnabled())
            -- Show or hide the mark on the screens under the menu.
            UIManager:setDirty("all", "ui")
        end,
    }
end

-- One instance is registered in each file browser and reader, to hear resume and Wi-Fi events.
function DeveloperMode:init()
    DeveloperMode.guard("adding the menu item", function()
        if self.ui and self.ui.menu then
            self.ui.menu:registerToMainMenu(self)
        end
    end)
    -- Now, before the plugins load: if the SSH plugin is set to start its server with
    -- KOReader, ours is already running with key login only, and the plugin leaves it.
    DeveloperMode.update()
end

function DeveloperMode:addToMainMenu(menu_items)
    -- The key sorts it just after the new interface's switch, `unified_interface`,
    -- at the end of the Settings tab.
    menu_items.unified_interface_developer_mode = DeveloperMode.menuItem()
end

function DeveloperMode:onResume()
    DeveloperMode.update()
    -- The sleep turned Wi-Fi off (NetworkListener:onSuspend): bring it back.
    if state.holding then
        -- And AutoTurn cleared the autosuspend pause on the way down.
        DeveloperMode.keepHold()
        UIManager:unschedule(DeveloperMode.checkWifi)
        UIManager:scheduleIn(DeveloperMode.WIFI_CHECK_SECONDS, DeveloperMode.checkWifi)
    end
end

-- Wi-Fi came up: NetworkListener has just put its idle check on the schedule (or will,
-- in this same event); take it off again after it, while the device is kept awake.
function DeveloperMode:onNetworkConnected()
    if not state.holding then return end
    UIManager:nextTick(function()
        if state.holding then DeveloperMode.guard("holding the Wi-Fi idle timer", DeveloperMode.holdWifiTimer) end
    end)
end

return DeveloperMode
