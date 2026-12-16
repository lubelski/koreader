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
  history…". Its strip has the funnel, as a collection's does: its menu chooses the
  status, and the sort (`HISTORY_SORTS`: its own order first, then by title and by
  author), kept in the house's own setting, `library_history_sort`.
* `LibraryBookSources.collection(name)`: the books of one collection, titled with
  the collection's name, in the collection's own order (its arranged order, or the
  sort it was given in the stock screen). Its strip has the funnel in place of the
  status words (`strip = "funnel"`): its menu chooses the status, and the sort
  (`SORTS`), kept where the stock screen keeps a collection's sort. The collections'
  chevron means nothing inside one collection. Its way back is the list of collections.

A source is a table:

* `id`, `title`, `back_text` (the name of the place the way back goes to, small above
  the title: Home's title, or "Collections" for a collection);
* `files(ui)`: `{ { file = path, missing = bool }, ... }`, in the source's order;
* `order(books, filter)`: the list's order for a filter (default: as `files` gave);
* `collections`: whether the collections are filters too (the chevron), default true;
* `default_filter`, `readFilter()`, `saveFilter(filter)`;
* optional `bookItems(ui, book, items, hooks)`: the book's actions, changed for the source;
* optional `viewItems(list, changed)`: rows after Layout behind the strip's dots;
* optional `back(ui)`: what the way back does once the list is closed;
* optional `strip`: `"funnel"` for the funnel and the count in place of the status words;
* optional `sorts` (`{ { id, text }, ... }`), `readSort()` (the id in force, or nil for
  a sort the list does not name), `sortText()` (what the menu says is in force) and
  `saveSort(id, ui)`: the sorts the funnel's menu offers.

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
local T = require("ffi/util").template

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
-- History's sort: one of HISTORY_SORTS' ids (its own order when unset).
local HISTORY_SORT_SETTING = "library_history_sort"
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

--[[--
The sorts History's funnel offers: its own order, most recently opened first, named as
a collection's menu names its sort by last read date, then by title and by author, as
each book's row shows them (the title, then its place in the history, breaks a tie). A
book with no author comes after those with one.
]]
LibraryBookSources.HISTORY_SORTS = {
    { id = "recent", text = _("Recently read") },
    { id = "title", text = _("Title") },
    { id = "authors", text = _("Author") },
}

--- History's sort, as one of `HISTORY_SORTS`' ids: the saved one, else "recent".
function LibraryBookSources.historySort()
    local saved = G_reader_settings:readSetting(HISTORY_SORT_SETTING)
    for _, sort in ipairs(LibraryBookSources.HISTORY_SORTS) do
        if sort.id == saved then return saved end
    end
    return "recent"
end

-- Whether `a` comes before `b` by strcoll, or nil when the two are the same to it.
local function collated(a, b)
    if BookList.strcoll(a, b) then return true end
    if BookList.strcoll(b, a) then return false end
end

--- `books` (described, in the history's order) in the order of History's sort `sort`.
function LibraryBookSources.historyOrder(books, sort)
    if sort == "recent" then return books end
    local ordered, place = {}, {}
    for i, book in ipairs(books) do ordered[i], place[book] = book, i end
    local function authorsOf(book)
        return book.authors ~= nil and book.authors ~= "" and book.authors or nil
    end
    table.sort(ordered, function(a, b)
        if sort == "authors" then
            local x, y = authorsOf(a), authorsOf(b)
            if x and y then
                local first = collated(x, y)
                if first ~= nil then return first end
            elseif x or y then
                return x ~= nil
            end
        end
        local x, y = a.title or "", b.title or ""
        local first = collated(BookList.getSortText(x) or x, BookList.getSortText(y) or y)
        if first == nil then first = collated(x, y) end
        if first ~= nil then return first end
        return place[a] < place[b]
    end)
    return ordered
end

--- The reading history.
function LibraryBookSources.history()
    return {
        id = "history",
        title = _("History"),
        back_text = homeTitle(),
        default_filter = "all",
        files = function() return LibraryBookSources.historyFiles() end,
        -- The funnel's strip: no status words, and no collections as filters.
        strip = "funnel",
        collections = false,
        order = function(books) return LibraryBookSources.historyOrder(books, LibraryBookSources.historySort()) end,
        sorts = LibraryBookSources.HISTORY_SORTS,
        readSort = function() return LibraryBookSources.historySort() end,
        sortText = function()
            local id = LibraryBookSources.historySort()
            for _, sort in ipairs(LibraryBookSources.HISTORY_SORTS) do
                if sort.id == id then return sort.text end
            end
        end,
        saveSort = function(id)
            G_reader_settings:saveSetting(HISTORY_SORT_SETTING, id)
            return true
        end,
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

-- The arranged order: by each book's place (`order`). A book with none (added while a
-- sort was set: the stock collection gives it none) comes after those with one.
local function arrangedBefore(a, b)
    if a.order and b.order then return a.order < b.order end
    if a.order or b.order then return a.order ~= nil end
    return a.file < b.file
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
        before = arrangedBefore
    end
    table.sort(items, before)
    local files = {}
    for i, item in ipairs(items) do files[i] = { file = item.file } end
    return files
end

--[[--
The sorts a collection's funnel offers: its arranged order (no sort set), then four of
the stock screen's sorts (`BookList.collates`) under plain names, each the way round
the stock screen gives it unreversed: by title, by author, by last read date with the
most recent first, and by the file's modified date with the newest first. An id other
than "arranged" is the stock sort's own id, which is what is saved.
]]
LibraryBookSources.SORTS = {
    { id = "arranged", text = _("Arranged") },
    { id = "title", text = _("Title") },
    { id = "authors", text = _("Author") },
    { id = "access", text = _("Recently read") },
    { id = "date", text = _("Date added") },
}

--- The sort collection `name` has, as one of `SORTS`' ids; nil when it has a stock sort
-- they do not name (another sort, or one reversed).
function LibraryBookSources.collectionSort(name)
    local settings = ReadCollection.coll_settings[name] or {}
    if not (settings.collate and BookList.collates[settings.collate]) then return "arranged" end
    if settings.collate_reverse then return nil end
    for _, sort in ipairs(LibraryBookSources.SORTS) do
        if sort.id == settings.collate then return sort.id end
    end
end

--- What the funnel's menu says collection `name` is sorted by: one of `SORTS`' names,
-- else the stock screen's own name for its sort, ", reversed" after it when it is.
function LibraryBookSources.collectionSortText(name)
    local id = LibraryBookSources.collectionSort(name)
    for _, sort in ipairs(LibraryBookSources.SORTS) do
        if sort.id == id then return sort.text end
    end
    local settings = ReadCollection.coll_settings[name]
    local text = BookList.collates[settings.collate].text:gsub("^%l", string.upper)
    if settings.collate_reverse then text = T(_("%1, reversed"), text) end
    return text
end

--[[--
Sort collection `name` by one of `SORTS`' ids, where the stock screen keeps its sort
(`collate`, and `collate_reverse` cleared), and write the collections. For "arranged",
a book with no place in the arranged order is given one after the rest, in the order
the list showed until now; `ui` is the file browser, for the sorts that read a book's
title or author. Returns false for a collection that is gone.
]]
function LibraryBookSources.setCollectionSort(name, id, ui)
    local settings, coll = ReadCollection.coll_settings[name], ReadCollection.coll[name]
    if not (settings and coll) then return false end
    if id == "arranged" then
        local place, items, unplaced = {}, {}, false
        for i, entry in ipairs(LibraryBookSources.collectionFiles(name, ui, true)) do place[entry.file] = i end
        for _, item in pairs(coll) do
            table.insert(items, item)
            if item.order == nil then unplaced = true end
        end
        if unplaced then
            table.sort(items, function(a, b)
                if a.order and b.order then return a.order < b.order end
                if a.order or b.order then return a.order ~= nil end
                return (place[a.file] or 0) < (place[b.file] or 0)
            end)
            ReadCollection:updateCollectionOrder(name, items)
        end
        settings.collate = nil
    else
        settings.collate = id
    end
    settings.collate_reverse = nil
    ReadCollection:write({ [name] = true })
    return true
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
        strip = "funnel",
        sorts = LibraryBookSources.SORTS,
        readSort = function() return LibraryBookSources.collectionSort(name) end,
        sortText = function() return LibraryBookSources.collectionSortText(name) end,
        saveSort = function(id, ui) return LibraryBookSources.setCollectionSort(name, id, ui) end,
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
