--[[--
What a bar's dots open, on every house page and on Home: the house's layered menu
(@{ui.widget.layeredmenu}), 250 wide, hung from the dots' cell with its notch under the
dots, as Home's menu always hung. Its head is a row of two icons, each with a word under
it: Light and Search. Under the head a line, then the rows that belong to the page. A
page with no rows of its own gets the head alone. There is no title.

The head is the same on every page, so a page never builds it: a page gives its rows
(@{ui.widget.pagescreen}'s `dots_items`), and Home and a book list give theirs
(@{apps.filemanager.filemanagerlibraryhome}). Home's bar is the one exception: it has
search and the sun on the bar itself, so its dots' menu has no head (`head = false`)
and no title, the main menu's rows alone.

* Light opens the light popover (@{ui.lightpopover}) hung from the dots' cell, where the
  menu was; the dots stay drawn open while it is up. If it fails, the stock dialog. On a
  device without a front light the icon is dim and does nothing, as the bars' sun was.
* Search opens the library's book search, the file searcher's dialog with the books'
  metadata included, from every page. A page opened in a book gets the same search:
  the reader has the same module (`ui.filesearcher`).

A tap on an icon lights its cell at the tap, closes the menu, and then opens what it
opens (@{ui.widget.layeredmenu}'s `head`).

Sizes are the design's (drawn at 536 x 724), in the table `D`.

@module ui.widget.bardotsmenu
]]

local Device = require("device")
local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local _ = require("gettext")
local Screen = Device.screen

local px = DesignTokens.px

-- The menu, as drawn (design units): its width, the gap from the bottom of the dots'
-- cell to the menu (the notch spans it), and the margin it keeps from the screen's edges
-- and from the bar's line.
local D = { design_w = 250, anchor_gap = 22, edge = 12 }

local BarDotsMenu = {
    fail_light_for_test = nil,
}
BarDotsMenu.D = D

--- The app running now: the reader while a book is open, else the file browser.
function BarDotsMenu.currentUI()
    local ReaderUI = package.loaded["apps/reader/readerui"]
    if ReaderUI and ReaderUI.instance then return ReaderUI.instance end
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    return FileManager and FileManager.instance or nil
end

--- The area a menu hung from a bar keeps inside: under the bar's line, less the margin.
function BarDotsMenu.bounds(bar_bottom)
    local margin = px(D.edge)
    local top = bar_bottom + margin
    return Geom:new{ x = margin, y = top, w = Screen:getWidth() - 2 * margin, h = Screen:getHeight() - margin - top }
end

--- The library's book search, from `ui` (default: the app running now).
function BarDotsMenu.search(ui)
    ui = ui or BarDotsMenu.currentUI()
    local searcher = ui and ui.filesearcher
    if not searcher then return end
    searcher.include_metadata = true
    searcher:onShowFileSearch()
end

--[[--
The light popover, hung from `o.anchor` (the dots' cell), the dots drawn open while it
is up. `o`: `anchor`, `bounds`, `set_open(open)`, `ui` (optional), `on_close` (optional).
If it cannot be built, the stock dialog. Returns the popover.
]]
function BarDotsMenu.showLight(o)
    o.set_open(true)
    local function closed()
        o.set_open(false)
        if o.on_close then o.on_close() end
    end
    return UnifiedInterface.try("the light popover", function()
        if BarDotsMenu.fail_light_for_test then error("made to fail by a test") end
        return require("ui/lightpopover").show(o.ui or BarDotsMenu.currentUI(), o.anchor, o.bounds, closed, D.anchor_gap)
    end, function()
        closed()
        Device:showLightDialog()
    end)
end

--[[--
Open the dots' menu. `o`:

* `anchor`: the dots' cell, in screen px;
* `items`: the page's rows (an item table; may be empty or nil);
* `set_open(open)`: draw the dots as an open control, or at rest;
* `bounds` (optional): where the menu stays; default under `bar_bottom`;
* `bar_bottom` (optional): the bar's line's bottom, in screen px;
* `ui` (optional): the app, for the light and the search; default the one running;
* `light(anchor)`, `search()` (optional): in place of the head's own; `search = false`
  dims the head's Search (the Search page's own dots, where it would open itself);
* `on_close` (optional): after the menu closes;
* `on_menu` (optional): given the menu, before it is shown;
* `head` (optional): false for a bar that has search and the light on it already (Home's):
  then the menu has no head and no title, the rows alone.

The dots light at the tap, before the menu is built (lean 7). Returns the menu.
]]
function BarDotsMenu.show(o)
    local LayeredMenu = require("ui/widget/layeredmenu")
    local bounds = o.bounds or BarDotsMenu.bounds(o.bar_bottom or 0)
    o.set_open(true)
    -- MENU DRAWING TRIAL: under "Trigger with the menu", lit with the menu, not ahead of it.
    if require("ui/menudrawingtrial").sendsTriggerAhead() then UIManager:forceRePaint() end
    local head = {
        {
            id = "light",
            icon = "resources/icons/readingbars/sun.svg",
            text = _("Light"),
            enabled = Device:hasFrontlight(),
            -- What it opens hangs where the menu was: the dots stay open.
            keeps_control_open = true,
            callback = function(anchor)
                if o.light then return o.light(anchor) end
                BarDotsMenu.showLight{ anchor = anchor, bounds = bounds, set_open = o.set_open, ui = o.ui }
            end,
        },
        {
            id = "search",
            icon = "resources/icons/library/search.svg",
            text = _("Search"),
            enabled = o.search ~= false,
            callback = function()
                if o.search == false then return end
                if o.search then return o.search() end
                BarDotsMenu.search(o.ui)
            end,
        },
    }
    if o.head == false then head = nil end
    local menu
    menu = LayeredMenu:new{
        item_table = o.items or {},
        head = head,
        untitled = head == nil,
        design_w = D.design_w,
        anchor = o.anchor,
        anchor_gap = D.anchor_gap,
        bounds = bounds,
        close_callback = function()
            if not (menu and menu.head_choice and menu.head_choice.keeps_control_open) then o.set_open(false) end
            if o.on_close then o.on_close() end
        end,
    }
    if o.on_menu then o.on_menu(menu) end
    UIManager:show(menu)
    return menu
end

return BarDotsMenu
