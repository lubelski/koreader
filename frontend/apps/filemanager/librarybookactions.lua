--[[--
A book's actions, as layered menu items (see @{ui.widget.menulayerrow}): Open;
Status, going deeper to a choose-one layer (New, Reading, On hold, Finished: one is
always in force); Collections, going deeper to a switch per collection and a last row,
New…, that makes a collection holding the book; Information; Remove from device…,
which asks first and names the book by its title, not its path.

@module apps.filemanager.librarybookactions
]]

local BookList = require("ui/widget/booklist")
local ConfirmBox = require("ui/widget/confirmbox")
local DocSettings = require("docsettings")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local ReadCollection = require("readcollection")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local util = require("util")
local T = require("ffi/util").template
local _ = require("gettext")

local LibraryBookActions = {}

-- The statuses a person can choose, in the order a book moves through them. New is
-- what a book is before it is opened, and what it can be marked again later.
LibraryBookActions.STATUSES = { "new", "reading", "abandoned", "complete" }

--[[--
Set a book's status, keeping the rest of its summary (rating, note) and everything
else in its settings. New on a book that has been opened is stored as the status
"new": its place, notes and settings stay, and opening it makes it Reading again
(`ReaderUI`). New on a book never opened changes nothing and makes no settings file.
Returns true if it wrote the status.
]]
function LibraryBookActions.setStatus(file, status)
    if status == "new" and not DocSettings:hasSidecarFile(file) then return false end
    local doc_settings = DocSettings:open(file)
    local summary = doc_settings:readSetting("summary") or {}
    summary.status = status
    filemanagerutil.saveSummary(doc_settings, summary)
    BookList.setBookInfoCacheProperty(file, "status", status)
    return true
end

--- The name a collection is shown by: the default one is Favorites.
local function collectionTitle(name)
    if name == ReadCollection.default_collection_name then return _("Favorites") end
    return name
end
LibraryBookActions.collectionTitle = collectionTitle

--- Every collection's name, in the order the library lists them: Favorites first,
-- then by name.
function LibraryBookActions.collectionNames()
    local names = {}
    for name in pairs(ReadCollection.coll) do table.insert(names, name) end
    table.sort(names, function(a, b)
        if a == ReadCollection.default_collection_name then return true end
        if b == ReadCollection.default_collection_name then return false end
        return a < b
    end)
    return names
end

--- Whether `name` is taken: a collection's name, or the name a collection is shown by.
function LibraryBookActions.collectionNameTaken(name)
    for existing in pairs(ReadCollection.coll) do
        if name == existing or name == collectionTitle(existing) then return true end
    end
    return false
end

--[[--
Make a collection named `name` holding `file`, and save it. Returns true if made; an
empty name, or one that is taken (see `collectionNameTaken`), makes nothing.
]]
function LibraryBookActions.newCollection(file, name)
    name = name and util.trim(name) or ""
    if name == "" or LibraryBookActions.collectionNameTaken(name) then return false end
    ReadCollection:addCollection(name)
    ReadCollection:addItem(file, name)
    ReadCollection:write({ [name] = true })
    return true
end

--[[--
Ask for a name, with the stock text box and keyboard, and make a collection holding
`file`. `made(name)` runs after it is made, before the prompt closes.
]]
function LibraryBookActions.askForNewCollection(file, made)
    local dialog
    dialog = InputDialog:new{
        title = _("Enter collection name"),
        buttons = {{
            {
                text = _("Cancel"),
                id = "close",
                callback = function() UIManager:close(dialog) end,
            },
            {
                text = _("Create"),
                is_enter_default = true,
                callback = function()
                    local name = util.trim(dialog:getInputText() or "")
                    if name == "" then return end
                    if LibraryBookActions.collectionNameTaken(name) then
                        UIManager:show(InfoMessage:new{
                            text = T(_("Collection already exists: %1"), name),
                        })
                        return
                    end
                    if LibraryBookActions.newCollection(file, name) then made(name) end
                    UIManager:close(dialog)
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
    return dialog
end

--- The names of the collections holding `file`, for the Collections row's value.
function LibraryBookActions.collectionsOf(file)
    local names = {}
    for name in pairs(ReadCollection.coll) do
        if ReadCollection:isFileInCollection(file, name) then table.insert(names, collectionTitle(name)) end
    end
    table.sort(names)
    return names
end

--[[--
The actions for `book` ({ file, title, authors }).

@param ui the file browser
@param book table
@param hooks table: `open()` opens the book; `changed()` says the book's status,
  collections or presence changed, so a list can read itself again.
]]
function LibraryBookActions.items(ui, book, hooks)
    local file = book.file
    local status_items = {}
    for _, status in ipairs(LibraryBookActions.STATUSES) do
        table.insert(status_items, {
            text = BookList.getBookStatusString(status, false, true),
            radio = true,
            checked_func = function() return BookList.getBookStatus(file) == status end,
            callback = function()
                if LibraryBookActions.setStatus(file, status) then hooks.changed() end
            end,
        })
    end
    -- The layer's rows: a switch per collection, Favorites first, then New…. Filled in
    -- place, so that after New… the open layer finds the new collection's row (the
    -- layered menu lays a layer out again when its number of rows changes).
    local function fillCollectionItems(items)
        for k = #items, 1, -1 do items[k] = nil end
        for _, name in ipairs(LibraryBookActions.collectionNames()) do
            table.insert(items, {
                text = collectionTitle(name),
                checked_func = function() return ReadCollection:isFileInCollection(file, name) end,
                callback = function()
                    if ReadCollection:isFileInCollection(file, name) then
                        ReadCollection:removeItem(file, name)
                    else
                        ReadCollection:addItem(file, name)
                        ReadCollection:write({ [name] = true })
                    end
                    hooks.changed()
                end,
            })
        end
        -- New… is set apart from the switches by the heavier rule under the last one.
        if #items > 0 then items[#items].separator = true end
        table.insert(items, {
            text = _("New…"),
            row_kind = "dialog",
            keep_menu_open = true,
            callback = function(layer)
                LibraryBookActions.askForNewCollection(file, function()
                    fillCollectionItems(items)
                    hooks.changed()
                    -- The layered menu re-reads its rows when the window it watched
                    -- closes; on a device that can be the keyboard, not the prompt, so
                    -- ask for it here too, once the prompt has closed.
                    if layer and layer.updateItems then
                        UIManager:nextTick(function() layer:updateItems() end)
                    end
                end)
            end,
        })
        return items
    end
    local collection_items = function() return fillCollectionItems({}) end
    return {
        { text = _("Open"), callback = function() hooks.open() end },
        {
            text = _("Status"),
            value_func = function()
                local status = BookList.getBookStatus(file)
                return BookList.getBookStatusString(status, false, true) or BookList.getBookStatusString(status)
            end,
            sub_item_table = status_items,
        },
        {
            text = _("Collections"),
            value_func = function() return table.concat(LibraryBookActions.collectionsOf(file), ", ") end,
            sub_item_table_func = collection_items,
        },
        {
            text = _("Information"),
            row_kind = "dialog",
            callback = function() ui.bookinfo:show(file) end,
        },
        {
            text = _("Remove from device"),
            row_kind = "dialog",
            callback = function() LibraryBookActions.askToRemove(ui, book, hooks) end,
        },
    }
end

--- Ask, naming the book, then remove it (and its reading progress) from the device.
function LibraryBookActions.askToRemove(ui, book, hooks)
    local name = book.authors and book.authors ~= ""
        and T(_("“%1” by %2"), book.title, book.authors) or T(_("“%1”"), book.title)
    UIManager:show(ConfirmBox:new{
        text = T(_("Remove %1 from the device?\n\nIts reading progress and notes are removed too."), name),
        ok_text = _("Remove"),
        ok_callback = function()
            if ui:deleteFile(book.file, true) then hooks.changed() end
        end,
    })
end

return LibraryBookActions
