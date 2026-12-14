--[[--
The toast: a passing message. A solid ink bar with rounded corners (radius 8), 488
wide at x 24 (design units), at least 44 high, growing for up to three lines. At its
left a white disc 20 across holding a mark in ink: a tick for an ordinary message, "!"
for one that stays. Then the text in white, regular 15, from 46 in.

It floats 14 under the top edge of the screen, or 14 under the line of the bar on top
(the reading bars, the library's top bar, a page's bar: any window under it with
`toastTop()`). No shadow, and it never brings the shade or the bars. It comes and goes
on the fast refresh, and when it goes what was under it is restored exactly.

Two kinds:

* A toast that goes away (`stays = false`, the default): gone after `timeout`
  seconds (2 by default). It takes no tap: a tap while it shows goes to whatever is
  under it, and dismisses it on the way (UIManager's `toast` windows).
  `takes_taps = true` makes one keep the tap that dismisses it.
* A toast that stays (`stays = true`): until it is tapped, or until the code that
  showed it closes it ("please wait"). A tap anywhere dismisses it and goes no
  further; `dismissable = false` keeps it up through taps.

`dismiss_callback` runs when a toast closes, however that happens.

Toasts do not stack: a toast asked for while another is showing replaces it in the
same place, so nothing on screen moves; one that stays runs its `dismiss_callback` as
if dismissed. `setText()` redraws a toast in place with new words ("please wait"
whose words change).

@module ui.widget.toast
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local Screen = Device.screen

local px, face = DesignTokens.px, DesignTokens.face
local colour = DesignTokens.colour
local font = DesignTokens.font

-- The toast, as drawn at 536 x 724 (design units), x and y from the bar's corner.
local D = {
    side = 24, gap = 14,          -- from the screen's sides, and under the top edge or a bar's line
    min_h = 44, corner = 8,
    pad_top = 12, pad_bottom = 12,
    disc = { x = 14, top = 12, d = 20 },
    text = { x = 46, right = 18, size = 15, line_h = 18 },
    max_lines = 3,
}
local REFRESH = "fast"

local Toast = InputContainer:extend{
    name = "toast",
    is_toast_message = true,
    text = "",
    stays = false,
    takes_taps = nil,              -- a toast that goes away but keeps the tap that dismisses it
    timeout = nil,                 -- seconds; a toast that goes away defaults to 2
    max_lines = D.max_lines,       -- false: as many lines as the text takes
    dismissable = true,
    dismiss_callback = nil,
    is_infomessage = nil,          -- kept for ui/trapper, as InfoMessage does
    no_refresh_on_close = nil,
    show_delay = nil,              -- painted only after this delay
    flush_events_on_show = false,
    honor_silent_mode = true,
    lang = nil, para_direction_rtl = nil, auto_para_direction = nil,
}
Toast.D = D
Toast.__index = Toast -- so a widget being adopted can take this class as its own

--- The toast showing now, if any: a new one takes its place.
Toast.current = nil

function Toast:init()
    -- UIManager keeps `toast` windows on top and passes every event on past them.
    local holds_taps = self.stays or self.takes_taps or false
    self.toast = not holds_taps
    self.modal = holds_taps or nil
    if holds_taps and self.dismissable then
        if Device:isTouchDevice() then
            self.ges_events.TapClose = { GestureRange:new{ ges = "tap",
                range = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } } }
        end
        if Device:hasKeys() then
            self.key_events.AnyKeyPressed = { { Device.input.group.Any } }
        end
    end
    if not self.stays and not self.timeout then self.timeout = 2 end
    self.min_h = nil
    self:layout()
    if self.show_delay then self.invisible = true end
end

--[[--
The text, laid out at the toast's text width, white on ink. With `max_lines`, a text
longer than that is cut there with an ellipsis.
]]
function Toast.textWidget(text, max_lines, o)
    o = o or {}
    local function make(lines)
        return TextBoxWidget:new{
            text = text, face = face(font.regular, D.text.size),
            width = Screen:getWidth() - 2 * px(D.side) - px(D.text.x) - px(D.text.right),
            fgcolor = colour.paper, bgcolor = colour.ink,
            line_height = D.text.line_h / D.text.size - 1,
            height = lines and lines * px(D.text.line_h) or nil,
            height_overflow_show_ellipsis = lines and true or nil,
            lang = o.lang, para_direction_rtl = o.para_direction_rtl, auto_para_direction = o.auto_para_direction,
        }
    end
    local widget = make()
    if max_lines and #(widget.vertical_string_list or {}) > max_lines then
        widget:free()
        widget = make(max_lines)
    end
    return widget
end

--- How many lines `text` takes in a toast.
function Toast.linesOf(text, o)
    local widget = Toast.textWidget(text, nil, o)
    local n = #(widget.vertical_string_list or {})
    widget:free()
    return n
end

--- Whether `text` fits a toast: three lines or fewer.
function Toast.fits(text, o)
    return Toast.linesOf(text, o) <= D.max_lines
end

--[[--
The screen y a toast floats under: the line of the bar on top, if a window under the
toast has a bar (`toastTop()`), or the top edge of the screen.
]]
function Toast.topEdge(except)
    for w in UIManager:topdown_widgets_iter() do
        if w ~= except and not w.is_toast_message and not w.toast then
            if w.toastTop then return w:toastTop() end
            if w.covers_fullscreen then break end
        end
    end
    return 0
end

function Toast:layout()
    if self.text_widget then self.text_widget:free() end
    self.text_widget = Toast.textWidget(tostring(self.text or ""), self.max_lines, self)
    local lines = math.max(1, #(self.text_widget.vertical_string_list or {}))
    if self.max_lines then lines = math.min(lines, self.max_lines) end
    local h = math.max(px(D.min_h), px(D.pad_top) + lines * px(D.text.line_h) + px(D.pad_bottom))
    -- Redrawn with new words, a toast never shrinks: nothing under it jumps.
    if self.min_h then h = math.max(h, self.min_h) end
    self.min_h = h
    local w = Screen:getWidth() - 2 * px(D.side)
    self.region = Geom:new{ x = px(D.side), y = (self.top or 0) + px(D.gap), w = w, h = h }
    self.dimen = self.region
end

-- A square pen of `t` px stamped along a line, in ink: no grey edges.
local function stroke(bb, x0, y0, x1, y1, t)
    local steps = math.max(math.abs(x1 - x0), math.abs(y1 - y0))
    for i = 0, steps do
        local f = steps == 0 and 0 or i / steps
        bb:paintRect(math.floor(x0 + (x1 - x0) * f + 0.5), math.floor(y0 + (y1 - y0) * f + 0.5), t, t, colour.ink)
    end
end

--- The tick, in a disc 20 across whose corner is at `x`, `y`.
function Toast.paintTick(bb, x, y)
    local t = math.max(1, px(2))
    stroke(bb, x + px(5), y + px(9.5), x + px(8.5), y + px(13), t)
    stroke(bb, x + px(8.5), y + px(13), x + px(14), y + px(6.5), t)
end

--- The "!", in a disc 20 across whose corner is at `x`, `y`.
function Toast.paintBang(bb, x, y)
    local t = math.max(1, px(2))
    local mid = x + math.floor(px(20) / 2) - math.floor(t / 2)
    bb:paintRect(mid, y + px(4.5), t, px(7.5), colour.ink)
    bb:paintRect(mid, y + px(13.5), t, t, colour.ink)
end

function Toast:paintTo(bb)
    if self.invisible then return end
    local r = self.region
    bb:paintRoundedRect(r.x, r.y, r.w, r.h, colour.ink, px(D.corner))
    local d = px(D.disc.d)
    local disc_x, disc_y = r.x + px(D.disc.x), r.y + px(D.disc.top)
    bb:paintCircle(disc_x + math.floor(d / 2), disc_y + math.floor(d / 2), math.floor(d / 2), colour.paper)
    if self.stays then
        Toast.paintBang(bb, disc_x, disc_y)
    else
        Toast.paintTick(bb, disc_x, disc_y)
    end
    self.text_widget:paintTo(bb, r.x + px(D.text.x), r.y + px(D.pad_top))
end

function Toast:getVisibleArea()
    if not self.invisible then return self.region end
end

function Toast:onShow()
    self.closed = nil
    -- Where it floats is decided as it shows: under the bar on top, if there is one.
    self.top = Toast.topEdge(self)
    self:layout()
    -- Toasts do not stack: this one takes the place of the one showing.
    local before = Toast.current
    Toast.current = self
    if before and before ~= self and not before.closed and UIManager:isWidgetShown(before) then
        UIManager:close(before)
    end
    if self.show_delay and self.invisible then
        self._delayed_show_action = function()
            self._delayed_show_action = nil
            self.invisible = false
            UIManager:setDirty(self, REFRESH, self.region)
        end
        UIManager:scheduleIn(self.show_delay, self._delayed_show_action)
    else
        UIManager:setDirty(self, REFRESH, self.region)
    end
    if self.flush_events_on_show then
        Device.input:inhibitInputUntil(true)
    end
    if self.on_shown then self.on_shown(self) end
    if self.timeout then
        self._timeout_func = function()
            self._timeout_func = nil
            UIManager:close(self)
        end
        UIManager:scheduleIn(self.timeout, self._timeout_func)
    end
    return true
end

--[[--
Redraw the toast in place with new words, on the fast refresh. Words set this way are
progress ("Indexing 3 / 40…"), shown whole: it grows if they need more lines, and never
shrinks while it shows, so nothing under it jumps.
]]
function Toast:setText(text)
    self.text = text
    self.max_lines = false
    local before = self.region
    self:layout()
    if self.closed or self.invisible or not UIManager:isWidgetShown(self) then return end
    UIManager:setDirty(self, REFRESH, before:combine(self.region))
end

function Toast:onCloseWidget()
    if self.closed then return end
    self.closed = true
    if Toast.current == self then Toast.current = nil end
    if self._timeout_func then
        UIManager:unschedule(self._timeout_func)
        self._timeout_func = nil
    end
    if self._delayed_show_action then
        UIManager:unschedule(self._delayed_show_action)
        self._delayed_show_action = nil
    end
    if self.dismiss_callback then
        self.dismiss_callback()
        -- ui/trapper brings its message back to life, and needs the callback again.
        if not self.is_infomessage then self.dismiss_callback = nil end
    end
    if self.on_closed then self.on_closed(self) end
    if self.invisible or self.no_refresh_on_close then return end
    UIManager:setDirty(nil, REFRESH, self.region)
end

function Toast:free()
    if self.text_widget then self.text_widget:free() end
    self.text_widget = nil
end

-- A toast that holds taps: a tap anywhere dismisses it, and goes no further.
function Toast:onTapClose()
    UIManager:close(self)
    return true
end
Toast.onAnyKeyPressed = Toast.onTapClose

--- The Back key, and code that sends Close: dismiss it.
function Toast:onClose()
    UIManager:close(self)
    return true
end

-- A toast that goes away: any input dismisses it, and passes on to what is under it.
function Toast:onGesture(ev)
    if self.toast then
        UIManager:close(self)
        return false
    end
    return InputContainer.onGesture(self, ev)
end

function Toast:onKeyPress(key)
    if self.toast then
        UIManager:close(self)
        return false
    end
    return InputContainer.onKeyPress(self, key)
end

function Toast:onKeyRepeat(key)
    if self.toast then
        UIManager:close(self)
        return false
    end
    return InputContainer.onKeyRepeat(self, key)
end

-- Toasts that go away do not stop events, and must not act on these as the base class
-- would (ui/widget/notification does the same).
for _, handler in ipairs({ "onIgnoreTouchInput", "onResume", "onPhysicalKeyboardDisconnected", "onInput" }) do
    Toast[handler] = function(self, ...)
        if self.toast then return true end
        local base = InputContainer[handler]
        if base then return base(self, ...) end
    end
end

return Toast
