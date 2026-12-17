--[[--
A long text as the body of a page (@{ui.widget.pagescreen}): set in the house's running
type, it turns by whole pages with the house scroll bar (@{ui.widget.scrolllist}, one
row a page).

The text is a @{ui.widget.textboxwidget} as tall as a page, so only the page on screen
is rendered, however long the text. Its options are the stock text viewer's: fixed-width
type, alignment, justification, the language and the direction of its paragraphs, and
the stock "poor text formatting" (bold runs, `TextBoxWidget.PTF_HEADER`).

A tap on the left half goes back a page and on the right half forward (mirrored for a
right-to-left interface), as in the stock viewer; a swipe up or down, left or right,
turns a page too. A tap or drag at the right edge brings the scroll bar's control. A
long press selects words, by the text box's own selection, and hands them to
`on_selection` (the stock viewer's callback arguments).

Sizes are in design units (536 x 724), in `D`.

@module ui.widget.textpage
]]

local BD = require("ui/bidi")
local DesignTokens = require("ui/designtokens")
local ScrollList = require("ui/widget/scrolllist")
local TextBoxWidget = require("ui/widget/textboxwidget")
local util = require("util")

local px = DesignTokens.px
local fromRight = DesignTokens.fromRight
local colour = DesignTokens.colour
local font = DesignTokens.font

local D = {
    -- The text column: the list rows' left and right, so a page of text lines up with
    -- the contents page; the column takes the room between them.
    x = 24, right = fromRight(30),
    top = 20,     -- from the body's top (under the bar's line) to the first line
    bottom = 16,  -- room under the last line, above the bar at rest's foot
    -- The house's running text: a book's description in its Information box.
    size = 14.5, pitch = 22,
    -- The stock viewer's size for that text: a stock size scales from here, so the one
    -- setting serves both (20 -> 14.5; fixed-width text's 16 -> 11.6).
    stock_size = 20,
}

local TextPage = { D = D }
TextPage.__index = TextPage

-- The PTF markers.
local HEADER, BOLD_START, BOLD_END = TextBoxWidget.PTF_HEADER, TextBoxWidget.PTF_BOLD_START, TextBoxWidget.PTF_BOLD_END

--- The characters a text shows, and which are bold (by index), with any PTF markers taken out.
function TextPage.parse(text)
    text = text or ""
    local chars = util.splitToChars(text)
    if chars[1] ~= HEADER then return chars, {} end
    local shown, bold, is_bold = {}, {}, false
    for i = 2, #chars do
        local ch = chars[i]
        if ch == BOLD_START then
            is_bold = true
        elseif ch == BOLD_END then
            is_bold = false
        else
            table.insert(shown, ch)
            if is_bold then bold[#shown] = true end
        end
    end
    return shown, bold
end

--- The text for `chars` with the chars in `bold` (by index) in bold: plain when none is.
function TextPage.build(chars, bold)
    if next(bold) == nil then return table.concat(chars) end
    local out, in_bold = { HEADER }, false
    for i, ch in ipairs(chars) do
        if bold[i] and not in_bold then
            table.insert(out, BOLD_START)
            in_bold = true
        elseif not bold[i] and in_bold then
            table.insert(out, BOLD_END)
            in_bold = false
        end
        table.insert(out, ch)
    end
    if in_bold then table.insert(out, BOLD_END) end
    return table.concat(out)
end

--[[--
A text page body.

@param o table: `text`; `font_size` (the stock viewer's size, default 20); `monospace`;
  `justified`; `alignment`, `alignment_strict`, `lang`, `para_direction_rtl`,
  `auto_para_direction`, `fgcolor` (as for TextBoxWidget); `on_selection(text,
  hold_duration, start_idx, end_idx, to_source_index_func)`.
]]
function TextPage.new(o)
    local body = setmetatable({ options = o }, TextPage)
    body.chars, body.bold = TextPage.parse(o.text)
    return body
end

--- The type for the options: the face's name and its size and line pitch in design units.
function TextPage.type(o)
    local scale = (o.font_size or D.stock_size) / D.stock_size
    return o.monospace and "smallinfont" or font.regular, D.size * scale, D.pitch * scale
end

function TextPage:makeBox(width, height)
    local o = self.options
    local name, size, pitch = TextPage.type(o)
    local mark = self.mark
    local bold = self.bold
    if mark then
        bold = {}
        for k in pairs(self.bold) do bold[k] = true end
        for k = mark.from, mark.from + mark.len - 1 do bold[k] = true end
    end
    return TextBoxWidget:new{
        text = TextPage.build(self.chars, bold),
        face = DesignTokens.face(name, size),
        fgcolor = o.fgcolor or colour.ink,
        width = width, height = height,
        line_height = px(pitch) / px(size) - 1,
        alignment = o.alignment or "left",
        alignment_strict = o.alignment_strict,
        justified = o.justified,
        lang = o.lang,
        para_direction_rtl = o.para_direction_rtl,
        auto_para_direction = o.auto_para_direction,
        dialog = self.page, -- the box asks this window to repaint when a selection changes
    }
end

function TextPage:layout(rect)
    local keep = self.box and self:firstChar() or nil
    self.rect = rect
    self:freeBox()
    self.text_x = rect.x + px(D.x)
    self.text_y = rect.y + px(D.top)
    self.box = self:makeBox(px(D.right) - px(D.x), rect.h - px(D.top) - px(D.bottom))
    local lines = math.max(1, #(self.box.vertical_string_list or {}))
    self.lines_per_page = self.box.lines_per_page
    local pages = {}
    for k = 1, math.max(1, math.ceil(lines / self.lines_per_page)) do pages[k] = { page = k } end
    self.list = ScrollList.new(pages, nil, {
        per_page = 1, top_pad = 0, row_h = rect.h,
        paint_row = function(bb, row) self:paintPage(bb, row.page) end,
    })
    self.list.page = { refresh = function(_, r) if self.page then self.page:refresh(r) end end }
    self.list:layout(rect)
    if keep then self.list:goToRow(self:pageOfChar(keep)) end
end

--- How many pages the text has, and which one is on screen.
function TextPage:pageCount() return #self.list.rows end
function TextPage:pageIndex() return self.list.first end

-- Render page `k` into the box, if it holds another.
function TextPage:showInBox(k)
    local first = (k - 1) * self.lines_per_page + 1
    if self.box.virtual_line_num ~= first then
        self.box:free(false)
        self.box.virtual_line_num = first
        self.box:_updateLayout()
    end
end

function TextPage:paintPage(bb, k)
    self:showInBox(k)
    self.box:paintTo(bb, self.text_x, self.text_y)
end

--- The first character on the page on screen (an index into the text as shown).
function TextPage:firstChar()
    local line = self.box.vertical_string_list[(self.list.first - 1) * self.lines_per_page + 1]
    return line and line.offset or 1
end

--- The page that holds character `charpos`.
function TextPage:pageOfChar(charpos)
    local top = self.box:getCharPageTopLineNumber(charpos)
    return math.floor((top - 1) / self.lines_per_page) + 1
end

--- Show page `k` (and repaint, if it is another page). Returns true if the page changed.
function TextPage:showPage(k)
    k = math.max(1, math.min(self:pageCount(), k))
    return self.list:showFrom(k)
end

--- Move `step` pages. Returns true if the page changed.
function TextPage:turn(step)
    return self.list:turn(step)
end

--- Show the page holding character `charpos`.
function TextPage:goToChar(charpos)
    return self:showPage(self:pageOfChar(charpos))
end

--- The text as shown (no PTF markers), as a list of characters: what a search looks in.
function TextPage:shownChars() return self.chars end

--[[--
Mark `len` characters from `from` in bold (a found word), or none (nil), keeping the
page, then show the page that holds them.
]]
function TextPage:setMark(from, len)
    self.mark = from and { from = from, len = len } or nil
    if self.rect then
        self:layout(self.rect)
        if from then self.list:goToRow(self:pageOfChar(from)) end
        self.list:refreshAll()
    end
end

--- Set an option (`font_size`, `monospace`, `justified`) and lay the text out again, on
-- the page that holds what was at the top of the page on screen.
function TextPage:setOption(key, value)
    self.options[key] = value
    if self.rect then
        self:layout(self.rect)
        self.list:refreshAll()
    end
end

function TextPage:paintTo(bb) self.list:paintTo(bb) end
function TextPage:paintOver(bb) self.list:paintOver(bb) end

-- Whether a touch at `pos` is the scroll bar's (its control shown, or at its edge).
function TextPage:barTakes(pos)
    return self.list.control_shown or self.list:zoneAt(pos) ~= "list"
end

function TextPage:onTap(pos)
    if self:barTakes(pos) then return self.list:onTap(pos) end
    local back = BD.flipIfMirroredUILayout(pos.x < self.rect.x + math.floor(self.rect.w / 2))
    self:turn(back and -1 or 1)
    return true
end

function TextPage:onSwipe(ges)
    local direction = BD.flipDirectionIfMirroredUILayout(ges.direction)
    if not self:barTakes(ges.pos) and (direction == "west" or direction == "east") then
        self:turn(direction == "west" and 1 or -1)
        return true
    end
    return self.list:onSwipe(ges)
end

function TextPage:onPan(ges) return self.list:onPan(ges) end
function TextPage:onPanRelease(ges) return self.list:onPanRelease(ges) end

-- A long press on the text selects words (the text box's own selection); on the bar, it
-- starts a drag of the handle.
function TextPage:onHold(ges)
    if self:barTakes(ges.pos) then return self.list:onHold(ges) end
    self.selecting = self.box:onHoldStartText(nil, ges) and true or nil
    return true
end

function TextPage:onHoldRelease(ges)
    if not self.selecting then return self.list:onHoldRelease(ges) end
    self.selecting = nil
    local on_selection = self.options.on_selection
    if on_selection then
        self.box:onHoldReleaseText(function(...) on_selection(...) end, ges)
    end
    return true
end

function TextPage:freeBox()
    if self.box then self.box:free(true) end
    self.box = nil
end

function TextPage:free()
    self:freeBox()
end

return TextPage
