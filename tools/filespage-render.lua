-- Windowless renders of Files, the house page for the file browser
-- (apps/filemanager/filespage.lua, ui/widget/fileslisting.lua), and of choosing a folder
-- (ui/widget/folderchooserpage.lua). Run by `tools/library-render.sh files-page <library
-- template>` as a user patch; do not load it on a device.
--
-- The stock browser first (Files made to fail, so Home's row opens it, as before), then
-- Files from Home's row: the Home folder, a page down, inside a folder, a folder with a
-- file KOReader cannot open (unsupported files shown), an empty folder, a
-- long path, a book's and a folder's dots open, the page's dots open, and choosing a
-- folder. Folders are made in the template's copy only. The strip shows paths as on a
-- Kobo (`/mnt/onboard/...`), so a render shows no local path. Saves PNGs in 16 greys
-- like the Clara BW's screen, writes checks to checks.txt, and puts the stock browser
-- beside Files (`30-`).
local Blitbuffer = require("ffi/blitbuffer")
local DesignTokens = require("ui/designtokens")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
local time = require("ui/time")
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

-- Render stand-ins, as in tools/library-render.lua: the new interface on, a fixed
-- battery and clock, no keyboard shortcut column in the stock lists.
G_reader_settings:saveSetting("unified_interface", true)
G_reader_settings:makeTrue("shorten_home_dir")
G_reader_settings:saveSetting("color_rendering", false)
Device:getPowerDevice().getCapacity = function() return 77 end
require("datetime").secondsToHour = function(_, twelve) return twelve and "9:41 PM" or "9:41" end
require("ui/widget/menu").is_enable_shortcut = false

local FilesListing = require("ui/widget/fileslisting")
local FilesPage = require("apps/filemanager/filespage")
local home_dir = G_reader_settings:readSetting("home_dir")
-- The copy's folder, shown as a Kobo's storage.
local work = home_dir:match("^(.*)/[^/]+$")
local pathText = FilesListing.pathText
FilesListing.pathText = function(path)
    local text = pathText(path)
    if text:sub(1, #work) == work then text = "/mnt/onboard" .. text:sub(#work + 1) end
    return text
end

local W, H = Screen:getWidth(), Screen:getHeight()
local function FM() return require("apps/filemanager/filemanager").instance end
local function home() return FM() and FM().libraryhome end
local function homeScreen() return home() and home().screen end
local function files() return home() and home().files end
local function listing() return files() and files().listing end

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

-- Pixels that changed between two grabs, inside `only` (all the screen when nil).
local function diff(a, b, only)
    local n = 0
    local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
    local da, db = ffi.cast("uint8_t*", a.data), ffi.cast("uint8_t*", b.data)
    local r = only or { x = 0, y = 0, w = W, h = H }
    for y = r.y, r.y + r.h - 1 do
        local ra, rb = da + y * a.stride, db + y * b.stride
        for x = r.x, r.x + r.w - 1 do
            if ra[x] ~= rb[x] then
                n = n + 1
                x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
            end
        end
    end
    if n == 0 then return 0 end
    return string.format("%d (in x %d..%d, y %d..%d)", n, x0, x1, y0, y1)
end

-- Two grabs side by side at half size, with a gap: `left` and `right`.
local function sideBySide(name, left, right)
    local gap = 24
    local c = Blitbuffer.new(W + gap, math.floor(H / 2), Blitbuffer.TYPE_BB8)
    c:fill(Blitbuffer.COLOR_WHITE)
    for k, bb in ipairs({ left, right }) do
        local x0 = (k - 1) * (math.floor(W / 2) + gap)
        for y = 0, math.floor(H / 2) - 1 do
            for x = 0, math.floor(W / 2) - 1 do
                local sum = 0
                for dy = 0, 1 do
                    for dx = 0, 1 do sum = sum + bb:getPixel(2 * x + dx, 2 * y + dy):getColor8().a end
                end
                c:setPixel(x0 + x, y, Blitbuffer.Color8(math.floor(sum / 4 + 0.5)))
            end
        end
    end
    c:writePNG(out .. "/" .. name .. ".png")
    c:free()
end

local function topWidget()
    local stack = UIManager._window_stack
    return stack[#stack].widget
end

local function indexNamed(name)
    for i, entry in ipairs(listing().entries) do
        if entry.name == name then return i end
    end
    error("no entry " .. name)
end
local function rowRect(name) return listing():entryRect(indexNamed(name)) end
local function tapRow(name)
    local rect = rowRect(name)
    tap(rect.x + px(60), rect.y + math.floor(rect.h / 2))
end
local function pageNames()
    local names = {}
    for _, s in ipairs(listing():shown()) do table.insert(names, listing().entries[s.i].name) end
    return table.concat(names, ", ")
end
local function menuTexts(menu)
    local texts = {}
    for i, item in ipairs(menu.layers[#menu.layers].item_table) do texts[i] = item.text end
    return table.concat(texts, ", ")
end
-- A tap outside the open menu, at the foot of the screen's left edge: it closes the menu.
local function tapOutside() tap(px(4), H - px(4)) end
-- What lies under the page's bar and strip: the rows.
local function listRect() return listing().list_rect end
local function aboveList() return Geom:new{ x = 0, y = 0, w = W, h = listRect().y } end

-- Folders made in the copy only: one with a long path.
local long = home_dir .. "/Austen, Jane/Collected novels and letters/Volume the first/Juvenilia and fragments"
local function makeLongPath()
    local path = ""
    for part in long:gmatch("[^/]+") do
        path = path .. "/" .. part
        if lfs.attributes(path, "mode") ~= "directory" then lfs.mkdir(path) end
    end
end

local steps = {
    function()
        -- The stock browser, as Home's row opened it before: Files made to fail.
        FilesPage.fail_for_test = true
        tapIn(homeScreen():rowRect(3)) -- Files
    end,
    function()
        shoot("20-stock-browser")
        say("Files made to fail opens the stock browser (want true):", topWidget() == FM())
        FilesPage.fail_for_test = nil
        FM():onHome()
    end,
    function() tapIn(homeScreen():rowRect(3)) end, -- Files
    function()
        shoot("01-the-home-folder")
        say("Files is up (want true):", files() and files():isShown() and topWidget() == files().screen)
        say("strip:", listing().path_text, "|", listing().count_text)
        say("page 1 of", listing():pageCount(), ":", pageNames())
        local rect = listRect()
        local x, y = math.floor(W / 2), rect.y + math.floor(rect.h / 2)
        UIManager:sendEvent(Event:new("Gesture", {
            ges = "swipe", direction = "north", distance = px(120), time = time.now(),
            pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, end_pos = Geom:new{ x = x, y = y - px(120), w = 0, h = 0 },
        }))
    end,
    function()
        shoot("02-the-second-page")
        say("page 2:", pageNames())
        say("a page down changes nothing above the list (want 0):",
            diff(grabs["01-the-home-folder"], grabs["02-the-second-page"], aboveList()))
        local rect = listRect()
        tap(rect.x + rect.w - px(6), rect.y + math.floor(rect.h / 2)) -- the bar at the right edge
    end,
    function()
        shoot("03-the-scroll-control")
        say("the control shows (want true):", listing().list.control_shown)
        listing().list:showControl(false)
        listing().list:turn(-1)
    end,
    function()
        tapRow("Dickens, Charles/")
    end,
    function()
        shoot("04-inside-a-folder")
        say("strip:", listing().path_text, "|", listing().count_text, "; rows:", pageNames())
        -- Files KOReader cannot open, shown as the stock browser shows them when asked to:
        -- a plain row with the size. Written to the copy only.
        local f = io.open(home_dir .. "/Documents/reading list.csv", "w")
        f:write("title,author\nDracula,Bram Stoker\n")
        f:close()
        FM().file_chooser:toggleShowFilesMode("show_unsupported")
        FM().file_chooser:changeToPath(home_dir .. "/Documents")
    end,
    function()
        shoot("04b-books-and-other-files")
        say("strip:", listing().path_text, "|", listing().count_text, "; rows:", pageNames())
        FM().file_chooser:toggleShowFilesMode("show_unsupported")
        FM().file_chooser:changeToPath(home_dir .. "/Dickens, Charles")
    end,
    function()
        tapRow("../")
    end,
    function()
        shoot("05-back-up", false)
        say("up again, the page holding the folder left (want true):",
            listing():pageOf(indexNamed("Dickens, Charles/")) == listing():pageIndex())
        say("...the home folder as it first was (pixels changed, want 0):",
            diff(grabs["01-the-home-folder"], grabs["05-back-up"]))
        tapRow("To read/")
    end,
    function()
        shoot("06-an-empty-folder")
        say("strip:", listing().path_text, "|", listing().count_text, "; rows:", pageNames())
        makeLongPath()
        FM().file_chooser:changeToPath(long)
    end,
    function()
        shoot("07-a-long-path")
        say("strip:", listing().path_text)
        FM().file_chooser:changeToPath(home_dir)
    end,
    function()
        shoot("08-home-again", false)
        local i = indexNamed("Dracula.epub")
        tapIn(FilesListing.dotsRect(listing():entryRect(i)))
    end,
    function()
        shoot("09-a-books-dots-open")
        local menu = files().menu
        say("a book's dots hold:", menu and menuTexts(menu))
        if menu then
            for _, item in ipairs(menu.layers[1].item_table) do
                if item.text == "More" then
                    local more = {}
                    for k, m in ipairs(item.sub_item_table) do more[k] = m.text end
                    say("...and More:", table.concat(more, ", "))
                end
            end
        end
        tapOutside()
    end,
    function()
        shoot("09b-closed", false)
        say("closing a row's dots restores the page (pixels changed, want 0):",
            diff(grabs["08-home-again"], grabs["09b-closed"]))
        tapIn(FilesListing.dotsRect(rowRect("Brontë sisters/")))
    end,
    function()
        shoot("10-a-folders-dots-open")
        say("a folder's dots hold:", files().menu and menuTexts(files().menu))
        tapOutside()
    end,
    function()
        tapIn(files().screen.dots_cell)
    end,
    function()
        shoot("11-the-pages-dots-open")
        local dots_menu = files().screen.dots_menu
        say("the page's dots hold:", dots_menu and menuTexts(dots_menu))
        tapOutside()
    end,
    function()
        shoot("11b-closed", false)
        say("closing the page's dots restores the page (pixels changed, want 0):",
            diff(grabs["08-home-again"], grabs["11b-closed"]))
        local PathChooser = require("ui/widget/pathchooser")
        UIManager:show(PathChooser:new{ select_file = false, path = home_dir, title = "Screenshot folder",
            onConfirm = function(path) say("chosen:", FilesListing.pathText(path)) end })
    end,
    function()
        shoot("12-choosing-a-folder")
        local page = topWidget()._folder_page
        say("the folder chooser is the house page (want true):", page ~= nil)
        if page then
            local l = page.listing
            for i, entry in ipairs(l.entries) do
                if entry.name == "Dickens, Charles/" then tapIn(l:entryRect(i)) end
            end
        end
    end,
    function()
        shoot("13-choosing-inside-a-folder")
        local page = topWidget()._folder_page
        if page then tapIn(page.listing.foot_rect) end
    end,
    function()
        shoot("14-chosen", false)
        say("choosing closes the chooser (want true):", topWidget() == files().screen)
        files().screen:goBack()
    end,
    function()
        shoot("15-back-home")
        say("the way back goes Home (want true):", homeScreen() ~= nil and topWidget() == homeScreen())
    end,
    function()
        sideBySide("30-stock-browser-and-files", grabs["20-stock-browser"], grabs["01-the-home-folder"])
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
