--[[--
The light popover: what the sun in the reading bars opens, with the new interface on
(see @{ui.unifiedinterface}). It takes the place of the stock frontlight dialog there;
the stock dialog is unchanged and is still what the light gestures and menus open.

A layered menu (@{ui.widget.layeredmenu}) with four rows:

* Light: on or off.
* Brightness: the value, a rail with a knob, ticks at the tens, and a door. A tap on
  the rail, or a drag that ends on it, lands on the nearest ten percent; the door opens
  the level a hardware step at a time, and the scale's lowest and highest levels.
* Warmth: the value and a full-width rail with one stop per hardware position (from the
  power daemon's `fl_warmth_min` and `fl_warmth_max`), and no door: there is nothing
  finer. Only on devices with natural light.
* Follow the sun: the automatic warmth plugin's mode, opening a layer with Off, By the
  sun where I am, By a schedule, and the place and schedule. Only when that plugin is
  loaded.

@module ui.lightpopover
]]

local Device = require("device")
local _ = require("gettext")

local LightPopover = {}

-- The automatic warmth plugin's modes (plugins/autowarmth.koplugin/main.lua).
local MODE_OFF, MODE_SUN, MODE_SCHEDULE = 0, 1, 2

-- Brightness: a tap lands on a multiple of this share of the range (the tens).
local BRIGHTNESS_SNAP_SHARE = 1 / 10

local function percent(value, low, high)
    if high <= low then return 0 end
    return math.floor(100 * (value - low) / (high - low) + 0.5)
end

-- Positions along a slider of `stops` stops: every stop when there are few, else the tens.
local function ticksFor(stops)
    local last = stops - 1
    local ticks = {}
    if last <= 20 then
        for p = 0, last do table.insert(ticks, p) end
    else
        for k = 0, 10 do table.insert(ticks, math.floor(last * k / 10 + 0.5)) end
    end
    local long = { 0, last }
    if last % 2 == 0 then table.insert(long, last / 2) end
    return ticks, long
end

--- The brightness row's slider: positions are the hardware's steps from `fl_min`.
function LightPopover.brightnessSlider(powerd)
    local low, high = powerd.fl_min, powerd.fl_max
    local stops = high - low + 1
    local ticks, long = ticksFor(stops)
    if stops - 1 > 20 then
        long = { 0, math.floor((stops - 1) / 2 + 0.5), stops - 1 }
    end
    local slider = {
        stops = stops,
        snap = (stops - 1) * BRIGHTNESS_SNAP_SHARE,
        ticks = ticks, long_ticks = long,
        -- The level kept for the light, also while it is off.
        get = function() return (powerd.fl_intensity or powerd:frontlightIntensity()) - low end,
        set = function(position)
            local level = low + position
            if level <= low then
                powerd:turnOffFrontlight()
            else
                powerd:setIntensity(level)
                if not powerd:isFrontlightOn() then powerd:turnOnFrontlight() end
            end
            powerd:updateResumeFrontlightState()
        end,
    }
    slider.door = function() return LightPopover.brightnessDoor(powerd, slider) end
    return slider
end

--[[--
What Brightness's door opens: the level a hardware step at a time, and the two ends of
the scale, "Lowest" (the lowest level that is still on) and "Highest". No default rows:
the reader has no default brightness.
]]
function LightPopover.brightnessDoor(powerd, slider)
    local low, high = powerd.fl_min, powerd.fl_max
    local function levelText(level) return percent(level, low, high) .. "%" end
    local function level() return low + slider.get() end
    local function setLevel(l) slider.set(math.max(0, math.min(high - low, l - low))) end
    local function goTo(l)
        return function() if level() ~= l or not powerd:isFrontlightOn() then setLevel(l) end end
    end
    return {
        {
            text = _("Brightness"), row_kind = "number",
            value_func = function() return levelText(level()) end,
            decrease_callback = function() if level() > low then setLevel(level() - 1) end end,
            increase_callback = function() if level() < high then setLevel(level() + 1) end end,
        },
        {
            text = _("Lowest"), row_kind = "action", keep_menu_open = true,
            value_func = function() return levelText(low + 1) end,
            callback = goTo(low + 1),
        },
        {
            text = _("Highest"), row_kind = "action", keep_menu_open = true,
            value_func = function() return levelText(high) end,
            callback = goTo(high),
        },
    }
end

--- The warmth row's slider: one stop per hardware position.
function LightPopover.warmthSlider(powerd)
    local low, high = powerd.fl_warmth_min, powerd.fl_warmth_max
    local stops = high - low + 1
    local ticks, long = ticksFor(stops)
    return {
        stops = stops,
        ticks = ticks, long_ticks = long,
        get = function() return powerd:toNativeWarmth(powerd:frontlightWarmth()) - low end,
        set = function(position) powerd:setWarmth(powerd:fromNativeWarmth(low + position)) end,
    }
end

--- The automatic warmth plugin of `ui`, if it is loaded.
function LightPopover.autoWarmth(ui)
    local plugin = ui and ui.autowarmth
    if plugin and plugin.getLocationMenu and plugin.getScheduleMenu then return plugin end
end

local function modeOf(plugin) return plugin.activate or MODE_OFF end

local function setMode(plugin, mode)
    -- As the plugin's own "Activate" menu does, without its notification.
    plugin.activate = mode
    G_reader_settings:saveSetting("autowarmth_activate", mode)
    plugin:scheduleMidnightUpdate()
end

--- The layer "Follow the sun" opens: the plugin's mode, its place and its schedule.
function LightPopover.followTheSunItems(plugin)
    local function choice(text, mode, separator)
        return {
            text = text, radio = true, separator = separator,
            checked_func = function() return modeOf(plugin) == mode end,
            callback = function() setMode(plugin, mode) end,
        }
    end
    return {
        choice(_("Off"), MODE_OFF),
        choice(_("By the sun where I am"), MODE_SUN),
        choice(_("By a schedule"), MODE_SCHEDULE, true),
        {
            -- The plugin's own latitude and longitude dialog.
            text = _("Where I am"), row_kind = "dialog", keep_menu_open = true,
            enabled_func = function() return modeOf(plugin) == MODE_SUN end,
            callback = function(layer) plugin:getLocationMenu()[2].callback(layer) end,
        },
        {
            -- The plugin's own schedule, with its time dialogs.
            text = _("Schedule"),
            enabled_func = function() return modeOf(plugin) == MODE_SCHEDULE end,
            sub_item_table_func = function() return plugin:getScheduleMenu() end,
        },
    }
end

local function followTheSunValue(plugin)
    local mode = modeOf(plugin)
    if mode == MODE_OFF then return _("Off") end
    if mode == MODE_SUN then return _("By the sun") end
    if mode == MODE_SCHEDULE then return _("By a schedule") end
    return _("Mixed") -- the plugin's "closer to noon" or "closer to midnight"
end

--- The popover's rows, for `ui` (a ReaderUI, for the automatic warmth plugin).
function LightPopover.items(ui, powerd)
    powerd = powerd or Device:getPowerDevice()
    local items = {
        {
            text = _("Light"),
            checked_func = function() return powerd:isFrontlightOn() end,
            callback = function()
                powerd:toggleFrontlight()
                powerd:updateResumeFrontlightState()
            end,
        },
        {
            text = _("Brightness"), row_kind = "slider",
            slider = LightPopover.brightnessSlider(powerd),
            value_func = function()
                return percent(powerd.fl_intensity or powerd:frontlightIntensity(), powerd.fl_min, powerd.fl_max) .. "%"
            end,
        },
    }
    if Device:hasNaturalLight() then
        table.insert(items, {
            text = _("Warmth"), row_kind = "slider",
            slider = LightPopover.warmthSlider(powerd),
            value_func = function() return math.floor(powerd:frontlightWarmth() + 0.5) .. "%" end,
        })
    end
    local plugin = LightPopover.autoWarmth(ui)
    if plugin then
        table.insert(items, {
            text = _("Follow the sun"),
            value_func = function() return followTheSunValue(plugin) end,
            sub_item_table_func = function() return LightPopover.followTheSunItems(plugin) end,
        })
    end
    return items
end

--[[--
Show the popover anchored to `anchor` (the sun's cell), inside `bounds`. Returns the
layered menu. `close_callback` runs when it closes.
]]
function LightPopover.show(ui, anchor, bounds, close_callback)
    local LayeredMenu = require("ui/widget/layeredmenu")
    local UIManager = require("ui/uimanager")
    local menu = LayeredMenu:new{
        title = _("Light"),
        item_table = LightPopover.items(ui),
        design_w = 324,
        anchor = anchor,
        bounds = bounds,
        close_callback = close_callback,
    }
    UIManager:show(menu)
    return menu
end

return LightPopover
