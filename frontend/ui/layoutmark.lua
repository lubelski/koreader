--[[--
The layout mark: what the new interface shows while a book is being laid out again.

After a change to how a reflowable book's text is set (a font, a size, spacing, a
style tweak), KOReader lays out only the current chapter at once ("partial
rerendering"), lays out the rest in the background once nothing has been over the page
for a few seconds (a menu, or the reading bars), and reloads the book after a few
seconds without a touch. Stock
KOReader marks the four steps with an icon in the page's top-left corner
(@{apps.reader.modules.readerflipping}), with no words, and a tap on it does nothing.

With the new interface on (@{ui.unifiedinterface}), the corner shows none of the four
icons. The reading bars show the step's icon instead, in their top bar's second row
(@{ui.widget.readingbarswidget}): one control cell right of developer mode's "DEV"
while that shows, in DEV's place otherwise. It is a control: a tap lights it and opens
a box that says in words where the layout stands (`LayoutMark.box`). With the bars
down nothing marks the page.

What partial rerendering does, and when it steps, is unchanged
(@{apps.reader.modules.readerrolling}). Stock holds the background layout and the
reload back while any window is over the reader, and the bars are a window: so while
the bars are up, the layout does not step on from "only this chapter", and a book
that is ready waits for the bars to close before it reloads.

With the new interface off, the corner icon is stock's.

@module ui.layoutmark
]]

local UnifiedInterface = require("ui/unifiedinterface")
local _ = require("gettext")

local LayoutMark = {
    fail_for_test = nil, -- true: building the box throws, as a fault would
}

-- The four steps that have a mark, by their name in ReaderRolling.RENDERING_STATE,
-- in the order they come.
LayoutMark.STATES = {
    "PARTIALLY_RERENDERED",
    "FULL_RENDERING_IN_BACKGROUND",
    "FULL_RENDERING_READY",
    "RELOADING_DOCUMENT",
}

LayoutMark.TITLE = _("Laying out the book")

-- The box's first paragraph: where the layout stands.
LayoutMark.WORDS = {
    PARTIALLY_RERENDERED = _("Only this chapter is laid out with the new text settings. The rest of the book follows a few seconds after the bars are closed."),
    FULL_RENDERING_IN_BACKGROUND = _("The rest of the book is being laid out in the background."),
    FULL_RENDERING_READY = _("The whole book is laid out. It reloads after a few seconds without a touch, with the bars closed."),
    RELOADING_DOCUMENT = _("Reloading the book."),
}

-- The box's second paragraph, the same in every step.
LayoutMark.CAVEAT = _("Until it reloads, page numbers, the contents and reading progress can be off.")

--- Whether the reading bars show the mark for `ui` (a ReaderUI), in place of the corner.
function LayoutMark.inBars(ui)
    return UnifiedInterface.isEnabled() and ui ~= nil and ui.readingbars ~= nil
end

--[[--
The step `ui`'s book is in, as its name in `LayoutMark.STATES`, or nil when no step
has a mark (laid out in full, about to reload, or not a reflowable book).
]]
function LayoutMark.state(ui)
    local rolling = ui and ui.rolling
    local current = rolling and rolling.rendering_state
    if current == nil then return nil end
    for _, name in ipairs(LayoutMark.STATES) do
        if rolling.RENDERING_STATE[name] == current then return name end
    end
    return nil
end

--- The stock icon's name for a step (the one the corner shows with the new interface off).
function LayoutMark.icon(state)
    -- Required here: the corner's module requires this one.
    return require("apps/reader/modules/readerflipping").rolling_rendering_state_icons[state]
end

-- The box's body: the two paragraphs, one under the other.
local D = { -- design units, as the message boxes' (ui/widget/messagebox)
    design_w = 400,
    pad_x = 24,
    top = 19,
    size = 15, line_h = 18,
    gap = 12, -- between the paragraphs
    after = 22,
}
LayoutMark.D = D

local Body = {}
Body.__index = Body

function Body:build(w)
    if self.built_w == w then return end
    self:free()
    self.built_w = w
    local DesignTokens = require("ui/designtokens")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    self.widgets = {}
    for i, text in ipairs(self.paragraphs) do
        self.widgets[i] = TextBoxWidget:new{
            text = text,
            face = DesignTokens.face(DesignTokens.font.regular, D.size),
            fgcolor = DesignTokens.colour.ink,
            width = w - 2 * DesignTokens.px(D.pad_x),
            line_height = D.line_h / D.size - 1,
        }
    end
end

function Body:height(w)
    self:build(w)
    local px = require("ui/designtokens").px
    local h = px(D.top) + px(D.after)
    for i, widget in ipairs(self.widgets) do
        if i > 1 then h = h + px(D.gap) end
        h = h + widget:getSize().h
    end
    return h
end

function Body:paintTo(bb, x, y, w)
    self:build(w)
    local px = require("ui/designtokens").px
    local top = y + px(D.top)
    for _, widget in ipairs(self.widgets) do
        widget:paintTo(bb, x + px(D.pad_x), top)
        top = top + widget:getSize().h + px(D.gap)
    end
end

function Body:free()
    for _, widget in ipairs(self.widgets or {}) do widget:free() end
    self.widgets = nil
    self.built_w = nil
end

--[[--
The box for `state` (a name in `LayoutMark.STATES`): a box that only shows something,
so a title bar with the close mark and no footer. It says the step it was made in, and
does not follow the layout on. Returns a ModalBox, not yet shown.
]]
function LayoutMark.box(state, o)
    if LayoutMark.fail_for_test then error("made to fail by a test") end
    local words = assert(LayoutMark.WORDS[state], "no layout step called " .. tostring(state))
    local ModalBox = require("ui/widget/modalbox")
    o = o or {}
    return ModalBox:new{
        name = "layoutmarkbox",
        title = LayoutMark.TITLE,
        content = setmetatable({ paragraphs = { words, LayoutMark.CAVEAT } }, Body),
        design_w = D.design_w,
        footer = false,
        layout_state = state,
        on_closed = o.on_closed,
    }
end

return LayoutMark
