--[[--
Where the new interface's page with the scroll list takes over from the stock full-screen
list, `Menu` (@{ui.widget.menu}). `Menu:init` asks here first; while the new interface is
on (see @{ui.unifiedinterface}) and the menu suits the page, the menu keeps its class and
everything its callers use (`item_table`, `switchItemTable`, `updateItems`, `onMenuSelect`,
`onMenuHold`, `onClose`, `close_callback`, `paths` and `onReturn`, `page`), and only what
it draws and how it takes a touch change: its one child is a @{ui.widget.pagescreen} whose
body is a @{ui.widget.scrolllist}. So none of its callers change.

* The page's title is the menu's title, and follows `switchItemTable`. Its back control
  does what the stock close did, and goes up a level first where the menu has gone down
  one (`sub_item_table`, or a menu that keeps its own `paths` and `onReturn`), naming the
  level it goes back to; at the top it names what is under the menu: the book's title in
  a book, the title of a list page under it, else "Back"; over the library it goes to
  Home, a bare chevron.
* A row is the item's text, its value (`mandatory`) at the right, and the states the stock
  menu draws, in house terms: a dimmed item in the disabled grey, a bold item in bold,
  the menu's current item (`item_table.current`) with the dotted fill. An item that goes
  deeper (`sub_item_table`, or one the menu says goes deeper with `itemGoesDeeper(item)`)
  ends in a chevron. A menu whose rows run to several lines (`items_max_lines`,
  `multilines_forced`, `multilines_show_more_text`) gets rows that tall, with the stock
  bold marks in the text (poor text formatting) kept.
* Where the menu has a long-press action (an `onMenuHold` of its own), each row ends in
  dots that run it; where some items carry their own `hold_callback`, only those do. The
  long press still works too.
* What the stock title bar's left button did (tap, and hold where the menu has
  `onLeftButtonHold`) and the stock footer's "go to a letter" and search are the page's
  own dots, at the bar's right end: a layered menu of them, or, where the caller's own
  menu is the only one, that menu itself, hung from the dots.
* Paging is the scroll list's: no page numbers, no chevrons, no wrap at the ends. A menu
  that loads more as it pages (the OPDS browser's `onNextPage`) still does. With the
  setting "Lists" on "Foot row", the page has the scroll list's foot row in place of the
  bar, and as many rows as fit above it. Where a page leaves room enough under its last
  row and more follow, the next row shows there, cut off, without dots.
* A caller may give the menu a style of its own (`list_page_style`), as the Collections
  page does (@{apps.filemanager.collectionspage}): `adopt(page)` (it may throw: the stock
  menu is built), `rowHeight()`, `paintRow(page, bb, row, rect, i)` (with
  `page:paintDots`), `actions()` (the page's dots, ahead of Find…), `reset()` (the list
  changed or paged), `free()`, and optionally `pageTitle(title)` (the page's title for
  the one the menu is given). Without one, every list is drawn as above.

What keeps the stock widget, and why:

* `BookList` and everything built on it (the file browser, History, a collection's
  books, the cover browser's lists, cloud storage, OPDS downloads): rows that are books,
  whose house form is an open design question.
* A menu that is not a full screen (a given `width` or `height` under 85% of the screen).
* A menu in a multi-select mode (the left button is a check mark, `"check"`).
* A caller that draws its own title bar (`custom_title_bar`) or has none (`no_title`).
* A caller that asks for it with `stock_list = true`: the book's Contents (`readertoc`),
  done already as @{ui.contentspage} and whose rows carry their own expand buttons, and
  the bookmarks list (`bookmarkbrowser`), which turns into a multi-select list in place
  and draws colour side lines and book headers in its rows.

If building the page throws, the error is logged and the stock menu is built as it would
have been.

@module ui.widget.listtakeovers
]]

local DesignTokens = require("ui/designtokens")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LibraryPieces = require("ui/widget/librarypieces")
local PageScreen = require("ui/widget/pagescreen")
local ScrollList = require("ui/widget/scrolllist")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local logger = require("logger")
local _ = require("gettext")
local Screen = require("device").screen

local px, line, face = DesignTokens.px, DesignTokens.line, DesignTokens.face
local colour = DesignTokens.colour
local font = DesignTokens.font

-- As drawn at 536 x 724 (design units); a one-line row is the scroll list's text row.
local D = {
    line_h = 22,                         -- a line of a row that runs to several lines
    max_lines = 4,                       -- the most lines a row is given
    chevron = { size = 16, box = 12 },   -- a deeper row's chevron, as the layered menu's
    -- A row's dots: the book list's (centred on its last 44 by 40), at the row's right end.
    dots = { cx = 494, w = 44, h = 40, icon_w = 18, icon_h = 4, gap = 8 },
    menu_w = 220,                        -- the layered menu the page's dots open
    menu_edge = 8,
}

local ListTakeovers = {
    -- Open choice: a menu at least this share of the screen each way is a full screen.
    FULL_SCREEN = 0.85,
    fail_for_test = nil,
}
ListTakeovers.D = D

-- The stock Menu class, read when it is first needed (menu.lua requires this module).
local function stockMenu()
    return require("ui/widget/menu")
end

-- Whether `menu`'s class is, or comes from, `class`.
local function isA(menu, class)
    local c = getmetatable(menu)
    while c do
        if c == class then return true end
        c = getmetatable(c)
    end
    return false
end

--- Whether `menu` (still being built) suits the page; the second value says why not.
function ListTakeovers.suits(menu)
    local BookList = package.loaded["ui/widget/booklist"]
    if BookList and isA(menu, BookList) then return false, "book list" end
    if menu.stock_list then return false, "asked for the stock list" end
    if menu.custom_title_bar or menu.no_title then return false, "its own title bar" end
    if menu.title_bar_left_icon == "check" then return false, "multi-select" end
    local w, h = Screen:getWidth(), Screen:getHeight()
    if (menu.width and menu.width < ListTakeovers.FULL_SCREEN * w)
            or (menu.height and menu.height < ListTakeovers.FULL_SCREEN * h) then
        return false, "not a full screen"
    end
    return true
end

-- The page ----------------------------------------------------------------------------

local ListPage = {}
ListPage.__index = ListPage
ListTakeovers.ListPage = ListPage

-- The window `menu` is drawn in: itself once shown, or the caller's container round it.
local function holds(widget, menu, depth)
    if widget == menu then return true end
    if depth == 0 or type(widget) ~= "table" then return false end
    for _, child in ipairs(widget) do
        if holds(child, menu, depth - 1) then return true end
    end
    return false
end

function ListPage:window()
    local stack = UIManager._window_stack
    for i = #stack, 1, -1 do
        if holds(stack[i].widget, self.menu, 3) then return stack[i].widget, i end
    end
end

-- What is under the menu, as the back control names it; true second when it is Home.
function ListPage:placeBelow()
    local index = select(2, self:window())
    if not index then return nil end
    local stack = UIManager._window_stack
    for i = index - 1, 1, -1 do
        local widget = stack[i].widget
        if not widget.invisible then
            local ReaderUI = package.loaded["apps/reader/readerui"]
            local FileManager = package.loaded["apps/filemanager/filemanager"]
            if ReaderUI and widget == ReaderUI.instance then
                return widget.doc_props and widget.doc_props.display_title or nil
            end
            if widget.name == "libraryhome" or (FileManager and widget == FileManager.instance) then
                return _("Home"), true
            end
            if widget._list_page then return widget._list_page.title end
            if widget.name == "pagescreen" then return widget.title end
            return nil
        end
    end
end

--- Where back goes from here, its name, and whether that is Home.
function ListPage:backTarget()
    local menu = self.menu
    local stack = menu.item_table_stack or {}
    if #stack > 0 then
        local parent = stack[#stack]
        return function() menu:onClose() end, parent.title or self.root_title
    end
    if menu.onReturn and menu.paths and #menu.paths > 0 then
        local up = menu.paths[#menu.paths - 1]
        return function() menu:onReturn() end, up and up.title or self.root_title
    end
    return function() menu:onClose() end, self.below, self.below_home
end

-- The lines a row is given: one, or as many as the menu asks for.
local function linesFor(menu)
    local lines = menu.items_max_lines
    if not lines and (menu.multilines_forced or menu.multilines_show_more_text) then lines = 2 end
    return math.max(1, math.min(D.max_lines, lines or 1))
end

function ListPage.rowHeight(lines)
    return px(ScrollList.D.row.h) + (lines - 1) * px(D.line_h)
end

--[[--
Turn `menu` into the page. Called from `Menu:init`, again on a menu already turned (a
caller that re-inits it, a screen resize): the state `Menu:init` resets is reset here.
]]
function ListPage.adopt(menu)
    local Menu = stockMenu()
    local old = menu._list_page
    local o = setmetatable({ menu = menu, style = menu.list_page_style }, ListPage)
    if o.style then o.style:adopt(o) end
    o.lines = old and old.lines or linesFor(menu)
    o.root_title = old and old.root_title or menu.title
    -- A menu inited again starts at its top, as the stock menu's title bar did.
    if old then menu.title = old.root_title end
    o.title = menu.title or ""
    o.left_icon = menu.title_bar_left_icon
    o.below = old and old.below
    o.below_home = old and old.below_home
    -- What Menu:init sets up, for the methods callers use.
    menu.show_parent = menu.show_parent or menu
    menu.item_table = menu.item_table or {}
    menu.item_table_stack = {}
    menu.paths = {}
    menu.page = 1
    menu.screen_w, menu.screen_h = Screen:getWidth(), Screen:getHeight()
    menu.dimen = Geom:new{ x = 0, y = 0, w = menu.screen_w, h = menu.screen_h }
    menu.layout = {}
    -- Several lines a row are the page's own: the stock heights would page differently.
    menu.items_max_lines = nil
    o:build()
    if old then old:free() end
    menu._list_page = o
    menu.title_bar = o:titleBar()
    menu.ges_events = {}
    menu:registerKeyEvents()
    if menu.item_table.current then
        menu.page = Menu.getPageNumber(menu, menu.item_table.current)
    end
    o:update()
    return o
end

function ListPage:build()
    local menu = self.menu
    local list
    local style = self.style
    list = ScrollList.new({}, function(i, pos) self:tapRow(i, pos) end, {
        row_h = style and style:rowHeight() or ListPage.rowHeight(self.lines),
        paint_row = function(bb, row, rect, i, cut)
            -- The cut of the next row has no dots: a tap there turns the page.
            if cut then row = setmetatable({ dots = false }, { __index = row }) end
            if style then return style:paintRow(self, bb, row, rect, i) end
            self:paintRow(bb, row, rect, i)
        end,
        cut_row = 1,
        on_scroll = function()
            if style then style:reset() end
            self:syncPage()
        end,
        row_keeps = function(pos) return self:dotsAt(pos) ~= nil end,
        foot_row = ScrollList.footRowChosen(),
    })
    -- A menu that loads more as it pages: a page forward goes through it.
    local Menu = stockMenu()
    list.turn = function(this, step)
        if step > 0 and menu.onNextPage ~= Menu.onNextPage and not self.turning then
            self.turning = true
            local ok, err = pcall(menu.onNextPage, menu)
            self.turning = false
            if not ok then logger.err("New interface: the list's next page failed:", err) end
            return true
        end
        return ScrollList.turn(this, step)
    end
    self.list = list
    local body = setmetatable({ page_owner = self }, { __index = function(_, key)
        local value = list[key]
        if type(value) == "function" then return function(_, ...) return value(list, ...) end end
        return value
    end })
    body.layout = function(_, rect) list:layout(rect) end
    body.paintTo = function(_, bb)
        local ok, err = pcall(list.paintTo, list, bb)
        if not ok then logger.err("New interface: painting the list failed:", err) end
    end
    body.onHold = function(_, ges) return self:hold(ges) end
    self.body = body
    local back_name, back_home = select(2, self:backTarget())
    local page = PageScreen:new{
        title = self.title,
        back_text = back_name or _("Back"),
        back_home = back_home or false,
        body = body,
    }
    -- The page is a child of the menu, not a window: it asks the menu's window to repaint,
    -- and its way back is the menu's.
    page.refresh = function(_, rect) self:refresh(rect) end
    page.goBack = function() self:goBack() end
    page.close = function() end
    page.onShow = function() self:onShown() end
    list.page = page
    self.page = page
    self.dots_cell = page.dots_cell
    menu[1] = page
    menu.perpage = list.per_page
end

-- A stand-in for the stock title bar, for callers that reach into it.
function ListPage:titleBar()
    local this = self
    return {
        setTitle = function(_, title) this:setTitle(title) end,
        setSubTitle = function() end,
        setLeftIcon = function(_, icon)
            this.left_icon = icon
            this:updateDots()
            this:refreshAll()
        end,
        setRightIcon = function() end,
        getHeight = function() return this.page.bar_bottom end,
        generateVerticalLayout = function() return {} end,
        -- Callers hang their own menu from the left button: it hangs from the page's dots.
        left_button = { image = { dimen = self.dots_cell } },
    }
end

function ListPage:setTitle(title)
    title = title or ""
    if self.style and self.style.pageTitle then title = self.style:pageTitle(title) end
    -- Kept on the menu too, so a level it opens saves the right title to come back to.
    self.menu.title = title
    if title == self.title then return end
    self.title = title
    self.relayout = true
end

-- Not yet shown, there is nothing to repaint: showing it paints it.
function ListPage:refresh(rect)
    local window = self:window()
    if window then UIManager:setDirty(window, "ui", rect) end
end

function ListPage:onShown()
    self.below, self.below_home = self:placeBelow()
    self:updateBack()
    self:refreshAll()
end

function ListPage:refreshAll()
    if self.relayout then
        self.relayout = false
        self.page.title = self.title
        self.page:layout()
        self.dots_cell = self.page.dots_cell
        self.menu.title_bar.left_button.image.dimen = self.dots_cell
    end
    self:refresh(self.page.dimen)
end

-- The page's dots are there while the page has actions.
function ListPage:updateDots()
    local want = #self:actions() > 0
    if want == (self.page.on_dots ~= nil) then return end
    self.page.on_dots = want and function(cell) self:openActions(cell) end or nil
    self.relayout = true
end

function ListPage:updateBack()
    local name, home = select(2, self:backTarget())
    name = name or _("Back")
    home = home or false
    if name ~= self.page.back_text or home ~= self.page.back_home then
        self.page.back_text = name
        self.page.back_home = home
        self.relayout = true
    end
end

function ListPage:goBack()
    local back = self:backTarget()
    back()
end

-- Rows ----------------------------------------------------------------------------

-- Whether the menu does something on a long press, and on which items.
function ListPage:holdRule()
    local Menu = stockMenu()
    if self.menu.onMenuHold == Menu.onMenuHold then return nil end
    for _, item in ipairs(self.menu.item_table) do
        if item.hold_callback then return "items" end
    end
    return "all"
end

local function itemText(item)
    local text = item.text_func and item.text_func() or item.text or ""
    if item.text_star_func and item.text_star_func() then text = text .. "   ★" end
    return text
end

function ListPage:goesDeeper(item)
    if item.sub_item_table ~= nil or item.sub_item_table_func then return true end
    local menu = self.menu
    return menu.itemGoesDeeper and menu:itemGoesDeeper(item) and true or false
end

--- The rows for the menu's items, as the page draws them.
function ListPage:rows()
    local menu = self.menu
    local hold = self:holdRule()
    local rows = {}
    for i, item in ipairs(menu.item_table) do
        item.idx = i
        local value = item.mandatory_func and item.mandatory_func() or item.mandatory
        local value_dim = item.mandatory_dim_func and item.mandatory_dim_func() or item.mandatory_dim or item.dim
        rows[i] = {
            item = item,
            text = (tostring(itemText(item)):gsub("\n", " ")),
            value = value ~= nil and tostring(value) or nil,
            dim = item.dim and true or false,
            value_dim = value_dim and true or false,
            bold = item.bold == true,
            current = menu.item_table.current == i,
            deeper = self:goesDeeper(item),
            dots = hold == "all" or (hold == "items" and item.hold_callback ~= nil),
        }
    end
    return rows
end

--- Show the menu's items, on the menu's page: what `Menu:updateItems` does for the page.
function ListPage:update()
    local menu = self.menu
    local list = self.list
    if self.style then self.style:reset() end
    list:setRows(self:rows())
    local page_count = list:pageCount()
    local page = math.max(1, math.min(page_count, menu.page or 1))
    list.first = (page - 1) * list.per_page + 1
    -- A row the menu marked (a search in the list found it): shown chosen until the next update.
    self.found = menu.itemnumber
    menu.itemnumber = nil
    if self.found then list:goToRow(self.found) end
    self:syncPage()
    self:updateBack()
    self:updateDots()
    self:refreshAll()
end

-- Keep the menu's paging fields true to the list, for callers that read them.
function ListPage:syncPage()
    local menu, list = self.menu, self.list
    menu.perpage = list.per_page
    menu.page = list:pageIndex()
    menu.page_num = list:pageCount()
end

--- Turn a page (the stock menu's next and previous page, without the wrap).
function ListPage:turn(step)
    ScrollList.turn(self.list, step)
    self:syncPage()
    return true
end

--- The first item on screen.
function ListPage:firstVisible()
    return self.list.first
end

-- A row's dots: the tap target, at the row's right end.
function ListPage:dotsRect(rect)
    local d = D.dots
    return Geom:new{ x = px(d.cx - d.w / 2), y = rect.y + math.floor((rect.h - px(d.h)) / 2), w = px(d.w), h = px(d.h) }
end

--- The index of the row whose dots hold `pos`, if any.
function ListPage:dotsAt(pos)
    local list = self.list
    if not list.per_page then return nil end
    for i = list.first, math.min(#list.rows, list.first + list.per_page - 1) do
        if list.rows[i].dots and self:dotsRect(list:rowRect(i)):contains(pos) then return i end
    end
end

function ListPage:dotsIcon(open)
    local key = open and "dots_open_icon" or "dots_icon"
    if not self[key] then
        self[key] = IconWidget:new{ file = open and "resources/icons/library/dots.svg" or "resources/icons/library/dots-grey.svg",
            width = px(D.dots.icon_w), height = px(D.dots.icon_h), alpha = true }
    end
    return self[key]
end

--[[--
Paint row `i`'s dots, in the row at `rect`, their middle at `mid_y` (default: the
middle of the dots' tap target), drawn open while lit. Returns the icon's left edge.
]]
function ListPage:paintDots(bb, i, rect, mid_y)
    local dots = self:dotsRect(rect)
    local open = self.dots_lit == i
    if open then DesignTokens.paintOpenControl(bb, dots) end
    local icon = self:dotsIcon(open)
    local size = icon:getSize()
    local x = dots.x + math.floor((dots.w - size.w) / 2)
    mid_y = mid_y or dots.y + math.floor(dots.h / 2)
    icon:paintTo(bb, x, mid_y - math.floor(size.h / 2))
    return x
end

function ListPage:paintRow(bb, row, rect, i)
    local r = ScrollList.D.row
    if row.current or self.found == i or self.lit == i then
        DesignTokens.paintActiveFill(bb, rect.x, rect.y, px(r.fill_right) - rect.x, rect.h)
    end
    local baseline = rect.y + px(r.baseline)
    local right = px(r.right)
    if row.dots then
        -- The dots stand on the first line, as the value does.
        right = self:paintDots(bb, i, rect, baseline - px(5)) - px(D.dots.gap)
    end
    if row.deeper then
        local chevron = LibraryPieces.text("›", face(font.regular, D.chevron.size), row.dim and colour.disabled or colour.ink)
        local box = px(D.chevron.box)
        LibraryPieces.paintAtBaseline(bb, chevron, right - box + math.floor((box - chevron:getWidth()) / 2), baseline)
        chevron:free()
        right = right - box - px(r.value_gap) / 2
    end
    local text_right = right
    if row.value and row.value ~= "" then
        local value = LibraryPieces.text(row.value, face(font.italic, r.value_size),
            row.value_dim and colour.disabled or colour.ink, math.floor((right - px(r.x)) / 2))
        LibraryPieces.paintAtBaseline(bb, value, right - value:getWidth(), rect.y + px(r.value_baseline))
        text_right = right - value:getWidth() - px(r.value_gap)
        value:free()
    end
    local x = px(r.x)
    local text_w = math.max(px(r.size), text_right - x)
    local fg = row.dim and colour.disabled or colour.ink
    local text_face = face(row.bold and font.bold or font.regular, r.size)
    if self.lines > 1 or row.text:sub(1, #TextBoxWidget.PTF_HEADER) == TextBoxWidget.PTF_HEADER then
        local box = TextBoxWidget:new{
            text = row.text, face = text_face, fgcolor = fg, width = text_w,
            line_height = D.line_h / r.size - 1,
            height = self.lines * px(D.line_h), height_overflow_show_ellipsis = true,
        }
        box:paintTo(bb, x, baseline - box:getBaseline())
        box:free()
    else
        local label = LibraryPieces.text(row.text, text_face, fg, text_w)
        LibraryPieces.paintAtBaseline(bb, label, x, baseline)
        label:free()
    end
    DesignTokens.paintLightRule(bb, px(r.x), rect.y + rect.h - line(1), px(r.right) - px(r.x), line(1))
end

-- Light a row (its fill) or its dots for a moment at the tap, then run `fn`.
function ListPage:litFor(field, i, rect, fn)
    local window = self:window()
    if window then
        self[field] = i
        UIManager:setDirty(window, "fast", rect)
        UIManager:forceRePaint()
        self[field] = nil
        UIManager:setDirty(window, "ui", rect)
    end
    fn()
end

-- Where in its row a touch fell, as the stock menu tells its callbacks (0 to 1 each way).
local function relative(pos, rect)
    return { x = (pos.x - rect.x) / rect.w, y = (pos.y - rect.y) / rect.h }
end

function ListPage:tapRow(i, pos)
    local list = self.list
    local row = list.rows[i]
    local rect = list:rowRect(i)
    if row.dots and self:dotsRect(rect):contains(pos) then
        local dots = DesignTokens.openControlRect(self:dotsRect(rect))
        self:litFor("dots_lit", i, dots, function() self.menu:onMenuHold(row.item, relative(pos, rect)) end)
        return
    end
    self.found = nil
    self:litFor("lit", i, rect, function() self.menu:onMenuSelect(row.item, relative(pos, rect)) end)
end

-- A long press on a row does what it did; elsewhere it is the list's (a drag of the bar).
function ListPage:hold(ges)
    local list = self.list
    if list:zoneAt(ges.pos) == "list" and self:holdRule() then
        for i = list.first, math.min(#list.rows, list.first + list.per_page - 1) do
            local rect = list:rowRect(i)
            if rect:contains(ges.pos) then
                self.menu:onMenuHold(list.rows[i].item, relative(ges.pos, rect))
                return true
            end
        end
    end
    return list:onHold(ges)
end

-- The page's actions --------------------------------------------------------------

--- What the page's dots hold: `{ { text, callback, own_menu } }`.
function ListPage:actions()
    local Menu = stockMenu()
    local menu = self.menu
    local actions = {}
    if self.style then
        actions = self.style:actions()
        if self.list:scrolls() then
            table.insert(actions, { text = _("Find…"), callback = function() self:showFind() end })
        end
        return actions
    end
    if self.left_icon and menu.onLeftButtonTap ~= Menu.onLeftButtonTap then
        local own_menu = self.left_icon ~= "plus"
        table.insert(actions, { text = own_menu and _("Actions…") or _("Add…"), own_menu = own_menu,
            callback = function() menu:onLeftButtonTap() end })
    end
    if menu.onLeftButtonHold ~= Menu.onLeftButtonHold then
        table.insert(actions, { text = _("More…"), callback = function() menu:onLeftButtonHold() end })
    end
    if self.list:scrolls() then
        table.insert(actions, { text = _("Find…"), callback = function() self:showFind() end })
    end
    return actions
end

function ListPage:openActions(cell)
    local actions = self:actions()
    if #actions == 0 then return end
    if #actions == 1 and actions[1].own_menu then
        -- The caller's own menu is the page's actions: it hangs from the dots.
        self.page.dots_open = true
        self:refresh(DesignTokens.openControlRect(cell))
        UIManager:forceRePaint()
        self.page.dots_open = false
        self:refresh(DesignTokens.openControlRect(cell))
        actions[1].callback()
        return
    end
    local LayeredMenu = require("ui/widget/layeredmenu")
    local items = {}
    for _, action in ipairs(actions) do
        table.insert(items, { text = action.text, row_kind = "dialog", callback = action.callback })
    end
    local edge = px(D.menu_edge)
    local top = self.page.bar_bottom + edge
    self.page:setDotsOpen(true)
    self.actions_menu = LayeredMenu:new{
        title = self.title,
        item_table = items,
        design_w = D.menu_w,
        anchor = cell,
        bounds = Geom:new{ x = edge, y = top, w = Screen:getWidth() - 2 * edge, h = Screen:getHeight() - edge - top },
        close_callback = function()
            self.actions_menu = nil
            self.page:setDotsOpen(false)
        end,
    }
    UIManager:show(self.actions_menu)
end

-- The stock footer's search: a word anywhere in a row, or the first letters of one.
function ListPage:showFind()
    local InputDialog = require("ui/widget/inputdialog")
    local menu = self.menu
    local dialog
    local function find(letter)
        local text = dialog:getInputText()
        if text == "" then return end
        UIManager:close(dialog)
        if letter then menu.search_index = nil end
        menu:goToMenuItemMatching(text, letter)
    end
    dialog = InputDialog:new{
        title = _("Find in the list"),
        input = menu.search_index and menu.search_string or nil,
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("First letters"), callback = function() find(true) end },
            { text = _("Find"), is_enter_default = true, callback = function() find(false) end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function ListPage:free()
    for _, key in ipairs({ "dots_icon", "dots_open_icon" }) do
        if self[key] then self[key]:free() end
        self[key] = nil
    end
    if self.style then self.style:free() end
end

--- The menu has closed: let go of what a style holds (covers). Shown again, it reads them again.
function ListPage:closed()
    if self.style then self.style:free() end
end

-- Taking over ---------------------------------------------------------------------

--[[--
Turn `menu`, from inside `Menu:init`, into the page, or leave it be. Returns true if
adopted; `Menu:init` then returns at once.
]]
function ListTakeovers.adoptMenu(menu)
    if not UnifiedInterface.isEnabled() then return false end
    if not menu._list_page and not ListTakeovers.suits(menu) then return false end
    return UnifiedInterface.try("the list page", function()
        if ListTakeovers.fail_for_test then error("made to fail by a test") end
        ListPage.adopt(menu)
        return true
    end, function()
        -- Back to the stock menu, which builds as before.
        if menu._list_page then menu._list_page:free() end
        menu._list_page, menu.title_bar, menu[1] = nil, nil, nil
        menu.ges_events = {}
        return false
    end) and true or false
end

return ListTakeovers
