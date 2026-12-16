--[[--
The sort: which of stock's settings goes in which section of the Settings page
(@{ui.settingspage}), in what order, and which are left off the page and why.

This file is the one place to change it. It holds no code that draws or runs a setting:
every row on the page is stock's own menu item, run by its own functions.

**To move a setting to another section,** change the section word on its line in
`PLACES`. Its place in the new section follows the order of the lines: a section's rows
are its lines, top to bottom. **To bring back a setting that is left off,** delete its
line in `LEFT_OFF` and give it a line in `PLACES`.

An address names a stock menu item:

* its menu id, as `frontend/ui/elements/filemanager_menu_order.lua` and the plug-ins
  name it (`"night_mode"`, `"screensaver"`, `"gesture_manager"`);
* or, for a row with no id, the id of the stock item it sits in, then its label as the
  source writes it in `_()`, joined by `" > "`: `"time > Duration format: %1"`. A `%1` in
  a label stands for whatever the row fills in, so a label that shows a value still
  matches in any language. A row can be named under a row named this way:
  `"filebrowser_settings > Mosaic and detailed list settings > Book info cache management"`.

`house` rows are the new interface's own items, not stock's (the house list's "Lists").

A stock item that sits in a group named in `GROUPS` and that no line here names is not
lost: it shows at the end of that group's section, as it does in stock's menu. So a
plug-in that adds a row to Network finds it on the Network section's page, and a row
added with no place (stock's "NEW:" rows) shows at the end of General. Any other stock
sub-menu that this file places is one row on its section's page that opens a page of its
own, with the rows it holds in stock, less any this file places elsewhere.

@module ui.settingssort
]]

local _ = require("gettext")

local SettingsSort = {}

--- The sections, in order, each with the hint under its name.
SettingsSort.SECTIONS = {
    { id = "general", title = _("General"), hint = _("Start-up, language, lists") },
    { id = "display", title = _("Display"), hint = _("Night mode, rotation, sleep screen") },
    { id = "light", title = _("Light"), hint = _("Brightness, warmth, timing") },
    { id = "library", title = _("Library"), hint = _("Listing, sorting, hidden files") },
    { id = "reading", title = _("Reading"), hint = _("New books, end of book, saving") },
    { id = "lookup", title = _("Lookup"), hint = _("Dictionary, Wikipedia") },
    { id = "typing", title = _("Typing"), hint = _("Keys, keyboard layouts") },
    { id = "touch", title = _("Touch"), hint = _("Taps, gestures, corners") },
    { id = "network", title = _("Network"), hint = _("Wi-Fi, when to connect") },
    { id = "device", title = _("Device"), hint = _("Time, sleep, storage") },
}

--[[--
Where each stock item goes: `{ address, section }`, in each section's order. An item a
device does not have (its conditions hide it there) is simply not found, and its line
does nothing on that device.
]]
SettingsSort.PLACES = {
    -- General
    { "language", "general" },
    { "units", "general" },
    { "time > Duration format: %1", "general" },
    { "screen_notification", "general" },
    { "filebrowser_settings > Info lists items per page: %1", "general" },
    { "house > lists", "general" },
    { "font_ui_fallbacks", "general" },
    { "unified_interface", "general" },

    -- Display
    { "night_mode", "display" },
    { "screen_rotation", "display" },
    { "screen_eink_opt", "display" },
    { "screen_dpi", "display" },
    { "color_rendering", "display" },
    { "fullscreen", "display" },
    { "screensaver", "display" },

    -- Light
    { "frontlight", "light" },
    { "autodim", "light" },
    { "autowarmth", "light" },

    -- Library
    { "filebrowser_settings > Show all files from subfolders", "library" },
    { "filebrowser_settings > Show hidden files", "library" },
    { "filebrowser_settings > Show unsupported files", "library" },
    { "filebrowser_settings > Ask to open files", "library" },
    { "filebrowser_settings > Show parent folder", "library" },
    { "filebrowser_settings > Show collection mark", "library" },
    { "show_filter", "library" },
    { "sort_by", "library" },
    { "reverse_sorting", "library" },
    { "sort_ignore_articles", "library" },
    { "sort_mixed", "library" },
    { "filebrowser_settings > Home folder settings", "library" },
    { "filebrowser_settings > History settings", "library" },
    { "filebrowser_settings > Mosaic and detailed list settings > Book info cache management", "library" },

    -- Reading
    { "document_metadata_location", "reading" },
    { "document_metadata_location_move", "reading" },
    { "document_auto_save", "reading" },
    { "document_metadata_arc", "reading" },
    { "document_end_action", "reading" },
    { "skim_dialog_position", "reading" },
    { "opening_page_location_stack", "reading" },
    { "back_to_exit", "reading" },
    { "back_in_filemanager", "reading" },
    { "back_in_reader", "reading" },
    { "menu_activate > Auto-show bottom menu", "reading" },
    { "ssh > Show SSH status in status bar", "reading" },

    -- Lookup
    { "dictionary_settings", "lookup" },
    { "wikipedia_settings", "lookup" },
    { "language_support", "lookup" },

    -- Typing
    { "keyboard_layout > Keyboard layouts: %1", "typing" },
    { "keyboard_layout > Layout-specific keyboard settings", "typing" },
    { "keyboard_layout > Remember last layout", "typing" },
    { "keyboard_layout > Swipe to input additional characters", "typing" },
    { "keyboard_layout > Keys show", "typing" },
    { "keyboard_layout > Show virtual keyboard", "typing" },
    { "gesture_intervals > Tap interval on keyboard", "typing" },
    { "external_keyboard", "typing" },

    -- Touch
    { "ignore_hold_corners", "touch" },
    { "screen_disable_double_tap", "touch" },
    { "gesture_intervals", "touch" },
    { "menu_activate", "touch" },
    { "gesture_manager", "touch" },
    { "gesture_overview", "touch" },
    { "physical_buttons_setup", "touch" },
    { "backspace_as_back", "touch" },
    { "android_volume_keys", "touch" },
    { "android_haptic_feedback", "touch" },
    { "android_back_button", "touch" },

    -- Network
    { "network_wifi", "network" },
    { "network_restore", "network" },
    { "network_powersave", "network" },
    { "network_before_wifi_action", "network" },
    { "network_after_wifi_action", "network" },
    { "network_dismiss_scan", "network" },
    { "network_info", "network" },
    { "network_proxy", "network" },
    { "ssh", "network" },

    -- Device
    { "time", "device" },
    { "device_status_alarm", "device" },
    { "autosuspend", "device" },
    { "autoshutdown", "device" },
    { "autostandby", "device" },
    { "charging_led", "device" },
    { "ignore_sleepcover", "device" },
    { "ignore_open_sleepcover", "device" },
    { "cover_events", "device" },
    { "pageturn_power", "device" },
    { "mass_storage_settings", "device" },
    { "screenshot", "device" },
    { "file_ext_assoc", "device" },
    { "screen_timeout", "device" },
    { "ignore_battery_optimizations", "device" },
    { "unified_interface_developer_mode", "device" },
}

--[[--
What is left off the page, each with its reason: `{ address, reason }`. Everything under
a left-off item is left off with it, except what `PLACES` names elsewhere.
]]
SettingsSort.LEFT_OFF = {
    { "start_with", "Does nothing with the new interface on: Home always opens." },
    { "filemanager_display_mode", "The stock file browser's display modes, and History's and Collections' (the house lists do not use them)." },
    { "filebrowser_settings > Classic mode settings", "The stock file browser's own looks: it acts on the stock file browser only." },
    { "filebrowser_settings > Mosaic and detailed list settings", "The cover browser's list settings: they act on the stock file browser only." },
    { "keyboard_layout > Keyboard appearance settings", "The house keyboard does not read them." },
}

--[[--
The stock groups whose rows are placed one by one, and the section where a row in them
that no line names goes (at its end, in stock's order). The tabs of the stock menu that
the page replaces are among them: the file browser's Display tab
(`filemanager_settings`, where stock puts a plug-in's row that names no place) and
Settings (`setting`).
]]
SettingsSort.GROUPS = {
    filemanager_settings = "general",
    setting = "general",
    filebrowser_settings = "library",
    network = "network",
    screen = "display",
    taps_and_gestures = "touch",
    navigation = "reading",
    document = "reading",
    device = "device",
    keyboard_layout = "typing",
    search_settings = "lookup",
}

--[[--
The defaults the page knows, for "N changed": `[address] = { key, default }`, a key of
`G_reader_settings` (`settings.reader.lua`) and its value when nothing was set. A setting
counts as changed when its key holds a value other than the default; while the key is
unset it is the default. A setting not listed here has a default the page cannot know
without running it, and is never counted as changed. A list of such pairs is one setting
held in several keys; it is changed when any of them is.
]]
SettingsSort.DEFAULTS = {
    -- General
    ["units"] = { "dimension_units", "mm" },
    ["time > Duration format: %1"] = { "duration_format", "classic" },
    ["house > lists"] = { "list_paging", "scroll_bar" },
    ["unified_interface"] = { "unified_interface", false },
    -- Display
    ["night_mode"] = { "night_mode", false },
    ["screen_rotation > Keep current rotation across views"] = { "lock_rotation", false },
    ["screen_rotation > Image viewer rotation > Invert default rotation in portrait mode"] =
        { "imageviewer_rotation_portrait_invert", false },
    ["screen_rotation > Image viewer rotation > Invert default rotation in landscape mode"] =
        { "imageviewer_rotation_landscape_invert", false },
    ["screen_rotation > Image viewer rotation > Auto-rotate for best fit"] =
        { "imageviewer_rotate_auto_for_best_fit", false },
    ["screen_eink_opt > Flash buttons and menu items"] = { "flash_ui", true },
    ["screen_eink_opt > Flash keyboard"] = { "flash_keyboard", true },
    ["screen_eink_opt > Avoid mandatory black flashes in UI"] = { "avoid_flashing_ui", false },
    ["screen_eink_opt > Sleep screen anti-ghosting redraws: "] = {
        { "screensaver_extra_flash_count", 0 }, { "screensaver_extra_flash_delay", 1000 } },
    ["screen_dpi"] = { "screen_dpi", nil },
    -- Light
    ["autodim > Idle time for dimmer: %1"] = { "autodim_starttime_minutes", -1 },
    ["autodim > Dimmer duration: %1"] = { "autodim_duration_seconds", 5 },
    ["autodim > Dim to %1 % of the regular brightness"] = { "autodim_fraction", 20 },
    -- Library
    ["filebrowser_settings > Show all files from subfolders"] = { "show_flat_view", false },
    ["filebrowser_settings > Show hidden files"] = { "show_hidden", false },
    ["filebrowser_settings > Show unsupported files"] = { "show_unsupported", false },
    ["filebrowser_settings > Ask to open files"] = { "file_ask_to_open", false },
    ["filebrowser_settings > Show parent folder"] = { "show_parent_folder", true },
    ["filebrowser_settings > Show collection mark"] = { "collection_show_mark", true },
    ["sort_by"] = { "collate", "strcoll" },
    ["reverse_sorting"] = { "reverse_collate", false },
    ["sort_ignore_articles"] = { "sort_ignore_articles", false },
    ["sort_mixed"] = { "collate_mixed", false },
    ["filebrowser_settings > Home folder settings > Shorten home folder"] = { "shorten_home_dir", true },
    ["filebrowser_settings > Home folder settings > Lock home folder"] = { "lock_home_folder", false },
    ["filebrowser_settings > History settings > Shorten date/time"] = { "history_datetime_short", false },
    ["filebrowser_settings > History settings > Freeze last read date of finished books"] =
        { "history_freeze_finished_books", false },
    ["filebrowser_settings > History settings > Auto-remove deleted or purged items from history"] =
        { "autoremove_deleted_items_from_history", false },
    ["filebrowser_settings > History settings > Show filename in Open previous menu items"] =
        { "open_last_menu_show_filename", false },
    -- Reading
    ["document_metadata_location"] = { "document_metadata_folder", "doc" },
    ["document_end_action > Always mark as finished"] = { "end_document_auto_mark", false },
    ["back_to_exit"] = { "back_to_exit", "prompt" },
    ["back_in_filemanager"] = { "back_in_filemanager", "default" },
    ["back_in_reader"] = { "back_in_reader", "previous_location" },
    ["opening_page_location_stack"] = { "opening_page_location_stack", false },
    ["skim_dialog_position"] = { "skim_dialog_position", nil },
    ["menu_activate > Auto-show bottom menu"] = { "show_bottom_menu", true },
    ["ssh > Show SSH status in status bar"] = { "SSH_show_in_footer", false },
    -- Typing
    ["keyboard_layout > Remember last layout"] = { "keyboard_remember_layout", true },
    ["keyboard_layout > Swipe to input additional characters"] = { "keyboard_swipes_enabled", true },
    -- Touch
    ["ignore_hold_corners"] = { "ignore_hold_corners", false },
    ["screen_disable_double_tap"] = { "disable_double_tap", true },
    -- Network
    ["network_restore"] = { "auto_restore_wifi", false },
    ["network_powersave"] = { "auto_disable_wifi", false },
    ["network_dismiss_scan"] = { "auto_dismiss_wifi_scan", true },
    ["ssh > Login with key only (SECURE, public key required)"] = { "SSH_key_only_auth", false },
    ["ssh > Login without password (DANGEROUS)"] = { "SSH_allow_no_password", false },
    ["ssh > Start SSH server with KOReader"] = { "SSH_autostart", false },
    -- Device
    ["time > 12-hour clock"] = { "twelve_hour_clock", true },
    ["charging_led"] = { "enable_charging_led", true },
    ["ignore_sleepcover"] = { "ignore_power_sleepcover", false },
    ["ignore_open_sleepcover"] = { "ignore_open_sleepcover", false },
    ["mass_storage_settings > Disable confirmation popup"] = { "mass_storage_confirmation_disabled", false },
    ["mass_storage_settings > Disable mass storage functionality"] = { "mass_storage_disabled", false },
    ["device_status_alarm > Battery level"] = { "device_status_battery_alarm", false },
    ["device_status_alarm > High memory usage"] = { "device_status_memory_alarm", false },
    ["device_status_alarm > Automatic restart"] = { "device_status_memory_auto_restart", false },
    ["unified_interface_developer_mode"] = { "developer_mode", false },
}

--[[--
Rows the count gets wrong from the row alone: `[address] = n`, the number of settings it
stands for. A row that opens a box for a value it does not show counts as none by the
rule (an action), and a row that shows a value it does not set counts as one.
]]
SettingsSort.COUNTS = {
    ["gesture_intervals > Text selection rate"] = 1,
    ["gesture_intervals > Tap interval"] = 1,
    ["gesture_intervals > Tap interval on keyboard"] = 1,
    ["gesture_intervals > Double tap interval"] = 1,
    ["gesture_intervals > Two finger tap duration"] = 1,
    ["gesture_intervals > Long-press interval"] = 1,
    ["gesture_intervals > Swipe interval"] = 1,
    ["autodim > Dim to %1 % of the regular brightness"] = 1,
    ["keyboard_layout > Keyboard layouts: %1"] = 1,
    ["filebrowser_settings > Home folder settings > Set home folder"] = 1,
    ["screenshot"] = 1,
    ["filebrowser_settings > Mosaic and detailed list settings > Book info cache management > Current cache size: "] = 0,
}

return SettingsSort
