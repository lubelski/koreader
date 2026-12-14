--[[--
The box for questions, errors, notes and choices: @{ui.widget.modalbox} 400 wide, with
a brief title word in its bar and the message in its body.

* Title words: "Confirm" for a question with one answer, "Choose" for a question with
  several, "Error", "Note".
* The body: a headline (bold 17) and, 8 under it, an optional line (regular 15), 24 in
  from each side, 20 under the bar; 22 under the text.
* One or two answers: cells across the foot, the usual answer last (right).
* Three or more: a choose-one list in the body, each answer a row 46 high with a
  dotted hairline above it, its label at the left and the menus' round choose-one mark
  at the right; one answer is marked. A tap on a row only moves the mark. One cell
  across the foot, "OK", runs the marked answer.
* The close mark, and a tap on the shade where dismissing is allowed, cancel. There is
  no Cancel button.

No grey anywhere in the box: ink, paper and dots, so it comes and goes on the fast
refresh.

    MessageBox.new{
        kind = "confirm", -- "choose", "error", "note"; or `title`
        text = "Restart KOReader?", -- or `headline` and `line`
        answers = { { text = "Restart", callback = function() end } },
        marked = 1, on_cancel = function() end, on_closed = function() end,
        dismissable = true, keep_open = false, timeout = nil,
    }

@module ui.widget.messagebox
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local MenuLayerRow = require("ui/widget/menulayerrow")
local ModalBox = require("ui/widget/modalbox")
local TextBoxWidget = require("ui/widget/textboxwidget")
local _ = require("gettext")

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The box, as drawn at 536 x 724 (design units), y from the rule under the bar.
local D = {
    design_w = 400,
    pad_x = 24,
    headline = { top = 19, size = 17, line_h = 22 },
    line = { gap = 8, size = 15, line_h = 18 },
    after = 22,
    -- A row of a choose-one list. Its mark is the menus' choose-one mark
    -- (menulayerrow's `choice-on` and `choice-off`), drawn 18 across here.
    row = { h = 46, size = 15, baseline = baselineOf(13, 15), mark = 18, mark_top = 14 },
    headline_chars = 70,       -- a first paragraph this short is the headline
}

local MessageBox = { D = D }

MessageBox.TITLES = {
    confirm = _("Confirm"),
    choose = _("Choose"),
    error = _("Error"),
    note = _("Note"),
}

local function charCount(s)
    local _, n = s:gsub("[^\128-\191]", "")
    return n
end

--[[--
Split a message into a headline and a line. If the text's first paragraph is short
(`D.headline_chars` characters or less), it is the headline and the rest is the line;
a single short paragraph is a headline alone. Otherwise the whole text is the line,
with no headline.

@treturn string|nil headline
@treturn string|nil line
]]
function MessageBox.splitText(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil, nil end
    local first, rest = text:match("^([^\n]*)\n+(.*)$")
    if not first then first = text end
    if charCount(first) <= D.headline_chars then
        if rest == "" then rest = nil end
        return first, rest
    end
    return nil, text
end

-- The body: the headline, the line, and (with three or more answers) the rows.
local Body = {}
Body.__index = Body

local function textBox(text, size, line_h, bold, w, o)
    return TextBoxWidget:new{
        text = text, face = face(bold and font.bold or font.regular, size), fgcolor = colour.ink,
        width = w, line_height = line_h / size - 1,
        lang = o.lang, para_direction_rtl = o.para_direction_rtl, auto_para_direction = o.auto_para_direction,
    }
end

function Body:build(w)
    if self.built_w == w then return end
    self:free()
    self.built_w = w
    local text_w = w - 2 * px(D.pad_x)
    if self.headline then
        self.headline_widget = textBox(self.headline, D.headline.size, D.headline.line_h, true, text_w, self.o)
    end
    if self.line then
        self.line_widget = textBox(self.line, D.line.size, D.line.line_h, false, text_w, self.o)
    end
    if self.rows then
        local size = px(D.row.mark)
        local dir = "resources/icons/layeredmenu/"
        self.mark_on = IconWidget:new{ file = dir .. "choice-on.svg", width = size, height = size, alpha = true }
        self.mark_off = IconWidget:new{ file = dir .. "choice-off.svg", width = size, height = size, alpha = true }
        self.labels = {}
        local label_w = text_w - size - px(MenuLayerRow.D.label_gap)
        for i, answer in ipairs(self.rows) do
            self.labels[i] = LibraryPieces.text(answer.text, face(font.regular, D.row.size), colour.ink, label_w)
        end
    end
end

--- Where the text ends: the top of the rows, or of the 22 under the text.
function Body:textHeight()
    local h = px(D.headline.top)
    if self.headline_widget then h = h + self.headline_widget:getSize().h end
    if self.line_widget then
        if self.headline_widget then h = h + px(D.line.gap) end
        h = h + self.line_widget:getSize().h
    end
    return h + px(D.after)
end

function Body:height(w)
    self:build(w)
    return self:textHeight() + #(self.rows or {}) * px(D.row.h)
end

function Body:rowRect(i, area)
    return Geom:new{ x = area.x, y = area.y + self:textHeight() + (i - 1) * px(D.row.h), w = area.w, h = px(D.row.h) }
end

function Body:markRect(i, area)
    local row = self:rowRect(i, area)
    local size = px(D.row.mark)
    return Geom:new{ x = row.x + row.w - px(D.pad_x) - size, y = row.y + px(D.row.mark_top), w = size, h = size }
end

function Body:paintTo(bb, x, y, w)
    self:build(w)
    local text_x = x + px(D.pad_x)
    local top = y + px(D.headline.top)
    if self.headline_widget then
        self.headline_widget:paintTo(bb, text_x, top)
        top = top + self.headline_widget:getSize().h + px(D.line.gap)
    end
    if self.line_widget then
        self.line_widget:paintTo(bb, text_x, top)
    end
    local area = Geom:new{ x = x, y = y, w = w, h = 0 }
    for i, label in ipairs(self.labels or {}) do
        local row = self:rowRect(i, area)
        DesignTokens.paintLightRule(bb, text_x, row.y, w - 2 * px(D.pad_x), line(0.5))
        LibraryPieces.paintAtBaseline(bb, label, text_x, row.y + px(D.row.baseline))
        local mark = self:markRect(i, area)
        local icon = i == self.marked and self.mark_on or self.mark_off
        icon:paintTo(bb, mark.x, mark.y)
        DesignTokens.snapToInk(bb, mark.x, mark.y, mark.w, mark.h)
    end
end

--- A tap on a row moves the mark there, and does nothing else.
function Body:onTap(pos, area)
    for i in ipairs(self.rows or {}) do
        if self:rowRect(i, area):contains(pos) then
            self:mark(i, area)
            return
        end
    end
end

function Body:mark(i, area)
    if i == self.marked then return end
    local before = self.marked
    self.marked = i
    area = area or self.box:contentArea()
    if before then self.box:refresh(self:markRect(before, area)) end
    self.box:refresh(self:markRect(i, area))
end

function Body:free()
    for _, field in ipairs({ "headline_widget", "line_widget", "mark_on", "mark_off" }) do
        if self[field] then self[field]:free() end
        self[field] = nil
    end
    for _, label in ipairs(self.labels or {}) do label:free() end
    self.labels = nil
    self.built_w = nil
end

local function wrap(fields, into)
    if into then
        for k, v in pairs(fields) do into[k] = v end
        local box = setmetatable(into, ModalBox)
        box:init()
        return box
    end
    return ModalBox:new(fields)
end

--[[--
Make a message box (see the module's usage). Returns a ModalBox ready to show. With
`into`, the box is built into that table (a stock widget being adopted, see
@{ui.widget.messagetakeovers}).
]]
function MessageBox.new(o, into)
    local headline, text_line = o.headline, o.line
    if o.text and not headline and not text_line then
        headline, text_line = MessageBox.splitText(o.text)
    end
    local answers = o.answers or {}
    local body = setmetatable({ headline = headline, line = text_line, o = o }, Body)
    local function run(answer)
        return function()
            if answer and answer.callback then answer.callback() end
            if o.keep_open then return false end
        end
    end
    local cells = {}
    if #answers >= 3 then
        body.rows = answers
        body.marked = math.max(1, math.min(#answers, o.marked or 1))
        cells[1] = { id = "ok", text = _("OK"), run = function() return run(answers[body.marked])() end }
    else
        for i, answer in ipairs(answers) do
            cells[i] = { id = "answer" .. i, text = answer.text, run = run(answer) }
        end
    end
    if #cells == 0 then
        cells[1] = { id = "ok", text = _("OK") }
    end
    local box = wrap({
        title = o.title or MessageBox.TITLES[o.kind or "note"], subtitle = false,
        design_w = D.design_w, content = body, cells = cells, closing = "commit",
        modal = true, name = "messagebox",
        dismissable = o.dismissable ~= false, timeout = o.timeout, flush_events_on_show = o.flush_events_on_show,
        on_cancel = function() if o.on_cancel then o.on_cancel() end end,
        on_closed = o.on_closed,
    }, into)
    body.box = box
    return box
end

--- Whether a box fits on the screen (a long text or many answers may not).
function MessageBox.fits(box)
    return box.h <= box:availableHeight()
end

return MessageBox
