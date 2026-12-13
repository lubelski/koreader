--[[--
A tooltip for a menu row's info icon: a black box with white text and a caret
pointing at the icon. It is the only black box in the menus, which sets it apart.

@module ui.widget.menutooltip
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")

local px, face = DesignTokens.px, DesignTokens.face
local colour = DesignTokens.colour

-- The tooltip, as drawn (design units).
local D = { w = 250, corner = 6, pad_x = 12, pad_y = 10, size = 12, caret_w = 16, caret_h = 8, overlap = 1, gap = 1 }

local MenuTooltip = {}
MenuTooltip.__index = MenuTooltip

--- A tooltip with `text`, pointing at the screen rect `target`, kept inside `bounds`.
function MenuTooltip.new(text, target, bounds)
    local tip = setmetatable({}, MenuTooltip)
    local w = px(D.w)
    tip.text_widget = TextBoxWidget:new{
        text = text,
        face = face(DesignTokens.font.regular, D.size),
        width = w - 2 * px(D.pad_x),
        fgcolor = colour.paper,
        bgcolor = colour.ink,
    }
    local h = tip.text_widget:getSize().h + 2 * px(D.pad_y)
    local cx = target.x + math.floor(target.w / 2)
    local caret_h = px(D.caret_h)
    -- Below the icon if it fits, else above it.
    local below_top = target.y + target.h + px(D.gap) + caret_h - px(D.overlap)
    local up = below_top + h <= bounds.y + bounds.h
    local y = up and below_top or (target.y - px(D.gap) - caret_h + px(D.overlap) - h)
    local x = math.max(bounds.x, math.min(cx - math.floor(w / 2), bounds.x + bounds.w - w))
    tip.box = Geom:new{ x = x, y = y, w = w, h = h }
    local caret_w = px(D.caret_w)
    local caret_y = up and (y - caret_h + px(D.overlap)) or (y + h - px(D.overlap))
    tip.caret = Geom:new{ x = cx - math.floor(caret_w / 2), y = caret_y, w = caret_w, h = caret_h }
    tip.caret_icon = IconWidget:new{
        file = "resources/icons/layeredmenu/tooltip-caret-" .. (up and "up" or "down") .. ".svg",
        width = caret_w, height = caret_h, alpha = true,
    }
    return tip
end

function MenuTooltip:region()
    return self.box:combine(self.caret)
end

function MenuTooltip:paintTo(bb)
    local b = self.box
    bb:paintRoundedRect(b.x, b.y, b.w, b.h, colour.ink, px(D.corner))
    self.caret_icon:paintTo(bb, self.caret.x, self.caret.y)
    self.text_widget:paintTo(bb, b.x + px(D.pad_x), b.y + px(D.pad_y))
end

function MenuTooltip:free()
    self.text_widget:free()
    self.caret_icon:free()
end

return MenuTooltip
