--[[--
Where the new interface's page of text takes over from the stock text viewer
(`TextViewer`). Its `init` asks here first; while the new interface is on (see
@{ui.unifiedinterface}) and the content suits a page, the viewer being built is turned
into a page (@{ui.widget.pagescreen}) whose body is the text (@{ui.widget.textpage}),
so none of its callers change: they `new` it, `show` it, and close it with
`UIManager:close` or `onClose` as before, and `close_callback` runs on the way back.

* The page's title is the viewer's title (or the file's name), and its way back names
  the place under it where that is known (a book, the home, a page, a list), else
  "Back".
* The text is set in the house's running type and turns by whole pages with the house
  scroll bar.
* The stock foot's buttons move behind the page's dots, in a layered menu: the
  caller's buttons first (a caller's "Close" is the page's way back, so it is left
  out), then the viewer's own (Find, and a file's pinned page) where the stock viewer
  would have shown them, then the text's type (size, fixed width, justify) unless the
  caller turned the viewer's menu off. Top and bottom are the scroll bar's.

What the page cannot show keeps the stock viewer:

* HTML and Markdown (`text_format`, or a file's suffix), which the stock viewer draws
  with its HTML engine: shown as plain text they would show their markup.
* A viewer the caller anchors to a place (`anchor`: a highlight's note, which pops up
  beside its highlight).
* A `modal` viewer: the text field's clipboard and selection, which sit over a text
  field and its keyboard.
* A caller's button whose label is only a symbol this module cannot name (a menu row
  needs words).

If building the page throws, the error is logged and the stock viewer is built as it
would have been.

@module ui.widget.texttakeovers
]]

local BD = require("ui/bidi")
local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Geom = require("ui/geometry")
local PageScreen = require("ui/widget/pagescreen")
local TextPage = require("ui/widget/textpage")
local UIManager = require("ui/uimanager")
local UnifiedInterface = require("ui/unifiedinterface")
local util = require("util")
local _ = require("gettext")

local px = DesignTokens.px

-- The dots' menu, as the home's: its width, its gap under the dots, its margin.
local MENU = { design_w = 280, anchor_gap = 22, edge = 12 }

local TextTakeovers = {
    fail_for_test = nil,
    MENU = MENU,
}

-- The page a viewer becomes.
local TextViewerPage = PageScreen:extend{
    name = "pagescreen",
    covers_fullscreen = true, -- hint for UIManager:_repaint()
}
TextViewerPage.__index = TextViewerPage -- (as `new` would set it) for a viewer turned into one
TextTakeovers.TextViewerPage = TextViewerPage

-- Fields ----------------------------------------------------------------------------------

-- The raw fields of a widget, so that it can be put back as it was.
local function rawCopy(widget)
    local copy = {}
    for k, v in pairs(widget) do copy[k] = v end
    return copy
end

-- Put `widget` back as the stock widget it was, ready for the stock `init`.
local function restore(widget, copy, class)
    for k in pairs(rawCopy(widget)) do widget[k] = nil end
    for k, v in pairs(copy) do widget[k] = v end
    widget.ges_events, widget.key_events = nil, nil
    setmetatable(widget, class)
    if widget._init then widget:_init() end
    widget._stock_only = true -- its own later re-inits stay stock
end

-- Labels ----------------------------------------------------------------------------------

-- The code point of each character of `s`.
local function codepoints(s)
    local points = {}
    for __, ch in ipairs(util.splitToChars(s)) do
        local b = { ch:byte(1, -1) }
        local cp = b[1]
        if #b == 2 then cp = (b[1] % 32) * 64 + b[2] % 64
        elseif #b == 3 then cp = (b[1] % 16) * 4096 + (b[2] % 64) * 64 + b[3] % 64
        elseif #b == 4 then cp = (b[1] % 8) * 262144 + (b[2] % 64) * 4096 + (b[3] % 64) * 64 + b[4] % 64
        end
        table.insert(points, cp)
    end
    return points
end

-- Whether a code point is a symbol, not a letter or digit: ASCII punctuation, general
-- punctuation (with bidi isolates), arrows and the symbol blocks, private use (icon fonts).
local function isSymbol(cp)
    if cp < 0x80 then
        return not ((cp >= 0x30 and cp <= 0x39) or (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A))
    end
    return (cp >= 0x2000 and cp <= 0x206F) or (cp >= 0x2190 and cp <= 0x2BFF)
        or (cp >= 0xE000 and cp <= 0xF8FF) or cp >= 0xF0000
end

-- A label with the bidi isolates the stock code wraps arrows in taken out.
local function bare(label)
    local kept = {}
    for __, ch in ipairs(util.splitToChars(label)) do
        local cp = codepoints(ch)[1]
        if not (cp >= 0x2066 and cp <= 0x2069) and not (cp >= 0x200E and cp <= 0x200F) then table.insert(kept, ch) end
    end
    return table.concat(kept)
end

--[[--
Words for a stock button's label, for a menu row: the label itself when it has a letter
or a digit; a name for a symbol the stock screens use as a label (a bookmark's arrows
and bin); nil when it is a symbol with no name here.
]]
function TextTakeovers.labelFor(label)
    if type(label) ~= "string" or label == "" then return nil end
    for __, cp in ipairs(codepoints(label)) do
        if not isSymbol(cp) then return label end
    end
    local prev, next_, first, last = BD.getArrowLabels()
    local names = {
        [bare(prev)] = _("Previous"), [bare(next_)] = _("Next"),
        [bare(first)] = _("First"), [bare(last)] = _("Last"),
        ["\u{F48E}"] = _("Delete"), -- a bin, from an icon font
    }
    return names[bare(label)]
end

-- What suits a page ---------------------------------------------------------------------

-- Whether the viewer would draw its text as HTML (as the stock init decides it).
local function isHtml(viewer)
    local format = viewer.text_format or (viewer.file and string.lower(util.getFileNameSuffix(viewer.file))) or ""
    return not viewer.force_txt and viewer.html_text_formats[format] and true or false
end

--- Whether a viewer's content suits the page: plain text, not tied to a place or a text
-- field, every caller's button nameable. Returns the answer and, when false, why.
function TextTakeovers.fits(viewer)
    if isHtml(viewer) then return false, "html" end
    if viewer.anchor then return false, "anchored" end
    if viewer.modal then return false, "modal" end
    for __, row in ipairs(viewer.buttons_table or {}) do
        for k = 1, #row do
            local button = row[k]
            local text = button.text_func and button.text_func() or button.text
            if not TextTakeovers.labelFor(text) then return false, "symbol" end
        end
    end
    return true
end

-- The way back ------------------------------------------------------------------------------

--[[--
The name of the place a page shown now goes back to: the window under it, skipping
toasts, hidden windows and layered menus (a popover over a place, closed by then or
left over it). A book is named by its title; the home and the book list by their bars'
titles; a page, or another full screen with a title, by that title. Else "Back".
]]
function TextTakeovers.backName()
    for widget in UIManager:topdown_widgets_iter() do
        if not (widget.invisible or widget.toast or widget.name == "layeredmenu") then
            if widget.name == "ReaderUI" then
                local title = widget.doc_props and widget.doc_props.display_title
                if title and title ~= "" then return title end
            elseif widget.top_bar and type(widget.top_bar.title) == "string" and widget.top_bar.title ~= "" then
                -- Home's bar: the way back goes to Home, a bare chevron.
                return widget.top_bar.title, widget.name == "libraryhome"
            elseif (widget.covers_fullscreen or widget.name == "pagescreen")
                    and type(widget.title) == "string" and widget.title ~= "" then
                return widget.title
            end
            return _("Back")
        end
    end
    return _("Back")
end

-- The page ---------------------------------------------------------------------------------

-- What the takeover reads from the viewer, through its class, so the class's defaults count.
local FIELDS = { "title", "text", "file", "text_type", "text_types", "alignment", "alignment_strict", "lang",
    "para_direction_rtl", "auto_para_direction", "fgcolor", "buttons_table", "add_default_buttons", "show_menu",
    "text_selection_callback", "page_turn_callback_prev", "page_turn_callback_next" }

--[[--
The settings a viewer starts with, as the stock init reads them: the reader's saved ones
for its kind of text, else the kind's defaults; and a file's pinned page.
]]
local function startSettings(f)
    local saved = G_reader_settings:readSetting("textviewer_text_types")
    local s = saved and saved[f.text_type] or f.text_types[f.text_type] or f.text_types.general
    local pinned
    if f.file then
        local pinned_pages = G_reader_settings:readSetting("textviewer_pinned_pages")
        pinned = pinned_pages and pinned_pages[f.file]
    end
    return { monospace = s.monospace_font, font_size = s.font_size, justified = s.justified, pinned = pinned }
end

function TextTakeovers.adoptTextViewer(viewer)
    if viewer._stock_only or not UnifiedInterface.isEnabled() then return false end
    local class = getmetatable(viewer)
    local copy = rawCopy(viewer)
    return UnifiedInterface.try("the page of text", function()
        if TextTakeovers.fail_for_test then error("made to fail by a test") end
        if not TextTakeovers.fits(viewer) then return false end
        local f = {}
        for __, k in ipairs(FIELDS) do f[k] = viewer[k] end
        f.stock_class = class
        local s = startSettings(f)
        local fgcolor = f.fgcolor
        if fgcolor == class.fgcolor then fgcolor = nil end -- the stock default: the house's ink
        viewer.text_settings = s
        viewer.pinned_page = s.pinned
        viewer.viewer_fields = f
        viewer.body = TextPage.new{
            text = tostring(f.text or ""), font_size = s.font_size, monospace = s.monospace, justified = s.justified,
            alignment = f.alignment, alignment_strict = f.alignment_strict, lang = f.lang,
            para_direction_rtl = f.para_direction_rtl, auto_para_direction = f.auto_para_direction,
            fgcolor = fgcolor,
            on_selection = function(...) viewer:handleTextSelection(...) end,
        }
        viewer.title = f.title or (f.file and select(2, util.splitFilePathName(f.file))) or ""
        viewer.back_text, viewer.back_home = TextTakeovers.backName()
        viewer.back_home = viewer.back_home or false
        viewer.on_back = function()
            if viewer.close_callback then viewer.close_callback() end
        end
        viewer.on_dots = function(cell) viewer:showDotsMenu(cell) end
        setmetatable(viewer, TextViewerPage)
        viewer:init()
        return true
    end, function()
        restore(viewer, copy, class)
        return false
    end)
end

function TextViewerPage:init()
    PageScreen.init(self)
    if Device:hasKeys() then
        self.key_events.ScrollOrPrev = { { Device.input.group.PgBack }, event = "ScrollOrNavigate", args = -1 }
        self.key_events.ScrollOrNext = { { Device.input.group.PgFwd }, event = "ScrollOrNavigate", args = 1 }
    end
end

-- The stock viewer's way out, for callers that call it: the page's way back.
function TextViewerPage:onClose()
    self:goBack()
    return true
end

-- A page key turns a page; past either end, the caller's own next or previous (a
-- bookmark's neighbours), as the stock viewer does.
function TextViewerPage:onScrollOrNavigate(direction)
    if self.body:turn(direction) then return true end
    local f = self.viewer_fields
    local callback = direction > 0 and f.page_turn_callback_next or f.page_turn_callback_prev
    if callback then
        callback()
        return true
    end
    return false
end

-- A selection goes to the caller's callback, else to the clipboard, as in the stock viewer.
function TextViewerPage:handleTextSelection(...)
    return self.viewer_fields.stock_class.handleTextSelection(self, ...)
end

-- The dots' menu ----------------------------------------------------------------------------

-- Whether the stock viewer would add its own buttons (Find, top, bottom, close; a file's pins).
function TextViewerPage:hasOwnButtons()
    local f = self.viewer_fields
    return f.add_default_buttons or not f.buttons_table
end

-- A caller's button as a menu row: the menu closes first, then the button does its thing.
function TextViewerPage:buttonItem(button)
    return {
        text_func = function()
            return TextTakeovers.labelFor(button.text_func and button.text_func() or button.text) or ""
        end,
        enabled_func = function()
            if button.enabled_func then return button.enabled_func() end
            return button.enabled ~= false
        end,
        callback = function()
            if self.dots_menu then self.dots_menu:closeAll() end
            if button.callback then button.callback() end
        end,
    }
end

--- The rows behind the dots.
function TextViewerPage:menuItems()
    local items = {}
    local f = self.viewer_fields
    for __, row in ipairs(f.buttons_table or {}) do
        if #row == 0 and items[#items] then items[#items].separator = true end
        for k = 1, #row do
            local button = row[k]
            if button.text ~= _("Close") then table.insert(items, self:buttonItem(button)) end
        end
    end
    if items[#items] then items[#items].separator = true end
    if self:hasOwnButtons() then
        table.insert(items, {
            text = _("Find…"),
            row_kind = "dialog",
            callback = function()
                if self.dots_menu then self.dots_menu:closeAll() end
                self:findDialog()
            end,
        })
        table.insert(items, {
            text = _("Find next"),
            enabled_func = function() return self.found_at ~= nil end,
            callback = function()
                if self.dots_menu then self.dots_menu:closeAll() end
                self._find_next = true
                self:findCallback()
            end,
        })
        if f.file then self:addPinItems(items) end
    end
    if items[#items] then items[#items].separator = true end
    if f.show_menu ~= false then
        table.insert(items, { text = _("Text"), sub_item_table = self:textItems() })
    end
    return items
end

function TextViewerPage:addPinItems(items)
    local Notification = require("ui/widget/notification")
    local file = self.viewer_fields.file
    table.insert(items, {
        text = _("Pin this page"),
        callback = function()
            self.pinned_page = self.body:firstChar()
            local pinned_pages = G_reader_settings:readSetting("textviewer_pinned_pages", {})
            pinned_pages[file] = self.pinned_page
            UIManager:show(Notification:new{ text = _("Page pinned") })
        end,
    })
    table.insert(items, {
        text = _("Go to pinned page"),
        enabled_func = function() return self.pinned_page ~= nil end,
        callback = function() self.body:goToChar(self.pinned_page) end,
    })
    table.insert(items, {
        text = _("Remove pinned page"),
        enabled_func = function() return self.pinned_page ~= nil end,
        callback = function()
            self.pinned_page = nil
            local pinned_pages = G_reader_settings:readSetting("textviewer_pinned_pages")
            if pinned_pages then
                pinned_pages[file] = nil
                if next(pinned_pages) == nil then G_reader_settings:delSetting("textviewer_pinned_pages") end
            end
            UIManager:show(Notification:new{ text = _("Pinned page removed") })
        end,
    })
end

-- Save the type settings for this kind of text, as the stock viewer does.
function TextViewerPage:saveTextSettings()
    local s = self.text_settings
    local saved = G_reader_settings:readSetting("textviewer_text_types", {})
    saved[self.viewer_fields.text_type] = { monospace_font = s.monospace, font_size = s.font_size, justified = s.justified }
end

function TextViewerPage:setTextOption(key, value)
    self.text_settings[key] = value
    self:saveTextSettings()
    self.body:setOption(key, value)
end

--- The text's type: its size (the stock viewer's numbers, 12 to 30), fixed width, justify.
function TextViewerPage:textItems()
    local s = self.text_settings
    return {
        {
            text = _("Font size"),
            row_kind = "number",
            value_func = function() return tostring(s.font_size) end,
            decrease_callback = function()
                if s.font_size > 12 then self:setTextOption("font_size", s.font_size - 1) end
            end,
            increase_callback = function()
                if s.font_size < 30 then self:setTextOption("font_size", s.font_size + 1) end
            end,
        },
        {
            text = _("Monospace font"),
            checked_func = function() return s.monospace end,
            callback = function() self:setTextOption("monospace", not s.monospace) end,
        },
        {
            text = _("Justify"),
            checked_func = function() return s.justified end,
            callback = function() self:setTextOption("justified", not s.justified) end,
        },
    }
end

function TextViewerPage:showDotsMenu(anchor)
    if self.dots_menu then return end
    -- Lit at the tap, before the menu is built (lean 7). PageScreen leaves that to the
    -- page's owner: the list pages light theirs their own way.
    self:setDotsOpen(true)
    UIManager:forceRePaint()
    local LayeredMenu = require("ui/widget/layeredmenu")
    local margin = px(MENU.edge)
    local top = self.bar_bottom + margin
    self.dots_menu = LayeredMenu:new{
        title = _("Menu"),
        item_table = self:menuItems(),
        design_w = MENU.design_w,
        anchor = anchor,
        anchor_gap = MENU.anchor_gap,
        bounds = Geom:new{ x = margin, y = top, w = self.dimen.w - 2 * margin, h = self.dimen.h - margin - top },
        close_callback = function()
            self.dots_menu = nil
            if UIManager:isWidgetShown(self) then self:setDotsOpen(false) end
        end,
    }
    UIManager:show(self.dots_menu)
end

-- Find ---------------------------------------------------------------------------------------

-- The stock search box (a text field is another piece of the new interface's work).
function TextViewerPage:findDialog()
    self.is_txt = true -- the stock box offers "Case sensitive" for plain text
    return self.viewer_fields.stock_class.findDialog(self)
end

--[[--
Find the search text (after the last match for "Find next" when it is on the page on
screen, else from the top of that page; from the start for "Find first"), mark it in
bold and show its page. "Not found." is a toast.
]]
function TextViewerPage:findCallback(input_dialog)
    if input_dialog then
        self.search_value = input_dialog:getInputText()
        if self.search_value == "" then return end
        UIManager:close(input_dialog)
    end
    if not self.search_value or self.search_value == "" then return end
    local body = self.body
    local start = 1
    if self._find_next then
        if self.found_at and body:pageOfChar(self.found_at) == body:pageIndex() then
            start = self.found_at + 1
        else
            start = body:firstChar()
        end
    end
    local char_pos = util.stringSearch(body:shownChars(), self.search_value, self.case_sensitive, start)
    if char_pos > 0 then
        self.found_at = char_pos
        self._find_next = true
        body:setMark(char_pos, #util.splitToChars(self.search_value))
    else
        self.found_at = nil
        self._find_next = false
        body:setMark(nil)
        local Notification = require("ui/widget/notification")
        UIManager:show(Notification:new{ text = _("Not found.") })
    end
end

return TextTakeovers
