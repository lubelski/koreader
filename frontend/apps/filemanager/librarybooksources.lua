--[[--
Where the book list's books come from. The book list
(@{ui.widget.librarybooklistscreen}) is one screen; what it shows is set by a source:

* `LibraryBookSources.all()`: every book under the Home folder ("All books"), by
  title, the books being read most recent first.
* `LibraryBookSources.history()`: every book in the reading history ("History"),
  most recently opened first, whatever its status. A book marked New stays here,
  though it leaves the home's recent books: History is the record of what was
  opened. A book whose file is gone stays too, marked `missing`: it cannot be
  opened, and its one action is "Remove from history". The strip's dots add "Clear
  history…".
* `LibraryBookSources.collection(name)`: the books of one collection, titled with
  the collection's name, in the collection's own order (its arranged order, or the
  sort it was given in the stock screen). Its strip has the status words alone: the
  collections' chevron means nothing inside one collection. Its way back is the
  list of collections.

A source is a table:

* `id`, `title`, `back_text` (the name of the place the way back goes to, small above
  the title: Home's title, or "Collections" for a collection);
* `files(ui)`: `{ { file = path, missing = bool }, ... }`, in the source's order;
* `order(books, filter)`: the list's order for a filter (default: as `files` gave);
* `collections`: whether the collections are filters too (the chevron), default true;
* `default_filter`, `readFilter()`, `saveFilter(filter)`;
* optional `bookItems(ui, book, items, hooks)`: the book's actions, changed for the source;
* optional `viewItems(list, changed)`: rows after Layout behind the strip's dots;
* optional `back(ui)`: what the way back does once the list is closed.

The file browser module (@{apps.filemanager.filemanagerlibraryhome}) describes the
files and shows the list.

@module apps.filemanager.librarybooksources
]]

local BookList = require("ui/widget/booklist")
local ConfirmBox = require("ui/widget/confirmbox")
local LibraryBookActions = require("apps/filemanager/librarybookactions")
local ReadCollection = require("readcollection")
local ReadHistory = require("readhistory")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")

local LibraryBookSources = {}

-- The Collections page's title (apps/filemanager/collectionspage), where a collection's
-- way back goes.
LibraryBookSources.COLLECTIONS_TITLE = _("Collections")

-- Home's title, where All books' and History's way back goes.
local function homeTitle()
    return require("ui/widget/libraryhomescreen").TITLE
end

-- All books: the list's filter is saved here, and Reading is the first it opens on.
local ALL_FILTER_SETTING = "library_book_list_filter"
local HISTORY_FILTER_SETTING = "library_history_filter"
-- A collection's filter, by collection name.
local COLLECTION_FILTERS_SETTING = "library_collection_filters"

-- The order All books shows for a filter: the books being read most recent first,
-- else by title.
local function allBooksOrder(books, filter)
    if filter ~= "reading" then return books end
    local ordered = {}
    for _, b in ipairs(books) do table.insert(ordered, b) end
    table.sort(ordered, function(a, b)
        if a.recency and b.recency then return a.recency < b.recency end
        if a.recency or b.recency then return a.recency ~= nil end
        return a.sort_title < b.sort_title
    end)
    return ordered
end
LibraryBookSources.allBooksOrder = allBooksOrder

--- Every book under the Home folder.
function LibraryBookSources.all()
    return {
        id = "all",
        title = _("All books"),
        back_text = homeTitle(),
        default_filter = "reading",
        order = allBooksOrder,
        readFilter = function() return G_reader_settings:readSetting(ALL_FILTER_SETTING) end,
        saveFilter = function(filter) G_reader_settings:saveSetting(ALL_FILTER_SETTING, filter) end,
    }
end

--- The history's files, most recently opened first, each once; a file that is gone
-- is `missing`.
function LibraryBookSources.historyFiles()
    local files, seen = {}, {}
    for _, entry in ipairs(ReadHistory.hist) do
        if entry.file and not seen[entry.file] then
            seen[entry.file] = true
            table.insert(files, { file = entry.file, missing = lfs.attributes(entry.file, "mode") ~= "file" })
        end
    end
    return files
end

--- Take `file` out of the history. Its book and settings stay.
function LibraryBookSources.removeFromHistory(file)
    if ReadHistory:getIndexByFile(file) then
        ReadHistory:removeItem({ file = file })
        return true
    end
    return false
end

--- Empty the history. The books and their settings stay.
function LibraryBookSources.clearHistory()
    for i = #ReadHistory.hist, 1, -1 do
        ReadHistory:removeItem(ReadHistory.hist[i], i, true)
    end
    ReadHistory:_flush()
end

-- "Remove from history", a plain action row: the row goes once the menu closes.
local function removeFromHistoryItem(book, hooks)
    return {
        text = _("Remove from history"),
        callback = function()
            if LibraryBookSources.removeFromHistory(book.file) then hooks.changed() end
        end,
    }
end

--- The reading history.
function LibraryBookSources.history()
    return {
        id = "history",
        title = _("History"),
        back_text = homeTitle(),
        default_filter = "all",
        files = function() return LibraryBookSources.historyFiles() end,
        readFilter = function() return G_reader_settings:readSetting(HISTORY_FILTER_SETTING) end,
        saveFilter = function(filter) G_reader_settings:saveSetting(HISTORY_FILTER_SETTING, filter) end,
        -- A book that is here gains "Remove from history" before "Remove from device";
        -- a book whose file is gone has that alone.
        bookItems = function(_ui, book, items, hooks)
            if book.missing then return { removeFromHistoryItem(book, hooks) } end
            table.insert(items, #items, removeFromHistoryItem(book, hooks))
            return items
        end,
        viewItems = function(_list, changed)
            return {
                {
                    text = _("Clear history…"),
                    row_kind = "dialog",
                    callback = function()
                        local UIManager = require("ui/uimanager")
                        UIManager:show(ConfirmBox:new{
                            text = _("Clear history?\n\nThe books and their reading progress stay on the device."),
                            ok_text = _("Clear"),
                            ok_callback = function()
                                LibraryBookSources.clearHistory()
                                changed()
                            end,
                        })
                    end,
                },
            }
        end,
    }
end

--[[--
The files of collection `name`, in the collection's order: the sort chosen for it in
the stock screen (`collate`, maybe reversed), else its arranged order. Folders the
collection follows are looked at first, as the stock screen does when it shows one,
unless `no_scan` (the Collections page's piles, drawn row by row).
]]
function LibraryBookSources.collectionFiles(name, ui, no_scan)
    if not no_scan then ReadCollection:updateCollectionFromFolder(name, nil, true) end
    local settings = ReadCollection.coll_settings[name] or {}
    local items = {}
    for _, item in pairs(ReadCollection.coll[name] or {}) do
        table.insert(items, { file = item.file, text = item.text, order = item.order, attr = item.attr })
    end
    local collate = settings.collate and BookList.collates[settings.collate]
    local before
    if collate then
        if collate.item_func then
            for _, item in ipairs(items) do collate.item_func(item, ui) end
        end
        before = collate.init_sort_func({})
        if settings.collate_reverse then
            local forward = before
            before = function(a, b) return forward(b, a) end
        end
    else
        before = function(a, b) return a.order < b.order end
    end
    table.sort(items, before)
    local files = {}
    for i, item in ipairs(items) do files[i] = { file = item.file } end
    return files
end

--- One collection's books.
function LibraryBookSources.collection(name)
    local function saved()
        return G_reader_settings:readSetting(COLLECTION_FILTERS_SETTING) or {}
    end
    return {
        id = "collection:" .. name,
        collection = name,
        title = LibraryBookActions.collectionTitle(name),
        back_text = LibraryBookSources.COLLECTIONS_TITLE,
        collections = false,
        default_filter = "all",
        files = function(ui) return LibraryBookSources.collectionFiles(name, ui) end,
        readFilter = function() return saved()[name] end,
        saveFilter = function(filter)
            local filters = saved()
            filters[name] = filter
            G_reader_settings:saveSetting(COLLECTION_FILTERS_SETTING, filters)
        end,
        -- The way back is the list of collections, as the stock screen's is, with this
        -- collection in view. The stock list goes straight to the default collection
        -- when one is set, unless it is told it is coming back from one.
        back = function(ui)
            local collections = ui.collections
            if not collections then return end
            collections.from_collection_name = LibraryBookActions.collectionTitle(name)
            collections.coming_back_from_books = true
            collections:onShowCollList()
            collections.coming_back_from_books = nil
        end,
    }
end

return LibraryBookSources
