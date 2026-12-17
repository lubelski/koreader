--[[--
The Collections page: the list of collections opened from Home's Collections row (and
from the file browser's menu), drawn as the house page of the generic list takeover
(@{ui.widget.listtakeovers}) with rows of its own. The stock list (`Menu`, built by
`FileManagerCollection:onShowCollList`) stays what its callers hold and change, so
rename, remove, arranging and a new collection all work as they did; this module is
the page's style (`list_page_style`), which the page asks how to draw a row and what
its dots hold.

* A row is as tall as a book's row in the house book list. It has the collection's name
  in the book title's type, "N books" under it in the secondary type, and at the right,
  before the row's dots, a pile of up to three of the collection's covers: the first
  book's whole and in front, the second and third behind it, each stepped right and
  down. The books are the first in the collection's own order (what its book list
  shows). Covers come from the cover cache, filled in the background for books not in
  it yet, as the book list does; a book with no cover gets the book list's placeholder.
* A tap on a row opens the collection's books; its dots open the collection's stock
  actions, as the generic page's dots do.
* The page's dots hold "New collection…", "Arrange collections…", "Search in
  collections…" (the stock dialog's three), and "Find…" when the list scrolls.
* A row the list is brought back to (coming back from a collection's books, or a
  collection just made) is shown, and not marked: nothing is open there.
* The page's title is "Collections", without the stock title's count: the rows are
  there to be counted. A collection's books name it so on their way back.

Used only in the file browser with the new interface on, and not for the list that
asks for a choice (putting a book into collections, with check marks): that one keeps
the stock list, as before. Anything opened from a book keeps the generic page. If
building the page throws, the stock list is built (the list takeover's fallback).

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module apps.filemanager.collectionspage
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryBookSources = require("apps/filemanager/librarybooksources")
local LibraryBooks = require("apps/filemanager/librarybooks")
local LibraryPieces = require("ui/widget/librarypieces")
local ReadCollection = require("readcollection")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local util = require("util")
local _ = require("gettext")
local N_ = _.ngettext
local T = require("ffi/util").template

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- A row, as drawn at 536 x 724 (design units). The row is a book row's height; the
-- name and the count sit as a pair in its middle; the pile ends a gap before the row's
-- dots (the generic page's, 44 wide centred on 494).
local D = {
    row_h = 82,
    left = 20, right = fromRight(20),
    name = { size = 16, top = 20 },
    count = { size = 12, top = 46 },
    -- The pile: the front cover at `x`, `w` by `h`, a 3 unit spine; each cover behind
    -- steps `step` right and down. Three covers end at 464 as drawn, eight before the dots;
    -- the pile is held to the right edge.
    pile = { x = fromRight(124), w = 40, h = 59.5, step = 6, spine = 3, covers = 3 },
    text_gap = 12, -- from the name's end to the pile
}

local CollectionsPage = {
    fail_for_test = nil,
}
CollectionsPage.D = D
CollectionsPage.__index = CollectionsPage

--- What a row says under the name: "1 book", "N books", or "No books".
function CollectionsPage.countText(n)
    if n == 0 then return _("No books") end
    return T(N_("1 book", "%1 books", n), n)
end

--- The files of collection `name` whose covers make its pile, in its own order: at
-- most three. The folders it follows are not looked at again here.
function CollectionsPage.pileFiles(name, ui)
    local files = {}
    for i, entry in ipairs(LibraryBookSources.collectionFiles(name, ui, true)) do
        if i > D.pile.covers then break end
        files[i] = entry.file
    end
    return files
end

--[[--
The page's style for the list of collections `manager` (a FileManagerCollection) is
about to build, or nil where the page keeps its generic rows: the new interface off,
outside the file browser.
]]
function CollectionsPage.styleFor(manager)
    if not UnifiedInterface.isEnabled() then return nil end
    if not (manager.ui and manager.ui.libraryhome) then return nil end
    return setmetatable({ manager = manager, piles = {}, asked = {} }, CollectionsPage)
end

--- Called by the page as it adopts the list: a test can make it fail here.
function CollectionsPage:adopt(page)
    if CollectionsPage.fail_for_test then error("made to fail by a test") end
    self.page = page
end

--- The page's title, for the stock list's "Collections (N)".
function CollectionsPage:pageTitle()
    return LibraryBookSources.COLLECTIONS_TITLE
end

function CollectionsPage:rowHeight()
    return px(D.row_h)
end

-- The pile of collection `name`, read once while its row is on screen: `{ files, boxes }`.
function CollectionsPage:pile(name)
    local pile = self.piles[name]
    if pile then return pile end
    local p = D.pile
    local files = CollectionsPage.pileFiles(name, self.manager.ui)
    pile = { files = files, boxes = {}, bbs = {} }
    local edges = { left = px(p.spine), top = line(1), right = line(1), bottom = line(1) }
    local missing = {}
    for k, file in ipairs(files) do
        local bb = LibraryBooks.cover(file)
        pile.bbs[k] = bb
        pile.boxes[k] = LibraryPieces.coverBox(bb, px(p.w), px(p.h), edges)
        if not bb and not self.asked[file] and LibraryBooks.notInCache(file) then
            self.asked[file] = true
            table.insert(missing, file)
        end
    end
    self.piles[name] = pile
    if #missing > 0 then
        -- Fill the cover cache in the background, as the book list does, then draw again.
        UIManager:nextTick(function()
            LibraryBooks.fillCacheInBackground(missing, function()
                self:reset()
                if self.page then self.page:refreshAll() end
            end)
        end)
    end
    return pile
end

--- The pile's rect in a row at `rect`, for `n` covers (the front cover never moves).
function CollectionsPage.pileRect(rect, n)
    local p = D.pile
    if n == 0 then return nil end
    local x = px(p.x)
    local y = rect.y + math.floor((rect.h - px(p.h + (D.pile.covers - 1) * p.step)) / 2)
    local step = (n - 1) * px(p.step)
    return Geom:new{ x = x, y = y, w = px(p.w) + step, h = px(p.h) + step }
end

function CollectionsPage:paintRow(page, bb, row, rect, i)
    local r = require("ui/widget/scrolllist").D.row
    if page.lit == i then
        DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(r.fill_right) - rect.x, rect.h)
    end
    local name = row.item.name
    local coll = ReadCollection.coll[name] or {}
    local pile = self:pile(name)
    -- The pile: the third cover, then the second, then the first, each stepped right and down.
    local where = CollectionsPage.pileRect(rect, #pile.boxes)
    for k = #pile.boxes, 1, -1 do
        local step = (k - 1) * px(D.pile.step)
        pile.boxes[k]:paintTo(bb, where.x + step, where.y + step)
    end
    local x = px(D.left)
    local text_right = px(D.pile.x) - px(D.text_gap)
    local title = LibraryPieces.text(row.text, face(font.semibold, D.name.size), colour.ink, text_right - x)
    LibraryPieces.paintAtBaseline(bb, title, x, rect.y + px(baselineOf(D.name.top, D.name.size)))
    title:free()
    local count = LibraryPieces.text(CollectionsPage.countText(util.tableSize(coll)),
        face(font.regular, D.count.size), colour.value, text_right - x)
    LibraryPieces.paintAtBaseline(bb, count, x, rect.y + px(baselineOf(D.count.top, D.count.size)))
    count:free()
    if row.dots then page:paintDots(bb, i, rect) end
    DesignTokens.paintLightRule(bb, x, rect.y + rect.h - line(1), px(D.right) - x, line(1))
end

--- What the page's dots hold, ahead of the page's own Find…: the stock dialog's three.
function CollectionsPage:actions()
    local manager = self.manager
    return {
        { text = _("New collection…"), callback = function() manager:addCollection() end },
        { text = _("Arrange collections…"), callback = function() manager:sortCollections() end },
        { text = _("Search in collections…"), callback = function() manager:onShowCollectionsSearchDialog() end },
    }
end

--- The list changed (a collection made, renamed, removed, arranged) or paged: read the
-- piles again as their rows are drawn.
function CollectionsPage:reset()
    for _, pile in pairs(self.piles) do
        for _, box in ipairs(pile.boxes) do box:free() end
        for _, bb in pairs(pile.bbs) do bb:free() end
    end
    self.piles = {}
end

function CollectionsPage:free()
    self:reset()
end

return CollectionsPage
