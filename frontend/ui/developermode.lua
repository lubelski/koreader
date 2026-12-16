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
  The power button still puts it to sleep. On battery that sleep is real and nothing
  reaches the device until the button wakes it. On an MTK Kobo (a Clara BW, say) on the
  charger, the kernel's part of a sleep is skipped and KOReader keeps running behind the
  sleep screen; Wi-Fi, which the sleep turns off, is brought back then (`watchSleep`), so
  the device stays reachable and a `wake` request can wake it.
- Remote requests (`developer_mode_requests`, on by default): KOReader looks once a
  second for a request file in `REQUEST_DIR`, which an SSH session makes with `touch`:
  `restart` restarts KOReader the way the menu does, `shot` writes the screen to
  `screen.png` there, `wake` and `sleep` do what the power button does (each only when
  it would change something), and `refreshes` writes the record of the last refreshes
  sent to the screen to `refreshes.txt` there. The running state is written to
  `status` there: the pid, whether it is watching, whether the device is asleep and
  charging, and whether a sleep now would leave it reachable (`remote_wake`).
- A small "DEV" mark shows in the library's top bar and on the reading bars. A tap on
  it opens the developer menu (ui/developermenu), with the three switches above.
- Menu drawing (`developer_menu_drawing`, "as_now" by default, and "Dither menus",
  `developer_menu_dithering`, on by default): an experiment in how
  layered menus ask the screen to show them, chosen in the developer menu, and a record
  of the refreshes sent to the screen (ui/menudrawingtrial). Ignored, and nothing
  recorded, while developer mode is off.
- The header's small line (`developer_header_small_line_size`, 12 by default, and
  `developer_header_small_line_capitals`, off by default): how small the name of the
  place a way back goes to can be drawn (ui/widget/waybackheader). Ignored while
  developer mode is off.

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
local MenuDrawingTrial = require("ui/menudrawingtrial")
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
local MENU_DRAWING = "developer_menu_drawing"
local MENU_DITHERING = "developer_menu_dithering"
local HEADER_SMALL_LINE_SIZE = "developer_header_small_line_size"
local HEADER_SMALL_LINE_CAPITALS = "developer_header_small_line_capitals"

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
-- How often, while asleep with the device kept awake, to look at Wi-Fi and the charger, in
-- seconds. Well under the 15 seconds between `Kobo:suspend`'s attempts, so Wi-Fi brought back
-- during a sleep on the charger is taken down soon after the charger comes out.
DeveloperMode.SLEEP_CHECK_SECONDS = 5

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
    status_text = nil,    -- what was last written to the status file
    wifi_kept = false,    -- Wi-Fi was brought back by us during this sleep
}

-- For specs: forget the process state.
function DeveloperMode.resetForTest()
    UIManager:unschedule(DeveloperMode.checkRequests)
    UIManager:unschedule(DeveloperMode.checkWifi)
    UIManager:unschedule(DeveloperMode.keepHold)
    UIManager:unschedule(DeveloperMode.watchSleep)
    MenuDrawingTrial.resetForTest()
    state = { ssh_checked = false, holding = false, pause_before = nil, watching = false, status_checked = false,
              status_text = nil, wifi_kept = false }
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

-- An experiment, to be judged on the device: how a layered menu asks the screen to show
-- it (see ui/menudrawingtrial). "as_now" is the house way; "one_bit" is the one called DU.
DeveloperMode.MENU_DRAWINGS = { "as_now", "one_bit", "gl16", "a2", "together", "wait" }

--- The way layered menus are drawn: the saved choice while developer mode is on, and
-- "as_now" while it is off, or when nothing (or something unknown, such as a way
-- taken out of the trial) is saved.
function DeveloperMode.menuDrawing()
    if not DeveloperMode.isEnabled() then return "as_now" end
    local way = G_reader_settings:readSetting(MENU_DRAWING)
    for _, known in ipairs(DeveloperMode.MENU_DRAWINGS) do
        if way == known then return way end
    end
    return "as_now"
end

--- Save the way layered menus are drawn, now; it applies to the next menu opened.
function DeveloperMode.setMenuDrawing(way)
    G_reader_settings:saveSetting(MENU_DRAWING, way)
    G_reader_settings:flush()
end

--- Whether layered menus' refreshes may carry the dithering flag ("Dither menus", a
-- part of the Menu drawing trial): on unless switched off, and on while developer mode
-- is off.
function DeveloperMode.menuDithering()
    if not DeveloperMode.isEnabled() then return true end
    return G_reader_settings:nilOrTrue(MENU_DITHERING)
end

--- Save "Dither menus", now; it applies to the next menu opened.
function DeveloperMode.setMenuDithering(on)
    G_reader_settings:saveSetting(MENU_DITHERING, on and true or false)
    G_reader_settings:flush()
end

-- The small line of a header with a way back (ui/widget/waybackheader), to judge small
-- type on the panel: its size, in design units (12 as drawn), and capitals.
DeveloperMode.HEADER_SMALL_LINE_SIZES = { 12, 11, 10, 9, 8 }

--- The header's small line's size: the saved choice while developer mode is on, else 12.
function DeveloperMode.headerSmallLineSize()
    if not DeveloperMode.isEnabled() then return 12 end
    local size = G_reader_settings:readSetting(HEADER_SMALL_LINE_SIZE)
    for _, known in ipairs(DeveloperMode.HEADER_SMALL_LINE_SIZES) do
        if size == known then return size end
    end
    return 12
end

--- Save the header's small line's size, now; it applies to the next page or list opened.
function DeveloperMode.setHeaderSmallLineSize(size)
    G_reader_settings:saveSetting(HEADER_SMALL_LINE_SIZE, size)
    G_reader_settings:flush()
end

--- Whether the header's small line is in capitals: off unless set, and off while
-- developer mode is off.
function DeveloperMode.headerSmallLineCapitals()
    if not DeveloperMode.isEnabled() then return false end
    return G_reader_settings:isTrue(HEADER_SMALL_LINE_CAPITALS)
end

--- Save "Small line in capitals", now; it applies to the next page or list opened.
function DeveloperMode.setHeaderSmallLineCapitals(on)
    G_reader_settings:saveSetting(HEADER_SMALL_LINE_CAPITALS, on and true or false)
    G_reader_settings:flush()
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
        DeveloperMode.guard("recording refreshes", MenuDrawingTrial.setRecording, on)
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
        UIManager:unschedule(DeveloperMode.watchSleep)
        state.wifi_kept = false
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
        -- A restore already under way (one started during a sleep on the charger, say).
        if NetworkMgr.pending_connectivity_check then return end
        logger.info("Developer mode: Wi-Fi was left on but is down, restoring it")
        NetworkMgr:restoreWifiAsync()
        NetworkMgr:scheduleConnectivityCheck()
    end)
end

-- Asleep on the charger ---------------------------------------------------------------

--- Whether the device is asleep: what the power button reads to choose between waking
-- and sleeping (`PowerRelease` in the Kobo's event handlers). A sleep screen left up after
-- a wake, waiting for a tap (`screen_saver_lock`), counts as awake, as it does there.
function DeveloperMode.isAsleep()
    return Device.screen_saver_mode and not Device.screen_saver_lock and true or false
end

--- Whether the device is on power: true, false, or nil when it cannot tell. A seam for specs.
function DeveloperMode.isCharging()
    local ok, charging = pcall(function() return Device:getPowerDevice():isCharging() end)
    if not ok then return nil end
    return charging and true or false
end

--- Whether a sleep on the charger leaves KOReader running on this device. True on MTK Kobos:
-- `Kobo:suspend` skips the kernel's part while charging ("device is plugged in and would
-- otherwise crash") and tries again every 15 seconds. A seam for specs.
function DeveloperMode.skipsSleepOnCharger()
    return Device:isKobo() and Device.isMTK ~= nil and Device:isMTK() and true or false
end

--- Whether a sleep now leaves KOReader running, so that Wi-Fi is kept up and a `wake`
-- request is heard: Keep awake holds, and the device skips the sleep on the charger.
function DeveloperMode.sleepKeepsRunning()
    return state.holding and DeveloperMode.skipsSleepOnCharger() and DeveloperMode.isCharging() == true
end

-- If Wi-Fi was left on but is down, start bringing it back (not twice at once).
local function keepWifiUp()
    if not Device:hasWifiRestore() or not G_reader_settings:isTrue("wifi_was_on") then return end
    local NetworkMgr = require("ui/network/manager")
    -- Up, or on its way up. A restore that fails gives up after a while and clears
    -- `wifi_was_on`, so this does not try again and again.
    if NetworkMgr:isWifiOn() or NetworkMgr.pending_connectivity_check then return end
    logger.info("Developer mode: asleep on the charger, so KOReader keeps running: bringing Wi-Fi back")
    state.wifi_kept = true
    NetworkMgr:restoreWifiAsync()
    NetworkMgr:scheduleConnectivityCheck()
end

-- The charger is out, so the next attempt to sleep is a real one: take down the Wi-Fi we
-- brought back, a restore still on its way included, before the kernel sleeps.
-- `Kobo:suspend` turns Wi-Fi off itself when it is on; this also stops a restore that
-- has not loaded the Wi-Fi module yet, which that check would miss.
local function dropKeptWifi()
    if not state.wifi_kept then return end
    state.wifi_kept = false
    logger.info("Developer mode: the charger is out, so the sleep will be a real one: turning Wi-Fi off again")
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:disableWifi()
end

--[[--
While asleep with Keep awake on, every `SLEEP_CHECK_SECONDS`. The sleep turns Wi-Fi off
(`Device:onPowerEvent`, before the Suspend event), and again on each charger or cover
event while asleep. If the sleep leaves KOReader running (an MTK Kobo on the charger),
Wi-Fi is brought back here, so SSH answers and a `wake` request is heard. If the charger
comes out, it is turned off again. Nothing else in the sleep changes: the sleep screen,
the frontlight and `Kobo:suspend`'s attempts every 15 seconds are KOReader's own.
]]
function DeveloperMode.watchSleep()
    UIManager:unschedule(DeveloperMode.watchSleep)
    if not state.holding or not DeveloperMode.isAsleep() then
        state.wifi_kept = false
        return
    end
    DeveloperMode.guard("keeping Wi-Fi up through the sleep", function()
        if DeveloperMode.sleepKeepsRunning() then
            keepWifiUp()
        else
            dropKeptWifi()
        end
    end)
    -- Elsewhere a sleep stops everything, this timer included, until the device wakes.
    if DeveloperMode.skipsSleepOnCharger() then
        UIManager:scheduleIn(DeveloperMode.SLEEP_CHECK_SECONDS, DeveloperMode.watchSleep)
    end
end

--- Wake the device the way the power button does, if it is asleep. Returns true if it asked.
function DeveloperMode.wake()
    if not DeveloperMode.isAsleep() then
        logger.info("Developer mode: asked to wake, but the device is already awake")
        return false
    end
    local resume = UIManager.event_handlers and UIManager.event_handlers.Resume
    if not resume then error("this device has no Resume handler") end
    if Device.is_cover_closed then
        logger.info("Developer mode: waking the device, as asked over SSH; the sleep cover is closed, so it goes back to sleep, as with the power button")
    else
        logger.info("Developer mode: waking the device, as asked over SSH")
    end
    -- As UIManager:suspend does for the other way: let this round of events finish first.
    UIManager:nextTick(function() DeveloperMode.guard("waking the device", resume) end)
    return true
end

--- Put the device to sleep the way the power button (or the menu's Sleep) does, if it is
-- awake. Returns true if it asked. On battery, or on a device that sleeps on the charger
-- too, only the power button wakes it again: tools/kobo-dev.sh asks before sending this.
function DeveloperMode.sleep()
    if DeveloperMode.isAsleep() then
        logger.info("Developer mode: asked to sleep, but the device is already asleep")
        return false
    end
    logger.info("Developer mode: putting the device to sleep, as asked over SSH;",
        DeveloperMode.sleepKeepsRunning() and "on the charger it stays reachable" or "it will not answer until woken by hand")
    UIManager:suspend()
    return true
end

-- Requests from an SSH session -------------------------------------------------------

-- The requests, in the order they are handled when several wait at once.
local REQUEST_NAMES = { "shot", "refreshes", "restart", "wake", "sleep" }

local function yesNo(value)
    if value == nil then return "unknown" end
    return value and "yes" or "no"
end

-- The status file's text: one `name=value` per line.
local function statusText()
    local charging = DeveloperMode.isCharging()
    return string.format("pid=%d\nwatching=%s\nasleep=%s\ncharging=%s\nremote_wake=%s\n",
        C.getpid(),
        yesNo(state.watching),
        yesNo(DeveloperMode.isAsleep()),
        yesNo(charging),
        -- Whether a sleep now (or the one under way) leaves the device reachable and a
        -- `wake` request heard. Only while watching: nobody hears it otherwise.
        yesNo(state.watching and DeveloperMode.sleepKeepsRunning()))
end

local function writeStatus()
    if not exists(DeveloperMode.REQUEST_DIR) and not state.watching then return end
    ensureRequestDir()
    local text = statusText()
    -- Noted first: if the write fails, it is not tried again every second.
    state.status_text = text
    writeFile(path("status"), text)
end

-- While watching: write the status again if something in it changed (asleep, charging).
local function refreshStatus()
    if not state.watching then return end
    if statusText() ~= state.status_text then writeStatus() end
end

--- Look for requests (true) or stop looking (false).
function DeveloperMode.setWatching(watch)
    if watch and not state.watching then
        ensureRequestDir()
        -- A request made while nobody was looking is stale: drop it, do not act on it.
        for _, name in ipairs(REQUEST_NAMES) do
            os.remove(path(name))
        end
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

--- Write the record of the last refreshes sent to the screen to `refreshes.txt` in the
-- request folder, oldest first, one line each; returns its path.
function DeveloperMode.writeRefreshes()
    local final = path("refreshes.txt")
    writeFile(final, MenuDrawingTrial.text())
    logger.info("Developer mode: wrote the record of refreshes to", final)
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
        if exists(path("refreshes")) then
            if os.remove(path("refreshes")) then
                DeveloperMode.guard("writing the record of refreshes", DeveloperMode.writeRefreshes)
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
        if exists(path("wake")) then
            if os.remove(path("wake")) then
                DeveloperMode.guard("waking the device", DeveloperMode.wake)
            else
                logger.err("Developer mode: could not remove the wake request, so not waking")
            end
        end
        if exists(path("sleep")) then
            if os.remove(path("sleep")) then
                DeveloperMode.guard("putting the device to sleep", DeveloperMode.sleep)
            else
                logger.err("Developer mode: could not remove the sleep request, so not sleeping")
            end
        end
    end)
    DeveloperMode.guard("writing the status", refreshStatus)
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
    -- Awake again: Wi-Fi brought back during the sleep simply stays up.
    UIManager:unschedule(DeveloperMode.watchSleep)
    state.wifi_kept = false
end

-- Going to sleep: the sleep has just turned Wi-Fi off. Watch it while kept awake.
function DeveloperMode:onSuspend()
    if not state.holding then return end
    state.wifi_kept = false
    UIManager:unschedule(DeveloperMode.watchSleep)
    UIManager:scheduleIn(DeveloperMode.SLEEP_CHECK_SECONDS, DeveloperMode.watchSleep)
end

-- The charger came out. If asleep with Wi-Fi brought back, turn it off now, before
-- KOReader's own handler of this event sends the device to a real sleep.
function DeveloperMode:onNotCharging()
    if not state.wifi_kept or not DeveloperMode.isAsleep() then return end
    DeveloperMode.guard("turning Wi-Fi off as the charger came out", function()
        if DeveloperMode.isCharging() == false then dropKeptWifi() end
    end)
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
