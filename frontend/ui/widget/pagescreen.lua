--[[--
A page: a full-screen view that comes from somewhere and says where it goes back to.

Its top bar has a chevron at the left with the name of the place it goes back to
beside it (the two are one control), and the page's title centred on the bar. No
battery and no clock. Under the bar, a 1 px ink line and the bars' shadow (the same
dotted shadow as the reading bars and the library's top bar); the body fills the
rest of the screen.

The body is an object laid out into the page's body rect, with:

* `layout(rect)`, `paintTo(bb)` (under the bar), `paintOver(bb)` (over the bar's
  shadow: a control that must abut the bar), `free()`;
* optionally `onTap(pos)`, `onSwipe(ges)`, `onPan(ges)`, `onPanRelease(ges)`, `onHold(ges)`,
  `onHoldRelease(ges)`, each returning true if it took the gesture.

The body asks for a repaint of part of itself with `page:refresh(rect)`.

A page may have dots at the right end of its bar (`dots`, a function): a tap on them
runs `dots(page, anchor)`, with `anchor` the open control's rect, to open the page's
own menu. `page:setDotsOpen(true)` draws them open (the dotted fill and its border)
while that menu is up. A page with no `dots` draws none, and its title is placed as
before; with them, the title is kept clear of their open control.

    UIManager:show(PageScreen:new{
        title = _("Contents"), back_text = "Frankenstein",
        body = some_body, on_back = function() end,
    })

@module ui.widget.pagescreen
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LibraryPieces = require("ui/widget/librarypieces")
local UIManager = require("ui/uimanager")
local Screen = Device.screen

local px, line, face = DesignTokens.px, DesignTokens.line, DesignTokens.face
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The bar, as drawn at 536 x 724 (design units).
local D = {
    bar_h = 64,
    shadow = { h = 5 },                      -- under the line: DesignTokens.paintBarShadow
    chevron = { x = 17, w = 9, h = 16 },
    back = { x = 44, size = 14, after = 12 }, -- the name of the place it goes back to
    title = { size = 18, gap = 16 },          -- centred; kept this far from the back name
    -- The dots, where a page has them: centred where the reading bars' dots are (508).
    dots = { cell_x = 480, cell_w = 56, icon_w = 18, icon_h = 4 },
}
local PAGE_REFRESH = "ui"

local PageScreen = InputContainer:extend{
    name = "pagescreen",
    title = "",
    back_text = "",
    body = nil,
    on_back = nil,  -- after the page closes from its way back
    dots = nil,     -- optional: function(page, anchor), run on a tap on the dots at the bar's right end
}
PageScreen.D = D

function PageScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:isTouchDevice() then
        for event, ges in pairs({ Tap = "tap", Swipe = "swipe", Pan = "pan", PanRelease = "pan_release",
                                  Hold = "hold", HoldRelease = "hold_release" }) do
            self.ges_events[event] = { GestureRange:new{ ges = ges, range = self.dimen } }
        end
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:layout()
end

function PageScreen:layout()
    self:freeBar()
    local w = self.dimen.w
    self.bar_bottom = px(D.bar_h) + line(1)
    local mid = math.floor(px(D.bar_h) / 2)
    self.chevron = IconWidget:new{ file = "resources/icons/readingbars/chevron.svg",
        width = px(D.chevron.w), height = px(D.chevron.h), alpha = true }
    -- The title, centred on the bar; then the back name, cut first if the two would meet.
    local title_face = face(font.bold, D.title.size)
    local back_x = px(D.back.x)
    local title_max = w - 2 * back_x
    self.dots_cell = nil
    if self.dots then
        -- The dots' tap cell runs the bar's height; the title stays clear of their open control.
        self.dots_cell = Geom:new{ x = px(D.dots.cell_x), y = 0, w = w - px(D.dots.cell_x), h = px(D.bar_h) }
        self.dots_icon = IconWidget:new{ file = "resources/icons/library/dots.svg",
            width = px(D.dots.icon_w), height = px(D.dots.icon_h), alpha = true }
        local open_left = DesignTokens.openControlRect(self.dots_cell).x
        title_max = math.min(title_max, 2 * (open_left - px(D.title.gap)) - w)
    end
    self.title_widget = LibraryPieces.text(self.title or "", title_face, colour.ink, title_max)
    local title_left = math.floor((w - self.title_widget:getWidth()) / 2)
    local back_max = math.max(px(D.back.size), title_left - px(D.title.gap) - back_x)
    self.back_widget = LibraryPieces.text(self.back_text or "", face(font.regular, D.back.size), colour.ink, back_max)
    self.title_x = title_left
    self.back_x = back_x
    self.mid = mid
    -- The way back: the chevron and the name together.
    self.back_cell = Geom:new{ x = 0, y = 0, w = back_x + self.back_widget:getWidth() + px(D.back.after), h = px(D.bar_h) }
    self.body_rect = Geom:new{ x = 0, y = self.bar_bottom, w = w, h = self.dimen.h - self.bar_bottom }
    if self.body then
        self.body.page = self
        self.body:layout(self.body_rect)
    end
end

--- The screen y a toast floats under: the bar's line.
function PageScreen:toastTop()
    return self.bar_bottom
end

-- Paint text so that its middle sits on the bar's middle.
local function paintMiddled(bb, widget, x, mid)
    widget:paintTo(bb, x, mid - math.floor(widget:getSize().h / 2))
end

function PageScreen:paintTo(bb)
    local w = self.dimen.w
    bb:paintRect(0, 0, w, self.dimen.h, colour.paper)
    if self.body then self.body:paintTo(bb) end
    -- The bar, its line and its shadow, over the body.
    bb:paintRect(0, 0, w, px(D.bar_h), colour.paper)
    self.chevron:paintTo(bb, px(D.chevron.x), self.mid - math.floor(px(D.chevron.h) / 2))
    paintMiddled(bb, self.back_widget, self.back_x, self.mid)
    paintMiddled(bb, self.title_widget, self.title_x, self.mid)
    if self.dots_cell then
        if self.dots_open then DesignTokens.paintOpenControl(bb, self.dots_cell) end
        local size = self.dots_icon:getSize()
        self.dots_icon:paintTo(bb, self.dots_cell.x + math.floor((self.dots_cell.w - size.w) / 2),
            self.mid - math.floor(size.h / 2))
    end
    bb:paintRect(0, px(D.bar_h), w, line(1), colour.ink)
    DesignTokens.paintBarShadow(bb, 0, self.bar_bottom, w, px(D.shadow.h))
    if self.body and self.body.paintOver then self.body:paintOver(bb) end
end

--- Repaint part of the page (the bar's shadow is repainted with it), refreshing only `rect`.
function PageScreen:refresh(rect)
    UIManager:setDirty(self, PAGE_REFRESH, rect)
end

function PageScreen:onShow()
    UIManager:setDirty(self, PAGE_REFRESH)
end

--- Draw the dots open (their menu is up) or at rest, refreshing only their open control.
function PageScreen:setDotsOpen(open)
    if not self.dots_cell or (self.dots_open or false) == (open or false) then return end
    self.dots_open = open or nil
    self:refresh(DesignTokens.openControlRect(self.dots_cell))
end

--- Leave the page for the place it came from.
function PageScreen:goBack()
    self:close()
    if self.on_back then self.on_back() end
end

function PageScreen:close()
    if self.closed then return end
    self.closed = true
    UIManager:close(self, PAGE_REFRESH)
end

function PageScreen:onTap(_, ges)
    if self.back_cell:contains(ges.pos) then
        self:goBack()
        return true
    end
    if self.dots_cell and self.dots_cell:contains(ges.pos) then
        -- Lit at the tap, before the menu is built (lean 7).
        self:setDotsOpen(true)
        UIManager:forceRePaint()
        self.dots(self, DesignTokens.openControlRect(self.dots_cell))
        return true
    end
    if ges.pos.y < self.bar_bottom then return true end
    if self.body and self.body.onTap then self.body:onTap(ges.pos) end
    return true
end

-- Other gestures go to the body as they are.
for _, name in ipairs({ "onSwipe", "onPan", "onPanRelease", "onHold", "onHoldRelease" }) do
    PageScreen[name] = function(self, _, ges)
        if self.body and self.body[name] then self.body[name](self.body, ges) end
        return true
    end
end

function PageScreen:onClose()
    self:goBack()
    return true
end

function PageScreen:freeBar()
    for _, field in ipairs({ "chevron", "title_widget", "back_widget", "dots_icon" }) do
        if self[field] then self[field]:free() end
        self[field] = nil
    end
end

function PageScreen:onCloseWidget()
    self:freeBar()
    if self.body and self.body.free then self.body:free() end
end

return PageScreen
