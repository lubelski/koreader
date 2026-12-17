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

local BarDotsMenu = require("ui/widget/bardotsmenu")
local LayeredMenu = require("ui/widget/layeredmenu")
local LibraryBookActions = require("apps/filemanager/librarybookactions")
local LibraryBookSources = require("apps/filemanager/librarybooksources")
local LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
local LibraryBooks = require("apps/filemanager/librarybooks")
local LibraryHomeScreen = require("ui/widget/libraryhomescreen")
local LibraryTopBar = require("ui/widget/librarytopbar")
local ScrollList = require("ui/widget/scrolllist")
local SettingsPage = require("ui/settingspage")
local BookWait = require("ui/bookwait")
local DesignTokens = require("ui/designtokens")
local FilesPage = require("apps/filemanager/filespage")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local WaysOut = require("ui/waysout")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ReadCollection = require("readcollection")
local ReadHistory = require("readhistory")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local logger = require("logger")
local time = require("ui/time")
local _ = require("gettext")

local px = DesignTokens.px

-- How many recent books the home shows after the one being read.
local RECENT_COUNT = 4

-- The menus hung from the bars, as drawn (design units): the gap from the bottom of the
-- control's cell to the popover, and the margin it keeps from the edges. The dots'
-- menu is @{ui.widget.bardotsmenu}'s.
local MENU = { anchor_gap = 22, edge = 12 }

-- A book's actions popover, as drawn (design units): its width, and the gap from the
-- bottom of the row's dots to the popover.
local BOOK_MENU = { design_w = 290, anchor_gap = 16 }

-- The book list's View menu, behind the dots at the right end of its filter strip, as
-- drawn (design units): its width, and the gap from the bottom of the dots' open control.
local VIEW_MENU = { design_w = 250, anchor_gap = 10 }

-- The funnel's menu on the strip of a collection or History, as drawn (design units):
-- its width, the gap from the bottom of the funnel's open control (the View menu's, as
-- both hang from the strip), and how far right of it a deeper layer steps, as there is
-- no room to step left at the screen's left edge.
local FILTER_MENU = { design_w = 230, anchor_gap = 10, sub_layer_step_right = 84 }

-- Display's Lists row: each of its two cells wide enough for "Scroll bar" (design units).
local LISTS_CELL_W = 76

-- The book list's filter when there is none saved yet, as drawn.
local DEFAULT_FILTER = "reading"
-- The book list's layout: "list" (also when unset) or "grid".
local LAYOUT_SETTING = "library_book_list_layout"

local FileManagerLibraryHome = WidgetContainer:extend{
    name = "libraryhome",
    screen = nil, -- the home, while shown
}

function FileManagerLibraryHome:init()
    self.ui.menu:registerToMainMenu(self)
    -- A new file browser (at start, or after a book closes): read books afresh.
    LibraryBooks.forget()
end

function FileManagerLibraryHome:addToMainMenu(menu_items)
    menu_items.unified_interface = UnifiedInterface.menuItem()
end

-- The file browser has just been shown: put the home over it; or, coming back from a
-- book opened from Files, Files at that folder and page.
function FileManagerLibraryHome:onShow()
    if UnifiedInterface.isEnabled() and not FileManagerLibraryHome.skip_next_show then
        local back = FilesPage.takeReturn()
        UIManager:nextTick(function()
            if back then
                self:showFiles(back.path, { first = back.first })
            else
                self:show()
            end
        end)
    end
    FileManagerLibraryHome.skip_next_show = nil
end

--- Show the home over the file browser. Returns true if it is shown.
function FileManagerLibraryHome:show()
    -- At Home, a book opened from Files earlier no longer comes back to Files.
    FilesPage.return_to = nil
    if self.files then self.files:close() end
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
                -- Back from a place Home opened: Home shows its first page again.
                local first_page = self.back_to_first_page
                self.back_to_first_page = nil
                self.screen:setContent(self:gatherContent(), first_page)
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

--[[--
Files (@{apps.filemanager.filespage}) at `path`, over the file browser; the home goes.
`opts` are the page's (`first`, `focus`). If the page cannot be built, the stock file
browser at `path`, as before. Returns true if Files is shown.
]]
function FileManagerLibraryHome:showFiles(path, opts)
    return UnifiedInterface.try("showing Files", function()
        self.files = self.files or FilesPage.new(self.ui)
        self.files:show(path, opts)
        self:close()
        return true
    end, function()
        if self.files then self.files:close() end
        -- The old way: the stock file browser at that folder.
        if path then self.ui.file_chooser:changeToPath(path) end
        self:close()
        return false
    end)
end

-- The stock browser read its folder again (a change of folder, or an action that
-- changed what is in it): Files shows it.
function FileManagerLibraryHome:onFileListRefreshed()
    if self.files then self.files:refreshed() end
end

function FileManagerLibraryHome:onScreenClosed()
    self.screen = nil
    self:freeCovers()
end

-- The file browser is going away (a book is opening, or KOReader is closing).
function FileManagerLibraryHome:onCloseWidget()
    self:close()
    if self.files then self.files:close() end
end

function FileManagerLibraryHome:onShowingReader()
    self:close()
    if self.files then self.files:close() end
end

-- What the home shows, read afresh.
function FileManagerLibraryHome:gatherContent()
    self:freeCovers()
    self.covers = {}
    local function book(file)
        local b = {}
        for k, v in pairs(LibraryBooks.describe(file, self.ui)) do b[k] = v end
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
        search = function(cell) self:searchFromBar(cell) end,
        light = function(cell) self:showLightPopover(cell, nil, "light") end,
        menu = function(anchor) self:showMenu(anchor) end,
        developer = function(anchor) self:showDeveloperMenu(anchor) end,
        row = function(id) self:openRow(id) end,
    }
end

-- Open another screen over the home; the home reads itself again when it is uncovered,
-- and shows its first page.
function FileManagerLibraryHome:openOver(open)
    self.stale = true
    self.back_to_first_page = true
    open()
end

function FileManagerLibraryHome:openBook(file, which)
    local book = { file = file }
    if self.screen then
        local content = self.screen.content
        local shown = which == "now" and content.now or content.recent[tonumber((which or ""):match("%d+")) or 0]
        if shown then book = shown end
        self.screen:showOpening(which)
    end
    self:startOpening(book)
end

-- Start the designed wait at the tap (ui/bookwait), then open the book once the
-- tapped row has been drawn grey.
function FileManagerLibraryHome:startOpening(book)
    -- Coming back from this book goes where it was opened from: Files sets its place
    -- again after this, when it opens one.
    FilesPage.return_to = nil
    BookWait.begin("opening", { file = book.file, title = book.title, authors = book.authors })
    UIManager:nextTick(function()
        filemanagerutil.openFile(self.ui, book.file)
    end)
end

function FileManagerLibraryHome:showSearch()
    local searcher = self.ui.filesearcher
    searcher.include_metadata = true
    searcher:onShowFileSearch()
end

function FileManagerLibraryHome:openRow(id)
    if id == "all_books" then
        self:openOver(function() self:showBookList() end)
    elseif id == "folders" then
        -- Files, at the Home folder (if it fails, the stock file browser there).
        self:showFiles(LibraryBooks.homeDir())
    elseif id == "collections" then
        self:openOver(function() self.ui.collections:onShowCollList() end)
    elseif id == "history" then
        self:openOver(function() self.ui.history:onShowHist() end)
    elseif id == "tools" then
        -- If the page cannot be built, Home's dots' menu opens from the dots with the stock
        -- Tools layer in it (`showToolsPage`).
        self.menu_screen = self.screen
        self.menu_anchor = self.screen and self.screen.top_bar.cells.dots
        self.back_to_first_page = true
        self:showToolsPage()
    elseif id == "settings" then
        -- If the page cannot be built, Home's dots' menu opens from the dots as it was
        -- before the page, with its Display and Settings layers (`showSettingsPage`).
        self.menu_screen = self.screen
        self.menu_anchor = self.screen and self.screen.top_bar.cells.dots
        self.back_to_first_page = true
        self:showSettingsPage()
    end
end

-- Titles for the file browser menu's tabs, which have icons only.
local FILE_BROWSER_TABS = {
    filemanager_settings = _("Display"),
}

-- The file browser menu's tab that the Tools page holds (`showToolsPage`).
local TOOLS_TAB = "tools"
-- The row of Search's tab that the Settings page holds (its Lookup section).
local SEARCH_SETTINGS = "search_settings"

--- The new interface's own rows that the Settings page places among stock's (@{ui.settingssort}).
function FileManagerLibraryHome:houseRows()
    return { lists = self:listsRow() }
end

-- More's own rows (the file browser menu's `main` tab), and where each is now in Home's
-- dots' menu (@{homeMenuItems}). A row More gains that is not here (a plug-in's) goes to
-- System, after Update.
FileManagerLibraryHome.MORE_ROWS = {
    history = "dropped: Home's History row",
    open_last_document = "dropped: the book at the top of Home",
    favorites = "dropped: Home's Collections row",
    collections = "dropped: Home's Collections row",
    bookmark_browser = "Bookmark browser, after Search",
    mass_storage_actions = "dropped: the same action as System's USB storage",
    ota_update = "System",
    help = "Help, after Tools",
    exit_menu = "System",
}

--[[--
The menu tree behind Home's dots, in this order, with no thick line anywhere in it:

1. Search (less its Settings, which are on the Settings page).
2. Bookmark browser: More's row, moved up as it is.
3. Help: More's row, moved up as it is.
4. System, a layer: Sleep, USB storage, Update (and any row a plug-in adds to More),
   Restart KOReader, Exit KOReader, then Power off and Reboot the device (and
   Cervantes' start_bq) as More > Exit has them, each where the device has it.

Every row is stock's own item, moved (a copy where its `separator` must change), or one
of the ways out (@{ui.waysout}). Gone: Last book (the book at the top of Home), More
(see `MORE_ROWS`), Display and Settings, on the Settings page (@{ui.settingspage}),
which Home's Settings row opens, and Tools, on the Tools page, which Home's Tools row
opens (`showToolsPage`).

Once the Settings page has failed to show (`settings_failed`), or while
`SettingsPage.fail_for_test` is set, Display (opening with Lists, `listsRow`) and the
stock Settings layer come first again, and Search keeps its Settings. Once the Tools page
has failed to show (`tools_failed`), or while `SettingsPage.fail_place_for_test` is set,
the stock Tools layer is back after Bookmark browser.
]]
function FileManagerLibraryHome:menuItems()
    local menu = self.ui.menu
    if not menu.tab_item_table then menu:setUpdateItemTable() end
    local page_ok = not self.settings_failed and UnifiedInterface.try("the Settings page", function()
        SettingsPage.check()
        return true
    end)
    local tools_ok = not self.tools_failed and UnifiedInterface.try("the Tools page", function()
        return SettingsPage.checkPlace()
    end)
    return self:homeMenuItems(not page_ok, not tools_ok)
end

-- A copy of `item` with `separator` set as given: the file browser's own menu keeps its item.
local function moved(item, separator)
    local row = {}
    for k, v in pairs(item) do row[k] = v end
    row.separator = separator or nil
    return row
end

--- See `menuItems`. `with_settings`: Display and the stock Settings layer come first;
-- `with_tools`: the stock Tools layer is there, after Bookmark browser.
function FileManagerLibraryHome:homeMenuItems(with_settings, with_tools)
    local menu = self.ui.menu
    local titles = {}
    for k, v in pairs(LayeredMenu.TAB_TITLES) do titles[k] = v end
    for k, v in pairs(FILE_BROWSER_TABS) do titles[k] = v end
    local tabs = {}
    for _, tab in ipairs(menu.tab_item_table) do
        if tab.id then tabs[tab.id] = tab end
    end
    -- The row for a tab, as the old menu's tabs become rows (nil: the tab is not there).
    local function tabRow(id)
        return tabs[id] and LayeredMenu.itemsFromTabs({ tabs[id] }, titles)[1]
    end
    local items = {}
    local function add(item)
        if item then table.insert(items, item) end
    end
    if with_settings then
        local display = tabRow("filemanager_settings")
        if display then
            -- A copy: the file browser's own menu keeps its tab as it was.
            local rows = { self:listsRow() }
            for _, entry in ipairs(tabs.filemanager_settings) do table.insert(rows, entry) end
            display.sub_item_table = rows
        end
        add(display)
        add(tabRow("setting"))
    end
    local search = tabRow("search")
    if search and not with_settings then
        -- A copy: the file browser's own menu keeps its Search tab as it was.
        local rows = {}
        for k, v in pairs(tabs.search) do
            if type(k) ~= "number" then rows[k] = v end
        end
        for _, entry in ipairs(tabs.search) do
            if entry.id ~= SEARCH_SETTINGS then table.insert(rows, entry) end
        end
        search.sub_item_table = rows
    end
    add(search)
    local more = tabs.main or {}
    local function moreRow(id)
        for _, entry in ipairs(more) do
            if entry.id == id then return entry end
        end
    end
    local bookmarks = moreRow("bookmark_browser")
    if bookmarks then add(moved(bookmarks)) end
    local tools = with_tools and tabRow(TOOLS_TAB)
    if tools then
        tools.separator = nil
        add(tools)
    end
    local help = moreRow("help")
    if help then add(moved(help)) end
    add(self:systemRow(more))
    return items
end

--[[--
The System row: a layer of Sleep, USB storage, Update (and More's rows that
`MORE_ROWS` does not name, a plug-in's), Restart KOReader, Exit KOReader, then More >
Exit's Power off and Reboot the device (and start_bq). No thick line in it.
]]
function FileManagerLibraryHome:systemRow(more)
    local ways = WaysOut.rows()
    local rows = {}
    if ways.sleep then table.insert(rows, ways.sleep) end
    if ways.usb then table.insert(rows, ways.usb) end
    local exit_menu
    for _, entry in ipairs(more) do
        if entry.id == "ota_update" then
            table.insert(rows, moved(entry))
        elseif entry.id == "exit_menu" then
            exit_menu = entry.sub_item_table
        end
    end
    for _, entry in ipairs(more) do
        if not FileManagerLibraryHome.MORE_ROWS[entry.id] then table.insert(rows, moved(entry)) end
    end
    if ways.restart then table.insert(rows, ways.restart) end
    table.insert(rows, ways.exit)
    for _, entry in ipairs(exit_menu or {}) do
        if entry.id == "poweroff" or entry.id == "reboot" or entry.id == "start_bq" then
            table.insert(rows, moved(entry))
        end
    end
    return { text = _("System"), sub_item_table = rows }
end

--[[--
The Tools page (@{ui.settingspage}, `showPlace`), opened by Home's Tools row: the file
browser menu's Tools tab, one page over Home, big rows on its first page and full-width
rows under it, in stock's order. A dots' menu still up closes first. If the page cannot
be built, Home's dots' menu opens from the dots with the stock Tools layer in it
(`tools_failed`, which `homeMenuItems` reads).
]]
function FileManagerLibraryHome:showToolsPage()
    local screen, anchor = self.menu_screen or self.screen, self.menu_anchor
    if self.layered_menu then self.layered_menu:closeAll() end
    if self.tools_page then return end
    local from_list = screen ~= nil and screen == self.list
    UnifiedInterface.try("showing the Tools page", function()
        self.tools_page = SettingsPage.showPlace{
            ui = self.ui,
            title = LayeredMenu.TAB_TITLES.tools,
            lines = require("ui/toolslines"),
            items = function()
                local menu = self.ui.menu
                if not menu.tab_item_table then menu:setUpdateItemTable() end
                for _, tab in ipairs(menu.tab_item_table) do
                    if tab.id == TOOLS_TAB then return tab end
                end
                return {}
            end,
            back_text = from_list and self.list.title or nil,
            on_close = function()
                self.tools_page = nil
                self.stale = true
            end,
        }
    end, function()
        if self.tools_page and self.tools_page.page then UIManager:close(self.tools_page.page) end
        self.tools_page = nil
        self.tools_failed = true
        if screen and UIManager:isWidgetShown(screen) then self:showMenu(anchor, screen) end
    end)
end

--[[--
The Settings page (@{ui.settingspage}), opened by Home's Settings row, over Home (or over
the screen `menu_screen` names: a book list, whose way back the page then names). A dots'
menu still up closes first. If the page cannot be built, the dots' menu opens from that
screen's dots as it was before the page: with its Display and Settings layers.
]]
function FileManagerLibraryHome:showSettingsPage()
    local screen, anchor = self.menu_screen or self.screen, self.menu_anchor
    if self.layered_menu then self.layered_menu:closeAll() end
    if self.settings_page then return end
    local from_list = screen ~= nil and screen == self.list
    UnifiedInterface.try("showing the Settings page", function()
        self.settings_page = SettingsPage.show{
            ui = self.ui,
            house = self:houseRows(),
            back_text = from_list and self.list.title or nil,
            on_close = function()
                self.settings_page = nil
                self.stale = true
            end,
        }
    end, function()
        self.settings_page = nil
        self.settings_failed = true
        if screen and UIManager:isWidgetShown(screen) then self:showMenu(anchor, screen) end
    end)
end

--[[--
The row that chooses how the house lists of rows turn their pages: "Scroll bar" (the
default) or "Foot row" (@{ui.widget.scrolllist}). A row of two cells, as the View menu's
Layout. A book list open behind the menu follows at once; other lists, as they are next
built.
]]
function FileManagerLibraryHome:listsRow()
    return {
        text = _("Lists"),
        row_kind = "cells",
        separator = true,
        cells = {
            cell_w = LISTS_CELL_W,
            choices = { { value = "scroll_bar", text = _("Scroll bar") }, { value = "foot_row", text = _("Foot row") } },
            get = function() return ScrollList.footRowChosen() and "foot_row" or "scroll_bar" end,
            set = function(value)
                if value == "foot_row" then
                    G_reader_settings:saveSetting(ScrollList.PAGING_SETTING, value)
                else
                    G_reader_settings:delSetting(ScrollList.PAGING_SETTING)
                end
                if self.list then self.list:pagingChanged() end
            end,
        },
    }
end

--[[--
The bar's dots' menu (@{ui.widget.bardotsmenu}). On Home, the main menu's rows
(`menuItems`) and nothing above them: Home's bar has search and the sun on it. A book
list's dots (`screen` given) open the menu's head alone, Light and Search: the main menu
is on Home, one tap back.
]]
function FileManagerLibraryHome:showMenu(anchor, screen)
    screen = screen or self.screen
    local on_home = screen ~= nil and screen == self.screen
    if not screen or self.layered_menu then return end
    self.menu_screen, self.menu_anchor = screen, anchor
    local function setOpen(open)
        if UIManager:isWidgetShown(screen) then screen:setBarActive("dots", open) end
    end
    BarDotsMenu.show{
        anchor = anchor,
        items = on_home and self:menuItems() or {},
        head = not on_home,
        bar_bottom = LibraryTopBar.height(),
        set_open = setOpen,
        ui = self.ui,
        light = function(cell) self:showLightPopover(cell, screen) end,
        search = function()
            if on_home then return self:openOver(function() self:showSearch() end) end
            self:showSearch()
        end,
        on_menu = function(menu) self.layered_menu = menu end,
        on_close = function() self.layered_menu = nil end,
    }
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

--[[--
Home's search, on its bar: the cell lights at the tap, then the library's book search
opens over Home.
]]
function FileManagerLibraryHome:searchFromBar(cell)
    local screen = self.screen
    if not screen then return end
    screen:setBarActive("search", true)
    -- MENU DRAWING TRIAL: under "Trigger with the menu", lit with the dialog, not ahead of it.
    if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
    screen:setBarActive("search", false)
    self:openOver(function() self:showSearch() end)
end

--[[--
The light popover (ui/lightpopover), the one the reading bars' sun opens, hung from
`anchor`: Home's sun (`cell_name` "light"), or the dots of a bar whose dots' menu has
Light at its head ("dots", the default). That control lights at the tap and is drawn
open while the popover is up; if the popover fails, the stock dialog.
]]
function FileManagerLibraryHome:showLightPopover(anchor, screen, cell_name)
    screen = screen or self.screen
    if not screen or self.light_popover then return end
    cell_name = cell_name or "dots"
    if cell_name ~= "dots" then
        -- The dots' menu lit the dots already; the sun lights here, at the tap.
        screen:setBarActive(cell_name, true)
        -- MENU DRAWING TRIAL: under "Trigger with the menu", lit with the menu, not ahead of it.
        if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
    end
    local margin = px(MENU.edge)
    local top = LibraryTopBar.height() + margin
    self.light_popover = BarDotsMenu.showLight{
        anchor = anchor,
        bounds = Geom:new{ x = margin, y = top, w = screen.dimen.w - 2 * margin, h = screen.dimen.h - margin - top },
        ui = self.ui,
        set_open = function(open)
            if UIManager:isWidgetShown(screen) then screen:setBarActive(cell_name, open) end
        end,
        on_close = function() self.light_popover = nil end,
    }
end

-- Developer mode's mark opens the developer menu (ui/developermenu), lit at the tap.
function FileManagerLibraryHome:showDeveloperMenu(anchor, screen)
    screen = screen or self.screen
    if not screen or self.developer_menu then return end
    screen:setBarActive("dev", true)
    -- MENU DRAWING TRIAL: under "Trigger with the menu", lit with the menu, not ahead of it.
    if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
    local top = LibraryTopBar.height() + px(MENU.edge)
    local margin = px(MENU.edge)
    self.developer_menu = require("ui/developermenu").show(self.ui, anchor,
        Geom:new{ x = margin, y = top, w = screen.dimen.w - 2 * margin, h = screen.dimen.h - margin - top },
        function()
            self.developer_menu = nil
            if UIManager:isWidgetShown(screen) then screen:setBarActive("dev", false) end
        end, MENU.anchor_gap)
end

-- The book list ---------------------------------------------------------------

--[[--
Every book under the Home folder, described for the list, sorted by title. Logs how
long finding and describing them took (`self.last_load` keeps the numbers).
]]
function FileManagerLibraryHome:loadBooks()
    local start = time.now()
    local files, folders, stopped = LibraryBooks.scan(LibraryBooks.homeDir())
    local scanned = time.now()
    local entries = {}
    for i, file in ipairs(files) do entries[i] = { file = file } end
    local books = self:describeBooks(entries)
    table.sort(books, function(a, b) return a.sort_title < b.sort_title end)
    local done = time.now()
    self.last_load = {
        books = #books, folders = folders, stopped = stopped,
        scan_s = time.to_s(scanned - start), describe_s = time.to_s(done - scanned),
    }
    logger.info("Library: found", #books, "books in", folders, "folders:",
        self.last_load.scan_s, "s to find,", self.last_load.describe_s, "s to describe",
        stopped and "(stopped at the limits)" or "")
    return books
end

--[[--
`entries` (`{ { file, missing }, ... }`, from a source) described for the list, in the
same order: each a copy of what @{apps.filemanager.librarybooks} says of it, with
`recency` (its place in the history), `collections` and `sort_title`. A book whose
file is gone is `missing`, with the stock history's status for it, "deleted", so only
All shows it.
]]
function FileManagerLibraryHome:describeBooks(entries)
    local recency = {}
    for i, entry in ipairs(ReadHistory.hist) do
        if entry.file and not recency[entry.file] then recency[entry.file] = i end
    end
    local books = {}
    for _, entry in ipairs(entries) do
        local book = {}
        for k, v in pairs(LibraryBooks.describe(entry.file, self.ui)) do book[k] = v end
        if entry.missing then
            book.missing = true
            book.status = "deleted"
            book.percent, book.page = nil, nil
        end
        book.recency = recency[entry.file]
        book.collections = ReadCollection:getCollectionsWithFile(entry.file)
        book.sort_title = book.title:lower()
        table.insert(books, book)
    end
    return books
end

--- A source's books, described (All books: `loadBooks`).
function FileManagerLibraryHome:sourceBooks(source)
    if not source.files then return self:loadBooks() end
    return self:describeBooks(source.files(self.ui))
end

-- The list's order for a filter, as the source says (as loaded, if it says nothing).
local function orderFor(source, books, filter)
    return source.order and source.order(books, filter) or books
end

--- The filter the book list opens on: the saved one if it is one of the list's
-- filters (a status, or one of `collections`), else `default` (Reading when not
-- given); All when a status would show no books. A collection with no books stays,
-- and says so.
function FileManagerLibraryHome.listFilter(saved, books, collections, default)
    local filter = LibraryBookListScreen.isFilter(saved, collections) and saved or default or DEFAULT_FILTER
    if not LibraryBookListScreen.collectionOf(filter) and #LibraryBookListScreen.matching(books, filter) == 0 then
        filter = "all"
    end
    return filter
end

--- Every collection, as the book list's filters name them, in the menu's order.
function FileManagerLibraryHome.listCollections()
    local collections = {}
    for _, name in ipairs(LibraryBookActions.collectionNames()) do
        table.insert(collections, { id = name, text = LibraryBookActions.collectionTitle(name) })
    end
    return collections
end

-- The collections a source's strip offers: none where the source says so.
local function collectionsFor(source)
    if source.collections == false then return {} end
    return FileManagerLibraryHome.listCollections()
end

--- All books, over the home. If it fails, the file browser at the Home folder.
function FileManagerLibraryHome:showBookList()
    if self.list then return end
    UnifiedInterface.try("showing the book list", function()
        if FileManagerLibraryHome.fail_list_for_test then error("made to fail by a test") end
        self:showSource(LibraryBookSources.all())
    end, function()
        -- The old way: the file browser at the Home folder.
        if self.list then UIManager:close(self.list) end
        self.list = nil
        self.ui.file_chooser:changeToPath(LibraryBooks.homeDir())
        self:close()
    end)
end

--[[--
Show the book list with the books of `source` (@{apps.filemanager.librarybooksources}).
A list already up gives way to it. Throws if the list cannot be built: callers go
through `UnifiedInterface.try` and fall back to their old screen.
]]
function FileManagerLibraryHome:showSource(source)
    if self.list then UIManager:close(self.list) end
    local books = self:sourceBooks(source)
    local collections = collectionsFor(source)
    local filter = FileManagerLibraryHome.listFilter(source.readFilter(), books, collections, source.default_filter)
    self.list_source = source
    self.list_books = books
    local list = LibraryBookListScreen:new{
        title = source.title,
        back_text = source.back_text,
        back_home = source.back_home,
        books = orderFor(source, books, filter),
        filter = filter,
        collections = collections,
        strip = source.strip,
        layout = G_reader_settings:readSetting(LAYOUT_SETTING) == "grid" and "grid" or "list",
        actions = self:listActions(),
    }
    self.list = list
    list.on_close = function()
        if self.list == list then
            self.list, self.list_source = nil, nil
        end
    end
    list.on_before_paint = function()
        if self.list_stale and self.list == list then
            self.list_stale = nil
            self:reloadList()
        end
    end
    UIManager:show(list)
    return list
end

--- Read the list's books again (after a change to a book, a collection or the history).
function FileManagerLibraryHome:reloadList()
    local list, source = self.list, self.list_source
    self.list_books = self:sourceBooks(source)
    -- Collections may have come or gone (New… in a book's actions).
    local now = collectionsFor(source)
    list:setCollections(now)
    if not LibraryBookListScreen.isFilter(list.filter, now) then
        list:setFilter(FileManagerLibraryHome.listFilter(nil, self.list_books, now, source.default_filter))
    end
    list:setBooks(orderFor(source, self.list_books, list.filter))
end

-- The list's books changed under it: read them again at its next paint.
function FileManagerLibraryHome:listChanged()
    self.list_stale = true
    self.stale = true
    if self.list and UIManager:isWidgetShown(self.list) then UIManager:setDirty(self.list, "ui") end
end

function FileManagerLibraryHome:listActions()
    return {
        cover = function(file) return LibraryBooks.cover(file) end,
        not_in_cache = function(file) return LibraryBooks.notInCache(file) end,
        fill_cache = function(files, done) LibraryBooks.fillCacheInBackground(files, done) end,
        back = function()
            self.stale = true
            local source = self.list_source
            if self.list then UIManager:close(self.list) end
            if source and source.back then source.back(self.ui) end
        end,
        menu = function(anchor) self:showMenu(anchor, self.list) end,
        view = function(anchor) self:showViewMenu(anchor) end,
        filterMenu = function(anchor) self:showFilterMenu(anchor) end,
        developer = function(anchor) self:showDeveloperMenu(anchor, self.list) end,
        filterChanged = function(filter)
            self.list_source.saveFilter(filter)
            self.list:setBooks(orderFor(self.list_source, self.list_books, filter))
        end,
        open = function(book, slot)
            -- A book whose file is gone cannot open: a tap shows what can be done with it.
            if book.missing then
                if self.list then self:showBookActions(book, self.list:dotsRect(slot), slot) end
                return
            end
            if self.list then self.list:showOpening(book, slot) end
            self:startOpening(book)
        end,
        actions = function(book, anchor, slot) self:showBookActions(book, anchor, slot) end,
    }
end

--- The View menu's rows: Layout, a box of two cells, the list and the grid; then any
-- rows the source adds (History's "Clear history…").
function FileManagerLibraryHome:viewItems(list)
    local items = {
        {
            text = _("Layout"),
            row_kind = "cells",
            cells = {
                choices = { { value = "list", mark = "list" }, { value = "grid", mark = "grid" } },
                get = function() return list.layout end,
                set = function(layout)
                    list:setLayout(layout)
                    G_reader_settings:saveSetting(LAYOUT_SETTING, layout)
                end,
            },
        },
    }
    local source = self.list_source
    if source and source.viewItems then
        for _, item in ipairs(source.viewItems(list, function() self:listChanged() end)) do
            table.insert(items, item)
        end
    end
    return items
end

--- The View menu, hung from the dots at the right end of the book list's filter strip.
-- A tap on a layout sets it at once, behind the menu, and the menu stays open.
function FileManagerLibraryHome:showViewMenu(anchor)
    local list = self.list
    if not list or self.layered_menu then return end
    local margin = px(MENU.edge)
    local top = LibraryTopBar.height() + margin
    self.layered_menu = LayeredMenu:new{
        title = _("View"),
        item_table = self:viewItems(list),
        design_w = VIEW_MENU.design_w,
        anchor = anchor,
        anchor_gap = VIEW_MENU.anchor_gap,
        bounds = Geom:new{ x = margin, y = top, w = list.dimen.w - 2 * margin, h = list.dimen.h - margin - top },
        close_callback = function()
            self.layered_menu = nil
            if UIManager:isWidgetShown(list) then list:setViewActive(false) end
        end,
    }
    list:setViewActive(true)
    UIManager:show(self.layered_menu)
end

-- A status's word, as the list's filters name it.
local function statusText(id)
    for _, filter in ipairs(LibraryBookListScreen.FILTERS) do
        if filter.id == id then return filter.text end
    end
    return id
end

--[[--
The funnel's menu's rows (the strip of a collection or History): Status and Sort, each
showing what is chosen and opening a layer to choose one; and, while a status other than All is on,
Clear filter after a thick rule. The table changes in place as that status comes and
goes, so the open menu lays itself out again, as a menu whose rows came or went does
(the layer above it closes).
]]
function FileManagerLibraryHome:filterItems(list)
    local source = self.list_source
    local items
    local clear = {
        text = _("Clear filter"),
        callback = function() list:chooseFilter("all") end,
    }
    local function placeClear() items[3] = list.filter ~= "all" and clear or nil end
    local statuses = {}
    for _, id in ipairs({ "all", "reading", "new", "abandoned", "complete" }) do
        table.insert(statuses, {
            text = statusText(id),
            radio = true,
            checked_func = function() return list.filter == id end,
            callback = function()
                list:chooseFilter(id)
                placeClear()
            end,
        })
    end
    local sorts = {}
    for _, sort in ipairs(source.sorts or {}) do
        table.insert(sorts, {
            text = sort.text,
            radio = true,
            checked_func = function() return source.readSort() == sort.id end,
            callback = function() self:chooseSort(sort.id) end,
        })
    end
    items = {
        { text = _("Status"), value_func = function() return statusText(list.filter) end, sub_item_table = statuses },
        { text = _("Sort"), value_func = function() return source.sortText() end, sub_item_table = sorts,
          separator = true },
    }
    placeClear()
    return items
end

--- Sort the list's books by `id`, one of its source's sorts: saved where the source
-- keeps it, and the list shows the new order from its first page.
function FileManagerLibraryHome:chooseSort(id)
    local list, source = self.list, self.list_source
    if not (list and source and source.saveSort) or source.readSort() == id then return end
    if not source.saveSort(id, self.ui) then return end
    self.list_books = self:sourceBooks(source)
    list:setOrder(orderFor(source, self.list_books, list.filter))
end

--- The funnel's menu ("Filter and sort"), hung from the funnel at the left of a
-- collection's or History's strip. A choice applies at once, behind the menu.
function FileManagerLibraryHome:showFilterMenu(anchor)
    local list = self.list
    if not list or self.layered_menu or not self.list_source then return end
    local margin = px(MENU.edge)
    local top = LibraryTopBar.height() + margin
    self.layered_menu = LayeredMenu:new{
        title = _("Filter and sort"),
        item_table = self:filterItems(list),
        design_w = FILTER_MENU.design_w,
        anchor = anchor,
        anchor_gap = FILTER_MENU.anchor_gap,
        sub_layer_step_right = FILTER_MENU.sub_layer_step_right,
        bounds = Geom:new{ x = margin, y = top, w = list.dimen.w - 2 * margin, h = list.dimen.h - margin - top },
        close_callback = function()
            self.layered_menu = nil
            if UIManager:isWidgetShown(list) then list:setFunnelActive(false) end
        end,
    }
    list:setFunnelActive(true)
    UIManager:show(self.layered_menu)
end

--- A book's actions, as a popover with a caret pointing at the row's dots.
function FileManagerLibraryHome:showBookActions(book, anchor, slot)
    local list = self.list
    if not list or self.layered_menu then return end
    local margin = px(MENU.edge)
    local top = LibraryTopBar.height() + margin
    local changed = false
    local hooks = {
        open = function()
            self.layered_menu:closeAll()
            list.actions.open(book, slot)
        end,
        changed = function()
            changed = true
            LibraryBooks.forget(book.file)
        end,
    }
    local items = LibraryBookActions.items(self.ui, book, hooks)
    local source = self.list_source
    if source and source.bookItems then items = source.bookItems(self.ui, book, items, hooks) end
    self.layered_menu = LayeredMenu:new{
        title = book.title,
        item_table = items,
        design_w = BOOK_MENU.design_w,
        anchor = anchor,
        anchor_gap = BOOK_MENU.anchor_gap,
        bounds = Geom:new{ x = margin, y = top, w = list.dimen.w - 2 * margin, h = list.dimen.h - margin - top },
        close_callback = function()
            self.layered_menu = nil
            if not UIManager:isWidgetShown(list) then return end
            list:setActive(nil, slot)
            if changed then
                -- Status, collections, the history or the book itself changed: read the list again.
                self:listChanged()
            end
        end,
    }
    list:setActive(book.file, slot)
    UIManager:show(self.layered_menu)
end

return FileManagerLibraryHome
