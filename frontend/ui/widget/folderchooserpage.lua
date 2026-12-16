--[[--
Choosing a folder, in the house style: where the stock `PathChooser`
(@{ui.widget.pathchooser}) asks for a folder, and only a folder, the new interface (see
@{ui.unifiedinterface}) shows a page with the Files listing (@{ui.widget.fileslisting}):
the folder's path in the strip, `../`, the folders only, with no dots on their rows,
and one cell at the foot, "Choose" and the folder's path, that chooses the folder
shown. The bar's way back cancels; its title is the caller's, or "Choose a folder"
in place of the stock title that explains the long press.

`PathChooser:init` asks here first (`adopt`), so its callers do not change: they `new`
it and `show` it, and `onConfirm(path)` gets the folder as before. The chooser keeps
its class; its one child is the page, and its `changeToPath` and `refreshPath` move the
page (the stock New folder and Folder shortcuts call them). The page's dots hold what
the stock title bar's home button held: the Home folder (a tap) and Folder shortcuts
and New folder (a long press).

What keeps the stock chooser, and why:

* A chooser that can choose a file (`select_file`), or cannot choose a folder: picking
  a file is another question, with its own confirmation and file details.

If building the page throws, the error is logged and the stock chooser is built.

@module ui.widget.folderchooserpage
]]

local FilesListing = require("ui/widget/fileslisting")
local Geom = require("ui/geometry")
local PageScreen = require("ui/widget/pagescreen")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")
local Screen = require("device").screen

local FolderChooserPage = {
    fail_for_test = nil,
    TITLE = _("Choose a folder"),
    CHOOSE = _("Choose"),
}
FolderChooserPage.__index = FolderChooserPage

--- Whether `chooser` (a PathChooser being built) suits the page; the second value says why not.
function FolderChooserPage.suits(chooser)
    if chooser.select_file then return false, "it can choose a file" end
    if not chooser.select_directory then return false, "it cannot choose a folder" end
    return true
end

--[[--
Turn `chooser` into the page, from inside `PathChooser:init`, or leave it be. `title`
is the caller's own title (nil: none). Returns true if adopted; `PathChooser:init` then
returns at once.
]]
function FolderChooserPage.adopt(chooser, title)
    if not UnifiedInterface.isEnabled() or not FolderChooserPage.suits(chooser) then return false end
    return UnifiedInterface.try("the folder chooser page", function()
        if FolderChooserPage.fail_for_test then error("made to fail by a test") end
        local page = setmetatable({ chooser = chooser }, FolderChooserPage)
        page:build(title)
        return true
    end, function()
        chooser[1], chooser._folder_page = nil, nil
        chooser.changeToPath, chooser.refreshPath, chooser.onCloseWidget = nil, nil, nil
        return false
    end) and true or false
end

function FolderChooserPage:build(title)
    local chooser = self.chooser
    chooser._folder_page = self
    chooser.path_items = {}
    chooser.item_table, chooser.item_table_stack = {}, {}
    chooser.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    chooser.covers_fullscreen = true
    chooser.ges_events = {}
    if lfs.attributes(chooser.path or "", "mode") ~= "directory" then
        chooser.path = require("apps/filemanager/filemanagerutil").getHomeFolder()
    end
    chooser.path = ffiUtil.realpath(chooser.path) or chooser.path
    local entries = self:read(chooser.path)
    self.listing = FilesListing.new{
        entries = entries,
        path_text = FilesListing.pathText(chooser.path),
        dots = false,
        on_open = function(i) self:open(i) end,
        foot = { label = FolderChooserPage.CHOOSE, on_tap = function() self:choose() end },
    }
    local this = self
    local page = PageScreen:new{
        title = title or FolderChooserPage.TITLE,
        back_text = _("Back"),
        body = self.listing,
        on_dots = function(cell) self:showActions(cell) end,
    }
    -- The page is the chooser's child, not a window: it repaints through the chooser,
    -- and its way back closes the chooser.
    page.refresh = function(_, rect) this:refresh(rect) end
    page.goBack = function() this:cancel() end
    page.close = function() end
    page.onShow = function() this:refresh(page.dimen) end
    self.page = page
    chooser[1] = page
    -- What callers and the stock buttons call to move the chooser.
    chooser.changeToPath = function(_, path, focused) this:goTo(path, focused) end
    chooser.refreshPath = function() this:goTo(chooser.path) end
    chooser.onCloseWidget = function() this:free() end
end

-- The folders in `path`, as the stock chooser lists them (its sort, its hidden folders).
function FolderChooserPage:read(path)
    local items = self.chooser:genItemTableFromPath(path)
    return FilesListing.entriesFrom(items, true)
end

function FolderChooserPage:refresh(rect)
    if UIManager:isWidgetShown(self.chooser) then UIManager:setDirty(self.chooser, "ui", rect) end
end

--- Show the folder `path`; `focused` (a folder in it) shows on the first page shown.
function FolderChooserPage:goTo(path, focused)
    local chooser = self.chooser
    local real = ffiUtil.realpath(path)
    while real == nil and path and path ~= "" do -- gone: up until there is a folder
        path = path:match("(.*)/.*")
        real = ffiUtil.realpath(path ~= "" and path or "/")
    end
    local from = chooser.path
    chooser.path = real or "/"
    local entries = self:read(chooser.path)
    -- The same folder keeps its page; coming up, the folder left shows.
    local want = from == chooser.path and self.listing:firstEntry() or 1
    focused = focused or (from and from ~= chooser.path and from:sub(1, #chooser.path) == chooser.path and from)
    for i, entry in ipairs(entries) do
        if focused and entry.kind ~= "up" and (entry.path == focused or focused:sub(1, #entry.path + 1) == entry.path .. "/") then
            want = i
            break
        end
    end
    self.listing:setEntries(entries, FilesListing.pathText(chooser.path), nil, want)
    self:refresh(self.page.body_rect)
end

function FolderChooserPage:open(i)
    local entry = self.listing.entries[i]
    if not entry then return end
    self.listing:litFor(i, self.chooser, function()
        if entry.kind == "up" then
            self:goTo(self.chooser.path .. "/..", self.chooser.path)
        else
            self:goTo(entry.path)
        end
    end)
end

--- Choose the folder shown: the caller's `onConfirm`, then the chooser closes.
function FolderChooserPage:choose()
    local chooser = self.chooser
    self.listing:footLitFor(chooser, function()
        local path = chooser.path
        if chooser.onConfirm then chooser.onConfirm(path) end
        UIManager:close(chooser)
    end)
end

function FolderChooserPage:cancel()
    UIManager:close(self.chooser)
end

-- The page's dots: what the stock title bar's home button did on a tap and a long press.
function FolderChooserPage:actions()
    local chooser = self.chooser
    return {
        {
            text = _("Home folder"),
            row_kind = "action",
            callback = function()
                chooser:changeToPath(require("apps/filemanager/filemanagerutil").getHomeFolder())
            end,
        },
        {
            text = _("Folder shortcuts"),
            row_kind = "dialog",
            callback = function()
                local FileManagerShortcuts = require("apps/filemanager/filemanagershortcuts")
                FileManagerShortcuts:onShowFolderShortcutsDialog(function(path) chooser:changeToPath(path) end)
            end,
        },
        {
            text = _("New folder"),
            row_kind = "dialog",
            callback = function()
                -- As the stock chooser's New folder: the file browser's, on this chooser.
                local FileManager = require("apps/filemanager/filemanager")
                FileManager.file_chooser = chooser
                FileManager:createFolder()
            end,
        },
    }
end

function FolderChooserPage:showActions(cell)
    if self.menu then return end
    local LayeredMenu = require("ui/widget/layeredmenu")
    local px = require("ui/designtokens").px
    local edge = px(FilesListing.D.dots.gap)
    local top = self.page.bar_bottom + edge
    self.page:setDotsOpen(true)
    self.menu = LayeredMenu:new{
        title = self.page.title,
        item_table = self:actions(),
        design_w = 220,
        anchor = cell,
        bounds = Geom:new{ x = edge, y = top, w = Screen:getWidth() - 2 * edge, h = Screen:getHeight() - edge - top },
        close_callback = function()
            self.menu = nil
            self.page:setDotsOpen(false)
        end,
    }
    UIManager:show(self.menu)
end

function FolderChooserPage:free()
    if self.menu then self.menu:closeAll() end
    self.listing:free()
    self.page:freeBar()
end

return FolderChooserPage
