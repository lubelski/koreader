--[[--
A page: a full-screen view that comes from somewhere and says where it goes back to.

Its top bar has a chevron at the left, the name of the place it goes back to small
above the page's title, and the title under it, both lines starting at the same x and
each cut on its own (@{ui.widget.waybackheader}, which a book list's bar draws too).
The chevron and the name are one control. At the right end, every bar's right end
(@{ui.widget.barrightend}, which the library's bar draws too): the dots, a small clock
and a small battery; the clock keeps time while the page is shown. Under the bar, a
1 px ink line and no shadow: a page's bar lies over nothing, like the library's top
bar. The body fills the rest of the screen.

The body is an object laid out into the page's body rect, with:

* `layout(rect)`, `paintTo(bb)` (under the bar), `paintOver(bb)` (painted last: a
  control that must abut the bar), `free()`;
* optionally `onTap(pos)`, `onSwipe(ges)`, `onPan(ges)`, `onPanRelease(ges)`, `onHold(ges)`,
  `onHoldRelease(ges)`, each returning true if it took the gesture.

The body asks for a repaint of part of itself with `page:refresh(rect)`.

Every page has the dots. They open the bar's dots' menu (@{ui.widget.bardotsmenu}):
Light and Search at its head, the same on every page, then the page's own rows,
`dots_items` (an item table, or a function returning one; none: the head alone). The
dots are drawn open from the tap until the menu, or the light popover opened from it,
closes (`setDotsOpen`). The menu is `dots_menu` while it is up. `dots_cell` is the
screen rect the dots are drawn in, what a menu opened from them hangs from.

A page that must open something else from its dots can still give `on_dots(cell)`, run
in place of the menu; it then has no head. Prefer `dots_items`.

A page may have one control of its own on the bar, left of the dots (`bar_control`: `{ id,
icon, icon_w, icon_h, on_tap = function(cell) end }`, as @{ui.widget.barrightend}'s
`page_control`); `setBarControlOpen(open)` draws it as an open control. A page whose
dots' head would only open itself dims that icon (`dots_search = false`).

    UIManager:show(PageScreen:new{
        title = _("Contents"), back_text = "Frankenstein",
        body = some_body, on_back = function() end,
    })

@module ui.widget.pagescreen
]]

local BarRightEnd = require("ui/widget/barrightend")
local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local WayBackHeader = require("ui/widget/waybackheader")
local Screen = Device.screen

local px, line = DesignTokens.px, DesignTokens.line
local colour = DesignTokens.colour

-- The bar, as drawn at 536 x 724 (design units). Its left part, the way back and the
-- title, is the way back header's (`WayBackHeader.D`); its right end, the dots, the
-- clock and the battery, is every bar's (`BarRightEnd.D`).
local D = {
    bar_h = 64,
}
local PAGE_REFRESH = "ui"

local PageScreen = InputContainer:extend{
    name = "pagescreen",
    title = "",
    back_text = "",
    back_home = false, -- the way back goes to Home: a bare chevron, no small line
    body = nil,
    on_back = nil,  -- after the page closes from its way back
    dots_items = nil, -- the rows of the dots' menu under its head: an item table, or a function returning one
    on_dots = nil,  -- function(cell): in place of the dots' menu (no head); prefer `dots_items`
    dots_open = false,
    bar_control = nil, -- one control of the page's own on the bar, left of the dots
    bar_control_open = false,
    dots_search = true, -- false: the head's Search is dimmed (the Search page's own dots)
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
    -- Laid out again while shown, the new bar keeps the clock's time too.
    local ticking = self.right_end ~= nil and self.right_end.clock_tick ~= nil
    self:freeBar()
    local w = self.dimen.w
    self.bar_bottom = px(D.bar_h) + line(1)
    local mid = math.floor(px(D.bar_h) / 2)
    -- The name and the title run to the right end's first control, the dots, less the
    -- gap every bar keeps; the way back stops at the dots.
    self.right_end = BarRightEnd.new{ page_control = self.bar_control }
    self.dots_cell = self.right_end.cells.dots
    local right, stop = self.right_end:titleRight(), self.right_end:stop()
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
    if ticking then self:startClock() end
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
    local active = { dots = self.dots_open }
    if self.bar_control then active[self.bar_control.id] = self.bar_control_open end
    self.right_end:paintTo(bb, active)
    bb:paintRect(0, px(D.bar_h), w, line(1), colour.ink)
    if self.body and self.body.paintOver then self.body:paintOver(bb) end
end

--- Draw the page's dots open (what they opened is up) or at rest, repainting only them.
function PageScreen:setDotsOpen(open)
    if not self.dots_cell or self.dots_open == (open and true or false) then return end
    self.dots_open = open and true or false
    self:refresh(DesignTokens.openControlRect(self.dots_cell))
end

--- The page's own control on the bar (`bar_control`): its cell, or nil.
function PageScreen:barControlCell()
    return self.bar_control and self.right_end and self.right_end.cells[self.bar_control.id] or nil
end

--- Draw the page's own control open (what it opened is up) or at rest, repainting only it.
function PageScreen:setBarControlOpen(open)
    local cell = self:barControlCell()
    if not cell or self.bar_control_open == (open and true or false) then return end
    self.bar_control_open = open and true or false
    self:refresh(DesignTokens.openControlRect(cell))
end

--- The rows the dots' menu holds under its head.
function PageScreen:dotsRows()
    local items = self.dots_items
    if type(items) == "function" then items = items(self) end
    return items or {}
end

--[[--
Open the dots' menu (@{ui.widget.bardotsmenu}): the head, then the page's rows. The
dots light at the tap and stay open while the menu, or the light popover opened from
it, is up.
]]
function PageScreen:openDotsMenu()
    if self.dots_menu then return end
    local search -- nil: the head's own Search
    if self.dots_search == false then search = false end
    self.dots_menu = require("ui/widget/bardotsmenu").show{
        anchor = self.dots_cell,
        items = self:dotsRows(),
        bar_bottom = self.bar_bottom,
        set_open = function(open) self:setDotsOpen(open) end,
        search = search,
        on_menu = function(menu) self.dots_menu = menu end,
        on_close = function() self.dots_menu = nil end,
    }
end

--- Repaint part of the page, refreshing only `rect`. Not shown, there is nothing to repaint.
function PageScreen:refresh(rect)
    if not UIManager:isWidgetShown(self) then return end
    UIManager:setDirty(self, PAGE_REFRESH, rect)
end

--- Whether the page is on screen: the clock keeps time while it is.
function PageScreen:isOnScreen()
    return UIManager:isWidgetShown(self)
end

--- Keep the bar's clock: at each new minute, repaint the clock and the battery.
function PageScreen:startClock()
    if not self.right_end then return end
    self.right_end:startClock(function()
        if self.closed or not self.right_end or not self:isOnScreen() then return false end
        self:refresh(self.right_end:statusRegion())
    end)
end

function PageScreen:onShow()
    UIManager:setDirty(self, PAGE_REFRESH)
    self:startClock()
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
    local control = self:barControlCell()
    if control and control:contains(ges.pos) then
        if self.bar_control.on_tap then self.bar_control.on_tap(control) end
        return true
    end
    if self.dots_cell and self.dots_cell:contains(ges.pos) then
        if self.on_dots then
            self.on_dots(self.dots_cell)
        else
            self:openDotsMenu()
        end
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
    if self.right_end then self.right_end:free() end
    self.right_end = nil
end

function PageScreen:onCloseWidget()
    self:freeBar()
    if self.body and self.body.free then self.body:free() end
end

return PageScreen
