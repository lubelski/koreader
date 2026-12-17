--[[--
The reading bars: a quiet top bar and bottom bar drawn over the page.

The page under the bars is never touched: this widget paints only the two bars
(and their shadows), so the page does not move or reflow when they come and go.

Every size here is the design's number, drawn at 536 x 724 (half a Kobo Clara BW),
passed through `px()`, which doubles it on the Clara BW and scales it the same
way the rest of KOReader scales on other screens.
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local DeveloperMode = require("ui/developermode")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LayoutMark = require("ui/layoutmark")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("gettext")
local Screen = Device.screen

-- The e-ink refresh mode used to show, hide and update the bars.
-- One place to change it while tuning on the device.
local REFRESH_MODE = "ui"

local INK = DesignTokens.colour.ink
local PAPER = DesignTokens.colour.paper
local ACTIVE_FILL = DesignTokens.colour.active
local VALUE_GREY = DesignTokens.colour.value
local DISABLED_GREY = DesignTokens.colour.disabled

local px, line, face, baselineOf = DesignTokens.px, DesignTokens.line, DesignTokens.face, DesignTokens.baselineOf
local fromRight = DesignTokens.fromRight

local FONT_REGULAR = DesignTokens.font.regular
local FONT_BOLD = DesignTokens.font.bold

-- Width of a text, for reserving room.
local function widthOf(text, text_face)
    local widget = TextWidget:new{ text = text, face = text_face, padding = 0 }
    local w = widget:getWidth()
    widget:free()
    return w
end

-- The design, as drawn at 536 x 724. An x is from the screen's left edge, or `fromRight`
-- from its right edge; the rule and the meter run between the two. The top bar's y is from
-- the screen's top; the bottom bar's (below) is held to the screen's bottom edge.
local D = {
    top_h = 112, top_shadow = 0,
    bottom_h = 96, bottom_shadow = 0,
    chevron = { x = 17, y = 48, w = 9, h = 16 },
    back_cell_w = 46,
    cover = { x = 46, y = 10, w = 64, h = 92, border = 2 },
    text_x = 124,
    title = { size = 18, baseline = baselineOf(12, 18) },
    author = { size = 12, baseline = baselineOf(37, 12) },
    clock = { size = 14, baseline = baselineOf(15, 14), right = fromRight(16) },
    battery = { right = fromRight(79), y = 16, w = 30, h = 15, border = 2, corner = 3,
                nub_w = 3, nub_h = 7, fill_inset = 4, fill_h = 7, gap_to_clock = 8 },
    rule = { y = 58, right = fromRight(16), h = 0.5 },
    controls = { cell_w = 56, top = 59 }, -- an open control in a cell: DesignTokens.paintOpenControl
    aa = { size = 21, baseline = baselineOf(71, 21) },
    -- Developer mode's mark: row 2, at the text column, on Aa's baseline. A control: its
    -- cell is centred on it, the width of the other controls' cells.
    dev = { size = 11 },
    -- The layout mark (ui/layoutmark): stock's icon for the step, at the sun's size, in a
    -- cell of its own: one cell right of DEV's while DEV shows, DEV's cell otherwise.
    layout_mark = { w = 24, h = 24 },
    sun = { w = 24, h = 24 },
    dots = { w = 18, h = 4 },
    -- Bottom bar: y as drawn on the 724 tall canvas, held to the screen's bottom edge
    -- (`bottom_y`), so it ends where the screen ends.
    -- The contents mark's left edge lines up with the meter's left end (both 24).
    contents = { x = 24, y = 649, w = 20, h = 14, cell_w = 56 },
    -- After a jump: "‹ Back to page N" in the chapter line's place, as an active control.
    way_back = { x = 56, y = 640, h = 40, min_w = 250, pad = 14, size = 15, corner = 8 },
    chapter = { x = 66, size = 15, baseline = baselineOf(647, 15) },
    pages = { right = fromRight(24), size = 13, baseline = baselineOf(649, 13), gap = 16 },
    meter = { left = 24, right = fromRight(24), track_y = 698, track_h = 0.5, fill_y = 697, fill_h = 2,
              mark_y = 695, mark_h = 6, chapter_w = 1, here_w = 4 },
    design_h = DesignTokens.canvas.h,
}

local ReadingBars = InputContainer:extend{
    name = "readingbars",
    ui = nil,          -- ReaderUI
    icons_dir = nil,   -- the plugin's icons folder
    cover_bb = nil,    -- the book cover, owned by the caller
    waiting = nil,     -- while a book opens or closes (see ui/bookwait): true
    wait_position = nil, -- then, the book's place if known: { page, total, chapter, ticks }
    way_back_page = nil, -- a function: the page the way back returns to, or nil
    actions = nil,     -- { back, text, light, menu, contents, dev, layout, dismiss, page_tap, way_back }
}

function ReadingBars:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.active = {} -- control name -> the widget it opened, while that is shown
    self.pressed = {} -- control name -> true from its tap until what it opens is shown

    if Device:isTouchDevice() then
        self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = self.dimen } }
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end

    self:layout()
end

-- Where everything goes. The parts that change (clock, battery, page count)
-- get fixed room here, so that nothing else moves when they change.
function ReadingBars:layout()
    local sw, sh = self.dimen.w, self.dimen.h
    local bottom_origin = sh - px(D.design_h) -- design y -> screen y for the bottom bar
    self.bottom_y = function(v) return bottom_origin + px(v) end

    self.top_h = px(D.top_h)
    self.top_line = line(1)
    self.top_region = Geom:new{ x = 0, y = 0, w = sw, h = self.top_h + self.top_line + px(D.top_shadow) }
    self.bottom_h = px(D.bottom_h)
    self.bottom_line = line(1)
    local bottom_top = sh - self.bottom_h - self.bottom_line - px(D.bottom_shadow)
    self.bottom_region = Geom:new{ x = 0, y = bottom_top, w = sw, h = sh - bottom_top }

    -- Clock: right-aligned, with room for its widest value.
    self.clock_face = face(FONT_BOLD, D.clock.size)
    self.clock_room = widthOf(DesignTokens.twelveHourClock() and "00:00pm" or "00:00", self.clock_face)
    self.clock_right = px(D.clock.right)

    -- Battery sits left of the clock's room, never moving.
    local b = D.battery
    local battery_right = math.min(px(b.right), self.clock_right - self.clock_room - px(b.gap_to_clock))
    self.battery = Geom:new{ x = battery_right - px(b.w + b.nub_w), y = px(b.y), w = px(b.w), h = px(b.h) }

    -- Second row: three cells, right-aligned to the screen edge.
    local c = D.controls
    local cell_w = px(c.cell_w)
    local row_top, row_bottom = px(c.top), self.top_h
    self.cells = {}
    for i, name in ipairs({ "text", "light", "menu" }) do
        self.cells[name] = Geom:new{ x = sw - (4 - i) * cell_w, y = row_top, w = cell_w, h = row_bottom - row_top }
    end
    self.cells.back = Geom:new{ x = 0, y = 0, w = px(D.back_cell_w), h = self.top_h }
    self.cells.contents = Geom:new{ x = 0, y = self.bottom_y(D.design_h - D.bottom_h),
        w = px(D.contents.cell_w), h = self.bottom_y(D.meter.mark_y) - self.bottom_y(D.design_h - D.bottom_h) }
    -- The chapter line: everything right of the contents mark, above the meter, left of
    -- the page count's room. Its own room, so the way back can come and go alone.
    self.chapter_region = Geom:new{ x = self.cells.contents.w, y = self.cells.contents.y,
        w = 0, h = self.cells.contents.h } -- the width is set with the page count's room

    -- Title and author run from the text column to just short of the battery.
    self.text_x = px(D.text_x)
    self.text_max_w = self.battery.x - px(12) - self.text_x

    -- Developer mode's mark, and its cell (tapped only while the mark shows).
    if self.dev_widget then self.dev_widget:free() end
    self.dev_widget = TextWidget:new{ text = DeveloperMode.MARK, face = face(FONT_BOLD, D.dev.size), fgcolor = INK, padding = 0 }
    local mark_centre = self.text_x + math.floor(self.dev_widget:getWidth() / 2)
    self.cells.dev = Geom:new{ x = mark_centre - math.floor(cell_w / 2), y = row_top, w = cell_w, h = row_bottom - row_top }
    self:layoutMarkCell()

    -- Page count: right-aligned, with room for the widest "current / total".
    self.pages_face = face(FONT_REGULAR, D.pages.size)
    self.pages_right = px(D.pages.right)

    local function icon(file, w, h)
        return IconWidget:new{ file = self.icons_dir .. "/" .. file, width = px(w), height = px(h), alpha = true }
    end
    self.icon_chevron = icon("chevron.svg", D.chevron.w, D.chevron.h)
    self.icon_sun = icon("sun.svg", D.sun.w, D.sun.h)
    self.icon_dots = icon("dots.svg", D.dots.w, D.dots.h)
    self.icon_contents = icon("contents.svg", D.contents.w, D.contents.h)
    self.aa_widget = TextWidget:new{ text = "Aa", face = face(FONT_BOLD, D.aa.size), fgcolor = INK, padding = 0 }

    self:makeCover()
    self:update()
end

function ReadingBars:makeCover()
    local cv = D.cover
    local inner_w, inner_h = px(cv.w) - 2 * px(cv.border), px(cv.h) - 2 * px(cv.border)
    if self.cover_bb then
        -- Fill the box, cropping what overflows, centred.
        local iw, ih = self.cover_bb:getWidth(), self.cover_bb:getHeight()
        self.cover_widget = ImageWidget:new{
            image = self.cover_bb,
            image_disposable = false,
            width = inner_w,
            height = inner_h,
            scale_factor = math.max(inner_w / iw, inner_h / ih),
        }
    else
        -- No cover in the book: a grey card with the title on it.
        local title = self.ui.doc_props and self.ui.doc_props.display_title or ""
        local TextBoxWidget = require("ui/widget/textboxwidget")
        self.cover_widget = TextBoxWidget:new{
            text = title:upper(),
            face = face(FONT_BOLD, 9),
            width = inner_w - 2 * px(4),
            alignment = "center",
            fgcolor = INK,
            bgcolor = ACTIVE_FILL,
            height = inner_h - 2 * px(4),
            height_adjust = true,
            height_overflow_show_ellipsis = true,
        }
    end
end

-- Read what the bars show from the book and the device.
function ReadingBars:update()
    local props = self.ui.doc_props or {}
    local authors = props.authors and props.authors:gsub("\n", ", ") or ""
    self:setText("title_widget", props.display_title or "", face(FONT_BOLD, D.title.size), INK, self.text_max_w)
    self:setText("author_widget", authors, face(FONT_REGULAR, D.author.size), VALUE_GREY, self.text_max_w)

    local page, total, chapter, ticks
    if self.waiting then
        -- The book is not open (see ui/bookwait): its place as last saved, if known,
        -- held still; else an empty track and no numbers.
        local where = self.wait_position
        self.unknown_place = where == nil
        if where then
            page, total, chapter, ticks = where.page, where.total, where.chapter, where.ticks
        else
            page, total = 1, 1
        end
    else
        self.unknown_place = false
        local doc = self.ui.document
        page = self.ui:getCurrentPage() or 1
        total = doc:getPageCount() or 1
        chapter = self.ui.toc and self.ui.toc:getTocTitleByPage(page) or ""
        ticks = self.ui.toc and self.ui.toc:getTocTicksFlattened()
    end
    self.page, self.total = page, total
    local pages_text = self.unknown_place and "" or string.format("%d / %d", page, total)
    -- Same digit count as the total, all zeros: Noto Sans digits share one width.
    local widest = string.format("%s / %d", string.rep("0", #tostring(total)), total)
    local pages_room = widthOf(widest, self.pages_face)
    self:setText("pages_widget", pages_text, self.pages_face, INK)

    local chapter_x = px(D.chapter.x)
    local chapter_right = self.pages_right - pages_room - px(D.pages.gap)
    local chapter_max = chapter_right - chapter_x
    self.chapter_region.w = chapter_right - self.chapter_region.x
    self:setText("chapter_widget", chapter or "", face(FONT_BOLD, D.chapter.size), INK, chapter_max)

    -- The way back, after a jump, in the chapter line's place.
    local back_page = not self.waiting and self.way_back_page and self.way_back_page()
    self.way_back_rect = nil
    if back_page then
        local wb = D.way_back
        self:setText("way_back_widget", "‹ " .. T(_("Back to page %1"), back_page),
            face(FONT_BOLD, wb.size), INK, chapter_right - px(wb.x) - 2 * px(wb.pad))
        local w = math.min(math.max(px(wb.min_w), self.way_back_widget:getWidth() + 2 * px(wb.pad)),
            chapter_right - px(wb.x))
        self.way_back_rect = Geom:new{ x = px(wb.x), y = self.bottom_y(wb.y), w = w, h = px(wb.h) }
    end

    self.ticks = ticks or {}
    self:updateStatus()
end

-- The parts that change with time.
function ReadingBars:updateStatus()
    self:setText("clock_widget", DesignTokens.clockText(), self.clock_face, INK)
    local powerd = Device:getPowerDevice()
    self.battery_level = Device:hasBattery() and powerd:getCapacity() or nil
end

function ReadingBars:setText(field, text, text_face, color, max_width)
    if self[field] then self[field]:free() end
    self[field] = TextWidget:new{
        text = text, face = text_face, fgcolor = color, max_width = max_width, padding = 0,
    }
end

-- Fraction along the meter for a page, first page at the start, last at the end.
function ReadingBars:fractionOf(page)
    if self.total <= 1 then return 0 end
    return math.max(0, math.min(1, (page - 1) / (self.total - 1)))
end

local paintShadow = DesignTokens.paintBarShadow

local function paintTextAtBaseline(bb, widget, x, baseline_y)
    widget:paintTo(bb, x, baseline_y - widget:getBaseline())
end

local function paintCentered(bb, widget, cell)
    local size = widget:getSize()
    widget:paintTo(bb, cell.x + math.floor((cell.w - size.w) / 2), cell.y + math.floor((cell.h - size.h) / 2))
end

function ReadingBars:isActive(name)
    if self.pressed[name] then return true end
    local w = self.active[name]
    return w ~= nil and UIManager:isWidgetShown(w)
end

-- An open control (DesignTokens.paintOpenControl) under its mark. Black and white only,
-- so the panel can draw it with its fast refresh, the moment it is tapped.
function ReadingBars:paintActive(bb, name)
    if not self:isActive(name) then return end
    DesignTokens.paintOpenControl(bb, self.cells[name])
end

function ReadingBars:paintTop(bb)
    local sw = self.dimen.w
    bb:paintRect(0, 0, sw, self.top_h, PAPER)
    bb:paintRect(0, self.top_h, sw, self.top_line, INK)
    paintShadow(bb, 0, self.top_h + self.top_line, sw, px(D.top_shadow))

    -- Way out.
    self.icon_chevron:paintTo(bb, px(D.chevron.x), px(D.chevron.y))

    -- Cover, spanning both rows.
    local cv = D.cover
    local cx, cy, cw, ch, cb = px(cv.x), px(cv.y), px(cv.w), px(cv.h), px(cv.border)
    if not self.cover_bb then bb:paintRect(cx, cy, cw, ch, ACTIVE_FILL) end
    local inner = Geom:new{ x = cx + cb, y = cy + cb, w = cw - 2 * cb, h = ch - 2 * cb }
    if self.cover_bb then
        self.cover_widget:paintTo(bb, inner.x, inner.y)
    else
        paintCentered(bb, self.cover_widget, inner)
    end
    bb:paintBorder(cx, cy, cw, ch, cb, INK)

    -- Row 1: title and author, then battery and clock.
    paintTextAtBaseline(bb, self.title_widget, self.text_x, px(D.title.baseline))
    paintTextAtBaseline(bb, self.author_widget, self.text_x, px(D.author.baseline))
    paintTextAtBaseline(bb, self.clock_widget, self.clock_right - self.clock_widget:getWidth(), px(D.clock.baseline))
    self:paintBattery(bb)

    -- The rule between the rows.
    bb:paintRect(self.text_x, px(D.rule.y), px(D.rule.right) - self.text_x, line(D.rule.h), INK)

    -- Row 2: Aa, sun, dots.
    for _, name in ipairs({ "text", "light", "menu" }) do self:paintActive(bb, name) end
    local aa = self.cells.text
    paintTextAtBaseline(bb, self.aa_widget, aa.x + math.floor((aa.w - self.aa_widget:getWidth()) / 2), px(D.aa.baseline))
    self.icon_sun.dim = not Device:hasFrontlight() or nil
    paintCentered(bb, self.icon_sun, self.cells.light)
    paintCentered(bb, self.icon_dots, self.cells.menu)

    -- Developer mode's mark, in row 2's empty left part: nothing else moves for it.
    if self:showsMark() then
        self:paintActive(bb, "dev")
        paintTextAtBaseline(bb, self.dev_widget, self.text_x, px(D.aa.baseline))
    end

    -- The layout mark, while the book is being laid out again (ui/layoutmark).
    self:paintLayoutMark(bb)
end

--[[--
The step of the layout the mark stands for (a name in `LayoutMark.STATES`), or nil:
no mark, and its cell takes no taps.
]]
function ReadingBars:layoutState()
    if self.waiting or not self.ui then return nil end
    local ok, state = pcall(LayoutMark.state, self.ui)
    return ok and state or nil
end

--- The layout mark's cell, worked out again (DEV may have come or gone): also `cells.layout`.
function ReadingBars:layoutMarkCell()
    local dev = self.cells.dev
    local x = dev.x
    if self:showsMark() then x = dev.x + dev.w end
    self.cells.layout = Geom:new{ x = x, y = dev.y, w = dev.w, h = dev.h }
    return self.cells.layout
end

function ReadingBars:layoutMarkIcon(state)
    self.layout_icons = self.layout_icons or {}
    if not self.layout_icons[state] then
        self.layout_icons[state] = IconWidget:new{ icon = LayoutMark.icon(state),
            width = px(D.layout_mark.w), height = px(D.layout_mark.h), alpha = true }
    end
    return self.layout_icons[state]
end

function ReadingBars:paintLayoutMark(bb)
    local state = self:layoutState()
    if not state then return end
    local cell = self:layoutMarkCell()
    self:paintActive(bb, "layout")
    paintCentered(bb, self:layoutMarkIcon(state), cell)
end

--- The layout stepped on: repaint the mark's cell, and nothing else.
function ReadingBars:refreshLayoutMark()
    self:refreshCell("layout", REFRESH_MODE)
end

function ReadingBars:paintBattery(bb)
    local b = D.battery
    local r = self.battery
    local color = self.battery_level and INK or DISABLED_GREY
    bb:paintBorder(r.x, r.y, r.w, r.h, px(b.border), color, px(b.corner))
    local nub_h = px(b.nub_h)
    bb:paintRect(r.x + r.w, r.y + math.floor((r.h - nub_h) / 2), px(b.nub_w), nub_h, color)
    if self.battery_level then
        local inset = px(b.fill_inset)
        local full_w = r.w - 2 * inset
        local fill_w = math.floor(full_w * math.max(0, math.min(100, self.battery_level)) / 100 + 0.5)
        local fill_h = px(b.fill_h)
        if fill_w > 0 then
            bb:paintRect(r.x + inset, r.y + math.floor((r.h - fill_h) / 2), fill_w, fill_h, INK)
        end
    end
end

function ReadingBars:paintBottom(bb)
    local sw, sh = self.dimen.w, self.dimen.h
    local y = self.bottom_y
    local bar_top = sh - self.bottom_h
    paintShadow(bb, 0, self.bottom_region.y, sw, px(D.bottom_shadow), true)
    bb:paintRect(0, bar_top - self.bottom_line, sw, self.bottom_line, INK)
    bb:paintRect(0, bar_top, sw, self.bottom_h, PAPER)

    self:paintActive(bb, "contents")
    local cell = self.cells.contents
    self.icon_contents:paintTo(bb, px(D.contents.x),
        cell.y + math.floor((cell.h - self.icon_contents:getSize().h) / 2))
    local wb = self.way_back_rect
    if wb then
        bb:paintRoundedRect(wb.x, wb.y, wb.w, wb.h, ACTIVE_FILL, px(D.way_back.corner))
        bb:paintBorder(wb.x, wb.y, wb.w, wb.h, line(1), INK, px(D.way_back.corner))
        local text = self.way_back_widget
        text:paintTo(bb, wb.x + px(D.way_back.pad), wb.y + math.floor((wb.h - text:getSize().h) / 2))
    else
        paintTextAtBaseline(bb, self.chapter_widget, px(D.chapter.x), y(D.chapter.baseline))
    end
    paintTextAtBaseline(bb, self.pages_widget, self.pages_right - self.pages_widget:getWidth(), y(D.pages.baseline))

    -- Progress meter: track, fill to here, chapter starts, here.
    local m = D.meter
    local left, right = px(m.left), px(m.right)
    local span = right - left
    bb:paintRect(left, y(m.track_y), span, line(m.track_h), INK)
    if self.unknown_place then return end -- an empty track while the book opens
    local here = left + math.floor(span * self:fractionOf(self.page) + 0.5)
    bb:paintRect(left, y(m.fill_y), here - left, px(m.fill_h), INK)
    local mark_y, mark_h = y(m.mark_y), px(m.mark_h)
    local chapter_w = line(m.chapter_w)
    for _, page in ipairs(self.ticks) do
        local tx = left + math.floor(span * self:fractionOf(page) + 0.5)
        bb:paintRect(tx, mark_y, chapter_w, mark_h, INK)
    end
    local here_w = px(m.here_w)
    bb:paintRect(here - math.floor(here_w / 2), mark_y, here_w, mark_h, INK)
end

-- The page between the bars, which a tap on now only puts the bars away.
function ReadingBars:pageRegion()
    local top = self.top_region.y + self.top_region.h
    return Geom:new{ x = 0, y = top, w = self.dimen.w, h = self.bottom_region.y - top }
end

-- While the bars are up the whole page is dimmed a little: a sparse, even lattice
-- of black dots, one pixel in eight. It says the page is set back, in place of a
-- shadow under each bar. The same shade a box brings (DesignTokens.paintShade).
function ReadingBars:paintScrim(bb)
    local r = self:pageRegion()
    DesignTokens.paintShade(bb, r.x, r.y, r.w, r.h)
end

--- The screen y a toast floats under while the bars are up: the top bar's line.
function ReadingBars:toastTop()
    return self.top_h + self.top_line
end

function ReadingBars:paintTo(bb, x, y)
    -- The bars, and the dimming of the page between them. The page itself is left
    -- as it is: nothing on it moves.
    if not self.waiting then self:paintScrim(bb) end
    self:paintTop(bb)
    self:paintBottom(bb)
end

-- Where popovers and layers opened from the bars may go: between the bars, 11 below
-- the top bar's line and 13 above the bottom bar's, 12 in from each side (design).
function ReadingBars:layerBounds()
    local top = self.top_h + self.top_line + px(11)
    local bottom = self.dimen.h - self.bottom_h - self.bottom_line - px(13)
    return Geom:new{ x = px(12), y = top, w = self.dimen.w - 2 * px(12), h = bottom - top }
end

-- Ask for a screen refresh of the bars only, never the page between them.
function ReadingBars:refreshBars(widget)
    UIManager:setDirty(widget, REFRESH_MODE, self.top_region, self.cover_bb ~= nil)
    UIManager:setDirty(widget, REFRESH_MODE, self.bottom_region)
    if not self.waiting then UIManager:setDirty(widget, "fast", self:pageRegion()) end
end

function ReadingBars:refreshCell(name, mode)
    -- "all": the bars' shadows darken what is under them, so what is under them
    -- is repainted first, or a repaint of the bars alone would darken it twice.
    -- "fast": a control is black and white, lit or not.
    if name == "layout" then self:layoutMarkCell() end
    UIManager:setDirty("all", mode or "fast", self.cells[name])
end

-- A control was tapped: light it at once, before what it opens is built and drawn.
function ReadingBars:press(name)
    self.pressed[name] = true
    self:refreshCell(name)
    -- MENU DRAWING TRIAL: under "Trigger with the menu", lit with what it opens, not ahead.
    if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
end

-- The tap opened nothing after all.
function ReadingBars:unpress(name)
    if not self.pressed[name] then return end
    self.pressed[name] = nil
    self:refreshCell(name)
end

function ReadingBars:onShow()
    self:refreshBars(self)
    self:scheduleClock()
end

function ReadingBars:scheduleClock()
    UIManager:unschedule(self.clock_tick)
    self.clock_tick = self.clock_tick or function()
        self:updateStatus()
        -- Clock and battery only; they keep their room, so nothing else moves.
        local r = self.battery
        UIManager:setDirty("all", REFRESH_MODE, Geom:new{ x = r.x, y = 0, w = self.dimen.w - r.x, h = px(D.rule.y) })
        self:scheduleClock()
    end
    -- On the next minute.
    UIManager:scheduleIn(61 - tonumber(os.date("%S")), self.clock_tick)
end

function ReadingBars:onCloseWidget()
    UIManager:unschedule(self.clock_tick)
    for _, field in ipairs({ "title_widget", "author_widget", "clock_widget", "pages_widget",
                             "chapter_widget", "way_back_widget", "aa_widget", "cover_widget", "dev_widget" }) do
        if self[field] then self[field]:free() end
    end
    for _, icon in pairs(self.layout_icons or {}) do icon:free() end
    self.layout_icons = nil
end

-- Refresh what the bars say, after the page moved under them.
function ReadingBars:onPageMoved()
    self:update()
    UIManager:setDirty("all", REFRESH_MODE, self.bottom_region)
end

-- Refresh the chapter line alone, as the way back comes or goes on the same page.
function ReadingBars:refreshChapterLine()
    self:update()
    UIManager:setDirty("all", REFRESH_MODE, self.chapter_region)
end

-- Developer mode's mark shows (and is a control) only while developer mode is on.
function ReadingBars:showsMark()
    return DeveloperMode.mark() ~= nil
end

function ReadingBars:hit(name, pos)
    if name == "dev" and not self:showsMark() then return false end
    if name == "layout" then
        if not self:layoutState() then return false end
        self:layoutMarkCell()
    end
    local cell = self.cells[name]
    return cell ~= nil and cell:contains(pos)
end

function ReadingBars:onTap(_, ges)
    local pos = ges.pos
    if self.way_back_rect and self.way_back_rect:contains(pos) then
        self.actions.way_back()
        return true
    end
    for _, name in ipairs({ "back", "dev", "layout", "text", "light", "menu", "contents" }) do
        if self:hit(name, pos) and self.actions[name] then
            if name == "light" and not Device:hasFrontlight() then return true end
            self.actions[name](name)
            return true
        end
    end
    if pos.y < self.top_h + self.top_line or pos.y >= self.dimen.h - self.bottom_h - self.bottom_line then
        return true -- on a bar, but not on a control
    end
    -- On the page: a rail turns the page under the bars; elsewhere L1 goes away.
    if self.actions.page_tap and self.actions.page_tap(pos) then return true end
    self.actions.dismiss()
    return true
end

function ReadingBars:onClose()
    self.actions.dismiss()
    return true
end

-- A tap that closed the menu of control `from`. On another control: open that one
-- now. On the page, the shade: put the bars away too, back to the book in one tap.
function ReadingBars:tapOtherControl(from, pos)
    if self:pageRegion():contains(pos) then
        UIManager:nextTick(function()
            if UIManager:isWidgetShown(self) then self.actions.dismiss() end
        end)
        return true
    end
    for _, name in ipairs({ "dev", "layout", "text", "light", "menu", "contents" }) do
        if name ~= from and self:hit(name, pos) and self.actions[name] then
            if name == "light" and not Device:hasFrontlight() then return true end
            UIManager:nextTick(function()
                if UIManager:isWidgetShown(self) then self.actions[name](name) end
            end)
            return true
        end
    end
    return false
end

-- Mark a control as having its screen open; repaint that control when it closes.
function ReadingBars:setActive(name, widget)
    self.active[name] = widget
    if self.pressed[name] then
        self.pressed[name] = nil -- already lit by the tap
    else
        self:refreshCell(name)
    end
    local bars = self
    local handleEvent = widget.handleEvent
    widget.handleEvent = function(this, event)
        if event.handler == "onCloseWidget" and bars.active[name] == this then
            bars.active[name] = nil
            if UIManager:isWidgetShown(bars) then bars:refreshCell(name) end
        end
        return handleEvent(this, event)
    end
end

ReadingBars.REFRESH_MODE = REFRESH_MODE
ReadingBars.px = px
return ReadingBars
