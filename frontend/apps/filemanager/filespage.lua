--[[--
Files: the house page for the file browser, while the new interface is on (see
@{ui.unifiedinterface}). Home's Files row opens it at the Home folder; it is a page
(@{ui.widget.pagescreen}) titled "Files" over the stock file browser, whose listing it
draws (@{ui.widget.fileslisting}).

The stock browser stays what holds the folder and what every action changes: the page
reads its list (`file_chooser.item_table`, so the stock sort, reverse, folders and
files mixed, flat view and hidden files settings all hold), moves through folders with
its `changeToPath`, and runs its own actions. When the stock list is read again
(`FileChooser:refreshPath`, after a rename, a paste, a new folder, a folder shortcut),
the file browser hears `FileListRefreshed` and the page shows the new listing.

* The bar's way back always leaves Files for Home, however deep the folder; `../` goes
  up a folder.
* A tap on a folder goes into it; on a book, it opens (with the house's wait), and
  coming back from the book shows Files at that folder, at the page it was on
  (`FilesPage.return_to`, read by the library home when the file browser starts
  again); on another file, it opens as the stock browser opens it.
* A row's dots: a book's are the book list's actions (Open, Status, Collections,
  Information, Remove from device) and More, a layer with the rest of the stock
  long-press sheet; a folder's and another file's are the stock sheet's buttons, as
  rows. The page's dots open the bars' dots' menu (@{ui.widget.bardotsmenu}): Light and
  Search at its head, then the stock plus button's buttons, as rows.
* Selecting several files is the stock browser's: Select (a row's) and Select files
  (the page's) close Files and turn on the stock select mode there.

What stays stock: the browser with the new interface off; the browser when the page
fails to build (`fail_for_test`); its select mode, as above; the stock sheet's long-press
extras (Open random document's "unopened only" hold); a rotation while Files is up
lays the stock browser out again but not the page.

Sizes are the listing's (`FilesListing.D`).

@module apps.filemanager.filespage
]]

local BookWait = require("ui/bookwait")
local DesignTokens = require("ui/designtokens")
local FilesListing = require("ui/widget/fileslisting")
local Geom = require("ui/geometry")
local LibraryBookActions = require("apps/filemanager/librarybookactions")
local LibraryBooks = require("apps/filemanager/librarybooks")
local PageScreen = require("ui/widget/pagescreen")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local util = require("util")
local _ = require("gettext")
local Screen = require("device").screen

local px = DesignTokens.px

-- The menus the dots open, as drawn (design units): their widths, and the gap from the
-- open control they hang from.
local MENU = { row_w = 290, anchor_gap = 10, edge = 12 }

local FilesPage = {
    TITLE = _("Files"),
    fail_for_test = nil,
    -- Set when a book opens from Files: `{ path, first }`, the folder and the first entry
    -- on the page shown. The library home reads it when the file browser starts again.
    return_to = nil,
}
FilesPage.__index = FilesPage
FilesPage.MENU = MENU

-- The page: a PageScreen that covers the stock browser under it.
local FilesScreen = PageScreen:extend{
    name = "files",
    covers_fullscreen = true,
}

function FilesScreen:onCloseWidget()
    PageScreen.onCloseWidget(self)
    if self.on_closed then self.on_closed() end
end

function FilesScreen:onShowingReader()
    self:close()
end

--- The Files page for the file browser `ui`, not yet shown.
function FilesPage.new(ui)
    return setmetatable({ ui = ui }, FilesPage)
end

--- Where to come back to after a book, once: nil after it is read.
function FilesPage.takeReturn()
    local back = FilesPage.return_to
    FilesPage.return_to = nil
    return back
end

function FilesPage:chooser()
    return self.ui.file_chooser
end

--- What the listing needs for an entry, read when it is first drawn.
function FilesPage:fill(entry)
    if entry.kind == "folder" then
        local ok, dirs, files = pcall(self:chooser().getList, self:chooser(), entry.path)
        if ok and dirs then entry.value = tostring(#dirs + #files) end
    elseif entry.kind == "file" or entry.kind == "book" then
        local size = entry.item.attr and entry.item.attr.size
        local size_text = size and util.getFriendlySize(size) or ""
        if entry.kind == "file" then
            entry.value = size_text
            return
        end
        local _, kind = filemanagerutil.splitFileNameType(entry.path)
        entry.detail = (kind or "") .. (size_text ~= "" and "  " .. size_text or "")
        local book = LibraryBooks.describe(entry.path, self.ui)
        local bare = filemanagerutil.splitFileNameType(entry.path)
        -- Where nothing is known, the library falls back to the file's name: say nothing.
        local title = book.title ~= "" and book.title or nil
        local authors = book.authors and book.authors ~= "" and book.authors or nil
        if authors then
            entry.title_line = title and (title .. " · " .. authors) or authors
        elseif title and title ~= bare then
            entry.title_line = title
        end
        entry.book = book
    end
end

-- The listing's entries and strip, from the stock browser's list.
function FilesPage:read()
    local chooser = self:chooser()
    local entries = FilesListing.entriesFrom(chooser.item_table)
    return entries, FilesListing.pathText(chooser.path), FilesListing.countText(FilesListing.itemCount(entries))
end

-- The entry whose path is `path`, if any.
local function indexOf(entries, path)
    for i, entry in ipairs(entries) do
        if entry.path == path then return i end
    end
end

--[[--
Show Files at `path` (nil: where the stock browser is). `opts`: `first`, the entry whose
page shows first; `focus`, a path whose page shows first. Throws if the page cannot be
built: the caller goes through `UnifiedInterface.try` and falls back to the stock browser.
]]
function FilesPage:show(path, opts)
    opts = opts or {}
    if FilesPage.fail_for_test then error("made to fail by a test") end
    self:close()
    local ui = self.ui
    -- Selecting several files is the stock browser's: Files starts out of it.
    if ui.selected_files then ui:onToggleSelectMode(true) end
    local chooser = self:chooser()
    -- Read the folder afresh, as the stock Files row did.
    if path then chooser:changeToPath(path) end
    local entries, path_text, count_text = self:read()
    self.path = chooser.path
    local first = opts.focus and indexOf(entries, opts.focus) or opts.first or 1
    self.listing = FilesListing.new{
        entries = entries,
        path_text = path_text,
        count_text = count_text,
        dots = true,
        first_entry = first,
        fill = function(entry) self:fill(entry) end,
        on_open = function(i) self:open(i) end,
        on_dots = function(i, rect) self:showRowActions(i, rect) end,
        cover = function(file) return LibraryBooks.cover(file) end,
        not_in_cache = function(file) return LibraryBooks.notInCache(file) end,
        fill_cache = function(files, done) LibraryBooks.fillCacheInBackground(files, done) end,
    }
    local screen = FilesScreen:new{
        title = FilesPage.TITLE,
        back_text = require("ui/widget/libraryhomescreen").TITLE,
        back_home = true, -- the way back always goes to Home: a bare chevron
        body = self.listing,
        dots_items = function() return self:pageItems() end,
        on_back = function() self:backHome() end,
    }
    screen.on_closed = function()
        if self.screen == screen then self.screen, self.listing = nil, nil end
        if self.menu then self.menu:closeAll() end
        if screen.dots_menu then screen.dots_menu:closeAll() end
    end
    self.screen = screen
    UIManager:show(screen)
    return screen
end

function FilesPage:isShown()
    return self.screen ~= nil
end

function FilesPage:close()
    if self.menu then self.menu:closeAll() end
    if self.screen then
        local screen = self.screen
        self.screen, self.listing = nil, nil
        screen:close()
    end
end

-- The way back: Home, however deep the folder.
function FilesPage:backHome()
    FilesPage.return_to = nil
    local home = self.ui.libraryhome
    if home then home:show() end
end

--[[--
The stock browser read its list again: show it. A new folder shows from its first page,
or, coming up out of a folder, from the page holding that folder; the same folder keeps
its page.
]]
function FilesPage:refreshed()
    if not self.screen or not self.listing then return end
    local chooser = self:chooser()
    local entries, path_text, count_text = self:read()
    local want
    if chooser.path == self.path then
        want = self.listing:firstEntry()
    elseif self.path and self.path:sub(1, #chooser.path + 1) == (chooser.path == "/" and "/" or chooser.path .. "/") then
        -- Up: the page holding the folder we came out of.
        local rest = self.path:sub(#chooser.path + (chooser.path == "/" and 1 or 2))
        local child = chooser.path == "/" and "/" .. rest:match("^[^/]+") or chooser.path .. "/" .. rest:match("^[^/]+")
        want = indexOf(entries, child)
    end
    if self.focus then
        want = indexOf(entries, self.focus) or want
        self.focus = nil
    end
    self.path = chooser.path
    self.listing:setEntries(entries, path_text, count_text, want or 1)
    self.screen:refresh(self.screen.body_rect)
end

-- Taps -----------------------------------------------------------------------------

function FilesPage:open(i)
    local entry = self.listing.entries[i]
    if not entry then return end
    self.listing:litFor(i, self.screen, function()
        if entry.kind == "up" or entry.kind == "folder" then
            -- The stock browser goes there (up: and keeps the folder it came out of to show).
            self:chooser():onMenuSelect(entry.item)
        elseif entry.kind == "book" then
            self:openBook(entry)
        else
            self:remember()
            filemanagerutil.openFile(self.ui, entry.path)
        end
    end)
end

-- Remember where Files is, for the way back from a book.
function FilesPage:remember()
    if not self.listing then return end
    FilesPage.return_to = { path = self.path, first = self.listing:firstEntry() }
end

function FilesPage:openBook(entry)
    local book = entry.book or LibraryBooks.describe(entry.path, self.ui)
    local home = self.ui.libraryhome
    if home then
        -- The house's wait (ui/bookwait), as a book opened from Home or a book list.
        home:startOpening({ file = entry.path, title = book.title, authors = book.authors })
    else
        BookWait.begin("opening", { file = entry.path, title = book.title, authors = book.authors })
        UIManager:nextTick(function() filemanagerutil.openFile(self.ui, entry.path) end)
    end
    self:remember()
end

-- Menus ----------------------------------------------------------------------------

--[[--
The rows for the stock `buttons` (a ButtonDialog's rows), in their order: a separator
row marks the row before it. `skip` names the `house_role`s left out; `wrap(button)`
may give a button's row its own callback.
]]
function FilesPage.rowsFromButtons(buttons, skip, wrap)
    local items = {}
    for _, row in ipairs(buttons or {}) do
        if #row == 0 then
            if #items > 0 then items[#items].separator = true end
        else
            for _, button in ipairs(row) do
                local text = button.text_func and button.text_func() or button.text
                if text and text ~= "" and not (skip and button.house_role and skip[button.house_role]) then
                    local enabled = button.enabled
                    if button.enabled_func then enabled = button.enabled_func() end
                    table.insert(items, {
                        text = text,
                        row_kind = "action",
                        enabled = enabled ~= false,
                        callback = wrap and wrap(button) or button.callback,
                    })
                end
            end
        end
    end
    if #items > 0 then items[#items].separator = nil end
    return items
end

-- A layered menu hung from `anchor`, under the page's bar.
function FilesPage:showMenu(title, items, anchor, design_w, on_close)
    local LayeredMenu = require("ui/widget/layeredmenu")
    local edge = px(MENU.edge)
    local top = self.screen.bar_bottom + edge
    self.menu = LayeredMenu:new{
        title = title,
        item_table = items,
        design_w = design_w,
        anchor = anchor,
        anchor_gap = MENU.anchor_gap,
        bounds = Geom:new{ x = edge, y = top, w = Screen:getWidth() - 2 * edge, h = Screen:getHeight() - edge - top },
        close_callback = function()
            self.menu = nil
            if on_close then on_close() end
        end,
    }
    UIManager:show(self.menu)
end

-- A stock button's callback, run as the stock sheet runs it. The stock sheet closes
-- itself first: there is none here. A book it opens (Open with…, Open random document)
-- comes back to Files.
function FilesPage:stockCallback(button)
    local chooser = self:chooser()
    return function()
        chooser.file_dialog = nil
        self.ui.plus_dialog = nil
        self:remember()
        if button.callback then button.callback() end
    end
end

-- Select (a row's) and Select files (the page's): the stock select mode, in the stock browser.
function FilesPage:toStockSelect(button)
    return function()
        self:close()
        self:stockCallback(button)()
        FilesPage.return_to = nil
    end
end

--- The rows a row's dots open for entry `i`.
function FilesPage:rowItems(i, hooks)
    local entry = self.listing.entries[i]
    return FilesPage.actionItems(self.ui, entry.item, entry.kind == "book" and (entry.book or LibraryBooks.describe(entry.path, self.ui)),
        hooks, function(button)
            if button.house_role == "select" then return self:toStockSelect(button) end
            return self:stockCallback(button)
        end)
end

--[[--
The rows a file's or folder's dots open, as on Files: for a book (`book`, what
@{apps.filemanager.librarybooks} says of it), the book list's actions and More, holding
the rest of the stock long-press sheet; for another file or a folder, the stock sheet's
buttons. `item` is a stock file list's item; `ui` the file browser; `hooks` the book
actions' (`open`, `changed`); `wrap(button)` gives a stock button's row its callback.
`skip` (optional) names more `house_role`s to leave out. Search shows the same rows.
]]
function FilesPage.actionItems(ui, item, book, hooks, wrap, skip)
    local chooser = ui.file_chooser
    local buttons = chooser and chooser.fileDialogButtons and chooser:fileDialogButtons(item) or {}
    local function skipping(roles)
        local all = {}
        for k, v in pairs(roles or {}) do all[k] = v end
        for k, v in pairs(skip or {}) do all[k] = v end
        return all
    end
    if not book then
        return FilesPage.rowsFromButtons(buttons, skipping(), wrap)
    end
    local items = LibraryBookActions.items(ui, { file = item.path, title = book.title, authors = book.authors }, hooks)
    local more = FilesPage.rowsFromButtons(buttons,
        skipping({ status = true, collections = true, information = true, delete = true }), wrap)
    if #more > 0 then
        items[#items].separator = true
        table.insert(items, { text = _("More"), sub_item_table = more })
    end
    return items
end

--- A row's dots: the actions for its file or folder, hung from the dots, which show open.
function FilesPage:showRowActions(i, dots_rect)
    if self.menu or not self.screen then return end
    local entry = self.listing.entries[i]
    if not entry or entry.kind == "up" then return end
    local dirty = false
    local hooks = {
        open = function()
            if self.menu then self.menu:closeAll() end
            self:openBook(entry)
        end,
        changed = function()
            LibraryBooks.forget(entry.path)
            -- While the menu is up, read the folder again when it closes; after (a
            -- question the menu left behind was answered), at once.
            if self.menu then
                dirty = true
            elseif self.screen then
                self:chooser():refreshPath()
            end
        end,
    }
    local items = self:rowItems(i, hooks)
    local listing = self.listing
    listing:setDotsOpen(i)
    -- MENU DRAWING TRIAL: under "Trigger with the menu", lit with the menu, not ahead of it.
    if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
    local title = entry.book and entry.book.title or (entry.name:gsub("/$", ""))
    self:showMenu(title, items, dots_rect, MENU.row_w, function()
        if self.listing == listing then listing:setDotsOpen(nil) end
        if dirty and self.screen then
            -- Status, collections or the file changed: read the folder again.
            self:chooser():refreshPath()
        end
    end)
end

--- What the page's dots hold: the stock plus button's buttons, as rows.
function FilesPage:pageItems()
    local ui = self.ui
    local buttons = select(2, ui:getPlusDialogButtons())
    local go_home = _("Go to HOME folder")
    local select_files = _("Select files")
    return FilesPage.rowsFromButtons(buttons, nil, function(button)
        if button.text == select_files then return self:toStockSelect(button) end
        if button.text == go_home then
            -- The Home folder, in Files (the stock button goes to Home with the new interface on).
            return function() self:chooser():goHome() end
        end
        return self:stockCallback(button)
    end)
end

--- The page's dots' menu: Light and Search, then `pageItems` (PageScreen's `dots_items`).
function FilesPage:showPageActions()
    if self.menu or not self.screen then return end
    self.screen:openDotsMenu()
    return self.screen.dots_menu
end

return FilesPage
