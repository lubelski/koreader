--[[--
What the library screens know about books, and where they get it.

* Which books there are: every file under the Home folder that KOReader can open,
  found by walking the folders (`scan`), without opening any of them.
* Title and author: the cover browser's cache (`bookinfo_cache.sqlite3`) when it
  has the book, else the book's own metadata saved when it was last opened, else
  the file name.
* Cover: the cover browser's cache only. A book not in the cache yet is drawn with
  a placeholder, and the cache is filled in the background (`fillCacheInBackground`).
* Status and progress: the book's sidecar, through `BookList`, which caches it.

@module apps.filemanager.librarybooks
]]

local BookList = require("ui/widget/booklist")
local DocumentRegistry = require("document/documentregistry")
local ReadCollection = require("readcollection")
local ReadHistory = require("readhistory")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local LibraryBooks = {}

-- The cover browser plugin's cache, if the plugin is there.
local function bookInfoManager()
    local ok, manager = pcall(require, "bookinfomanager")
    return ok and manager or nil
end

-- Limits on a walk of the folders, so a huge or looping tree cannot freeze the device.
LibraryBooks.SCAN_LIMITS = { depth = 10, seconds = 3 }

--[[--
Every book under `dir`, as a list of paths. Skips hidden folders and files, the
`.sdr` folders KOReader keeps beside books, and folders that are symbolic links.
Returns the list, the number of folders walked, and true if the walk stopped early
at the limits in `LibraryBooks.SCAN_LIMITS`.
]]
function LibraryBooks.scan(dir)
    local time = require("ui/time")
    local files, folders, stopped = {}, 0, false
    local deadline = time.now() + time.s(LibraryBooks.SCAN_LIMITS.seconds)
    local function walk(path, depth)
        if depth > LibraryBooks.SCAN_LIMITS.depth or time.now() > deadline then
            stopped = true
            return
        end
        folders = folders + 1
        local ok, iter, dir_obj = pcall(lfs.dir, path)
        if not ok then return end
        for name in iter, dir_obj do
            if name:sub(1, 1) ~= "." then
                local full = path .. "/" .. name
                local mode = lfs.symlinkattributes(full, "mode")
                if mode == "link" then
                    mode = lfs.attributes(full, "mode")
                    if mode == "directory" then mode = nil end -- don't follow linked folders
                end
                if mode == "directory" then
                    if not name:match("%.sdr$") then walk(full, depth + 1) end
                elseif mode == "file" and DocumentRegistry:hasProvider(full) then
                    table.insert(files, full)
                end
            end
        end
    end
    if dir and lfs.attributes(dir, "mode") == "directory" then walk(dir, 1) end
    return files, folders, stopped
end

--- The Home folder.
function LibraryBooks.homeDir()
    return G_reader_settings:readSetting("home_dir") or filemanagerutil.getDefaultDir()
end

--[[--
The books in history that still exist, most recent first, at most `n`: what the home
shows as being read and as recent. A book marked New is left out. It stays in history,
but it is back among the books not yet started, so the home does not show it as being
read.
]]
function LibraryBooks.recent(n)
    local files = {}
    for _, entry in ipairs(ReadHistory.hist) do
        if #files >= n then break end
        if entry.file and lfs.attributes(entry.file, "mode") == "file"
                and BookList.getBookStatus(entry.file) ~= "new" then
            table.insert(files, entry.file)
        end
    end
    return files
end

--- How many collections there are (Favorites counts as one).
function LibraryBooks.collectionCount()
    local n = 0
    for _ in pairs(ReadCollection.coll) do n = n + 1 end
    return n
end

-- What `describe` found, by file, so a list opened again in the same session does not
-- read every sidecar again. `forget()` drops one book (after its status or collections
-- change) or all of them (when the file browser starts, as after reading).
local described = {}

function LibraryBooks.forget(file)
    if file then described[file] = nil else described = {} end
end

--[[--
What a list shows for a book: { file, title, authors, status, percent, page, pages }.
`status` is "new", "reading", "abandoned" or "complete". `ui` is the file browser
(for its book information module), or nil. The result is shared: copy it to change it.
]]
function LibraryBooks.describe(file, ui)
    if described[file] then return described[file] end
    local book = LibraryBooks.read(file, ui)
    described[file] = book
    return book
end

-- What `describe` returns, read afresh.
function LibraryBooks.read(file, ui)
    local book = { file = file }
    local manager = bookInfoManager()
    local info = manager and manager:getBookInfo(file, false)
    if info and info.has_meta then
        book.title = info.title
        book.authors = info.authors
        book.pages = info.pages
    end
    if not book.title and ui and ui.bookinfo then
        local ok, props = pcall(ui.bookinfo.getDocProps, ui.bookinfo, file, nil, true)
        if ok and props then
            book.title = props.title
            book.authors = book.authors or props.authors
        end
    end
    if not book.title or book.title == "" then
        book.title = filemanagerutil.splitFileNameType(file)
    end
    if book.authors then
        book.authors = book.authors:gsub("\n", ", ")
    end
    book.status = BookList.getBookStatus(file)
    local book_info = BookList.getBookInfo(file)
    book.percent = book_info.percent_finished
    book.pages = book_info.pages or book.pages
    if book.percent and book.pages then
        book.page = math.max(1, math.floor(book.percent * book.pages + 0.5))
    end
    return book
end

--- The cached cover of `file` (a BlitBuffer the caller must free), or nil.
function LibraryBooks.cover(file)
    local manager = bookInfoManager()
    if not manager then return nil end
    local info = manager:getBookInfo(file, true)
    return info and info.cover_bb or nil
end

--- True if the cover browser's cache has nothing yet for `file`.
function LibraryBooks.notInCache(file)
    local manager = bookInfoManager()
    return manager ~= nil and manager:getBookInfo(file, false) == nil
end

--[[--
Fill the cover browser's cache for `files` in a background process, as the cover
browser does for the pages it shows. Calls `done` once the cache has them.
]]
function LibraryBooks.fillCacheInBackground(files, done)
    local manager = bookInfoManager()
    if not manager or #files == 0 then return end
    local UIManager = require("ui/uimanager")
    local jobs = {}
    for _, file in ipairs(files) do
        table.insert(jobs, { filepath = file, cover_specs = { max_cover_w = 600, max_cover_h = 800 } })
    end
    local ok, err = pcall(manager.extractInBackground, manager, jobs)
    if not ok then
        logger.warn("Library: could not fill the cover cache:", err)
        return
    end
    local tries = 0
    local function check()
        tries = tries + 1
        if manager:isExtractingInBackground() and tries < 60 then
            UIManager:scheduleIn(1, check)
        elseif done then
            done()
        end
    end
    UIManager:scheduleIn(1, check)
end

--- A file's name without its folder, for a book with no title.
function LibraryBooks.fileName(file)
    local _, name = util.splitFilePathName(file)
    return name
end

return LibraryBooks
