--[[--
The box: one focused box over the page, for a setting, a question, an error, a note or
a choice. Square corners, white, a 1 px ink border, the dotted drop shadow, centred.

* A short title bar (30 high): one brief word or a setting's name at the LEFT
  (semi-bold 13), the close mark at the right, a 1 px ink rule under it.
* The body: an optional line of the caller's (`subtitle`, regular 15, in line with the
  settings contents, 22 in), then the content.
* Extra buttons (`extra_buttons`, such as "Use default"): rows above the footer.
* The footer: a 1 px ink rule, then "big buttons": cells 48 high across the whole
  width, equal widths, 1 px ink dividers, labels semi-bold 14, centred.

One closing motif: the close mark is always there and always cancels (leaves with
nothing changed; for a box that only shows things, or applies each change at once, it
simply closes). The footer is the way out that keeps the work:

* `closing = "done"`: the box only shows things, or applies each change at once: one
  cell, "Done".
* `closing = "commit"`: the box commits a change: one cell, `action_text` ("Set" for a
  number, "Apply" for several changes that take effect together).
* `cells`: the caller's own cells, `{ { id =, text =, run = function(box) end }, ... }`,
  for a question with one or two answers (see @{ui.widget.messagebox}). `run` may
  return false to keep the box open.
* `footer = false`: no footer at all. For a box that only shows something (a book's
  information, a short list of values): the close mark is the way out.

A box is centred, unless the caller gives its place: `design_top` and `design_bottom`
(design units) fix its top and its foot, and the content gets the room between them.

A box blocks the reader, so when the reading bars are not up it brings the shade (the
lattice the bars paint over the page, `DesignTokens.paintShade`) over the whole screen
behind it. A tap on the shade is the same as the close mark, unless the caller said
the box cannot be dismissed (`dismissable = false`). With the bars up the shade is
already there, and the box paints none.

The content is an object with `height(box_w, max_h)`, `paintTo(bb, x, y, w)`, and
optionally `onTap(pos, area)`, `onHold(pos, area)`, `onSwipe(ges, area)` and `free()`;
`area` is the content's rect on the screen. A content asks for a repaint of part of
itself with `box:refresh(rect)`.

Opening refreshes the box and its shadow, and the screen when the shade comes with it;
closing restores what was under it (the windows under it are repainted).

@module ui.widget.modalbox
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LibraryPieces = require("ui/widget/librarypieces")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Screen = Device.screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The box, as drawn at 536 x 724 (design units).
local D = {
    side = 28, edge = 28,                             -- a settings box: 28 in from each side
    inset = 22,                                       -- the settings contents' own inset
    pad_x = 24,                                       -- a cell's label keeps this clear of its edges
    bar = { h = 30, title_x = 14, size = 13, baseline = baselineOf(7, 13) },
    close = { size = 14, centre_from_right = 17.5, tap = 44 },
    note = { top = 19, size = 15, line_h = 18, after = 4 }, -- the caller's line, at the top of the body
    extra = { h = 40, size = 15, baseline = baselineOf(10.5, 15) }, -- a row per extra button
    footer = { h = 48, size = 14, baseline = baselineOf(15, 14) },
}
local MODAL_REFRESH = "ui"

local ModalBox = InputContainer:extend{
    name = "modalbox",
    title = "",
    subtitle = nil,                 -- a line at the top of the body
    closing = "done",               -- "done" or "commit"
    action_text = _("Set"),
    done_text = _("Done"),
    cells = nil,                    -- the footer's cells, in place of the one from `closing`
    extra_buttons = nil,            -- { { text = , callback = function(box) end }, ... }: rows above the footer
    content = nil,
    design_w = nil,                 -- the box's width in design units; nil: 28 in from each side
    placement = "centre",           -- or "top", leaving room under it (for the keyboard)
    design_top = nil,               -- with design_bottom: the box's top and foot, in design units (`fromBottom`: from the screen's foot)
    design_bottom = nil,
    footer = true,                  -- false: no footer (the close mark is the way out)
    room_below = 0,                 -- screen px kept free under the box when placed at the top
    shade = true,                   -- bring the shade when the bars are not up
    dismissable = true,             -- false: a tap on the shade does nothing (the close mark still cancels)
    timeout = nil,                  -- seconds, then the box closes by itself
    flush_events_on_show = false,   -- drop taps already queued, so none lands on the new box
    on_done = nil, on_cancel = nil, on_action = nil, -- on_action may return false to stay open
}
ModalBox.D = D
ModalBox.__index = ModalBox -- so a widget being adopted can take this class as its own

function ModalBox:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:isTouchDevice() then
        local range = self.dimen
        self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = range } }
        self.ges_events.Hold = { GestureRange:new{ ges = "hold", range = range } }
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = range } }
    end
    if Device:hasKeys() and self.dismissable ~= false then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:layout()
end

--- The most height a content may take, given where the box goes.
function ModalBox:maxContentHeight()
    if self:fixedPlace() then
        return px(self.design_bottom) - px(self.design_top) - self:headerHeight() - 2 * line(1)
            - self:footerHeight() - self:extraRowsHeight()
    end
    return self:availableHeight() - self:headerHeight() - 2 * line(1) - self:footerHeight() - self:extraRowsHeight()
end

--- Whether the caller gave the box its place (`design_top` and `design_bottom`).
function ModalBox:fixedPlace()
    return self.design_top ~= nil and self.design_bottom ~= nil
end

--- The footer's height: none for a box made with `footer = false`.
function ModalBox:footerHeight()
    if self.footer == false then return 0 end
    return px(D.footer.h)
end

function ModalBox:extraRowsHeight()
    return #(self.extra_buttons or {}) * px(D.extra.h)
end

function ModalBox:availableHeight()
    local edge = px(D.edge)
    if self.placement == "top" then
        return self.dimen.h - (self.room_below or 0) - 2 * edge
    end
    return self.dimen.h - 2 * edge
end

--- The bar, its rule, and the caller's line under it: everything above the content.
function ModalBox:headerHeight()
    local h = px(D.bar.h)
    if self.note_widget then
        -- The rule under the bar, then the line: the content starts under it.
        h = h + px(D.note.top) + self.note_widget:getSize().h + px(D.note.after)
    end
    return h
end

function ModalBox:layout()
    self:freeHeader()
    if self.design_w then
        self.w = math.min(px(self.design_w), self.dimen.w)
    else
        self.w = self.dimen.w - 2 * px(D.side)
    end
    self.x = math.floor((self.dimen.w - self.w) / 2)
    local title_w = self.w - px(D.bar.title_x) - px(D.close.centre_from_right) - px(D.close.size)
    self.title_widget = LibraryPieces.text(self.title or "", face(font.semibold, D.bar.size), colour.ink, title_w)
    if self.subtitle and self.subtitle ~= "" then
        self.note_widget = TextBoxWidget:new{
            text = self.subtitle, face = face(font.regular, D.note.size), fgcolor = colour.ink,
            width = self.w - 2 * px(D.inset),
            line_height = D.note.line_h / D.note.size - 1,
        }
    end
    self.close_icon = self.close_icon or IconWidget:new{ file = "resources/icons/modal/close.svg",
        width = px(D.close.size), height = px(D.close.size), alpha = true }
    self.header_h = self:headerHeight()
    self.content_h = self.content and self.content:height(self.w, self:maxContentHeight()) or 0
    if self:fixedPlace() then
        -- The place is the caller's: the content has all the room between bar and foot.
        self.content_h = self:maxContentHeight()
    end
    -- Under the content: the rule over the footer, or with no footer the box's own border.
    self.h = self.header_h + line(1) + self.content_h + self:extraRowsHeight() + line(1) + self:footerHeight()
    if self:fixedPlace() then
        self.y = px(self.design_top)
    elseif self.placement == "top" then
        self.y = px(D.edge)
    else
        self.y = math.floor((self.dimen.h - self.h) / 2)
    end
    local tap = px(D.close.tap)
    local cx = self.x + self.w - px(D.close.centre_from_right)
    local cy = self.y + math.floor(px(D.bar.h) / 2)
    self.close_rect = Geom:new{ x = cx - math.floor(tap / 2), y = cy - math.floor(tap / 2), w = tap, h = tap }
    self:layoutFooter()
end

--- The footer's cells: the caller's, or one from `closing`.
function ModalBox:footerCells()
    if self.footer == false then return {} end
    if self.cells then return self.cells end
    return { { id = "main", text = self.closing == "commit" and self.action_text or self.done_text } }
end

-- Where the footer's cells are, and where the extra rows are.
function ModalBox:layoutFooter()
    local f = D.footer
    local footer_top = self.y + self.h - px(f.h)
    local cells = self:footerCells()
    local cell_face = face(font.semibold, f.size)
    self.buttons = {}
    local n = #cells
    for i, cell in ipairs(cells) do
        local left = self.x + math.floor(self.w * (i - 1) / n)
        local right = self.x + math.floor(self.w * i / n)
        table.insert(self.buttons, { id = cell.id or ("cell" .. i), text = cell.text, face = cell_face,
            run = cell.run, cell = true, divider = i > 1,
            rect = Geom:new{ x = left, y = footer_top, w = right - left, h = px(f.h) } })
    end
    local row_top = self.y + self.header_h + line(1) + self.content_h
    for i, extra in ipairs(self.extra_buttons or {}) do
        table.insert(self.buttons, { id = "extra" .. i, text = extra.text, face = face(font.regular, D.extra.size),
            extra = extra, row = true,
            rect = Geom:new{ x = self.x, y = row_top + (i - 1) * px(D.extra.h), w = self.w, h = px(D.extra.h) } })
    end
end

--- The box and its shadow: everything the box draws on, but for the shade.
function ModalBox:outerRegion()
    local s = px(DesignTokens.layer_shadow.depth)
    return Geom:new{ x = self.x, y = self.y, w = self.w + s, h = self.h + s }
end

--- What opening and closing refresh: the screen when the box brings the shade.
function ModalBox:paintedRegion()
    if self:bringsShade() then return Geom:new{ x = 0, y = 0, w = self.dimen.w, h = self.dimen.h } end
    return self:outerRegion()
end

function ModalBox:box()
    return Geom:new{ x = self.x, y = self.y, w = self.w, h = self.h }
end

function ModalBox:contentArea()
    return Geom:new{ x = self.x, y = self.y + self.header_h + line(1), w = self.w, h = self.content_h }
end

--- Whether the reading bars are up under the box (their shade is then already there).
function ModalBox.readingBarsUp()
    for w in UIManager:topdown_widgets_iter() do
        if w.name == "readingbars" then return true end
    end
    return false
end

--- Whether this box paints the shade: it asks for it, and the bars are not up. Decided
-- when it is shown, so that opening and closing refresh the same region.
function ModalBox:bringsShade()
    if self.with_shade == nil then
        self.with_shade = self.shade ~= false and not ModalBox.readingBarsUp()
    end
    return self.with_shade
end

function ModalBox:paintTo(bb)
    local x, y, w, h = self.x, self.y, self.w, self.h
    if self:bringsShade() then
        DesignTokens.paintShade(bb, 0, 0, self.dimen.w, self.dimen.h)
    end
    DesignTokens.paintBoxShadow(bb, x, y, w, h)
    bb:paintRect(x, y, w, h, colour.paper)
    bb:paintBorder(x, y, w, h, line(1), colour.ink)
    -- The bar: the title at the left, the close mark at the right, a rule under it.
    LibraryPieces.paintAtBaseline(bb, self.title_widget, x + px(D.bar.title_x), y + px(D.bar.baseline))
    local size = px(D.close.size)
    local cx, cy = x + w - px(D.close.centre_from_right) - math.floor(size / 2), y + math.floor((px(D.bar.h) - size) / 2)
    self.close_icon:paintTo(bb, cx, cy)
    DesignTokens.snapToInk(bb, cx, cy, size, size)
    bb:paintRect(x, y + px(D.bar.h), w, line(1), colour.ink)
    if self.note_widget then
        self.note_widget:paintTo(bb, x + px(D.inset), y + px(D.bar.h) + line(1) + px(D.note.top))
    end
    local area = self:contentArea()
    if self.content then self.content:paintTo(bb, area.x, area.y, area.w) end
    if self.footer ~= false then
        bb:paintRect(x, y + h - px(D.footer.h) - line(1), w, line(1), colour.ink)
    end
    self:paintFooter(bb)
end

function ModalBox:paintFooter(bb)
    local f = D.footer
    for _, button in ipairs(self.buttons) do
        local rect = button.rect
        local label = LibraryPieces.text(button.text, button.face, colour.ink, rect.w - px(D.pad_x))
        if button.row then
            -- An extra button: a row with a dotted hairline above it, the label at the left.
            DesignTokens.paintLightRule(bb, rect.x + px(D.inset), rect.y, rect.w - 2 * px(D.inset), line(0.5))
            LibraryPieces.paintAtBaseline(bb, label, rect.x + px(D.inset), rect.y + px(D.extra.baseline))
        else
            -- A cell: lit while it is pressed, a divider before all but the first.
            if self.pressed == button then
                DesignTokens.paintActiveFill(bb, rect.x + line(1), rect.y, rect.w - 2 * line(1), rect.h - line(1))
            end
            if button.divider then bb:paintRect(rect.x, rect.y, line(1), rect.h, colour.ink) end
            LibraryPieces.paintAtBaseline(bb, label, rect.x + math.floor((rect.w - label:getWidth()) / 2), rect.y + px(f.baseline))
        end
        label:free()
    end
end

--- Ask for a repaint of part of the box (what is under it is repainted first, since
-- the shadow and the shade darken it), refreshing only `rect`.
function ModalBox:refresh(rect)
    UIManager:setDirty("all", MODAL_REFRESH, rect)
end

--- Lay the box out again (its content changed size), refreshing old and new places.
function ModalBox:relayout()
    local old = self:outerRegion()
    self:layout()
    self:refresh(old:combine(self:outerRegion()))
end

function ModalBox:onShow()
    self.closed, self.close_handled = nil, nil
    self.with_shade = nil -- decided again, by what is under the box now
    self:refresh(self:paintedRegion())
    if self.flush_events_on_show then
        -- Discard queued and upcoming input events, so none lands on the new box.
        Device.input:inhibitInputUntil(true)
    end
    if self.timeout then
        UIManager:unschedule(self._timeout_func)
        self._timeout_func = function()
            self._timeout_func = nil
            self:close()
        end
        UIManager:scheduleIn(self.timeout, self._timeout_func)
    end
end

function ModalBox:close()
    if self.closed then return end
    self.closed = true
    UIManager:close(self, MODAL_REFRESH, self:paintedRegion())
end

function ModalBox:pressButton(button)
    if button.id == "main" and not button.run then
        if self.closing == "commit" then
            if self.on_action and self.on_action(self) == false then return end
        elseif self.on_done then
            self.on_done(self)
        end
        self:close()
    elseif button.cell then
        if button.run and button.run(self) == false then return end
        self:close()
    elseif button.extra then
        button.extra.callback(self)
    end
end

--- A cell lights at the tap, before what it does is done and drawn.
function ModalBox:pressCell(button)
    self.pressed = button
    self:refresh(button.rect)
    UIManager:forceRePaint()
    self:pressButton(button)
    if self.pressed == button then
        self.pressed = nil
        if not self.closed then self:refresh(button.rect) end
    end
end

function ModalBox:onTap(_, ges)
    local pos = ges.pos
    if self.close_rect:contains(pos) then
        return self:onClose()
    end
    if not self:box():contains(pos) then
        -- A tap on the shade: the same as the close mark, if the box may be dismissed.
        -- Whoever opened the box may set `pass_outside_tap(pos)` to be handed that tap
        -- once the box is closed, as a layered menu's opener may (the reading bars do).
        if self.dismissable ~= false then
            local pass = self.pass_outside_tap
            self:onClose()
            if pass then pass(pos) end
        end
        return true
    end
    for _, button in ipairs(self.buttons) do
        if button.rect:contains(pos) then
            if button.cell then self:pressCell(button) else self:pressButton(button) end
            return true
        end
    end
    local area = self:contentArea()
    if self.content and self.content.onTap and area:contains(pos) then
        self.content:onTap(pos, area)
    end
    return true
end

function ModalBox:onHold(_, ges)
    local area = self:contentArea()
    if self.content and self.content.onHold and area:contains(ges.pos) then
        self.content:onHold(ges.pos, area)
    end
    return true
end

function ModalBox:onSwipe(_, ges)
    local area = self:contentArea()
    if self.content and self.content.onSwipe and area:contains(ges.pos) then
        self.content:onSwipe(ges, area)
    end
    return true
end

--- The close mark (and the Back key, and a tap on the shade): always cancel, leaving
-- with nothing changed.
function ModalBox:onClose()
    if self.closing == "commit" then
        if self.on_cancel then self.on_cancel(self) end
    elseif self.on_done then
        self.on_done(self)
    end
    self:close()
    return true
end

function ModalBox:freeHeader()
    if self.close_icon then self.close_icon:free() end
    self.close_icon = nil
    if self.title_widget then self.title_widget:free() end
    if self.note_widget then self.note_widget:free() end
    self.title_widget, self.note_widget = nil, nil
end

function ModalBox:onCloseWidget()
    -- Once only, however it was closed: by the box, or by a caller's UIManager:close.
    if self.close_handled then return end
    self.close_handled = true
    self.closed = true
    if self._timeout_func then
        UIManager:unschedule(self._timeout_func)
        self._timeout_func = nil
    end
    self:freeHeader()
    if self.content and self.content.free then self.content:free() end
    if self.on_closed then self.on_closed(self) end
end

return ModalBox
