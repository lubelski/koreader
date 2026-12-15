--[[--
A layered menu: popovers that stack.

The first layer is a popover anchored to the control that opened it, with a caret
pointing at that control. Going deeper opens a new layer over the last, stepped to
the left. Lower layers stay drawn underneath, and a layer's content never shifts
or navigates in place.

It takes the same item tables as @{ui.widget.touchmenu} (see
@{ui.widget.menulayerrow} for how each item becomes a row), and gives callbacks a
layer as their `touchmenu_instance`.

Only what changes is redrawn and refreshed: opening a layer refreshes that layer
and the row that opened it; closing one refreshes where it was.

Several behaviours here are open design questions, each kept in one named place
so it can be changed in one line: see `REFRESH_MODE`, `SUB_LAYER_STEP_LEFT`,
`placeSubLayer`, `onTapOnLowerLayer`, `onTapOutside`, `afterCallback`,
`showsHoldCallback`, and the separator and paging choices in @{ui.widget.menulayer}.

@usage
    local menu = LayeredMenu:new{
        title = _("Menu"),
        item_table = items,
        design_w = 274,    -- design units (px() is applied)
        anchor = control_rect, -- screen rect of the control that opened it
        bounds = area,         -- screen rect the layers must stay inside
        close_callback = function() end,
    }
    UIManager:show(menu)

@module ui.widget.layeredmenu
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local DeveloperMode = require("ui/developermode")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local MenuLayer = require("ui/widget/menulayer")
local MenuLayerRow = require("ui/widget/menulayerrow")
local MenuTooltip = require("ui/widget/menutooltip")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Screen = Device.screen

local px = DesignTokens.px

local LayeredMenu = InputContainer:extend{
    name = "layeredmenu",
    title = nil,
    item_table = nil,
    design_w = 274,   -- design units
    anchor = nil,         -- Geom, screen px
    anchor_gap = nil,     -- design units between the control and the box (the caret spans it)
    bounds = nil,         -- Geom, screen px
    close_callback = nil,
}

-- Open choice ("Grey and shadow on the device"): the refresh mode for opening and
-- closing a layer, and for a row that changes.
LayeredMenu.REFRESH_MODE = "ui"

-- An experiment behind developer mode ("Menu drawing", `DeveloperMode.menuDrawing`):
-- under "one_bit_then_sharpen", how long after the last 1-bit refresh the menu asks
-- for the same regions again in REFRESH_MODE, in seconds.
LayeredMenu.SHARPEN_DELAY = 0.35

-- A sub-layer steps this far left of its parent...
LayeredMenu.SUB_LAYER_STEP_LEFT = 28
-- ...and starts no higher than this far below its parent's top.
LayeredMenu.SUB_LAYER_DROP = 13

-- The gap between the control and the first layer's box (the caret spans it).
local ANCHOR_GAP = 12 -- the default, as drawn under the reading bars' controls

-- Titles for the tabs of the old top menu, by their ids in the menu order.
-- Open choice ("What the dots hold"): the old tabs have icons, not names.
LayeredMenu.TAB_TITLES = {
    navi = _("Navigation"),
    typeset = _("Typeset"),
    setting = _("Settings"),
    tools = _("Tools"),
    search = _("Search"),
    filemanager = _("Go to library"),
    main = _("More"),
}

--[[--
Where a sub-layer goes: on the row that opened it, and as high as that allows.

Two aims, in this order. First, the finger that tapped the row should have next to no
way to travel to the new layer. Second, within that, the layer opens as high as it
can, down to just below its parent's top, so it covers as much of the parent as it
can. Three cases follow:

- A tall layer starts just below its parent's top and runs down over its row.
- A short layer, which could not reach its row from there, rises from the row: its
  bottom edge (the box's, not its shadow's) lies level with the tip of the chevron
  that opened it, `tip_y` (a deeper row's chevron, or a slider door's; the row's
  vertical middle when not given). The rest of the row still shows under it, which
  says where the layer came from.
- In between (it would end part of the way down its row), it starts a little lower,
  far enough to cover the whole row.

It stays inside `bounds`: a layer taller than that pages.
Returns x, y and the most height it may take.

@param parent Geom the parent layer's box
@param row Geom the row that opened it
@param height number the sub-layer's height with every row showing
@param bounds Geom the area layers must stay inside
@param tip_y number (optional) the screen y of the tip of the row's chevron
]]
function LayeredMenu.placeSubLayer(parent, row, height, bounds, tip_y)
    local x = math.max(bounds.x, parent.x - px(LayeredMenu.SUB_LAYER_STEP_LEFT))
    local bottom = bounds.y + bounds.h
    local highest = parent.y + px(LayeredMenu.SUB_LAYER_DROP)
    local row_bottom = row.y + row.h
    local tip = tip_y or row.y + math.floor(row.h / 2)
    local y
    if highest + height >= row_bottom then
        y = highest -- tall
    elseif tip - height >= highest then
        y = tip - height -- short: its bottom edge level with the chevron's tip
    else
        y = row_bottom - height -- in between
    end
    y = math.max(bounds.y, math.min(y, bottom - height))
    return x, y, bounds.y + bounds.h - y
end

--[[--
Where the first layer goes: under the control if the control is in the top half
of the screen, over it otherwise, centred on it and kept inside `bounds`.
Returns the box's x and y (its bottom edge, when it opens upward), the most
height it may take, and the caret.
]]
function LayeredMenu.placeFirstLayer(anchor, width, height, bounds, gap)
    gap = px(gap or ANCHOR_GAP)
    local cx = anchor.x + math.floor(anchor.w / 2)
    local x = math.max(bounds.x, math.min(cx - math.floor(width / 2), bounds.x + bounds.w - width))
    if anchor.y + anchor.h / 2 < Screen:getHeight() / 2 then
        local y = anchor.y + anchor.h + gap
        return x, y, bounds.y + bounds.h - y, { x = cx, direction = "up" }
    end
    -- Over the control: `y` is where the box's bottom edge goes; the caller
    -- moves the box up by its height once that is known.
    local bottom = anchor.y - gap
    return x, bottom, bottom - bounds.y, { x = cx, direction = "down" }
end

--- The root item table for the tabs of an old top menu (a TouchMenu `tab_item_table`).
function LayeredMenu.itemsFromTabs(tab_item_table, titles)
    titles = titles or LayeredMenu.TAB_TITLES
    local items = {}
    for _, tab in ipairs(tab_item_table) do
        local title = titles[tab.id] or tab.id or "?"
        if tab.callback and #tab == 0 then
            table.insert(items, { text = title, callback = tab.callback })
        elseif #tab > 0 then
            table.insert(items, { text = title, sub_item_table = tab })
        end
    end
    return items
end

function LayeredMenu:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.bounds = self.bounds or self.dimen:copy()
    self.layers = {}
    if Device:isTouchDevice() then
        self.ges_events.Tap = { GestureRange:new{ ges = "tap", range = self.dimen } }
        -- Drags on a slider row: the knob lands where the finger lifts.
        for event, ges in pairs({ Swipe = "swipe", Pan = "pan", PanRelease = "pan_release",
                                  Hold = "hold", HoldRelease = "hold_release" }) do
            self.ges_events[event] = { GestureRange:new{ ges = ges, range = self.dimen } }
        end
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:openFirstLayer()
end

function LayeredMenu:openFirstLayer()
    local layer = MenuLayer.new{
        menu = self, item_table = self.item_table, title = self.title,
        width = px(self.design_w), item_table_stack = {},
    }
    local anchor = self.anchor or Geom:new{ x = self.dimen.w / 2, y = 0, w = 0, h = 0 }
    local x, y, max_h, caret = LayeredMenu.placeFirstLayer(anchor, layer.w, layer:naturalHeight(), self.bounds, self.anchor_gap)
    layer:fitTo(max_h)
    layer.x, layer.y = x, caret.direction == "down" and y - layer.h or y
    layer.caret = caret
    -- ONE-BIT TRIAL: a 1-bit menu places, sizes and draws its own layers (ui/onebit/onebitmenu).
    if self.one_bit then require("ui/onebit/onebitmenu").adopt(self, layer, max_h) end
    self.layers[1] = layer
end

function LayeredMenu:onShow()
    self:refreshOpened(self.layers[1])
end

--[[--
Repaint everything (what is under a layer must be redrawn first, as a layer's
shadow darkens it), but refresh only `region`.

`kind` says why: "open" (a layer opening), "close" (a layer, a tooltip or the menu
going, which brings back what was under it), or "change" (anything else while the
menu is open: a row, a page, a tooltip showing). As the house draws it ("as_now"),
every kind is REFRESH_MODE. The other ways are an experiment chosen in the developer
menu (`DeveloperMode.menuDrawing`): "one_bit" and "one_bit_then_sharpen" ask for
"fast" in place of it while the menu is open, except where something closes, and the
second asks again in REFRESH_MODE once the menu has been still a moment
(`sharpenLater`). "white_first" is in `refreshOpened`.
]]
function LayeredMenu:refresh(region, kind)
    -- ONE-BIT TRIAL: a 1-bit menu asks for its own refresh mode (ui/onebit/onebitmenu).
    if self.one_bit then return require("ui/onebit/onebitmenu").refresh(self, region, kind) end
    local way = DeveloperMode.menuDrawing()
    local one_bit = kind ~= "close" and (way == "one_bit" or way == "one_bit_then_sharpen")
    UIManager:setDirty("all", one_bit and "fast" or LayeredMenu.REFRESH_MODE, region)
    if way == "one_bit_then_sharpen" then
        if one_bit then self:sharpenLater(region) else self:dropSharpening(region) end
    end
end

-- A layer has opened: refresh it. Under "white_first", it is first painted as a plain
-- white box with its border, sent to the screen in "fast", and only then drawn whole.
function LayeredMenu:refreshOpened(layer)
    -- ONE-BIT TRIAL: a 1-bit menu is drawn whole at once, whatever Menu drawing says.
    if self.one_bit then return self:refresh(layer:outerRegion(), "open") end
    local region = layer:outerRegion()
    if DeveloperMode.menuDrawing() == "white_first" then
        self.blank_layer = layer
        UIManager:setDirty("all", "fast", region)
        UIManager:forceRePaint()
        self.blank_layer = nil
    end
    self:refresh(region, "open")
end

-- "one_bit_then_sharpen": one pending pass per menu, put off until SHARPEN_DELAY after
-- the last 1-bit refresh, that asks for every region touched since in REFRESH_MODE
-- with no repaint (the buffer already holds the menu with its greys).
function LayeredMenu:sharpenLater(region)
    self.to_sharpen = self.to_sharpen or {}
    table.insert(self.to_sharpen, region:copy())
    if self.sharpen_task then UIManager:unschedule(self.sharpen_task) end
    self.sharpen_task = function() self:sharpen() end
    UIManager:scheduleIn(LayeredMenu.SHARPEN_DELAY, self.sharpen_task)
end

-- A region refreshed in REFRESH_MODE meanwhile needs no sharpening.
function LayeredMenu:dropSharpening(region)
    if not self.to_sharpen then return end
    for k = #self.to_sharpen, 1, -1 do
        if region:contains(self.to_sharpen[k]) then table.remove(self.to_sharpen, k) end
    end
end

function LayeredMenu:sharpen()
    local regions = self.to_sharpen
    self.to_sharpen, self.sharpen_task = nil, nil
    if self.closed or not regions then return end
    -- The same dithering hint a repaint of these windows would give.
    local dither = false
    for _, window in ipairs(UIManager._window_stack) do
        if window.widget.dithered then dither = true end
    end
    for _, region in ipairs(regions) do
        UIManager:setDirty(nil, LayeredMenu.REFRESH_MODE, region, dither)
    end
end

function LayeredMenu:paintTo(bb)
    for _, layer in ipairs(self.layers) do
        if layer == self.blank_layer then
            -- "white_first": the box and its 1 px border, nothing in it, no shadow.
            bb:paintRect(layer.x, layer.y, layer.w, layer.h, DesignTokens.colour.paper)
            bb:paintBorder(layer.x, layer.y, layer.w, layer.h, DesignTokens.line(1), DesignTokens.colour.ink)
        else
            layer:paintTo(bb)
        end
    end
    if self.tooltip then self.tooltip:paintTo(bb) end
end

function LayeredMenu:indexOf(layer)
    for i, l in ipairs(self.layers) do
        if l == layer then return i end
    end
end

--- Open the sub-menu of item `i` of `parent` as a new layer on top.
function LayeredMenu:openSubLayer(parent, i, item)
    local sub_item_table = item.sub_item_table_func and item.sub_item_table_func() or item.sub_item_table
    if not sub_item_table or #sub_item_table == 0 then return end
    local stack = {}
    for _, l in ipairs(self.layers) do table.insert(stack, l.item_table) end
    local layer = MenuLayer.new{
        menu = self, item_table = sub_item_table, title = MenuLayerRow.textOf(item),
        width = parent.w, item_table_stack = stack, opener = i,
    }
    local row = parent:rowRect(i)
    local tip = parent.rows[i] and parent.rows[i]:chevronTipY()
    local x, y, max_h = LayeredMenu.placeSubLayer(parent:box(), row, layer:naturalHeight(), self.bounds,
        tip and row.y + tip)
    row = parent:rowRegion(i)
    layer.x, layer.y = x, y
    if sub_item_table.open_on_menu_item_id_func then
        local target = sub_item_table.open_on_menu_item_id_func()
        for k, v in ipairs(sub_item_table) do
            if v.menu_item_id == target then layer.target_index = k end
        end
    end
    layer:fitTo(max_h)
    -- ONE-BIT TRIAL: a 1-bit menu places, sizes and draws its own layers (ui/onebit/onebitmenu).
    if self.one_bit then require("ui/onebit/onebitmenu").adopt(self, layer, max_h) end
    if layer.target_index and layer.paged then
        layer.page = math.floor((layer.target_index - 1) / layer.per_page) + 1
        layer:buildRows()
    end
    parent.opened_row = i
    table.insert(self.layers, layer)
    self:refreshOpened(layer)
    self:refresh(row, "change")
end

--- Close every layer above `layer`.
function LayeredMenu:closeLayersAbove(layer)
    local index = self:indexOf(layer)
    if not index then return end
    local regions = {}
    while #self.layers > index do
        local top = table.remove(self.layers)
        table.insert(regions, top:outerRegion())
        top:free()
    end
    if layer.opened_row then
        local row = layer:rowRegion(layer.opened_row)
        if row then table.insert(regions, row) end
        layer.opened_row = nil
    end
    for _, region in ipairs(regions) do self:refresh(region, "close") end
end

--- Close `layer` and everything above it (the first layer: the whole menu).
function LayeredMenu:closeLayersFrom(layer)
    local index = self:indexOf(layer)
    if not index then return end
    if index == 1 then return self:closeAll() end
    self:closeLayersAbove(self.layers[index - 1])
end

function LayeredMenu:closeAll()
    if self.closed then return end
    self.closed = true
    local regions = {}
    for _, layer in ipairs(self.layers) do table.insert(regions, layer:outerRegion()) end
    if self.tooltip then table.insert(regions, self.tooltip:region()) end
    UIManager:close(self)
    for _, region in ipairs(regions) do
        UIManager:setDirty(nil, LayeredMenu.REFRESH_MODE, region)
    end
end

-- However it was closed (closeAll, or UIManager:close by someone else).
function LayeredMenu:onCloseWidget()
    self.closed = true
    if self.sharpen_task then UIManager:unschedule(self.sharpen_task) end
    self.sharpen_task, self.to_sharpen = nil, nil
    for _, layer in ipairs(self.layers) do layer:free() end
    if self.tooltip then self.tooltip:free() end
    self.tooltip = nil
    if self.close_callback then
        local callback = self.close_callback
        self.close_callback = nil
        callback()
    end
end

--- Re-read every row; redraw only rows that changed.
function LayeredMenu:refreshAll()
    if self.closed then return end
    for index, layer in ipairs(self.layers) do
        local changed = layer:refreshRows()
        if changed == "relayout" then
            -- Open choice ("Menus that change"): a menu whose rows came or went is
            -- laid out again in place, and the layers above it close.
            self:closeLayersAbove(layer)
            local old = layer:outerRegion()
            if layer.caret and layer.caret.direction == "down" then
                local bottom = layer.y + layer.h
                layer:fitTo(bottom - self.bounds.y)
                layer.y = bottom - layer.h
            else
                layer:fitTo(self.bounds.y + self.bounds.h - layer.y)
            end
            self:refresh(old:combine(layer:outerRegion()), "change")
        else
            for _, rect in ipairs(changed) do self:refresh(rect, "change") end
        end
    end
end

-- Open choice ("Which tap closes what"): a tap on a visible part of a lower layer
-- closes the layers above it, and does nothing else.
function LayeredMenu:onTapOnLowerLayer(layer, pos)
    self:closeLayersAbove(layer)
end

-- Open choice ("Which tap closes what"): a tap outside every layer closes them all.
-- Whoever opened the menu may set `pass_outside_tap(pos)` to be handed that tap
-- once the layers are closed, for a tap that lands on another of its controls.
function LayeredMenu:onTapOutside(pos)
    local pass = self.pass_outside_tap
    self:closeAll()
    if pass then pass(pos) end
end

-- Open choice ("Which tap closes what", whether an action row closes the whole
-- stack after it runs): as the old menu did. A switch or choice stays open and
-- redraws; any other callback closes the whole menu, unless `keep_menu_open`.
function LayeredMenu:afterCallback(item)
    if item.checked or item.checked_func then
        if not item.check_callback_closes_menu then self:refreshAll() end
    elseif not item.keep_menu_open then
        self:closeAll()
    else
        self:refreshAll()
    end
end

-- Open choice: an item's `hold_callback` is neither run nor shown.
function LayeredMenu.showsHoldCallback(item)
    return false
end

function LayeredMenu:onTap(_, ges)
    local pos = ges.pos
    if self.tooltip then
        -- A tap anywhere closes the tooltip, and does nothing else.
        local region = self.tooltip:region()
        self.tooltip:free()
        self.tooltip = nil
        self:refresh(region, "close")
        return true
    end
    for index = #self.layers, 1, -1 do
        local layer = self.layers[index]
        if layer:contains(pos) then
            if index < #self.layers then
                self:onTapOnLowerLayer(layer, pos)
            else
                self:onTapInLayer(layer, pos)
            end
            return true
        end
    end
    self:onTapOutside(pos)
    return true
end

function LayeredMenu:onTapInLayer(layer, pos)
    local what, i = layer:hit(pos)
    if what == "earlier" or what == "later" then
        return self:turnPage(layer, what == "earlier" and -1 or 1)
    end
    if what ~= "row" then return end
    local item = layer.item_table[i]
    local row = layer.rows[i]
    local rect = layer:rowRect(i)
    local part, cell = row:partAt(pos.x - rect.x, pos.y - rect.y)
    if part == "info" then
        local box = row:infoIconBox()
        return self:showTooltip(MenuLayerRow.helpOf(item, layer), Geom:new{
            x = rect.x + box.x, y = rect.y + box.y, w = box.w, h = box.h })
    end
    if not row.enabled then return end
    self.slider_x = pos.x - rect.x
    self:activate(layer, i, item, row, part, cell)
end

-- The slider row of the top layer under `pos`, if any: layer, index, row and rect.
-- Only the rail counts: a drag that starts on a stepper or a door moves no knob.
function LayeredMenu:sliderAt(pos)
    local layer = self.layers[#self.layers]
    if not layer or not layer:contains(pos) then return end
    local what, i = layer:hit(pos)
    if what ~= "row" then return end
    local row, rect = layer.rows[i], layer:rowRect(i)
    if row.kind ~= "slider" or not row.enabled then return end
    if row:partAt(pos.x - rect.x, pos.y - rect.y) ~= "rail" then return end
    return layer, i, row, rect
end

-- A drag that started on a slider's rail: the knob does not follow the finger (the
-- screen cannot keep up); it lands where the finger lifts.
function LayeredMenu:dragTo(start, finish)
    local layer, i, row, rect = self:sliderAt(start)
    if not layer then return false end
    self.slider_x = finish.x - rect.x
    self:activate(layer, i, layer.item_table[i], row, "rail")
    return true
end

function LayeredMenu:onSwipe(_, ges)
    if self.tooltip then return true end
    if not self:dragTo(ges.pos, ges.end_pos or ges.pos) then
        self:swipePage(ges.pos, ges.direction)
    end
    return true
end

-- A swipe up or down on a long menu turns its page, as its strips do: up for what
-- comes later. The layer is the topmost one under where the swipe began.
function LayeredMenu:swipePage(pos, direction)
    local step = (direction == "north" and 1) or (direction == "south" and -1)
    if not step then return false end
    for n = #self.layers, 1, -1 do
        local layer = self.layers[n]
        if layer:contains(pos) then
            if not layer.paged then return false end
            self:turnPage(layer, step)
            return true
        end
    end
    return false
end

-- A drag that was not on a slider: if it went up or down by a row or more, it is a slow
-- swipe.
function LayeredMenu:dragOrScroll(start, finish)
    if self:dragTo(start, finish) then return true end
    local dx, dy = finish.x - start.x, finish.y - start.y
    if math.abs(dy) < px(MenuLayerRow.HEIGHT) or math.abs(dy) <= math.abs(dx) then return false end
    return self:swipePage(start, dy < 0 and "north" or "south")
end

function LayeredMenu:onPan(_, ges)
    if not self.drag_start then self.drag_start = ges.start_pos or ges.pos end
    return true
end

function LayeredMenu:onPanRelease(_, ges)
    local start = self.drag_start
    self.drag_start = nil
    if start then self:dragOrScroll(start, ges.pos) end
    return true
end

function LayeredMenu:onHold(_, ges)
    self.drag_start = ges.pos
    return true
end

function LayeredMenu:onHoldRelease(_, ges)
    local start = self.drag_start
    self.drag_start = nil
    if start then self:dragOrScroll(start, ges.pos) end
    return true
end

function LayeredMenu:turnPage(layer, step)
    local page = layer.page + step
    if page < 1 or page > layer.page_count then return end
    self:closeLayersAbove(layer)
    layer.page = page
    layer:buildRows()
    local first, last = layer:slotRect(1), layer:slotRect(layer.slots)
    self:refresh(Geom:new{ x = layer.x, y = first.y, w = layer.w, h = last.y + last.h - first.y }, "change")
end

function LayeredMenu:showTooltip(text, icon_box)
    if not text then return end
    self.tooltip = MenuTooltip.new(text, icon_box, self.dimen)
    self:refresh(self.tooltip:region(), "change")
end

-- Do what row `i` of `layer` is for. `cell` is the cell tapped in a `cells` row.
function LayeredMenu:activate(layer, i, item, row, part, cell)
    local kind = row.kind
    if kind == "info" then return end
    if kind == "cells" then
        -- A tap on a cell sets its value at once and the menu stays open, the fill
        -- moving to that cell; a tap on the cell in force, or beside the box, does nothing.
        local choice = part == "cell" and item.cells and item.cells.choices[cell]
        if choice and choice.value ~= item.cells.get() then
            item.cells.set(choice.value)
            self:refreshAll()
        end
        return
    end
    if kind == "deeper" then
        return self:openSubLayer(layer, i, item)
    end
    if kind == "slider" then
        local slider = item.slider
        if part == "door" then return self:openDoor(layer, i, item) end
        local position
        if part == "rail" then
            position = math.max(0, math.min(slider.stops - 1, row:sliderPositionAt(self.slider_x or 0)))
        elseif part == "minus" or part == "plus" then
            -- The stepper: the slider's own `handle_step` first, if it has one; else to
            -- the next tick that way, and nothing at the ends.
            local direction = part == "minus" and -1 or 1
            if slider.handle_step and slider.handle_step(direction) then
                return self:refreshAll()
            end
            position = MenuLayerRow.stepPosition(slider, slider.get(), direction)
        end
        if position and position ~= slider.get() then
            slider.set(position)
            self:refreshAll()
        end
        return
    end
    if kind == "number" then
        local callback = part == "minus" and item.decrease_callback or part == "plus" and item.increase_callback
        if callback then
            callback(layer)
            self:refreshAll()
        end
        return
    end
    if part == "mark" and item.checkmark_callback then
        item.checkmark_callback()
        return self:refreshAll()
    end
    if item.tap_input or item.tap_input_func then
        if not item.keep_menu_open then self:closeAll() end
        self:onInput(item.tap_input or item.tap_input_func())
        return
    end
    local callback = item.callback_func and item.callback_func() or item.callback
    if not callback then return end
    local before = {}
    for _, window in ipairs(UIManager._window_stack) do before[window.widget] = true end
    callback(layer)
    if self.closed then return end
    self:watchDialog(layer, i, before)
    self:afterCallback(item)
end

--[[--
A slider's door: open the layer behind it, through the usual stacking, with the slider
row as the row that opened it. The door is drawn open at the tap, before the layer is
built, and stays open while its layer shows.
]]
function LayeredMenu:openDoor(layer, i, item)
    local door = item.slider and item.slider.door
    if not door then return end
    self:closeLayersAbove(layer)
    layer.opened_row = i
    self:refresh(layer:rowRegion(i), "change")
    UIManager:forceRePaint()
    self:openSubLayer(layer, i, { text = item.text, text_func = item.text_func, sub_item_table_func = door })
end

-- If the callback opened a dialog over the menu, draw its row as open until the
-- dialog closes, then re-read the rows (the dialog may have changed a value).
function LayeredMenu:watchDialog(layer, i, before)
    local stack = UIManager._window_stack
    for k = #stack, 1, -1 do
        local widget = stack[k].widget
        if widget == self then return end
        if not before[widget] and not widget.toast then
            layer.dialogs = layer.dialogs or {}
            layer.dialogs[i] = widget
            local menu = self
            local handleEvent = widget.handleEvent
            widget.handleEvent = function(this, event)
                if event.handler == "onCloseWidget" and layer.dialogs and layer.dialogs[i] == this then
                    layer.dialogs[i] = nil
                    if not menu.closed then
                        local rect = layer:rowRegion(i)
                        if rect then menu:refresh(rect, "change") end
                        UIManager:nextTick(function() menu:refreshAll() end)
                    end
                end
                return handleEvent(this, event)
            end
            local rect = layer:rowRegion(i)
            if rect then self:refresh(rect, "change") end
            return
        end
    end
end

function LayeredMenu:onClose()
    self:closeAll()
    return true
end

return LayeredMenu
