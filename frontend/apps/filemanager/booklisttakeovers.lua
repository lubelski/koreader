--[[--
Where the house book list (@{ui.widget.librarybooklistscreen}) takes over from the
stock History screen (`FileManagerHistory:onShowHist`) and the stock list of one
collection's books (`FileManagerCollection:onShowColl`). Each asks here first; while
the new interface is on (see @{ui.unifiedinterface}) and the content suits the house
list, the book list is shown with that source (@{apps.filemanager.librarybooksources})
and the stock screen is not built. So every caller in the file browser gets it: Home's
History row, a collection tapped in the list of collections, the file browser's menu
(History, Favorites) and the gestures that open them.

What stays stock, and why:

* Anything in the reader. The house list lives in the file browser (its book actions
  and its way to open a book are the library home's), so History and a collection
  opened from a book keep their stock screens.
* A history search (`onShowHist(search_info)`, the "search history" gesture): the
  house list has no search of its own yet.
* A collection of search results (one with `find_results`): a tap there opens the
  book at what was found, which the house list does not do.

If building the house list throws, the error is logged and the stock screen is built
as it would have been.

@module apps.filemanager.booklisttakeovers
]]

local LibraryBookSources = require("apps/filemanager/librarybooksources")
local ReadCollection = require("readcollection")
local UnifiedInterface = require("ui/unifiedinterface")

local BookListTakeovers = {
    fail_for_test = nil,
}

-- Show `source` in the house list for the stock module `manager`, or say it was not.
local function take(what, manager, source)
    local home = manager.ui and manager.ui.libraryhome
    if not home or not UnifiedInterface.isEnabled() then return false end
    return UnifiedInterface.try(what, function()
        if BookListTakeovers.fail_for_test then error("made to fail by a test") end
        home:showSource(source())
        return true
    end, function()
        return false
    end)
end

--- From `FileManagerHistory:onShowHist`: true if the house list shows the history.
function BookListTakeovers.history(manager, search_info)
    if search_info then return false end
    return take("showing History as the book list", manager, LibraryBookSources.history)
end

--- From `FileManagerCollection:onShowColl`: true if the house list shows the books of
-- collection `name`.
function BookListTakeovers.collection(manager, name)
    local settings = ReadCollection.coll_settings and ReadCollection.coll_settings[name]
    if not ReadCollection.coll[name] or (settings and settings.find_results) then return false end
    return take("showing a collection as the book list", manager, function()
        return LibraryBookSources.collection(name)
    end)
end

return BookListTakeovers
