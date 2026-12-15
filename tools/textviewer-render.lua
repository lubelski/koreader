-- Windowless renders of the stock text viewer and the page it becomes in the new interface.
-- Run by `tools/library-render.sh text-viewer <library template>` as a user patch; do not
-- load it on a device.
--
-- Three texts, each drawn by the stock viewer (the new interface off) and then as a page:
-- a long plain text (Stave One of A Christmas Carol, from the template's public-domain
-- book), a fixed-width text (a stylesheet, with the CSS viewer's Prettify button), and a
-- text with a caller's own buttons (a catalogue's download dialog). The long text is
-- paged, its scroll control shown, its dots opened, a word found. Each pair is also
-- saved side by side (`pair-*.png`, the stock viewer on the left). Checks go to checks.txt.
local Blitbuffer = require("ffi/blitbuffer")
local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local time = require("ui/time")
local util = require("util")
local Screen = Device.screen
local px = DesignTokens.px

local out = assert(os.getenv("LIBRARY_RENDER_DIR"), "LIBRARY_RENDER_DIR not set")
local log = io.open(out .. "/checks.txt", "w")
local function say(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    log:write(table.concat(parts, " "), "\n")
    log:flush()
end

-- Render stand-ins, as in tools/library-render.lua.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
G_reader_settings:delSetting("textviewer_text_types")
G_reader_settings:delSetting("textviewer_pinned_pages")
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function homeScreen() return FM() and FM().libraryhome and FM().libraryhome.screen end
local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end

local function tap(x, y)
    UIManager:sendEvent(Event:new("Gesture", {
        ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
    }))
end
local function tapIn(rect) tap(rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2)) end

local grabs = {}
local function shoot(name, save)
    local bb = Blitbuffer.new(W, H, Blitbuffer.TYPE_BB8)
    bb:blitFrom(Screen.bb)
    local data = ffi.cast("uint8_t*", bb.data)
    for y = 0, H - 1 do
        local row = data + y * bb.stride
        for x = 0, W - 1 do row[x] = math.floor(row[x] / 17 + 0.5) * 17 end
    end
    if grabs[name] then grabs[name]:free() end
    grabs[name] = bb
    if save ~= false then bb:writePNG(out .. "/" .. name .. ".png") end
end

-- Pixels that differ outside each rect in `skip`, with where.
local function diff(a, b, skip)
    local n = 0
    local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    for y = 0, H - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = 0, W - 1 do
            if ra[x] ~= rb[x] then
                local skipped = false
                for _, r in ipairs(skip or {}) do
                    if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then skipped = true break end
                end
                if not skipped then
                    n = n + 1
                    x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
                end
            end
        end
    end
    if n == 0 then return 0 end
    return string.format("%d (in x %d..%d, y %d..%d)", n, x0, x1, y0, y1)
end

-- Two grabs side by side, the stock one on the left, a white gap with a rule between.
local function pair(name, left, right)
    local gap = px(24)
    local bb = Blitbuffer.new(2 * W + gap, H, Blitbuffer.TYPE_BB8)
    bb:fill(Blitbuffer.COLOR_WHITE)
    bb:blitFrom(grabs[left], 0, 0, 0, 0, W, H)
    bb:blitFrom(grabs[right], W + gap, 0, 0, 0, W, H)
    bb:paintRect(W + math.floor(gap / 2) - 1, 0, 2, H, Blitbuffer.COLOR_BLACK)
    bb:writePNG(out .. "/" .. name .. ".png")
    bb:free()
end

-- The rows of the top layer of an open layered menu, by label.
local function menuRow(menu, text)
    local layer = menu.layers[#menu.layers]
    for i, item in ipairs(layer.item_table) do
        local label = item.text_func and item.text_func() or item.text or ""
        if label == text then return layer:rowRect(i) end
    end
    error("no menu row " .. text)
end

-- The texts ---------------------------------------------------------------------------

local TextViewer = require("ui/widget/textviewer")

-- Stave One of A Christmas Carol, as plain text, from the template's book; written to a
-- text file in the copied library, as a reader's own text file would be.
local function christmasCarolFile()
    local books = G_reader_settings:readSetting("home_dir")
    local epub = books .. "/Dickens, Charles/A Christmas Carol.epub"
    local Archiver = require("ffi/archiver")
    local reader = Archiver.Reader:new()
    assert(reader:open(epub), "no Christmas Carol in the template")
    local html
    for entry in reader:iterate() do
        if entry.path:match("_46%-h%-0%.htm%.xhtml$") then html = reader:extractToMemory(entry.path) end
    end
    reader:close()
    assert(html, "no text in the book")
    -- Stave One's paragraphs, each on one line, as a text file would hold them.
    local from = html:find('id="link1"', 1, true)
    local to = html:find('id="link2"', from, true)
    local paragraphs = { "STAVE ONE.\nMARLEY’S GHOST." }
    for p in html:sub(from, to):gmatch("<p[^>]*>(.-)</p>") do
        p = util.htmlEntitiesToUtf8((p:gsub("<[^>]+>", "")))
        p = util.trim((p:gsub("%s+", " ")))
        if p ~= "" then table.insert(paragraphs, p) end
    end
    local text = table.concat(paragraphs, "\n\n")
    local path = books .. "/Documents/A Christmas Carol, Stave One.txt"
    local f = assert(io.open(path, "w"))
    f:write(text)
    f:close()
    return path, text
end

local CSS = [[
/* A plain stylesheet for a novel */
body { margin: 0; padding: 0; text-align: justify; }
h1, h2, h3 { text-align: center; font-weight: bold; page-break-before: always; margin: 2em 0 1em; }
h2.chapter { font-size: 1.4em; letter-spacing: 0.05em; }
p { text-indent: 1.2em; margin: 0; widows: 2; orphans: 2; }
p.first, h2 + p { text-indent: 0; }
p.first::first-letter { font-size: 2.6em; float: left; line-height: 0.9; margin: 0.05em 0.08em 0 0; }
blockquote { margin: 1em 2em; font-style: italic; }
.smallcaps { font-variant: small-caps; }
.center { text-align: center; text-indent: 0; }
hr.section { border: none; text-align: center; margin: 1.5em 0; }
hr.section::after { content: "* * *"; }
img { max-width: 100%; display: block; margin: 1em auto; }
table.contents { width: 100%; border-collapse: collapse; }
table.contents td { padding: 0.2em 0.4em; vertical-align: top; }
table.contents td.page { text-align: right; width: 3em; }
.footnote { font-size: 0.8em; line-height: 1.3; }
.footnote a.back { text-decoration: none; }
@media (max-width: 600px) { blockquote { margin: 1em; } }
]]

local function cssViewer()
    local viewer
    viewer = TextViewer:new{
        title = "stylesheet.css",
        text = CSS,
        text_type = "code",
        para_direction_rtl = false,
        auto_para_direction = false,
        add_default_buttons = true,
        buttons_table = { { { text = "Prettify", callback = function() say("Prettify ran") end } } },
    }
    return viewer
end

local ran = {}
local function catalogueViewer()
    local B, S, E = TextBoxWidget.PTF_BOLD_START, TextBoxWidget.PTF_BOLD_END, TextBoxWidget.PTF_HEADER
    local text = table.concat({ E,
        B, "Download folder", S, "\nBooks\n\n",
        B, "Download filename", S, "\nMary Shelley - Frankenstein.epub\n\n",
        B, "Book description", S, "\n",
        "Frankenstein; or, The Modern Prometheus is a novel by Mary Shelley, first published in 1818. ",
        "Victor Frankenstein, a young scientist, creates a living being from lifeless matter and then ",
        "abandons it. The creature, rejected by everyone it meets, seeks out its maker, and the two pursue ",
        "each other to the Arctic ice.\n\nThe story is told in letters by the explorer Robert Walton, who ",
        "meets Frankenstein in the far north and writes down his account." })
    local viewer
    local function run(what) return function() table.insert(ran, what) end end
    viewer = TextViewer:new{
        title = "Project Gutenberg",
        text = text,
        text_type = "book_info",
        buttons_table = {
            { { text = "EPUB", callback = run("epub") }, { text = "EPUB (no images)", callback = run("epub3") } },
            { { text = "Kindle", callback = run("kindle") }, { text = "Plain text", callback = run("txt") } },
            {},
            { { text = "Choose folder", callback = run("folder") }, { text = "Change filename", callback = run("filename") } },
            { { text = "Book cover", callback = run("cover") }, { text = "Close", callback = function() viewer:onClose() end } },
        },
    }
    return viewer
end

local carol_path
local function carolViewer(stock)
    if stock then
        -- The stock viewer titles a file with its whole path, a local one here: give the name.
        return TextViewer:new{ file = carol_path, title = "A Christmas Carol, Stave One.txt", title_multilines = true,
            text = util.readFromFile(carol_path, "rb"), text_type = "file_content" }
    end
    TextViewer.openFile(carol_path) -- the file browser's "Open with: Text viewer"
    return topWidget()
end

local TextViewerPage = require("ui/widget/texttakeovers").TextViewerPage
local current
local function show(widget) current = widget UIManager:show(widget) end
local function setInterface(on)
    G_reader_settings:saveSetting("unified_interface", on)
    G_reader_settings:saveSetting("reading_bars_on_tap", on)
end

local steps = {
    -- The stock viewer, with the new interface off.
    function()
        carol_path = christmasCarolFile()
        setInterface(false)
        show(carolViewer(true))
        say("with the new interface off, the stock viewer is built (want true):", getmetatable(current) == TextViewer)
    end,
    function() shoot("11-stock-plain-text"); UIManager:close(current) end,
    function() show(cssViewer()) end,
    function() shoot("12-stock-fixed-width"); UIManager:close(current) end,
    function() show(catalogueViewer()) end,
    function() shoot("13-stock-caller-buttons"); UIManager:close(current) end,
    -- The page, with the new interface on.
    function()
        setInterface(true)
        UIManager:setDirty("all", "full")
    end,
    function()
        shoot("00-home", false)
        current = carolViewer()
        say("the viewer became a page (want true):", getmetatable(current) == TextViewerPage)
        say("its title is the file's name:", current.title)
        say("it goes back to:", current.back_text)
        say("pages:", current.body:pageCount(), "lines a page:", current.body.lines_per_page)
    end,
    function()
        shoot("01-plain-text")
        tap(math.floor(W * 3 / 4), math.floor(H / 2))
    end,
    function()
        shoot("02-plain-text-next-page")
        say("a tap on the right half turned to page 2 (want 2):", current.body:pageIndex())
        say("the page turn changes nothing in the bar (pixels changed, want 0):",
            diff(grabs["01-plain-text"], grabs["02-plain-text-next-page"], { current.body_rect }))
        tap(W - px(8), math.floor(H / 2))
    end,
    function()
        shoot("03-scroll-control")
        say("the control changes nothing outside itself (pixels changed, want 0):",
            diff(grabs["02-plain-text-next-page"], grabs["03-scroll-control"], { current.body.list:controlRegion() }))
        tap(math.floor(W / 2), math.floor(H / 2)) -- hides the control
    end,
    function()
        shoot("03b-control-hidden", false)
        say("a tap on the text hides the control and turns no page (pixels changed, want 0):",
            diff(grabs["02-plain-text-next-page"], grabs["03b-control-hidden"]))
        tapIn(current.dots_cell)
    end,
    function()
        shoot("04-dots-menu")
        local menu = current.dots_menu
        local skip = { DesignTokens.openControlRect(current.dots_cell) }
        for _, layer in ipairs(menu.layers) do table.insert(skip, layer:outerRegion()) end
        say("the dots menu changes nothing outside itself and the open dots (pixels changed, want 0):",
            diff(grabs["02-plain-text-next-page"], grabs["04-dots-menu"], skip))
        tapIn(menuRow(menu, "Text"))
    end,
    function()
        shoot("05-text-type")
        tap(px(20), H - px(20)) -- outside the menu
    end,
    function()
        shoot("06-menu-closed", false)
        say("closing the menu restores the page (pixels changed, want 0):",
            diff(grabs["02-plain-text-next-page"], grabs["06-menu-closed"]))
        current.search_value = "humbug"
        current._find_next = false
        current:findCallback()
    end,
    function()
        shoot("07-found")
        say("Find showed the page with the first humbug (want the page of the match, true):",
            current.body:pageIndex() == current.body:pageOfChar(current.found_at), current.body:pageIndex())
        current.body:showPage(current.body:pageCount())
    end,
    function()
        shoot("08-last-page")
        tapIn(Geom:new{ x = 0, y = 0, w = current.back_x + px(20), h = px(64) })
    end,
    function()
        shoot("09-back-home", false)
        say("the way back closed the page (want false):", UIManager:isWidgetShown(current))
        say("...and the home is as it was (pixels changed, want 0):", diff(grabs["00-home"], grabs["09-back-home"]))
        show(cssViewer())
        say("fixed-width text became a page (want true):", getmetatable(current) == TextViewerPage)
    end,
    function()
        shoot("21-fixed-width")
        UIManager:close(current)
    end,
    function()
        show(catalogueViewer())
        say("a text with a caller's buttons became a page (want true):", getmetatable(current) == TextViewerPage)
    end,
    function()
        shoot("31-caller-buttons")
        tapIn(current.dots_cell)
    end,
    function()
        shoot("32-caller-buttons-in-the-dots")
        tapIn(menuRow(current.dots_menu, "Book cover"))
    end,
    function()
        say("the caller's Book cover ran from the dots (want cover):", table.concat(ran, ","))
        say("...and the menu closed, the page still up (want true true):", current.dots_menu == nil, UIManager:isWidgetShown(current))
        pair("pair-1-plain-text", "11-stock-plain-text", "01-plain-text")
        pair("pair-2-fixed-width", "12-stock-fixed-width", "21-fixed-width")
        pair("pair-3-caller-buttons", "13-stock-caller-buttons", "32-caller-buttons-in-the-dots")
        UIManager:close(current)
    end,
}

local function run(i)
    local step = steps[i]
    if not step then
        for _, bb in pairs(grabs) do bb:free() end
        log:close()
        UIManager:quit()
        return
    end
    local ok, err = pcall(step)
    if not ok then say("step", i, "FAILED", err) end
    UIManager:scheduleIn(1.5, function() run(i + 1) end)
end

local tries = 0
local function waitForHome()
    tries = tries + 1
    if homeScreen() then
        UIManager:scheduleIn(2, function() run(1) end)
    elseif tries > 60 then
        say("the library home never appeared")
        log:close()
        UIManager:quit()
    else
        UIManager:scheduleIn(0.5, waitForHome)
    end
end
UIManager:scheduleIn(1, waitForHome)
