--[[--
The library home, in the file browser: when the new interface is on (see
@{ui.unifiedinterface}), the file browser shows the library home over itself as
soon as it appears. So KOReader starts on it, leaving a book lands on it, and
closing a screen it opened (History, Collections, search) returns to it. The file
browser's house icon goes back to it.

If building the home fails, the error is logged and the file browser stays, as
before.

@module apps.filemanager.filemanagerlibraryhome
]]

local LayeredMenu = require("ui/widget/layeredmenu")
local LibraryBooks = require("apps/filemanager/librarybooks")
local LibraryHomeScreen = require("ui/widget/libraryhomescreen")
local LibraryTopBar = require("ui/widget/librarytopbar")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local WaysOut = require("ui/waysout")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local _ = require("gettext")

local px = DesignTokens.px

-- How many recent books the home shows after the one being read.
local RECENT_COUNT = 4

-- The dots menu, as drawn (design units): the popover's width, the gap from the
-- bottom of the dots' cell to the popover, and the margin it keeps from the edges.
local MENU = { design_w = 280, anchor_gap = 22, edge = 12 }

local FileManagerLibraryHome = WidgetContainer:extend{
    name = "libraryhome",
    screen = nil, -- the home, while shown
}

function FileManagerLibraryHome:init()
    self.ui.menu:registerToMainMenu(self)
end

function FileManagerLibraryHome:addToMainMenu(menu_items)
    menu_items.unified_interface = UnifiedInterface.menuItem()
end

-- The file browser has just been shown: put the home over it.
function FileManagerLibraryHome:onShow()
    if UnifiedInterface.isEnabled() and not FileManagerLibraryHome.skip_next_show then
        UIManager:nextTick(function() self:show() end)
    end
    FileManagerLibraryHome.skip_next_show = nil
end

--- Show the home over the file browser. Returns true if it is shown.
function FileManagerLibraryHome:show()
    if self.screen then return true end
    return UnifiedInterface.try("showing the library home", function()
        if FileManagerLibraryHome.fail_for_test then error("made to fail by a test") end
        self.screen = LibraryHomeScreen:new{
            content = self:gatherContent(),
            actions = self:actions(),
        }
        self.screen.on_close = function() self:onScreenClosed() end
        self.screen.on_before_paint = function()
            if self.stale then
                self.stale = nil
                self.screen:setContent(self:gatherContent())
            end
        end
        UIManager:show(self.screen)
        self:fillMissingCovers()
        return true
    end, function()
        self.screen = nil
        return false
    end)
end

-- The house icon in the file browser goes back to the home.
function FileManagerLibraryHome:onLibraryHome()
    if not UnifiedInterface.isEnabled() then return false end
    return self:show()
end

function FileManagerLibraryHome:close()
    if self.screen then
        local screen = self.screen
        self.screen = nil
        UIManager:close(screen)
    end
end

function FileManagerLibraryHome:onScreenClosed()
    self.screen = nil
    self:freeCovers()
end

-- The file browser is going away (a book is opening, or KOReader is closing).
function FileManagerLibraryHome:onCloseWidget()
    self:close()
end

function FileManagerLibraryHome:onShowingReader()
    self:close()
end

-- What the home shows, read afresh.
function FileManagerLibraryHome:gatherContent()
    self:freeCovers()
    self.covers = {}
    local function book(file)
        local b = LibraryBooks.describe(file, self.ui)
        b.cover_bb = LibraryBooks.cover(file)
        if b.cover_bb then table.insert(self.covers, b.cover_bb) end
        return b
    end
    local files = LibraryBooks.recent(RECENT_COUNT + 1)
    local content = { recent = {}, counts = {} }
    if files[1] then content.now = book(files[1]) end
    for i = 2, #files do table.insert(content.recent, book(files[i])) end
    self.files_shown = files
    local all, _, stopped = LibraryBooks.scan(LibraryBooks.homeDir())
    content.counts.all_books = stopped and (#all .. "+") or #all
    content.counts.collections = LibraryBooks.collectionCount()
    return content
end

function FileManagerLibraryHome:freeCovers()
    for _, bb in ipairs(self.covers or {}) do bb:free() end
    self.covers = nil
end

-- Books on the home that the cover cache does not have yet: fill it in the
-- background, then draw them again.
function FileManagerLibraryHome:fillMissingCovers()
    local missing = {}
    for _, file in ipairs(self.files_shown or {}) do
        if LibraryBooks.notInCache(file) then table.insert(missing, file) end
    end
    LibraryBooks.fillCacheInBackground(missing, function()
        if self.screen then
            self.stale = true
            UIManager:setDirty(self.screen, "ui")
        end
    end)
end

function FileManagerLibraryHome:actions()
    return {
        open = function(file, which) self:openBook(file, which) end,
        search = function() self:openOver(function() self:showSearch() end) end,
        menu = function(anchor) self:showMenu(anchor) end,
        row = function(id) self:openRow(id) end,
    }
end

-- Open another screen over the home; the home reads itself again when it is uncovered.
function FileManagerLibraryHome:openOver(open)
    self.stale = true
    open()
end

function FileManagerLibraryHome:openBook(file, which)
    if self.screen then self.screen:showOpening(which) end
    UIManager:nextTick(function()
        filemanagerutil.openFile(self.ui, file)
    end)
end

function FileManagerLibraryHome:showSearch()
    local searcher = self.ui.filesearcher
    searcher.include_metadata = true
    searcher:onShowFileSearch()
end

function FileManagerLibraryHome:openRow(id)
    if id == "all_books" or id == "folders" then
        -- Until the book list is built, both are the file browser at the Home folder.
        self.ui.file_chooser:changeToPath(LibraryBooks.homeDir())
        self:close()
    elseif id == "collections" then
        self:openOver(function() self.ui.collections:onShowCollList() end)
    elseif id == "history" then
        self:openOver(function() self.ui.history:onShowHist() end)
    end
end

-- Titles for the file browser menu's tabs, which have icons only.
local FILE_BROWSER_TABS = {
    filemanager_settings = _("Display"),
    reader = _("Last book"),
}

--- The menu tree behind the dots: the file browser menu's tabs, then the ways out.
function FileManagerLibraryHome:menuItems()
    local menu = self.ui.menu
    if not menu.tab_item_table then menu:setUpdateItemTable() end
    local titles = {}
    for k, v in pairs(LayeredMenu.TAB_TITLES) do titles[k] = v end
    for k, v in pairs(FILE_BROWSER_TABS) do titles[k] = v end
    return WaysOut.appendTo(LayeredMenu.itemsFromTabs(menu.tab_item_table, titles))
end

function FileManagerLibraryHome:showMenu(anchor)
    local screen = self.screen
    if not screen or self.layered_menu then return end
    local top = LibraryTopBar.height() + px(MENU.edge)
    local margin = px(MENU.edge)
    self.layered_menu = LayeredMenu:new{
        title = _("Menu"),
        item_table = self:menuItems(),
        design_w = MENU.design_w,
        anchor = anchor,
        anchor_gap = MENU.anchor_gap,
        bounds = Geom:new{ x = margin, y = top, w = screen.dimen.w - 2 * margin, h = screen.dimen.h - margin - top },
        close_callback = function()
            self.layered_menu = nil
            if self.screen then self.screen:setBarActive("dots", false) end
        end,
    }
    screen:setBarActive("dots", true)
    UIManager:show(self.layered_menu)
    -- Menu items written for the old menu close it through FileManagerMenu; close ours too.
    local file_menu = self.ui.menu
    if not file_menu._libraryhome_close_hooked then
        file_menu._libraryhome_close_hooked = true
        local onClose = file_menu.onCloseFileManagerMenu
        file_menu.onCloseFileManagerMenu = function(this, ...)
            if self.layered_menu then self.layered_menu:closeAll() end
            return onClose(this, ...)
        end
    end
end

return FileManagerLibraryHome
