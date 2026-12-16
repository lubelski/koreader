--[[--
A page: a full-screen view that comes from somewhere and says where it goes back to.

Its top bar has a chevron at the left, the name of the place it goes back to small
above the page's title, and the title under it, both lines starting at the same x and
each cut on its own (@{ui.widget.waybackheader}, which a book list's bar draws too).
The chevron and the name are one control. No battery and no clock. Under the bar, a
1 px ink line and no shadow: a page's bar lies over nothing, like the library's top
bar. The body fills the rest of the screen.

The body is an object laid out into the page's body rect, with:

* `layout(rect)`, `paintTo(bb)` (under the bar), `paintOver(bb)` (painted last: a
  control that must abut the bar), `free()`;
* optionally `onTap(pos)`, `onSwipe(ges)`, `onPan(ges)`, `onPanRelease(ges)`, `onHold(ges)`,
  `onHoldRelease(ges)`, each returning true if it took the gesture.

The body asks for a repaint of part of itself with `page:refresh(rect)`.

Optionally, the page's own dots at the bar's right end, for the page's actions:
`on_dots(cell)` runs on a tap on them, with the screen rect they are drawn in (what a
menu they open hangs from). While what they opened is up, `setDotsOpen(true)` draws
them as an open control. A page without `on_dots` has no dots, and its lines run to
the bar's right margin.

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
local UIManager = require("ui/uimanager")
local WayBackHeader = require("ui/widget/waybackheader")
local Screen = Device.screen

local px, line = DesignTokens.px, DesignTokens.line
local colour = DesignTokens.colour

-- The bar, as drawn at 536 x 724 (design units). Its left part, the way back and the
-- title, is the way back header's (`WayBackHeader.D`).
local D = {
    bar_h = 64,
    right = 516,  -- without dots, the lines run to here: the house's right margin
    -- The page's own dots (with `on_dots`): centred where the book list's strip has its
    -- dots, the tap target 44 by 40, the mark 18 by 4 in ink.
    dots = { cx = 508, w = 44, h = 40, icon_w = 18, icon_h = 4 },
}
local PAGE_REFRESH = "ui"

local PageScreen = InputContainer:extend{
    name = "pagescreen",
    title = "",
    back_text = "",
    back_home = false, -- the way back goes to Home: a bare chevron, no small line
    body = nil,
    on_back = nil,  -- after the page closes from its way back
    on_dots = nil,  -- function(cell): the page's own dots, at the bar's right end
    dots_open = false,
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
    -- The name and the title run to the right end's first control, less the gap the
    -- library's bar keeps; without dots, to the right margin.
    local right, stop = px(D.right), w
    self.dots_cell = nil
    if self.on_dots then
        local d = D.dots
        self.dots_cell = Geom:new{ x = px(d.cx - d.w / 2), y = mid - math.floor(px(d.h) / 2), w = px(d.w), h = px(d.h) }
        self.dots_icon = self.dots_icon or IconWidget:new{ file = "resources/icons/library/dots.svg",
            width = px(d.icon_w), height = px(d.icon_h), alpha = true }
        stop = self.dots_cell.x
        right = stop - px(WayBackHeader.D.gap)
    end
    self.header = WayBackHeader.new{ title = self.title, back_text = self.back_text, back_home = self.back_home,
        right = right, stop = stop }
    -- Kept under their names: the title, the name and where they start.
    self.chevron, self.title_widget, self.back_widget = self.header.chevron, self.header.title_widget, self.header.back_widget
    self.title_x, self.back_x = self.header.x, self.header.x
    self.mid = mid
    -- The way back: the chevron and the name together, the bar's full height.
    self.back_cell = self.header.back_cell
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

function PageScreen:paintTo(bb)
    local w = self.dimen.w
    bb:paintRect(0, 0, w, self.dimen.h, colour.paper)
    if self.body then self.body:paintTo(bb) end
    -- The bar and its line, over the body.
    bb:paintRect(0, 0, w, px(D.bar_h), colour.paper)
    self.header:paintTo(bb)
    if self.dots_cell then
        if self.dots_open then DesignTokens.paintOpenControl(bb, self.dots_cell) end
        local size = self.dots_icon:getSize()
        self.dots_icon:paintTo(bb, self.dots_cell.x + math.floor((self.dots_cell.w - size.w) / 2),
            self.dots_cell.y + math.floor((self.dots_cell.h - size.h) / 2))
    end
    bb:paintRect(0, px(D.bar_h), w, line(1), colour.ink)
    if self.body and self.body.paintOver then self.body:paintOver(bb) end
end

--- Draw the page's dots open (what they opened is up) or at rest, repainting only them.
function PageScreen:setDotsOpen(open)
    if not self.dots_cell or self.dots_open == (open and true or false) then return end
    self.dots_open = open and true or false
    self:refresh(DesignTokens.openControlRect(self.dots_cell))
end

--- Repaint part of the page, refreshing only `rect`.
function PageScreen:refresh(rect)
    UIManager:setDirty(self, PAGE_REFRESH, rect)
end

function PageScreen:onShow()
    UIManager:setDirty(self, PAGE_REFRESH)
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
        self.on_dots(self.dots_cell)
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
    if self.header then self.header:free() end
    self.header, self.chevron, self.title_widget, self.back_widget = nil, nil, nil, nil
    if self.dots_icon then self.dots_icon:free() end
    self.dots_icon = nil
end

function PageScreen:onCloseWidget()
    self:freeBar()
    if self.body and self.body.free then self.body:free() end
end

return PageScreen
