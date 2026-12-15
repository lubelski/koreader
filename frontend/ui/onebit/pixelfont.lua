--[[--
A pixel font: a reader and painter for PxOS's 1-bit font grids. ONE-BIT TRIAL.

Part of the 1-bit developer menu trial (@{ui.onebit.onebitmenu}): delete this folder to
remove it.

A font file (see `resources/pixelfonts/ABOUT.md`) starts with `#` comment lines, then a
header of `key: value` lines (`line`, `ascent`, `caps`, `xheight`, `descent`,
`fallback`), then `kern U+XXXX U+YYYY n` lines, then each glyph as a line `glyph U+XXXX`
followed by `line` rows of `#` (ink) and `.` (paper). A row's width is the glyph's
advance, its blank columns on the right included. The baseline is under row `ascent`.

Text is measured by advances plus kerning pairs, and painted as whole pixels of one
colour: no grey, ever. A character the font lacks is drawn and measured as the font's
`fallback` glyph (an empty box).

@usage
    local font = PixelFont.load("classic/standard")
    local w = font:width("Keep awake")
    font:paint(bb, x, baseline - font.ascent, "Keep awake", Blitbuffer.COLOR_BLACK)

@module ui.onebit.pixelfont
]]

local PixelFont = {}
PixelFont.__index = PixelFont

-- Where the fonts are, relative to KOReader's folder.
PixelFont.DIR = "resources/pixelfonts/"

local HEADER_NUMBERS = { line = true, ascent = true, caps = true, xheight = true, descent = true }

local function codepoint(hex)
    return tonumber(hex, 16)
end

--- The code points of a UTF-8 string, in order. A byte that is not valid UTF-8 counts as itself.
function PixelFont.codepoints(text)
    local out = {}
    for char in tostring(text):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local b1 = char:byte(1)
        local cp
        if b1 < 0x80 then
            cp = b1
        elseif b1 < 0xE0 and #char == 2 then
            cp = (b1 % 0x20) * 0x40 + char:byte(2) % 0x40
        elseif b1 < 0xF0 and #char == 3 then
            cp = ((b1 % 0x10) * 0x40 + char:byte(2) % 0x40) * 0x40 + char:byte(3) % 0x40
        elseif #char == 4 then
            cp = (((b1 % 0x08) * 0x40 + char:byte(2) % 0x40) * 0x40 + char:byte(3) % 0x40) * 0x40 + char:byte(4) % 0x40
        else
            cp = 0xFFFD
        end
        table.insert(out, cp)
    end
    return out
end

-- A glyph's rows as runs of ink: { [row] = { x1, len1, x2, len2, ... } }, rows from 0.
local function inkRuns(rows)
    local runs = {}
    local ink_right = 0
    for r, row in ipairs(rows) do
        local list = {}
        local x = 1
        while true do
            local s, e = row:find("#+", x)
            if not s then break end
            table.insert(list, s - 1)
            table.insert(list, e - s + 1)
            if e > ink_right then ink_right = e end
            x = e + 1
        end
        if #list > 0 then runs[r - 1] = list end
    end
    return runs, ink_right
end

--[[--
Read a font from the text of a grid file. `name` is only for error messages.
Raises an error on a malformed file: a row of another width, a character other than
`#` and `.`, the wrong number of rows, or a missing header value or fallback glyph.
]]
function PixelFont.parse(text, name)
    name = name or "font"
    local font = setmetatable({ name = name, glyphs = {}, kerns = {}, glyph_count = 0 }, PixelFont)
    local current, rows, line_no
    local function finish()
        if not current then return end
        if #rows ~= font.line then
            error(string.format("%s: glyph U+%04X has %d rows, not %d", name, current, #rows, font.line))
        end
        local advance = #rows[1]
        local runs, ink_right = inkRuns(rows)
        font.glyphs[current] = { advance = advance, runs = runs, ink_right = ink_right }
        font.glyph_count = font.glyph_count + 1
        current = nil
    end
    line_no = 0
    for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
        line_no = line_no + 1
        local l = raw:gsub("\r$", "")
        local glyph_hex = l:match("^glyph U%+(%x+)")
        if glyph_hex then
            finish()
            if not font.line then error(name .. ": a glyph before the header's line") end
            current, rows = codepoint(glyph_hex), {}
        elseif current then
            if l ~= "" then
                if l:find("[^#.]") then
                    error(string.format("%s:%d: a row may hold only '#' and '.'", name, line_no))
                end
                if #rows > 0 and #l ~= #rows[1] then
                    error(string.format("%s:%d: a row of another width in U+%04X", name, line_no, current))
                end
                table.insert(rows, l)
            end
        elseif l:sub(1, 1) ~= "#" and l ~= "" then
            local a, b, n = l:match("^kern U%+(%x+) U%+(%x+) (%-?%d+)")
            if a then
                local first = codepoint(a)
                font.kerns[first] = font.kerns[first] or {}
                font.kerns[first][codepoint(b)] = tonumber(n)
            else
                local key, value = l:match("^(%w+):%s*(.-)%s*$")
                if key and HEADER_NUMBERS[key] then
                    font[key] = tonumber(value)
                elseif key == "fallback" then
                    font.fallback = codepoint(value:match("U%+(%x+)") or "FFFD")
                elseif key then
                    font["header_" .. key] = value
                end
            end
        end
    end
    finish()
    for key in pairs(HEADER_NUMBERS) do
        if not font[key] then error(name .. ": no " .. key .. " in the header") end
    end
    if not (font.fallback and font.glyphs[font.fallback]) then
        error(name .. ": no fallback glyph")
    end
    return font
end

local cache = {}

--- The font `name` (such as "classic/standard"), read from `PixelFont.DIR` once.
function PixelFont.load(name)
    if cache[name] then return cache[name] end
    local path = PixelFont.DIR .. name .. ".txt"
    local file = assert(io.open(path, "rb"), "no pixel font at " .. path)
    local text = file:read("*a")
    file:close()
    cache[name] = PixelFont.parse(text, name)
    return cache[name]
end

--- Whether the font has its own glyph for code point `cp`.
function PixelFont:has(cp)
    return self.glyphs[cp] ~= nil
end

--- The glyph drawn for code point `cp`: its own, or the fallback.
function PixelFont:glyph(cp)
    return self.glyphs[cp] or self.glyphs[self.fallback]
end

-- What a code point is measured and kerned as: itself, or the fallback.
function PixelFont:shown(cp)
    return self.glyphs[cp] and cp or self.fallback
end

--- The kerning between two code points, in pixels (0 when the pair has none).
function PixelFont:kerning(a, b)
    local row = self.kerns[self:shown(a)]
    return row and row[self:shown(b)] or 0
end

-- Each glyph's x in a line of code points, and the line's width.
function PixelFont:layout(cps)
    local xs, x = {}, 0
    for i, cp in ipairs(cps) do
        if i > 1 then x = x + self:kerning(cps[i - 1], cp) end
        xs[i] = x
        x = x + self:glyph(cp).advance
    end
    return xs, x
end

--- The width of `text`: its glyphs' advances plus kerning, the last glyph's blank columns included.
function PixelFont:width(text)
    local _, w = self:layout(PixelFont.codepoints(text))
    return w
end

--- The width of `text` up to its last column of ink: for text set flush right.
function PixelFont:inkWidth(text)
    local cps = PixelFont.codepoints(text)
    if #cps == 0 then return 0 end
    local xs = self:layout(cps)
    return xs[#cps] + self:glyph(cps[#cps]).ink_right
end

--- `text`, or as much of it as fits in `max_w` pixels of ink followed by "…".
function PixelFont:fit(text, max_w)
    if self:inkWidth(text) <= max_w then return text end
    local cps = PixelFont.codepoints(text)
    local ellipsis = "…"
    while #cps > 0 do
        table.remove(cps)
        local shorter = PixelFont.encode(cps) .. ellipsis
        if self:inkWidth(shorter) <= max_w then return shorter end
    end
    return ellipsis
end

--- A UTF-8 string from code points.
function PixelFont.encode(cps)
    local out = {}
    for _, cp in ipairs(cps) do
        if cp < 0x80 then
            table.insert(out, string.char(cp))
        elseif cp < 0x800 then
            table.insert(out, string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40))
        elseif cp < 0x10000 then
            table.insert(out, string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40,
                0x80 + cp % 0x40))
        else
            table.insert(out, string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
                0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40))
        end
    end
    return table.concat(out)
end

--[[--
Paint `text` into `bb` with the line's top at (`x`, `top`), in `colour`, as whole pixels.
With `pattern` "checker", only every other pixel of the ink is painted (a disabled row's
text, with no grey). Returns the text's width.
]]
function PixelFont:paint(bb, x, top, text, colour, pattern)
    local cps = PixelFont.codepoints(text)
    local xs, width = self:layout(cps)
    for i, cp in ipairs(cps) do
        local gx = x + xs[i]
        for row, runs in pairs(self:glyph(cp).runs) do
            local y = top + row
            for k = 1, #runs, 2 do
                local rx, len = gx + runs[k], runs[k + 1]
                if pattern == "checker" then
                    for col = rx + (rx + y) % 2, rx + len - 1, 2 do
                        bb:paintRect(col, y, 1, 1, colour)
                    end
                else
                    bb:paintRect(rx, y, len, 1, colour)
                end
            end
        end
    end
    return width
end

return PixelFont
