--[[--
The menu of collections behind the chevron at the end of the book list's filter strip.

A white box with a 1 px ink border and the house box shadow, hung from the strip with
a small caret pointing at the chevron. Inside, the collections' names as plain words in
the strip's own type: no title, no rules between them, no marks. A tap on a name picks
it and closes the menu; a tap anywhere outside closes it and changes nothing.

More than eight names: the first page shows eight with a strip at its foot that turns
to the next; a later page has a like strip at its head that turns back. A swipe up or
down on the menu turns it too. The box keeps one size from page to page.

It belongs to the strip's tabs and is not a layered menu (@{ui.widget.layeredmenu}).

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@usage
    UIManager:show(CollectionFilterMenu:new{
        names = { { id = "favorites", text = "Favorites" }, ... },
        anchor = chevron_rect, -- screen rect of the chevron's mark
        on_pick = function(id) end,
        close_callback = function() end,
    })

@module ui.widget.collectionfiltermenu
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local LibraryPieces = require("ui/widget/librarypieces")
local UIManager = require("ui/uimanager")
local Screen = Device.screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The menu, as drawn (design units).
local D = {
    top = 106,                 -- the box's top edge: 10 above the strip's rule, over the strip's foot
    reach = 14,                -- the box's right edge, past the chevron's right end
    pad_w = 32,                -- the box's width over the longest name
    inset = 14,                -- a name's start, from the box's left edge
    first = 10,                -- the first name's top, below the box's top edge (or the head strip)
    row = 34,                  -- from one name to the next
    foot_pad = 3,              -- under the last name's row
    size = 14, line = 17,      -- the strip's own type, and the height of its line
    per_page = 8,
    pager_h = 24,              -- a strip that turns the page: a light rule and a chevron alone
    pager_chevron = { half = 4.5, t = 1.5 },
    caret = { w = 14, h = 6 },
    edge = 12,                 -- the least room kept from the screen's edges
}

local CollectionFilterMenu = InputContainer:extend{
    name = "collectionfiltermenu",
    names = nil,          -- { { id, text }, ... }, in the order shown
    anchor = nil,         -- Geom, screen px: the chevron's mark
    on_pick = nil,        -- function(id)
    close_callback = nil,
}
CollectionFilterMenu.D = D

--[[--
How `n` names fall into pages: a list of `{ first, last, head, foot }`, where `head`
and `foot` say which page-turning strips the page has. One page when they all fit;
else the first page has eight and a foot strip, the last has a head strip and up to
eight, and any page between has both strips and seven, so the box is one size.
]]
function CollectionFilterMenu.pagesFor(n)
    local per = D.per_page
    if n <= per then return { { first = 1, last = n } } end
    local pages = { { first = 1, last = per, foot = true } }
    local i = per + 1
    while i <= n do
        if n - i + 1 <= per then
            table.insert(pages, { first = i, last = n, head = true })
            break
        end
        table.insert(pages, { first = i, last = i + per - 2, head = true, foot = true })
        i = i + per - 1
    end
    return pages
end

function CollectionFilterMenu:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:isTouchDevice() then
        self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = self.dimen } }
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self.face = face(font.regular, D.size)
    self.pages = CollectionFilterMenu.pagesFor(#self.names)
    self.page = 1
    self:layout()
end

-- The box: its width from the longest name, its right edge 14 past the chevron, its
-- height from the rows a page holds.
function CollectionFilterMenu:layout()
    local longest = 0
    for _, entry in ipairs(self.names) do
        longest = math.max(longest, LibraryPieces.widthOf(entry.text, self.face))
    end
    local edge = px(D.edge)
    local right = math.min(self.anchor.x + self.anchor.w + px(D.reach), self.dimen.w - edge)
    local w = math.min(longest + px(D.pad_w), right - edge)
    local rows = math.min(#self.names, D.per_page)
    local h = px(D.first) + rows * px(D.row) + px(D.foot_pad)
    if #self.pages > 1 then h = h + px(D.pager_h) end
    self.box = Geom:new{ x = right - w, y = px(D.top), w = w, h = h }
end

--- The caret on the box's top edge, pointing at the middle of the chevron.
function CollectionFilterMenu:caretRect()
    local cw, ch = px(D.caret.w), px(D.caret.h)
    local cx = self.anchor.x + math.floor(self.anchor.w / 2)
    return Geom:new{ x = cx - math.floor(cw / 2), y = self.box.y - ch, w = cw, h = ch }
end

--- All the menu draws on: the box, its shadow and its caret.
function CollectionFilterMenu:outerRegion()
    local s = px(DesignTokens.layer_shadow.depth)
    local b = self.box
    return Geom:new{ x = b.x, y = b.y, w = b.w + s, h = b.h + s }:combine(self:caretRect())
end

-- Where the names of the page on screen start (the first name's top), and its strips.
function CollectionFilterMenu:rowsTop()
    local page = self.pages[self.page]
    return self.box.y + (page.head and px(D.pager_h) or 0) + px(D.first)
end

function CollectionFilterMenu:headStrip()
    return Geom:new{ x = self.box.x, y = self.box.y, w = self.box.w, h = px(D.pager_h) }
end

function CollectionFilterMenu:footStrip()
    local h = px(D.pager_h)
    return Geom:new{ x = self.box.x, y = self.box.y + self.box.h - h, w = self.box.w, h = h }
end

--- The tap target of the `k`th name on the page on screen: a row's height, centred on
-- the name's line, across the box.
function CollectionFilterMenu:rowRect(k)
    local row = px(D.row)
    local y = self:rowsTop() + (k - 1) * row - px((D.row - D.line) / 2)
    return Geom:new{ x = self.box.x, y = y, w = self.box.w, h = row }
end

--- What is at `pos` in the box: "earlier" or "later" (the strips), or "name" with the
-- name's index in `names`; nil outside the box.
function CollectionFilterMenu:hit(pos)
    if not self.box:contains(pos) then return nil end
    local page = self.pages[self.page]
    if page.head and self:headStrip():contains(pos) then return "earlier" end
    if page.foot and self:footStrip():contains(pos) then return "later" end
    local count = page.last - page.first + 1
    local row = px(D.row)
    local k = math.floor((pos.y - self:rowRect(1).y) / row) + 1
    k = math.max(1, math.min(count, k))
    return "name", page.first + k - 1
end

function CollectionFilterMenu:paintTo(bb)
    local b = self.box
    local bw = line(1)
    DesignTokens.paintBoxShadow(bb, b.x, b.y, b.w, b.h)
    bb:paintRect(b.x, b.y, b.w, b.h, colour.paper)
    bb:paintBorder(b.x, b.y, b.w, b.h, bw, colour.ink)
    self:paintCaret(bb, bw)
    local page = self.pages[self.page]
    local inset = px(D.inset)
    local top = self:rowsTop()
    for i = page.first, page.last do
        local word = LibraryPieces.text(self.names[i].text, self.face, colour.ink, b.w - 2 * inset)
        LibraryPieces.paintAtBaseline(bb, word, b.x + inset, top + (i - page.first) * px(D.row) + px(baselineOf(0, D.size)))
        word:free()
    end
    -- As the strip's chevron: `t` across a stroke, √2 times that down it.
    local half, t = px(D.pager_chevron.half), math.max(2, px(D.pager_chevron.t * math.sqrt(2)))
    local function strip(rect, up)
        local rule_y = up and rect.y + rect.h - bw or rect.y
        DesignTokens.paintLightRule(bb, b.x + inset, rule_y, b.w - 2 * inset, bw)
        DesignTokens.paintChevron(bb, b.x + math.floor(b.w / 2), rect.y + math.floor((rect.h - half - t) / 2), half, t, up)
    end
    if page.head then strip(self:headStrip(), true) end
    if page.foot then strip(self:footStrip(), false) end
end

-- The caret: two ink sides, paper inside, and the box's border opened under its base,
-- painted pixel by pixel so it holds no grey.
function CollectionFilterMenu:paintCaret(bb, bw)
    local rect = self:caretRect()
    local cx, half = rect.x + math.floor(rect.w / 2), rect.w / 2
    local prev = 0
    for r = 0, rect.h - 1 do
        local hw = math.floor((r + 1) * half / rect.h + 0.5)
        local y = rect.y + r
        bb:paintRect(cx - hw, y, 2 * hw + 1, 1, colour.paper)
        bb:paintRect(cx - hw, y, math.max(bw, hw - prev + 1), 1, colour.ink)
        bb:paintRect(cx + prev, y, math.max(bw, hw - prev + 1), 1, colour.ink)
        prev = hw
    end
    bb:paintRect(cx - prev + bw, self.box.y, 2 * (prev - bw) + 1, bw, colour.paper)
end

function CollectionFilterMenu:onShow()
    UIManager:setDirty("all", "ui", self:outerRegion())
end

--- Turn to the next page (`step` 1) or the one before (-1), if there is one.
function CollectionFilterMenu:turnPage(step)
    local page = self.page + step
    if page < 1 or page > #self.pages then return false end
    self.page = page
    UIManager:setDirty(self, "ui", self.box)
    return true
end

function CollectionFilterMenu:close()
    if self.closed then return end
    self.closed = true
    local region = self:outerRegion()
    UIManager:close(self)
    UIManager:setDirty(nil, "ui", region)
end

function CollectionFilterMenu:onCloseWidget()
    self.closed = true
    if self.close_callback then
        local callback = self.close_callback
        self.close_callback = nil
        callback()
    end
end

function CollectionFilterMenu:onTap(_, ges)
    local what, i = self:hit(ges.pos)
    if what == "earlier" then
        self:turnPage(-1)
    elseif what == "later" then
        self:turnPage(1)
    elseif what == "name" then
        local id = self.names[i].id
        self:close()
        if self.on_pick then self.on_pick(id) end
    elseif not self:caretRect():contains(ges.pos) then
        -- Outside the menu: it closes, and nothing else happens.
        self:close()
    end
    return true
end

-- A swipe up on the menu shows what comes later, down what came before.
function CollectionFilterMenu:onSwipe(_, ges)
    if self.box:contains(ges.pos) then
        if ges.direction == "north" then self:turnPage(1)
        elseif ges.direction == "south" then self:turnPage(-1) end
    end
    return true
end

function CollectionFilterMenu:onClose()
    self:close()
    return true
end

return CollectionFilterMenu
