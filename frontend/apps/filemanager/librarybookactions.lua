--[[--
A book's actions, as layered menu items (see @{ui.widget.menulayerrow}): Open;
Status, going deeper to a choose-one layer; Collections, going deeper to a switch
per collection; Information; Remove from device…, which asks first and names the
book by its title, not its path.

@module apps.filemanager.librarybookactions
]]

local BookList = require("ui/widget/booklist")
local ConfirmBox = require("ui/widget/confirmbox")
local DocSettings = require("docsettings")
local ReadCollection = require("readcollection")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local T = require("ffi/util").template
local _ = require("gettext")

local LibraryBookActions = {}

-- The statuses a person can choose (New is what a book is before it is opened).
LibraryBookActions.STATUSES = { "reading", "abandoned", "complete" }

--- Set a book's status, keeping the rest of its summary (rating, note).
function LibraryBookActions.setStatus(file, status)
    local doc_settings = DocSettings:open(file)
    local summary = doc_settings:readSetting("summary") or {}
    summary.status = status
    filemanagerutil.saveSummary(doc_settings, summary)
    BookList.setBookInfoCacheProperty(file, "status", status)
end

local function collectionTitle(name)
    if name == ReadCollection.default_collection_name then return _("Favorites") end
    return name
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
                LibraryBookActions.setStatus(file, status)
                hooks.changed()
            end,
        })
    end
    local collection_items = function()
        local items = {}
        local names = {}
        for name in pairs(ReadCollection.coll) do table.insert(names, name) end
        table.sort(names, function(a, b)
            if a == ReadCollection.default_collection_name then return true end
            if b == ReadCollection.default_collection_name then return false end
            return a < b
        end)
        for _, name in ipairs(names) do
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
        return items
    end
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
