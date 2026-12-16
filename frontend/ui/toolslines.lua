--[[--
The line in plain words under each tool's name on the Tools page's first screen
(@{ui.settingspage}, `showPlace`), keyed by the stock item's menu id
(`frontend/ui/elements/filemanager_menu_order.lua`, `tools`). Stock has no such words;
these are the page's own. To change a line, change it here. A tool with no line here (a
plug-in's own) shows its name alone.

@module ui.toolslines
]]

local _ = require("gettext")

return {
    read_timer = _("An alarm, after a while or at a set time"),
    calibre = _("Books sent from a computer over Wi-Fi"),
    exporter = _("To a file, or to a notes service"),
    statistics = _("Time read, by book and by day"),
    cloudstorage = _("Books from Dropbox, FTP or WebDAV"),
    -- It moves or copies the book that is open to a folder; it does not ask if it is finished.
    move_to_archive = _("The open book, moved to a folder of its own"),
    wallabag = _("Articles saved to read later"),
    news_downloader = _("Feeds, fetched as books"),
    text_editor = _("Plain text files, opened and changed"),
    profiles = _("A set of actions, run in one tap"),
    qrclipboard = _("What was copied, as a code to scan"),
    more_tools = _("Battery, plug-ins, patches, a terminal"),
}
