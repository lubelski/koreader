--[[--
Where the new interface's pages take over from stock full-screen lists. As in
@{ui.widget.modaltakeovers}, each stock widget's `init` asks here (after the modals,
which take the short ones); while the new interface is on and the content suits a
page, the widget being built is turned into a page (@{ui.widget.pagescreen}) with the
scroll list (@{ui.widget.scrolllist}), so its callers need no change, and its
callbacks receive what they did before.

* A key-value page that is long, or whose rows can be tapped, becomes a page of
  values: the key at the left and the value at the right; a key and value too wide for
  one line take two, the value on the second, at the right. A row with a tap action
  ends in a chevron and lights at the tap; a row with a hold action ends in dots, which
  run that action (a long press still does too). Separators are kept. A value too long
  even for its own line is cut, and a tap shows it whole, as the stock page does.
* A sort list too long for the arrange box becomes a page of rows with the box's up
  and down on each; each move applies at once, and the way back leaves the page. With
  the setting "Lists" on "Foot row" it pages with the scroll list's foot row; the page
  of values, a long text in all but name, keeps the bar.

A page's way back names the place it goes back to: the page a "return" goes back to
(`callback_return`), else what is under it (a page, a menu's layer, the book, Home).

If building a page throws, the error is logged and the stock widget is built as it
would have been.

What stays stock, and why:

* A key-value page with an icon in its title bar (`title_bar_left_icon`), a set size
  (`width`, `height`), or no rows: the page has no place for the icon, is always the
  whole screen, and has nothing to show for no rows (the stock page says "No items").
* A book's Information page (`BookInfo:showStock`): a book's Information is a box of
  its own; its stock page, still reached for a deleted book and from its edit flows,
  asks to stay (`keep_stock`).
* A sort list that also toggles its items (`checked_func`), has hold actions, or is a
  pick rather than an arrangement (`sort_disabled`): the arrange row has no switch, and
  a pick is not an arrangement. The arrange box leaves these to the stock screen too.

@module ui.widget.pagetakeovers
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local LibraryPieces = require("ui/widget/librarypieces")
local UnifiedInterface = require("ui/unifiedinterface")
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

-- As drawn at 536 x 724 (design units), x from the screen's left (`fromRight`: from its
-- right edge), y from an entry's top.
local D = {
    x = 24, right = fromRight(30),
    line_h = 46,                      -- an entry of one line
    second_line = 22,                 -- added for an entry of two
    key = { size = 16, baseline = baselineOf(13, 16) },
    value = { size = 13, baseline = baselineOf(15, 13), second_baseline = baselineOf(37, 13) },
    gap = 12,                         -- between the key and the value on one line
    chevron = { size = 14, w = 12, gap = 6 },
    dots = { w = 44, icon_w = 18, icon_h = 4, gap = 4 },
    top_pad = 1, bottom_pad = 4,
    arrange = { row_h = 56, label_size = 16, arrow_size = 20, up_x = fromRight(118), down_x = fromRight(70), arrow_w = 20, cell_w = 48 },
}

local PageTakeovers = { D = D, fail_for_test = nil }

-- The raw fields of a widget, so that it can be put back as it was.
local function rawCopy(widget)
    local copy = {}
    for k, v in pairs(widget) do copy[k] = v end
    return copy
end

local function restore(widget, copy, class)
    for k in pairs(rawCopy(widget)) do widget[k] = nil end
    for k, v in pairs(copy) do widget[k] = v end
    widget.ges_events, widget.key_events = nil, nil -- the stock init starts afresh
    setmetatable(widget, class)
    if widget._init then widget:_init() end
    widget._stock_only = true
end

-- Turn `widget` into a page with `build()`, or leave it be. Returns true if adopted.
local function adopt(what, widget, applies, build)
    if widget._stock_only or not UnifiedInterface.isEnabled() then return false end
    local class = getmetatable(widget)
    local copy = rawCopy(widget)
    return UnifiedInterface.try(what, function()
        if PageTakeovers.fail_for_test then error("made to fail by a test") end
        if not applies() then return false end
        build()
        return true
    end, function()
        restore(widget, copy, class)
        return false
    end)
end

-- The place a page goes back to ------------------------------------------------------

-- The title of the last page of ours to close, kept for a page that goes back to it.
local last_closed_title

--- The name of what is on screen under a page about to open: a page, a menu's layer,
-- the book, or Home (and then true, second: a bare chevron).
function PageTakeovers.placeBelow()
    local UIManager = require("ui/uimanager")
    for w in UIManager:topdown_widgets_iter() do
        if w.name == "pagescreen" and w.title and w.title ~= "" then return w.title end
        if w.name == "layeredmenu" and w.layers and w.layers[#w.layers] and w.layers[#w.layers].title then
            return w.layers[#w.layers].title
        end
        if w.name == "librarybooklist" then return w.title or _("All books") end
        if w.name == "ReaderUI" then return w.doc_props and w.doc_props.display_title or "" end
        if w.name == "libraryhome" or w.name == "filemanager" then return _("Home"), true end
    end
    return ""
end

-- Turn `widget` into a page with `body`; `back` runs after the way back closes it.
local function becomePage(widget, title, back_text, body, back, back_home)
    local PageScreen = require("ui/widget/pagescreen")
    rawset(PageScreen, "__index", PageScreen) -- as PageScreen:new does, so it can be an instance's class
    widget.title, widget.back_text, widget.body, widget.on_back = title or "", back_text or "", body, back
    widget.back_home = back_home or false
    setmetatable(widget, PageScreen)
    widget:init()
    -- A caller may close it with UIManager:close, and show it again after (a page
    -- that a "return" brings back): it is laid out again, since closing freed its bar.
    widget.onCloseWidget = function(this)
        last_closed_title = this.title
        this.closed, this.freed = true, true
        return PageScreen.onCloseWidget(this)
    end
    widget.onShow = function(this)
        if this.freed then
            this.closed, this.freed = nil, nil
            this:layout()
        end
        return PageScreen.onShow(this)
    end
    return widget
end

-- Paint `str` at `x`, its baseline at `baseline`, cut to `max_w`; returns its width.
local function paintText(bb, str, text_face, ink, x, baseline, max_w)
    local widget = LibraryPieces.text(str, text_face, ink, max_w)
    local w = widget:getWidth()
    LibraryPieces.paintAtBaseline(bb, widget, x, baseline)
    widget:free()
    return w
end

local function paintRightAligned(bb, str, text_face, ink, right, baseline, max_w)
    local widget = LibraryPieces.text(str, text_face, ink, max_w)
    LibraryPieces.paintAtBaseline(bb, widget, right - widget:getWidth(), baseline)
    widget:free()
end

-- Key-value pages ---------------------------------------------------------------------

--- Whether a key-value page suits a page (the short plain ones are boxes already).
function PageTakeovers.valuesSuit(kvp)
    if kvp.keep_stock or kvp.title_bar_left_icon or kvp.width or kvp.height then return false end
    for _, entry in ipairs(kvp.kv_pairs or {}) do
        if type(entry) == "table" then return true end
    end
    return false
end

-- A value as the stock page shows it: control characters as "|".
local function valueText(value)
    if value == nil then return "" end
    return (tostring(value):gsub("[\n\t]", "|"))
end

--[[--
The body of a page of values: the entries laid out one under another, two lines for
one too wide for one, broken into pages that never split an entry. Each page is a
row of a scroll list (`per_page = 1`), so the paging, the bar and the control are the
list's.
]]
local Values = {}
Values.__index = Values

function Values.new(kvp)
    return setmetatable({ kvp = kvp }, Values)
end

-- The entries, from the stock page's `kv_pairs`: separators ("---" strings) go on the
-- entry before them.
function Values:entries()
    local entries = {}
    local any_plain_key = false
    for idx, entry in ipairs(self.kvp.kv_pairs) do
        if type(entry) == "table" then
            table.insert(entries, { entry = entry, idx = idx, key = tostring(entry[1] or ""), value = valueText(entry[2]),
                separator = entry.separator })
            if entry.key_bold == false then any_plain_key = true end
        elseif type(entry) == "string" and entry:sub(1, 1) == "-" and entries[#entries] then
            entries[#entries].separator = true
        end
    end
    -- A page whose keys are plain but for a few (the gestures overview) makes those few
    -- headings, in bold, as the stock page does.
    for _, e in ipairs(entries) do
        e.heading = any_plain_key and e.entry.key_bold ~= false
        if e.value:match("^%s*$") then e.value = "" end
    end
    return entries
end

-- Where an entry's key and value end: before its chevron and its dots.
function Values.contentRight(e)
    local right = px(D.right)
    if e.entry.hold_callback then right = right - px(D.dots.w) - px(D.dots.gap) end
    if e.entry.callback then right = right - px(D.chevron.w) - px(D.chevron.gap) end
    return right
end

-- Lay an entry out: one line or two, and whether its value is cut.
function Values.measure(e)
    local key_face = face(e.heading and font.bold or font.regular, D.key.size)
    local value_face = face(font.italic, D.value.size)
    local room = Values.contentRight(e) - px(D.x)
    local kw = LibraryPieces.widthOf(e.key, key_face)
    local vw = e.value ~= "" and LibraryPieces.widthOf(e.value, value_face) or 0
    e.two_lines = vw > 0 and kw + px(D.gap) + vw > room
    e.truncated = vw > room or (not e.two_lines and kw > room)
    e.h = px(D.line_h) + (e.two_lines and px(D.second_line) or 0)
end

function Values:layout(rect)
    self.rect = rect
    local ScrollList = require("ui/widget/scrolllist")
    local entries = self:entries()
    local room = rect.h - px(D.top_pad) - px(D.bottom_pad)
    local pages, current, used = {}, {}, 0
    for _, e in ipairs(entries) do
        Values.measure(e)
        if used + e.h > room and #current > 0 then
            table.insert(pages, current)
            current, used = {}, 0
        end
        e.y = used
        table.insert(current, e)
        used = used + e.h
    end
    if #current > 0 then table.insert(pages, current) end
    self.pages = pages
    local first = self.list and self.list.first or 1
    self.list = ScrollList.new(pages, function(i, pos) self:tapped(i, pos) end, {
        row_h = rect.h - px(D.top_pad), top_pad = px(D.top_pad), per_page = 1,
        paint_row = function(bb, page_entries, row_rect) self:paintPage(bb, page_entries, row_rect) end,
    })
    self.list.page = self.page
    self.list.first = math.min(first, math.max(1, #pages))
    self.list:layout(rect)
end

function Values:entryRect(e, page_rect)
    return Geom:new{ x = 0, y = page_rect.y + e.y, w = page_rect.w, h = e.h }
end

function Values:dotsRect(e, page_rect)
    local r = self:entryRect(e, page_rect)
    return Geom:new{ x = px(D.right) - px(D.dots.w), y = r.y, w = px(D.dots.w), h = px(D.line_h) }
end

function Values:paintEntry(bb, e, r)
    local key_face = face(e.heading and font.bold or font.regular, D.key.size)
    local value_face = face(font.italic, D.value.size)
    local x, right = px(D.x), Values.contentRight(e)
    if self.lit == e then DesignTokens.paintActiveFill(bb, r.x, r.y, px(D.right) + px(D.x) / 2 - r.x, r.h - line(1)) end
    paintText(bb, e.key, key_face, colour.ink, x, r.y + px(D.key.baseline), math.max(px(D.key.size), right - x))
    if e.value ~= "" then
        local baseline = r.y + (e.two_lines and px(D.value.second_baseline) or px(D.value.baseline))
        paintRightAligned(bb, e.value, value_face, colour.ink, right, baseline, right - x)
    end
    if e.entry.callback then
        local chevron_right = px(D.right) - (e.entry.hold_callback and (px(D.dots.w) + px(D.dots.gap)) or 0)
        paintRightAligned(bb, "›", face(font.regular, D.chevron.size), colour.ink, chevron_right,
            r.y + px(D.key.baseline), px(D.chevron.w))
    end
    if e.entry.hold_callback then
        local IconWidget = require("ui/widget/iconwidget")
        local dots = self:dotsRect(e, Geom:new{ x = 0, y = r.y - e.y, w = r.w, h = 0 })
        if self.open_dots == e then DesignTokens.paintOpenControl(bb, dots) end
        local icon = IconWidget:new{ file = self.open_dots == e and "resources/icons/library/dots.svg"
            or "resources/icons/library/dots-grey.svg",
            width = px(D.dots.icon_w), height = px(D.dots.icon_h), alpha = true }
        icon:paintTo(bb, dots.x + math.floor((dots.w - px(D.dots.icon_w)) / 2),
            dots.y + math.floor((dots.h - px(D.dots.icon_h)) / 2))
        icon:free()
    end
    -- Under each entry a dotted rule; under one with a separator, an ink line.
    if e.separator then
        bb:paintRect(px(D.x), r.y + r.h - line(1), px(D.right) - px(D.x), line(1), colour.ink)
    else
        DesignTokens.paintLightRule(bb, px(D.x), r.y + r.h - line(1), px(D.right) - px(D.x), line(1))
    end
end

function Values:paintPage(bb, page_entries, page_rect)
    for _, e in ipairs(page_entries) do self:paintEntry(bb, e, self:entryRect(e, page_rect)) end
end

-- What the stock page passed its callbacks as the row: its key, value and place.
function Values:item(e)
    return { key = e.entry[1], value = e.entry[2], kv_pairs_idx = e.idx, kv_page = self.kvp,
        callback = e.entry.callback, hold_callback = e.entry.hold_callback, value_lang = self.kvp.values_lang }
end

-- Light `e` (its row, or its dots) at the tap, run `fn`, then clear the light.
function Values:lightWhile(field, e, rect, fn)
    local UIManager = require("ui/uimanager")
    self[field] = e
    if self.page then self.page:refresh(rect) end
    UIManager:forceRePaint()
    fn()
    self[field] = nil
    if self.page and not self.page.closed then self.page:refresh(rect) end
end

function Values:showWhole(e)
    local TextViewer = require("ui/widget/textviewer")
    require("ui/uimanager"):show(TextViewer:new{ title = e.key, title_multilines = true,
        text = tostring(e.entry[2] or ""), lang = self.kvp.values_lang })
end

function Values:entryAt(i, pos)
    local page_rect = self.list:rowRect(i)
    for _, e in ipairs(self.pages[i] or {}) do
        if self:entryRect(e, page_rect):contains(pos) then return e, page_rect end
    end
end

function Values:tapped(i, pos)
    local e, page_rect = self:entryAt(i, pos)
    if not e then return end
    local kvp = self.kvp
    if e.entry.hold_callback and self:dotsRect(e, page_rect):contains(pos) then
        local dots = self:dotsRect(e, page_rect)
        self:lightWhile("open_dots", e, DesignTokens.openControlRect(dots), function()
            e.entry.hold_callback(kvp, self:item(e))
        end)
        return
    end
    if e.entry.callback then
        self:lightWhile("lit", e, self:entryRect(e, page_rect), function()
            e.entry.callback(kvp, self:item(e))
        end)
    elseif e.truncated then
        self:showWhole(e)
    end
end

-- A long press: the row's hold action, as on the stock page (its dots do the same).
function Values:onHold(ges)
    self.held = ges.pos
    return self.list:onHold(ges)
end

function Values:onHoldRelease(ges)
    local held = self.held
    self.held = nil
    if held and math.abs(ges.pos.y - held.y) < px(D.line_h) / 2 and self.list:zoneAt(held) == "list" then
        local e = self:entryAt(self.list.first, held)
        if e and e.entry.hold_callback then
            e.entry.hold_callback(self.kvp, self:item(e))
        elseif e and e.truncated then
            self:showWhole(e)
        end
        self.list.drag_start = nil
        return true
    end
    return self.list:onHoldRelease(ges)
end

--- Take an entry out, as the stock page's `removeKeyValueItem` does, and repaint.
function Values:remove(idx)
    table.remove(self.kvp.kv_pairs, idx)
    self:layout(self.rect)
    self.list:refreshAll()
end

function Values:paintTo(bb) self.list:paintTo(bb) end
function Values:paintOver(bb) self.list:paintOver(bb) end
function Values:onTap(pos) return self.list:onTap(pos) end
function Values:onSwipe(ges) return self.list:onSwipe(ges) end
function Values:onPan(ges) return self.list:onPan(ges) end
function Values:onPanRelease(ges) return self.list:onPanRelease(ges) end
function Values:free() end

PageTakeovers.Values = Values

local KVP_FIELDS = { "title", "kv_pairs", "callback_return", "close_callback", "values_lang" }

function PageTakeovers.adoptKeyValuePage(kvp)
    return adopt("the page of values", kvp, function() return PageTakeovers.valuesSuit(kvp) end, function()
        local f = {}
        for _, k in ipairs(KVP_FIELDS) do f[k] = kvp[k] end
        -- A page a "return" goes back to was closed just before this one was made.
        local back_text, back_home
        if f.callback_return and last_closed_title then
            back_text = last_closed_title
        else
            back_text, back_home = PageTakeovers.placeBelow()
        end
        local body = Values.new(kvp)
        becomePage(kvp, f.title, back_text, body, function()
            if f.callback_return then
                f.callback_return(kvp)
            elseif f.close_callback then
                f.close_callback()
            end
        end, back_home)
        -- What callers do with the stock page.
        kvp.removeKeyValueItem = function(this, kv_item)
            if kv_item and kv_item.kv_pairs_idx then this.body:remove(kv_item.kv_pairs_idx) end
        end
        -- Closing it from the code (not by the way back) is the stock page's close.
        kvp.onClose = function(this)
            this:close()
            if f.close_callback then f.close_callback() end
            return true
        end
    end)
end

-- Sort lists ------------------------------------------------------------------------------

--- Whether a sort list is an arrangement the house rows can show: no toggles, no hold
-- actions, not a pick. Short ones go to the arrange box, long ones to a page.
function PageTakeovers.arrangeSuits(sort)
    if sort.sort_disabled or type(sort.item_table) ~= "table" or #sort.item_table == 0 then return false end
    for _, item in ipairs(sort.item_table) do
        if item.checked_func or item.hold_callback then return false end
    end
    return true
end

--[[--
The body of a long arrange list: a scroll list of rows, each with the label at the left
and up and down at the right. A move applies at once and marks the moved row; a move
off the page turns to the page it went to.
]]
local Arrange = {}
Arrange.__index = Arrange

function Arrange.new(items, on_move)
    return setmetatable({ items = items, on_move = on_move }, Arrange)
end

function Arrange:layout(rect)
    local ScrollList = require("ui/widget/scrolllist")
    local first = self.list and self.list.first or 1
    self.list = ScrollList.new(self.items, function(i, pos) self:tapped(i, pos) end, {
        row_h = px(D.arrange.row_h), top_pad = px(D.top_pad),
        paint_row = function(bb, item, row_rect, i) self:paintRow(bb, item, row_rect, i) end,
        foot_row = ScrollList.footRowChosen(),
    })
    self.list.page = self.page
    self.list.first = first
    self.list:layout(rect)
end

function Arrange:paintRow(bb, item, r, i)
    local a = D.arrange
    if self.moved == i then DesignTokens.paintActiveFill(bb, r.x, r.y, px(D.right) + px(D.x) / 2 - r.x, r.h - line(1)) end
    local label_face = face(font.regular, a.label_size)
    local label = LibraryPieces.text(item.text or "", label_face, item.dim and colour.disabled or colour.ink,
        px(a.up_x) - px(D.x) - px(16))
    local baseline = r.y + math.floor(r.h / 2) + math.floor(label:getBaseline() / 2) - px(2)
    LibraryPieces.paintAtBaseline(bb, label, px(D.x), baseline)
    label:free()
    for _, arrow in ipairs({ { "↑", a.up_x, i > 1 }, { "↓", a.down_x, i < #self.items } }) do
        local glyph = LibraryPieces.text(arrow[1], face(font.regular, a.arrow_size), arrow[3] and colour.ink or colour.disabled)
        LibraryPieces.paintAtBaseline(bb, glyph, px(arrow[2]) + math.floor((px(a.arrow_w) - glyph:getWidth()) / 2), baseline)
        glyph:free()
    end
    DesignTokens.paintLightRule(bb, px(D.x), r.y + r.h - line(1), px(D.right) - px(D.x), line(1))
end

function Arrange:tapped(i, pos)
    local a = D.arrange
    local function inCell(x) return math.abs(pos.x - (px(x) + px(a.arrow_w) / 2)) <= px(a.cell_w) / 2 end
    if inCell(a.up_x) and i > 1 then
        self:move(i, i - 1)
    elseif inCell(a.down_x) and i < #self.items then
        self:move(i, i + 1)
    end
end

--- Move item `from` to `to` (next to it), apply at once, and repaint what changed.
function Arrange:move(from, to)
    local before = self.moved
    table.insert(self.items, to, table.remove(self.items, from))
    self.moved = to
    if self.on_move then self.on_move(self.items) end
    local list = self.list
    if not list:rowRect(to) then
        -- It left the page: show the page it went to.
        list:goToRow(to)
        list:refreshAll()
        return
    end
    local rows = { from, to }
    if before then table.insert(rows, before) end
    local region
    for _, i in ipairs(rows) do
        local r = list:rowRect(i)
        if r then region = region and region:combine(r) or r end
    end
    if self.page and region then self.page:refresh(region) end
end

function Arrange:paintTo(bb) self.list:paintTo(bb) end
function Arrange:paintOver(bb) self.list:paintOver(bb) end
function Arrange:onTap(pos) return self.list:onTap(pos) end
function Arrange:onSwipe(ges) return self.list:onSwipe(ges) end
function Arrange:onPan(ges) return self.list:onPan(ges) end
function Arrange:onPanRelease(ges) return self.list:onPanRelease(ges) end
function Arrange:onHold(ges) return self.list:onHold(ges) end
function Arrange:onHoldRelease(ges) return self.list:onHoldRelease(ges) end
function Arrange:free() end

PageTakeovers.Arrange = Arrange

function PageTakeovers.adoptSortWidget(sort)
    return adopt("the arrange page", sort, function() return PageTakeovers.arrangeSuits(sort) end, function()
        local callback = sort.callback
        local body = Arrange.new(sort.item_table, function()
            -- Each move applies at once: the stock screen applied with its ✓, as `self:callback()`.
            if callback then callback(sort) end
        end)
        local back_text, back_home = PageTakeovers.placeBelow()
        becomePage(sort, sort.title, back_text, body, nil, back_home)
    end)
end

return PageTakeovers
