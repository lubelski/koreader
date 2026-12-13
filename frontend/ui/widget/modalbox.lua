--[[--
The modal: a focused box for a task that needs more than a menu row, with the page
still showing around it. 28 in from each side of the screen (design units), as tall as
its content, centred; white, a 1 px border, rounded corners, the layers' shadow.

A title (Bold 19, sentence case, centred) with a close mark at the top right, an
optional line under it (Regular 13, grey), a rule, the content, a matching rule, and a
footer with one button.

One closing motif: the close mark is always there and always cancels (leaves with
nothing changed; for a modal that only shows things, or applies each change at once,
it simply closes). The footer's one button is the way out that keeps the work, at the
right in a rounded box with the active grey fill (`closing`):

* `"done"`: the modal only shows things, or applies each change at once: "Done".
* `"commit"`: the modal commits a change: one plainly named action, `action_text`
  ("Set" for a number, "Apply" for several changes that take effect together).

Other things a caller offers (`extra_buttons`, such as "Use default") are rows at the
end of the content, above the footer's rule. A tap outside the box does nothing, so a
stray tap cannot lose work.

The content is an object with `height(box_w)`, `paintTo(bb, x, y, w)`, and optionally
`onTap(pos, area)`, `onHold(pos, area)`, `onSwipe(ges, area)` and `free()`; `area` is
the content's rect on the screen. A content asks for a repaint of part of itself with
`box:refresh(rect)`.

Only the box and its shadow are refreshed when it opens and closes, and closing
restores what was under it (the windows under it are repainted).

@module ui.widget.modalbox
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LibraryPieces = require("ui/widget/librarypieces")
local MenuLayer = require("ui/widget/menulayer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Screen = Device.screen

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The box, as drawn at 536 x 724 (design units).
local D = {
    side = 28, edge = 28, corner = 6, border = 1,
    inset = 22,                                       -- text and rules inside the box
    title = { size = 19, baseline = baselineOf(18, 19) },
    close = { size = 16, right = 28, top = 21, tap = 48 },       -- the close mark, top right
    extra = { h = 40, size = 15, baseline = baselineOf(10.5, 15) }, -- a row per extra button
    subtitle = { size = 13, top = 44, after = 13 },   -- the rule sits 13 under the line
    header_h = 56,                                    -- to the rule, with no line under the title
    footer = { h = 57, button_top = 11, button_h = 36, button_min_w = 63, button_pad = 18,
               corner = 8, size = 15, baseline = baselineOf(8, 15) },
}
local MODAL_REFRESH = "ui"

local ModalBox = InputContainer:extend{
    name = "modalbox",
    title = "",
    subtitle = nil,
    closing = "done",               -- "done" or "commit"
    action_text = _("Set"),
    done_text = _("Done"),
    extra_buttons = nil,            -- { { text = , callback = function(box) end }, ... }: rows above the footer
    content = nil,
    placement = "centre",           -- or "top", leaving room under it (for the keyboard)
    room_below = 0,                 -- screen px kept free under the box when placed at the top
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
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:layout()
end

--- The most height a content may take, given where the box goes.
function ModalBox:maxContentHeight()
    return self:availableHeight() - self:headerHeight() - 2 * line(1) - px(D.footer.h) - self:extraRowsHeight()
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

function ModalBox:headerHeight()
    if not self.subtitle_widget then return px(D.header_h) end
    return px(D.subtitle.top) + self.subtitle_widget:getSize().h + px(D.subtitle.after)
end

function ModalBox:layout()
    self:freeHeader()
    self.w = self.dimen.w - 2 * px(D.side)
    self.x = px(D.side)
    -- The title is centred on the box, clear of the close mark on either side.
    local title_w = self.w - 2 * (px(D.close.right) + px(D.close.size) + px(D.inset) / 2)
    self.title_widget = LibraryPieces.text(self.title or "", face(font.bold, D.title.size), colour.ink, title_w)
    if self.subtitle and self.subtitle ~= "" then
        self.subtitle_widget = TextBoxWidget:new{
            text = self.subtitle, face = face(font.regular, D.subtitle.size), fgcolor = colour.value,
            width = title_w, alignment = "center",
        }
    end
    self.close_icon = self.close_icon or IconWidget:new{ file = "resources/icons/modal/close.svg",
        width = px(D.close.size), height = px(D.close.size), alpha = true }
    self.header_h = self:headerHeight()
    self.content_h = self.content and self.content:height(self.w, self:maxContentHeight()) or 0
    self.h = self.header_h + line(1) + self.content_h + self:extraRowsHeight() + line(1) + px(D.footer.h)
    if self.placement == "top" then
        self.y = px(D.edge)
    else
        self.y = math.floor((self.dimen.h - self.h) / 2)
    end
    local tap = px(D.close.tap)
    local cx = self.x + self.w - px(D.close.right) - math.floor(px(D.close.size) / 2)
    local cy = self.y + px(D.close.top) + math.floor(px(D.close.size) / 2)
    self.close_rect = Geom:new{ x = cx - math.floor(tap / 2), y = cy - math.floor(tap / 2), w = tap, h = tap }
    self:layoutFooter()
end

-- Where the footer's one button is, and where the extra rows are.
function ModalBox:layoutFooter()
    local f = D.footer
    local footer_top = self.y + self.h - px(f.h)
    local right = self.x + self.w - px(D.inset)
    local by, bh = footer_top + px(f.button_top), px(f.button_h)
    local main_text = self.closing == "commit" and self.action_text or self.done_text
    local main_face = face(font.semibold, f.size)
    local main_w = math.max(px(f.button_min_w), LibraryPieces.widthOf(main_text, main_face) + 2 * px(f.button_pad))
    self.buttons = {
        { id = "main", text = main_text, face = main_face,
          rect = Geom:new{ x = right - main_w, y = by, w = main_w, h = bh }, boxed = true },
    }
    local row_top = self.y + self.header_h + line(1) + self.content_h
    for i, extra in ipairs(self.extra_buttons or {}) do
        table.insert(self.buttons, { id = "extra" .. i, text = extra.text, face = face(font.regular, D.extra.size),
            extra = extra, row = true,
            rect = Geom:new{ x = self.x, y = row_top + (i - 1) * px(D.extra.h), w = self.w, h = px(D.extra.h) } })
    end
end

--- The box and its shadow: everything the modal draws on.
function ModalBox:outerRegion()
    local s = px(DesignTokens.layer_shadow.far)
    return Geom:new{ x = self.x, y = self.y, w = self.w + s, h = self.h + s }
end

function ModalBox:box()
    return Geom:new{ x = self.x, y = self.y, w = self.w, h = self.h }
end

function ModalBox:contentArea()
    return Geom:new{ x = self.x, y = self.y + self.header_h + line(1), w = self.w, h = self.content_h }
end

function ModalBox:paintTo(bb)
    local x, y, w, h = self.x, self.y, self.w, self.h
    local r = px(D.corner)
    MenuLayer.paintBoxShadow(bb, x, y, w, h, r)
    bb:paintRoundedRect(x, y, w, h, colour.paper, r)
    bb:paintBorder(x, y, w, h, line(D.border), colour.ink, r)
    local title = self.title_widget
    LibraryPieces.paintAtBaseline(bb, title, x + math.floor((w - title:getWidth()) / 2), y + px(D.title.baseline))
    if self.subtitle_widget then
        local sub = self.subtitle_widget
        sub:paintTo(bb, x + math.floor((w - sub:getSize().w) / 2), y + px(D.subtitle.top))
    end
    self.close_icon:paintTo(bb, x + w - px(D.close.right) - px(D.close.size), y + px(D.close.top))
    -- The rule under the title and the rule over the footer match: 1 px of ink.
    bb:paintRect(x, y + self.header_h, w, line(1), colour.ink)
    local area = self:contentArea()
    if self.content then self.content:paintTo(bb, area.x, area.y, area.w) end
    bb:paintRect(x, y + h - px(D.footer.h) - line(1), w, line(1), colour.ink)
    self:paintFooter(bb)
end

function ModalBox:paintFooter(bb)
    local f = D.footer
    for _, button in ipairs(self.buttons) do
        local rect = button.rect
        local label = LibraryPieces.text(button.text, button.face)
        if button.row then
            -- An extra button: a row with a hairline above it, the label at the left.
            bb:paintRect(rect.x + px(D.inset), rect.y, rect.w - 2 * px(D.inset), line(0.5), colour.rule)
            LibraryPieces.paintAtBaseline(bb, label, rect.x + px(D.inset), rect.y + px(D.extra.baseline))
        elseif button.boxed then
            local corner = px(f.corner)
            bb:paintRoundedRect(rect.x, rect.y, rect.w, rect.h, colour.active, corner)
            bb:paintBorder(rect.x, rect.y, rect.w, rect.h, line(1), colour.ink, corner)
            LibraryPieces.paintAtBaseline(bb, label, rect.x + math.floor((rect.w - label:getWidth()) / 2), rect.y + px(f.baseline))
        else
            LibraryPieces.paintAtBaseline(bb, label, rect.x, rect.y + px(f.baseline))
        end
        label:free()
    end
end

--- Ask for a repaint of part of the modal (what is under it is repainted first,
-- since the shadow darkens it), refreshing only `rect`.
function ModalBox:refresh(rect)
    UIManager:setDirty("all", MODAL_REFRESH, rect)
end

--- Lay the modal out again (its content changed size), refreshing old and new places.
function ModalBox:relayout()
    local old = self:outerRegion()
    self:layout()
    self:refresh(old:combine(self:outerRegion()))
end

function ModalBox:onShow()
    self:refresh(self:outerRegion())
end

function ModalBox:close()
    if self.closed then return end
    self.closed = true
    UIManager:close(self, MODAL_REFRESH, self:outerRegion())
end

function ModalBox:pressButton(button)
    if button.id == "main" then
        if self.closing == "commit" then
            if self.on_action and self.on_action(self) == false then return end
        elseif self.on_done then
            self.on_done(self)
        end
        self:close()
    elseif button.extra then
        button.extra.callback(self)
    end
end

-- Taps with a small margin around the footer's words, so they are easy to hit.
local function hits(rect, pos)
    local m = px(8)
    return pos.x >= rect.x - m and pos.x < rect.x + rect.w + m and pos.y >= rect.y - m and pos.y < rect.y + rect.h + m
end

function ModalBox:onTap(_, ges)
    local pos = ges.pos
    if not self:box():contains(pos) then
        return true -- a tap outside does nothing
    end
    if self.close_rect:contains(pos) then
        return self:onClose()
    end
    for _, button in ipairs(self.buttons) do
        if (button.row and button.rect:contains(pos)) or (not button.row and hits(button.rect, pos)) then
            self:pressButton(button)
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

--- The close mark (and the Back key): always cancel, leaving with nothing changed.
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
    if self.subtitle_widget then self.subtitle_widget:free() end
    self.title_widget, self.subtitle_widget = nil, nil
end

function ModalBox:onCloseWidget()
    self:freeHeader()
    if self.content and self.content.free then self.content:free() end
    if self.on_closed then self.on_closed(self) end
end

return ModalBox
