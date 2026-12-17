--[[--
Search: the library's file search as a page of its own, while the new interface is on
(see @{ui.unifiedinterface}). Stock's `FileSearcher:onShowFileSearch` and
`onShowSearchResults` (@{apps.filemanager.filemanagerfilesearcher}) ask here first, so
every caller gets the page: Home's spyglass, Search at the head of every page's dots'
menu, the menus' "File search" and "Last file search results".

* A page titled "Search", over where it was opened from, with its way back.
* The field at the top: stock's text field (@{ui.widget.inputtext}) under the house's
  look, a spyglass at its start and a mark at its end that clears the words, shown while
  there are any. The page opens with the last words searched for in it, the cursor after
  them and the keyboard up.
* The options: one control on the page's bar, just left of its dots, the dots' size
  (@{ui.widget.pagescreen}'s `bar_control`), its mark the sliders, one picture file
  (`OPTIONS_ICON`, to swap). A tap draws it open and hangs the house's menu from it,
  under the bar; the keyboard stays where it is. The dots' head dims its Search here. Each row sets what stock's check box sets on
  the searcher. A change applies to the next search, and with results showing, runs the
  search again when the menu closes. The options are kept for the session.
* Return on the keyboard runs stock's own search (`FileSearcher:doSearch`, its matching,
  its cache of the last search, its "Incorrect pattern"), with stock's message while it
  runs, and puts the keyboard away.
* One line under the field says how many were found; then the results, a row 64 units
  tall each whatever its kind, on the house scroll list: a box of a cover's shape (a
  book's cover, filled late; a page with a folded corner for another file; a folder's
  outline), the name in bold, and a grey line (a book's author and its progress or
  status word; a file's type and size; "Folder" and how many things it holds); the
  row's dots open what the same thing's dots open on Files
  (@{apps.filemanager.filespage}). Nothing found says so in the results' place.
* A tap on a book opens it with the house's wait; coming back from it shows Search with
  its words and results, at the page it was on (`SearchPage.return_to`, read by the file
  searcher when the file browser shows). A tap on another file opens it as stock does,
  on a folder goes to Files at that folder.

What stays stock: everything with the new interface off; stock's box when the page
cannot be built (`fail_for_test`); in the reader, a row's dots open stock's own sheet for
the result (the house book actions need the file browser); stock's sheet for a result
found inside a book (Open at first search result, Open and search forward, Open and
search all results) has no place on the page: a tap opens the book.

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module apps.filemanager.searchpage
]]

local BD = require("ui/bidi")
local DesignTokens = require("ui/designtokens")
local DocumentRegistry = require("document/documentregistry")
local FilesListing = require("ui/widget/fileslisting")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryBooks = require("apps/filemanager/librarybooks")
local LibraryPieces = require("ui/widget/librarypieces")
local PageScreen = require("ui/widget/pagescreen")
local ScrollList = require("ui/widget/scrolllist")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template
local Screen = require("device").screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The options' mark: one picture file, to be swapped for another.
local OPTIONS_ICON = "resources/icons/library/search-options.svg"

-- As drawn at 536 x 724 (design units); y from the top of the page's body (under the bar's
-- line), x from the screen's left edge or, `fromRight`, from its right edge.
local D = {
    left = 20, right = fromRight(20),
    -- The field: a box with a 1 unit ink border, the margins' width; the spyglass, the
    -- words (the room between the spyglass and the clear mark), the clear mark.
    field = { top = 13, h = 40, x = 20, right = fromRight(20), spyglass_cx = 40, spyglass = 16,
              text_x = 56, text_right = fromRight(60), size = 15, clear_cx = fromRight(40), clear = 12,
              clear_tap = 40 },
    -- The options' mark, in its control on the bar.
    options = { icon_w = 20, icon_h = 18 },
    -- The count's line, in the strip's type, and the rule under it.
    count = { size = 14, baseline = baselineOf(72, 14), rule = 107 },
    -- The results: rows 64 tall, a box of a cover's shape, a name and a grey line.
    rows = { top = 108, h = 64, box = { x = 20, dy = 6, w = 38, h = 52 }, text_x = 72,
             name = { size = 15, baseline = baselineOf(13, 15) },
             detail = { size = 12, baseline = baselineOf(37, 12) },
             fold = 10, folder = { h = 36, tab_w = 14, tab_h = 5, slant = 4 } },
    dots = { cell_x = fromRight(68), w = 44, h = 40, icon_w = 18, icon_h = 4 },
    empty = { size = 14, baseline = baselineOf(20, 14) },
    menu = { design_w = 260, anchor_gap = 10, edge = 12 },
}

local SearchPage = {
    TITLE = _("Search"),
    OPTIONS_ICON = OPTIONS_ICON,
    fail_for_test = nil,
    -- Set when a book opens from Search: `{ first }`, the first row on the page shown.
    return_to = nil,
    -- The options, kept for the session (see `options()`).
    kept = nil,
}
SearchPage.__index = SearchPage
SearchPage.D = D

--- The options as they start: as Home's search has had them.
SearchPage.DEFAULTS = { metadata = true, content = false, case = false, patterns = false, subfolders = true,
                        look_in = "home" }

--- The options in force, kept from one search to the next.
function SearchPage.options()
    if not SearchPage.kept then
        SearchPage.kept = {}
        for k, v in pairs(SearchPage.DEFAULTS) do SearchPage.kept[k] = v end
    end
    return SearchPage.kept
end

--- What the count's line says: "0 results", "1 result", "4 results".
function SearchPage.countText(n)
    return T(N_("1 result", "%1 results", n), n)
end

-- The page's window: a page that covers what it was opened over.
-- It shows the house keyboard, a modal window above it: like stock's own box with a
-- keyboard (`InputDialog`), it takes the taps the keyboard leaves (`is_always_active`).
local SearchScreen = PageScreen:extend{
    name = "search",
    covers_fullscreen = true,
    is_always_active = true,
}

-- The dots' menu, and the light popover it may open, go under the keyboard (a modal
-- window stays on top): the keyboard is put away first.
function SearchScreen:openDotsMenu()
    if self.on_dots_menu then self.on_dots_menu() end
    return PageScreen.openDotsMenu(self)
end

function SearchScreen:onCloseWidget()
    PageScreen.onCloseWidget(self)
    if self.on_closed then self.on_closed() end
end

function SearchScreen:onShowingReader()
    self:close()
end

-- The stock text field asks its parent these; the page has no focus to move.
function SearchScreen:getFocusableWidgetXY() end
function SearchScreen:onCloseDialog() self:goBack() end

--[[--
Show the Search page for `searcher` (the file browser's or the reader's FileSearcher),
from inside stock. `words` (optional) go in the field, else the last ones searched for.
`o.results`: show the last search's results too; `o.first`: the result whose page shows.
Returns true if the page is shown; false to let stock show its box.
]]
function SearchPage.show(searcher, words, o)
    if not UnifiedInterface.isEnabled() then return false end
    local page = searcher.search_page
    if page and page:isShown() then
        page:focusField()
        return true
    end
    return UnifiedInterface.try("the Search page", function()
        if SearchPage.fail_for_test then error("made to fail by a test") end
        page = setmetatable({ searcher = searcher, ui = searcher.ui }, SearchPage)
        searcher.search_page = page
        page:open(words, o or {})
        return true
    end, function()
        if page then page:close() end
        searcher.search_page = nil
        return false
    end) and true or false
end

--- The file browser has just shown: back from a book opened from Search, Search again.
function SearchPage.onFileBrowserShown(searcher)
    local back = SearchPage.return_to
    SearchPage.return_to = nil
    if not back or not UnifiedInterface.isEnabled() or searcher.ui.document then return end
    -- After the library home, which shows itself on the next tick: Search goes over it.
    UIManager:nextTick(function()
        UIManager:nextTick(function()
            SearchPage.show(searcher, nil, { results = true, first = back.first })
        end)
    end)
end

-- The folder Search was opened from, where there is one: Files' folder, or the book's.
function SearchPage:openedFrom()
    local ui = self.ui
    if ui.document and ui.document.file then
        return ui.document.file:match("(.*)/")
    end
    local files = ui.libraryhome and ui.libraryhome.files
    if files and files:isShown() and ui.file_chooser then return ui.file_chooser.path end
end

function SearchPage:homeDir()
    return G_reader_settings:readSetting("home_dir") or filemanagerutil.getHomeFolder()
end

function SearchPage:open(words, o)
    local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    self.here = self:openedFrom()
    self.entries = nil
    local placeBelow = require("ui/widget/pagetakeovers").placeBelow
    local back_text, back_home = placeBelow()
    local this = self
    local body = {}
    function body.layout(_, rect) this:layout(rect) end
    function body.paintTo(_, bb) this:paintBody(bb) end
    function body.paintOver(_, bb) if this.list then this.list:paintOver(bb) end end
    function body.onTap(_, pos) return this:tap(pos) end
    function body.onSwipe(_, ges) return this:listGesture("onSwipe", ges) end
    function body.onPan(_, ges) return this:listGesture("onPan", ges) end
    function body.onPanRelease(_, ges) return this:listGesture("onPanRelease", ges, true) end
    function body.onHold(_, ges) return this:hold(ges) end
    function body.onHoldRelease(_, ges) return this:listGesture("onHoldRelease", ges, true) end
    function body.free() this:free() end
    self.body = body
    self.words = words or FileSearcher.search_string or ""
    local screen = SearchScreen:new{
        title = SearchPage.TITLE,
        back_text = back_text ~= "" and back_text or _("Back"),
        back_home = back_home or false,
        body = body,
        bar_control = { id = "options", icon = OPTIONS_ICON, icon_w = D.options.icon_w, icon_h = D.options.icon_h,
                        on_tap = function() this:showOptions() end },
        dots_search = false, -- Search from Search's own dots would open itself: dimmed
    }
    screen.on_dots_menu = function() if self.input then self.input:onCloseKeyboard() end end
    screen.on_closed = function()
        if self.screen == screen then self.screen = nil end
        if self.searcher.search_page == self then self.searcher.search_page = nil end
    end
    self.screen = screen
    self:makeField(screen)
    self.clear_shown = self:hasWords()
    if o.results and FileSearcher.search_results then
        self:setResults(FileSearcher.search_results, o.first)
    end
    UIManager:show(screen)
    if not o.results then self:focusField() end
end

function SearchPage:isShown()
    return self.screen ~= nil and not self.screen.closed
end

function SearchPage:close()
    if self.menu then self.menu:closeAll() end
    if self.screen then
        local screen = self.screen
        self.screen = nil
        screen:close()
    end
end

-- The field --------------------------------------------------------------------------

function SearchPage:makeField(screen)
    local InputText = require("ui/widget/inputtext")
    local f = D.field
    local this = self
    self.input = InputText:new{
        text = self.words,
        hint = _("Search books"),
        face = face(font.regular, f.size),
        width = px(f.text_right) - px(f.text_x),
        height = px(f.size + 6),
        bordersize = 0, padding = 0, margin = 0,
        scroll = false,
        focused = true,
        cursor_at_end = true,
        parent = screen, -- what the field repaints through
        enter_callback = function() this:runSearch() end,
        edit_callback = function() this:fieldChanged() end,
    }
end

function SearchPage:hasWords()
    return self.input ~= nil and #self.input.charlist > 0
end

-- Words came or went: the clear mark comes or goes with them.
function SearchPage:fieldChanged()
    local has = self:hasWords()
    if has ~= self.clear_shown then
        self.clear_shown = has
        if self.field_rect then self:refresh(self.field_rect) end
    end
end

--- The cursor in the field and the keyboard up.
function SearchPage:focusField()
    if not self.input then return end
    if not self.input:isKeyboardVisible() then self.input:onShowKeyboard() end
end

function SearchPage:clearField()
    self.input:delAll()
    self:fieldChanged()
    self:focusField()
end

-- The options --------------------------------------------------------------------------

-- What the searcher's own check boxes are set to, from the options in force.
function SearchPage:applyOptions()
    local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    local opt = SearchPage.options()
    local searcher = self.searcher
    searcher.include_metadata = opt.metadata and true or false
    searcher.include_content = (opt.content and not self.ui.document) and true or false
    searcher.case_sensitive = opt.case and true or false
    searcher.use_patterns = opt.patterns and true or false
    searcher.include_subfolders = opt.subfolders and true or false
    FileSearcher.search_path = (opt.look_in == "here" and self.here) or self:homeDir()
end

function SearchPage:lookInText()
    local opt = SearchPage.options()
    if opt.look_in == "here" and self.here then
        return BD.directory(select(2, util.splitFilePathName(self.here)) or self.here)
    end
    return _("Home folder")
end

--- The rows the options' menu holds: what stock's box offers.
function SearchPage:optionItems()
    local opt = SearchPage.options()
    local function switch(text, key)
        return {
            text = text,
            checked_func = function() return opt[key] and true or false end,
            callback = function()
                opt[key] = not opt[key]
                self.options_changed = true
            end,
        }
    end
    local items = { switch(_("Titles and authors"), "metadata") }
    if not self.ui.document then -- stock leaves it out in a book: two book engines at once
        table.insert(items, switch(_("Inside the books"), "content"))
    end
    table.insert(items, switch(_("Match case"), "case"))
    table.insert(items, switch(_("Patterns"), "patterns"))
    table.insert(items, switch(_("Subfolders too"), "subfolders"))
    if self.here then
        local function choice(value, text)
            return {
                text = text,
                radio = true,
                checked_func = function() return (opt.look_in == "here" and "here" or "home") == value end,
                callback = function()
                    if opt.look_in ~= value then self.options_changed = true end
                    opt.look_in = value
                end,
            }
        end
        items[#items].separator = true
        table.insert(items, {
            text = _("Look in"),
            value_func = function() return self:lookInText() end,
            sub_item_table = {
                choice("home", _("Home folder")),
                choice("here", BD.directory(select(2, util.splitFilePathName(self.here)) or self.here)),
            },
        })
    end
    return items
end

function SearchPage:showOptions()
    if self.menu or not self.screen then return end
    local LayeredMenu = require("ui/widget/layeredmenu")
    local m = D.menu
    local edge = px(m.edge)
    local top = self.screen.bar_bottom + edge
    local cell = self.screen:barControlCell()
    self.options_open = true
    self.screen:setBarControlOpen(true)
    -- MENU DRAWING TRIAL: under "Trigger with the menu", lit with the menu, not ahead of it.
    if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
    self.options_changed = false
    self.menu = LayeredMenu:new{
        title = _("Options"),
        item_table = self:optionItems(),
        design_w = m.design_w,
        anchor = cell,
        anchor_gap = m.anchor_gap,
        bounds = Geom:new{ x = edge, y = top, w = Screen:getWidth() - 2 * edge, h = Screen:getHeight() - edge - top },
        close_callback = function()
            self.menu = nil
            self.options_open = false
            if self.screen then self.screen:setBarControlOpen(false) end
            -- With results showing, a change searches again.
            if self.options_changed and self.entries and self.screen then
                self.options_changed = false
                UIManager:nextTick(function() self:runSearch() end)
            end
        end,
    }
    -- The keyboard stays up, a modal window above the menu: the menu takes the taps it leaves.
    self.menu.is_always_active = true
    UIManager:show(self.menu)
end

-- Searching ----------------------------------------------------------------------------

--- Return: stock's search with the words and the options, the keyboard put away.
function SearchPage:runSearch()
    if not self.screen then return end
    local words = self.input:getText()
    if words == "" then return end
    local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    FileSearcher.search_string = words
    self:applyOptions()
    self.input:onCloseKeyboard()
    local Trapper = require("ui/trapper")
    Trapper:wrap(function()
        self.searcher:doSearch()
    end)
end

--[[--
Stock's search is done (`FileSearcher:doSearch`): show its results, from the first page.
`not_cached`: it searched afresh (stock then says how many books it skipped for want of
their metadata, as it does over its own list).
]]
function SearchPage:searched(not_cached)
    local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    local results = FileSearcher.search_results or {}
    self:setResults(results, 1)
    if self.screen then self:refresh(self.screen.body_rect) end
    if not_cached and (self.searcher.no_metadata_count or 0) ~= 0 then
        self.searcher:showSearchResultsMessage(#results == 0)
    end
end

-- The kind of a stock result: "book", "file" or "folder".
local function kindOf(item)
    if not item.is_file then return "folder" end
    return DocumentRegistry:hasProvider(item.path) and "book" or "file"
end

function SearchPage:setResults(items, first)
    self:freeCovers()
    self.entries = {}
    for _, item in ipairs(items) do
        table.insert(self.entries, { item = item, path = item.path, kind = kindOf(item) })
    end
    self.want_first = first or 1
    if self.list then
        self.list.control_shown = false
        self.list:setRows(self.entries)
        self.list:goToRow(self.want_first)
    end
end

-- What a row shows, read when it is first drawn: its name and its grey line.
function SearchPage:fill(entry)
    if entry.filled then return end
    entry.filled = true
    local item = entry.item
    local file_name = select(2, util.splitFilePathName(entry.path))
    if entry.kind == "folder" then
        entry.name = item.text or (file_name .. "/")
        if entry.name:sub(-1) ~= "/" then entry.name = entry.name .. "/" end
        local FileChooser = require("ui/widget/filechooser")
        local counter = self.ui.file_chooser
            or setmetatable({ file_filter = function(f) return DocumentRegistry:hasProvider(f) end }, { __index = FileChooser })
        local ok, dirs, files = pcall(counter.getList, counter, entry.path)
        local n = ok and dirs and (#dirs + #files) or 0
        entry.detail = _("Folder") .. " · " .. FilesListing.countText(n)
        return
    end
    local size = item.attr and item.attr.size or lfs.attributes(entry.path, "size")
    local size_text = size and util.getFriendlySize(size) or ""
    if entry.kind == "file" then
        entry.name = file_name
        local kind = select(2, filemanagerutil.splitFileNameType(entry.path))
        entry.detail = (kind or "") .. (size_text ~= "" and " · " .. size_text or "")
        return
    end
    local book = LibraryBooks.describe(entry.path, self.ui)
    entry.book = book
    local bare = filemanagerutil.splitFileNameType(entry.path)
    local authors = book.authors and book.authors ~= "" and book.authors or nil
    -- A title where one is known; the library falls back to the file's name.
    entry.name = (authors or (book.title and book.title ~= bare)) and book.title or file_name
    local parts = {}
    if authors then table.insert(parts, authors) end
    local progress = require("ui/widget/librarybooklistscreen").progressText(book)
    if progress ~= "" then table.insert(parts, progress) end
    entry.detail = table.concat(parts, " · ")
end

-- Layout and painting -------------------------------------------------------------------

function SearchPage:layout(rect)
    self.rect = rect
    local f = D.field
    local top = rect.y + px(f.top)
    self.field_rect = Geom:new{ x = px(f.x), y = top, w = px(f.right) - px(f.x), h = px(f.h) }
    local tap = px(f.clear_tap)
    self.clear_rect = Geom:new{ x = px(f.clear_cx) - math.floor(tap / 2), y = top, w = tap, h = px(f.h) }
    self.count_rule_y = rect.y + px(D.count.rule)
    local list_rect = Geom:new{ x = rect.x, y = rect.y + px(D.rows.top), w = rect.w }
    list_rect.h = rect.y + rect.h - list_rect.y
    self.list_rect = list_rect
    local this = self
    self.list = ScrollList.new(self.entries or {}, function(i, pos) this:tapRow(i, pos) end, {
        row_h = px(D.rows.h),
        top_pad = 0,
        cut_row = 1,
        foot_row = ScrollList.footRowChosen(),
        paint_row = function(bb, entry, row_rect, i, cut) this:paintRow(bb, entry, row_rect, i, cut) end,
        on_scroll = function() this:freeCovers() end,
        row_keeps = function(pos) return this:dotsAt(pos) ~= nil end,
    })
    self.list.page = self
    self.list:layout(list_rect)
    if self.entries then self.list:goToRow(self.want_first or 1) end
end

--- Repaint part of the page.
function SearchPage:refresh(rect)
    if self.screen then self.screen:refresh(rect) end
end

local function icon(file, w, h)
    return IconWidget:new{ file = file, width = px(w), height = px(h), alpha = true }
end

function SearchPage:icons()
    if not self.icon_cache then
        local f, d = D.field, D.dots
        self.icon_cache = {
            spyglass = icon("resources/icons/library/search.svg", f.spyglass, f.spyglass),
            clear = icon("resources/icons/library/clear.svg", f.clear, f.clear),
            dots = icon("resources/icons/library/dots-grey.svg", d.icon_w, d.icon_h),
            dots_open = icon("resources/icons/library/dots.svg", d.icon_w, d.icon_h),
        }
    end
    return self.icon_cache
end

local function paintCentred(bb, widget, cx, cy)
    local size = widget:getSize()
    widget:paintTo(bb, cx - math.floor(size.w / 2), cy - math.floor(size.h / 2))
end

function SearchPage:paintBody(bb)
    local icons = self:icons()
    local f = D.field
    local r = self.field_rect
    local mid = r.y + math.floor(r.h / 2)
    -- The field: its box, the spyglass, the words, and the clear mark while there are any.
    bb:paintBorder(r.x, r.y, r.w, r.h, line(1), colour.ink)
    paintCentred(bb, icons.spyglass, px(f.spyglass_cx), mid)
    local ok, err = pcall(function()
        local size = self.input:getSize()
        self.input:paintTo(bb, px(f.text_x), mid - math.floor(size.h / 2))
    end)
    if not ok then logger.err("New interface: painting Search's field failed:", err) end
    self.clear_shown = self:hasWords()
    if self.clear_shown then paintCentred(bb, icons.clear, px(f.clear_cx), mid) end
    if not self.entries then return end
    -- The count's line and its rule; then the results, or that nothing was found.
    -- After a search, the line always says how many ("0 results" too), so it never comes
    -- and goes between searches.
    local n = #self.entries
    local count = LibraryPieces.text(SearchPage.countText(n), face(font.regular, D.count.size), colour.ink)
    LibraryPieces.paintAtBaseline(bb, count, px(D.left), self.rect.y + px(D.count.baseline))
    count:free()
    bb:paintRect(0, self.count_rule_y, self.rect.w, line(1), colour.rule)
    if n == 0 then
        local empty = LibraryPieces.text(_("Nothing found."), face(font.regular, D.empty.size), colour.value)
        LibraryPieces.paintAtBaseline(bb, empty, px(D.left), self.list_rect.y + px(D.empty.baseline))
        empty:free()
        return
    end
    self.list:paintTo(bb)
    self:fillMissingCovers()
end

-- A box's marks: a page with its corner folded, and a folder's outline.
local function stroke(bb, x0, y0, x1, y1, t)
    local steps = math.max(math.abs(x1 - x0), math.abs(y1 - y0), 1)
    for k = 0, steps do
        local x = x0 + math.floor((x1 - x0) * k / steps + 0.5)
        local y = y0 + math.floor((y1 - y0) * k / steps + 0.5)
        bb:paintRect(x, y, t, t, colour.ink)
    end
end

function SearchPage.paintPageMark(bb, x, y, w, h)
    local t, fold = line(1), px(D.rows.fold)
    stroke(bb, x, y, x + w - fold, y, t)
    stroke(bb, x + w - fold, y, x + w - t, y + fold, t)
    stroke(bb, x + w - t, y + fold, x + w - t, y + h - t, t)
    stroke(bb, x, y + h - t, x + w - t, y + h - t, t)
    stroke(bb, x, y, x, y + h - t, t)
    stroke(bb, x + w - fold, y, x + w - fold, y + fold, t)
    stroke(bb, x + w - fold, y + fold, x + w - t, y + fold, t)
    -- Three lines of text on it, light.
    for k = 1, 3 do
        local ly = y + fold + px(6) * k
        DesignTokens.paintLightRule(bb, x + px(6), ly, w - px(12) - (k == 3 and px(8) or 0), line(1))
    end
end

function SearchPage.paintFolderMark(bb, x, y, w, h)
    local t, fo = line(1), D.rows.folder
    local fh = px(fo.h)
    local top = y + math.floor((h - fh) / 2)
    local tab_w, tab_h, slant = px(fo.tab_w), px(fo.tab_h), px(fo.slant)
    stroke(bb, x, top, x + tab_w, top, t)
    stroke(bb, x + tab_w, top, x + tab_w + slant, top + tab_h, t)
    stroke(bb, x + tab_w + slant, top + tab_h, x + w - t, top + tab_h, t)
    stroke(bb, x + w - t, top + tab_h, x + w - t, top + fh - t, t)
    stroke(bb, x, top + fh - t, x + w - t, top + fh - t, t)
    stroke(bb, x, top, x, top + fh - t, t)
end

function SearchPage:cover(entry)
    self.covers = self.covers or {}
    local c = self.covers[entry.path]
    if c then return c end
    local b = D.rows.box
    local bb = LibraryBooks.cover(entry.path)
    c = { bb = bb, box = LibraryPieces.coverBox(bb, px(b.w), px(b.h)) }
    self.covers[entry.path] = c
    self.asked = self.asked or {}
    if not bb and not self.asked[entry.path] and LibraryBooks.notInCache(entry.path) then
        self.asked[entry.path] = true
        self.missing = self.missing or {}
        table.insert(self.missing, entry.path)
    end
    return c
end

-- Covers the cache has nothing for yet: fill it in the background, then draw again.
function SearchPage:fillMissingCovers()
    local missing = self.missing
    self.missing = nil
    if not missing then return end
    UIManager:nextTick(function()
        LibraryBooks.fillCacheInBackground(missing, function()
            self:freeCovers()
            if self.list_rect then self:refresh(self.list_rect) end
        end)
    end)
end

function SearchPage:freeCovers()
    for _, c in pairs(self.covers or {}) do
        c.box:free()
        if c.bb then c.bb:free() end
    end
    self.covers = {}
end

--- A row's dots: their tap target, at the row's right end, centred on its height.
function SearchPage.dotsRect(rect)
    local d = D.dots
    return Geom:new{ x = px(d.cell_x), y = rect.y + math.floor((rect.h - px(d.h)) / 2), w = px(d.w), h = px(d.h) }
end

function SearchPage:paintRow(bb, entry, rect, i, cut)
    self:fill(entry)
    local r = D.rows
    if self.lit == i and not cut then
        DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(526) - rect.x, rect.h)
    end
    local bx, by, bw, bh = px(r.box.x), rect.y + px(r.box.dy), px(r.box.w), px(r.box.h)
    if entry.kind == "book" then
        self:cover(entry).box:paintTo(bb, bx, by)
    elseif entry.kind == "file" then
        SearchPage.paintPageMark(bb, bx, by, bw, bh)
    else
        SearchPage.paintFolderMark(bb, bx, by, bw, bh)
    end
    local x = px(r.text_x)
    local w = px(D.dots.cell_x) - px(8) - x
    local name = LibraryPieces.text(entry.name or "", face(font.semibold, r.name.size), colour.ink, w)
    LibraryPieces.paintAtBaseline(bb, name, x, rect.y + px(r.name.baseline))
    name:free()
    if entry.detail and entry.detail ~= "" then
        local detail = LibraryPieces.text(entry.detail, face(font.regular, r.detail.size), colour.value, w)
        LibraryPieces.paintAtBaseline(bb, detail, x, rect.y + px(r.detail.baseline))
        detail:free()
    end
    if not cut then
        local dots = SearchPage.dotsRect(rect)
        local icons = self:icons()
        local open = self.dots_open == i
        if open then DesignTokens.paintOpenControl(bb, dots) end
        paintCentred(bb, open and icons.dots_open or icons.dots, dots.x + math.floor(dots.w / 2), dots.y + math.floor(dots.h / 2))
    end
    DesignTokens.paintLightRule(bb, px(D.left), rect.y + rect.h - line(1), px(D.right) - px(D.left), line(1))
end

-- Taps -----------------------------------------------------------------------------------

--- The result whose dots hold `pos`, and their rect, if any.
function SearchPage:dotsAt(pos)
    local list = self.list
    if not (list and self.entries and list.per_page) then return nil end
    for i = list.first, math.min(#list.rows, list.first + list.per_page - 1) do
        local rect = list:rowRect(i)
        if rect then
            local dots = SearchPage.dotsRect(rect)
            if dots:contains(pos) then return i, dots end
        end
    end
end

function SearchPage:tap(pos)
    if self.field_rect:contains(pos) then
        if self:hasWords() and self.clear_rect:contains(pos) then
            self:clearField()
        elseif self.input.onTapTextBox then
            self.input:onTapTextBox(nil, { pos = pos })
        else
            self:focusField()
        end
        return true
    end
    if self.entries and #self.entries > 0 and self.list_rect:contains(pos) then
        return self.list:onTap(pos)
    end
    return true
end

function SearchPage:listGesture(name, ges, always)
    if self.list and self.entries and (always or self.list_rect:contains(ges.start_pos or ges.pos)) then
        self.list[name](self.list, ges)
    end
    return true
end

-- A long press on a row is a shortcut to its dots; on the bar it starts a drag of the handle.
function SearchPage:hold(ges)
    if not (self.list and self.entries and self.list_rect:contains(ges.pos)) then return true end
    if self.list:zoneAt(ges.pos) ~= "list" then return self.list:onHold(ges) end
    local list = self.list
    for i = list.first, math.min(#list.rows, list.first + list.per_page - 1) do
        local rect = list:rowRect(i)
        if rect and rect:contains(ges.pos) then
            self:showRowActions(i, SearchPage.dotsRect(rect))
            return true
        end
    end
    return true
end

function SearchPage:tapRow(i, pos)
    local entry = self.entries[i]
    local rect = self.list:rowRect(i)
    if not entry or not rect then return end
    local dots = SearchPage.dotsRect(rect)
    if dots:contains(pos) then
        self:showRowActions(i, dots)
        return
    end
    -- Lit at the tap, then opened.
    if self.screen and UIManager:isWidgetShown(self.screen) then
        self.lit = i
        UIManager:setDirty(self.screen, "fast", rect)
        UIManager:forceRePaint()
        self.lit = nil
        UIManager:setDirty(self.screen, "ui", rect)
    end
    self:openEntry(entry)
end

-- Where Search was: the first row on the page shown, for the way back from a book.
function SearchPage:remember()
    SearchPage.return_to = { first = self.list and self.list.first or 1 }
end

function SearchPage:openEntry(entry)
    if lfs.attributes(entry.path) == nil then return end
    local ui = self.ui
    if entry.kind == "folder" then
        self:close()
        if ui.document then
            -- From a book: the file browser, which shows Files at that folder.
            require("apps/filemanager/filespage").return_to = { path = entry.path }
            ui:onClose()
            ui:showFileManager(entry.path .. "/")
        elseif ui.libraryhome then
            ui.libraryhome:showFiles(entry.path)
        elseif ui.file_chooser then
            ui.file_chooser:changeToPath(entry.path)
        end
        return
    end
    if entry.kind == "book" and not ui.document and ui.libraryhome then
        self:fill(entry)
        local book = entry.book or {}
        -- The house's wait, as from Home; it forgets where Files was, then Search remembers.
        ui.libraryhome:startOpening({ file = entry.path, title = book.title, authors = book.authors })
        self:remember()
        return
    end
    if not ui.document then self:remember() end
    filemanagerutil.openFile(ui, entry.path)
end

-- A row's dots -----------------------------------------------------------------------

function SearchPage:setDotsOpen(i)
    local before = self.dots_open
    self.dots_open = i
    for _, k in ipairs({ before, i }) do
        local rect = k and self.list and self.list:rowRect(k)
        if rect then self:refresh(DesignTokens.openControlRect(SearchPage.dotsRect(rect))) end
    end
end

-- Results whose file or folder is gone (removed, moved, renamed) leave the list.
function SearchPage:dropGone()
    if not self.entries then return end
    local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    local kept, changed = {}, false
    for _, item in ipairs(FileSearcher.search_results or {}) do
        if lfs.attributes(item.path) then table.insert(kept, item) else changed = true end
    end
    for _, entry in ipairs(self.entries) do entry.filled = nil end
    if changed then
        FileSearcher.search_results = kept
        FileSearcher.search_hash = nil
        self:setResults(kept, self.list.first)
    end
    if self.screen then self:refresh(self.screen.body_rect) end
end

--[[--
The rows a result's dots open: what the same thing's dots open on Files. In a book, where
there is no file browser, stock's own sheet for the result.
]]
function SearchPage:showRowActions(i, dots_rect)
    if self.menu or not self.screen then return end
    local entry = self.entries[i]
    if not entry or lfs.attributes(entry.path) == nil then return end
    local ui = self.ui
    if not ui.file_chooser then return self:showStockSheet(entry) end
    self:fill(entry)
    local FilesPage = require("apps/filemanager/filespage")
    local hooks = {
        open = function()
            if self.menu then self.menu:closeAll() end
            self:openEntry(entry)
        end,
        changed = function()
            LibraryBooks.forget(entry.path)
            if not self.menu then self:dropGone() end
        end,
    }
    local chooser = ui.file_chooser
    local function wrap(button)
        return function()
            chooser.file_dialog = nil
            if button.callback then button.callback() end
        end
    end
    -- Selecting several files belongs to the file browser.
    local items = FilesPage.actionItems(ui, entry.item, entry.kind == "book" and entry.book, hooks, wrap, { select = true })
    local LayeredMenu = require("ui/widget/layeredmenu")
    local m = D.menu
    local edge = px(m.edge)
    local top = self.screen.bar_bottom + edge
    self:setDotsOpen(i)
    if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
    self.menu = LayeredMenu:new{
        title = entry.book and entry.book.title or (entry.name or ""):gsub("/$", ""),
        item_table = items,
        design_w = FilesPage.MENU.row_w,
        anchor = dots_rect,
        anchor_gap = m.anchor_gap,
        bounds = Geom:new{ x = edge, y = top, w = Screen:getWidth() - 2 * edge, h = Screen:getHeight() - edge - top },
        close_callback = function()
            self.menu = nil
            if self.screen then
                self:setDotsOpen(nil)
                self:dropGone()
            end
        end,
    }
    self.menu.is_always_active = true -- under the keyboard, if it is up
    UIManager:show(self.menu)
end

-- In a book: stock's sheet for a result, as its list showed it on a long press.
function SearchPage:showStockSheet(entry)
    local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
    local this = self
    local stand_in = {
        _manager = self.searcher,
        ui = self.ui,
        item_table = FileSearcher.search_results or {},
        close_callback = function() this:close() end,
    }
    function stand_in.updateItems() this:dropGone() end
    -- What the sheet's callbacks ask of the searcher's list: here, the page.
    stand_in._manager = setmetatable({ updateItemTable = function() this:dropGone() end }, { __index = self.searcher })
    local idx
    for k, item in ipairs(stand_in.item_table) do
        if item == entry.item then idx = k end
    end
    entry.item.idx = idx
    FileSearcher.onMenuHold(stand_in, entry.item)
end

function SearchPage:free()
    if self.menu then self.menu:closeAll() end
    self:freeCovers()
    for _, w in pairs(self.icon_cache or {}) do w:free() end
    self.icon_cache = nil
    if self.input then
        self.input:onCloseKeyboard()
        self.input:onCloseWidget()
        self.input = nil
    end
end

return SearchPage
