--[[--
The Settings page's content, worked out from stock's own menu (@{ui.settingspage}).

It takes the item tables the file browser's menu builds (`FileManagerMenu.tab_item_table`,
the same tables Home's dots open) and the sort (@{ui.settingssort}), and says which
items are each section's rows, which rows a deeper row's page holds, what kind of row
each is, and how many settings a row, a page and a section hold and how many of those
are changed from their defaults. It draws nothing and runs no item's callback: it calls
only the functions that say what a row shows (`text_func`, `checked_func`,
`enabled_func`, `sub_item_table_func`).

A node is `{ item = <stock item>, address = <its address in the sort, or nil> }`.

How it counts, from the rows (so the count follows a row that moves):

* a switch, a select, a row of cells: one setting each;
* the choose-one rows of one page together: one setting;
* a deeper row that shows a value (it opens a choice: "Sort by: name", a gesture's
  "Top left (Pass through)"), or whose page holds only choices (Language): one;
* any other deeper row: what its page holds;
* a row that opens a box and shows its value ("Items per page: 14"): one; an action
  that shows no value, and a row that only says something: none;
* `SettingsSort.COUNTS` corrects the few rows this gets wrong.

A setting is changed when the sort knows its default (`SettingsSort.DEFAULTS`) and its
key holds another value.

@module ui.settingsmodel
]]

local MenuLayerRow = require("ui/widget/menulayerrow")
local SettingsSort = require("ui/settingssort")
local logger = require("logger")
local _ = require("gettext")

local SettingsModel = {}
SettingsModel.__index = SettingsModel

-- A choice of at most this many is a select on its row; more are a page of choices.
SettingsModel.SELECT_MAX = 8
-- How deep the count goes below a section's row (a guard: stock's trees are shallower).
local MAX_DEPTH = 8

local SEPARATOR = " > "

-- Calls that only say what a row shows may still fail on a device that lacks something:
-- a row that fails says nothing.
local function safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, ...)
    if ok then return result end
    logger.warn("Settings page: a menu item failed to say what it shows:", result)
    return nil
end

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--- The label a row shows, trimmed.
function SettingsModel.labelOf(item)
    if item.text_func then return trim(safe(item.text_func) or "") end
    return trim(item.text or "")
end

-- A label from the source, as a pattern that matches the label shown in any language:
-- `%1` and the like stand for what the row fills in.
local pattern_cache = {}
local function labelPattern(msgid)
    if pattern_cache[msgid] then return pattern_cache[msgid] end
    local translated = trim(_(msgid))
    local parts, pos = {}, 1
    while true do
        local a, b = translated:find("%%%d", pos)
        local literal = translated:sub(pos, (a or 0) - 1)
        if not a then literal = translated:sub(pos) end
        table.insert(parts, (literal:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")))
        if not a then break end
        pos = b + 1
    end
    local pattern = "^" .. table.concat(parts, ".-") .. "$"
    pattern_cache[msgid] = pattern
    return pattern
end

--- Whether `item`'s label is the one `msgid` (a label as the source writes it) gives. A
-- label that ends in ": " in the source is the start of one built by joining; one that
-- ends in ": %1" also matches the name before it, alone.
function SettingsModel.matches(item, msgid)
    local label = SettingsModel.labelOf(item)
    if msgid:sub(-2) == ": " then
        local start = trim(_(msgid))
        return label:sub(1, #start) == start
    end
    -- "Name: %1" also names the row while it shows its name alone ("Idle time for dimmer").
    if msgid:match(": %%1$") then
        local stem = trim(_(msgid)):match("^(.-)%s*:%s*%%1$")
        if stem and label == stem then return true end
    end
    local pattern = labelPattern(msgid)
    -- A value left empty leaves the label without the space before it ("Keyboard layouts:").
    return label:match(pattern) ~= nil or (label .. " "):match(pattern) ~= nil
end

--- The rows a deeper item holds, as stock gives them (a fresh table where stock makes one).
function SettingsModel.childrenOf(item)
    if item.sub_item_table then return item.sub_item_table end
    if item.sub_item_table_func then return safe(item.sub_item_table_func) or {} end
    return {}
end

--- Whether an item goes deeper.
function SettingsModel.isDeeper(item)
    return MenuLayerRow.kindOf(item) == "deeper"
end

--- The choose-one rows of a deeper item, when it holds nothing else.
function SettingsModel.choicesOf(item)
    if not SettingsModel.isDeeper(item) or item.row_kind then return nil end
    local children = SettingsModel.childrenOf(item)
    if #children == 0 then return nil end
    for _, child in ipairs(children) do
        if MenuLayerRow.kindOf(child) ~= "choose_one" then return nil end
    end
    return children
end

--- The choice in force among `choices`, if any.
function SettingsModel.chosen(choices)
    for _, choice in ipairs(choices or {}) do
        local checked = choice.checked_func and safe(choice.checked_func) or choice.checked
        if checked then return choice end
    end
end

--[[--
Split a stock label into what the row is called and the value it shows: "Sort by: name"
is "Sort by" with "name", a gesture's "Top left   (Pass through)" is "Top left" with
"Pass through". A label with neither form is all name.
]]
function SettingsModel.splitLabel(label)
    local name, value = label:match("^(.-)%s%s+%((.+)%)$")
    if name and name ~= "" then return trim(name), trim(value) end
    name, value = label:match("^([^:(]-):%s+(.+)$")
    if name and name ~= "" then return trim(name), trim(value) end
    name = label:match("^([^:(]-):$")
    if name and name ~= "" then return trim(name), nil end
    return label, nil
end

--[[--
What a row for `item` is and shows: `kind` (the menus' kinds, `MenuLayerRow.kindOf`, plus
"select" for a short choice of one, and "choices" for a deeper row whose page holds only
choices), `label`, `value` (or nil), and for a select its `choices`.
]]
function SettingsModel.describe(item)
    local kind = MenuLayerRow.kindOf(item)
    local label = SettingsModel.labelOf(item)
    local name, value = SettingsModel.splitLabel(label)
    local own = item.value_func and safe(item.value_func) or item.value
    if own ~= nil then name, value = label, tostring(own) end
    local d = { kind = kind, label = name, value = value }
    if kind == "deeper" then
        local choices = SettingsModel.choicesOf(item)
        if choices then
            local chosen = SettingsModel.chosen(choices)
            d.value = chosen and SettingsModel.labelOf(chosen) or d.value
            d.kind = #choices <= SettingsModel.SELECT_MAX and "select" or "choices"
            d.choices = choices
        end
    elseif kind == "choose_one" or kind == "info" and not value then
        d.label = label
    elseif kind == "dialog" or (kind == "action" and not value) then
        d.label = label
    end
    return d
end

-- The model -----------------------------------------------------------------------------

--[[--
The model for `menu` (a file browser's menu: its `tab_item_table` is built if need be).
`house` holds the new interface's own rows by name (`lists`).
]]
function SettingsModel.new(menu, house)
    local self = setmetatable({ menu = menu, house = house or {} }, SettingsModel)
    if not menu.tab_item_table then menu:setUpdateItemTable() end
    self:index()
    self:resolve()
    return self
end

--[[--
A model with no sort, for a tree shown in stock's own order (the Tools page,
@{ui.settingspage}): its pages hold every row stock gives them, and nothing is placed
or left off. Only `describe`, `pageRows` and the walks (`reachableFrom`,
`stockItemsUnder`) are of use on it.
]]
function SettingsModel.unsorted()
    return setmetatable({ placed = {}, left_off = {}, known = {}, sections = {}, roots = {}, ids = {} }, SettingsModel)
end

-- Every stock item with a menu id, from the trees the page replaces, and the roots.
function SettingsModel:index()
    self.ids = {}
    self.roots = {}
    local function walk(items, depth)
        if depth > MAX_DEPTH then return end
        for _, item in ipairs(items) do
            if type(item) == "table" then
                if item.id and not self.ids[item.id] then self.ids[item.id] = item end
                if item.sub_item_table then walk(item.sub_item_table, depth + 1) end
            end
        end
    end
    for _, tab in ipairs(self.menu.tab_item_table) do
        if tab.id == "filemanager_settings" or tab.id == "setting" or tab.id == "search" then
            self.ids[tab.id] = { id = tab.id, sub_item_table = tab, tab = true }
            walk(tab, 1)
        end
    end
    for _, id in ipairs({ "filemanager_settings", "setting", "search_settings" }) do
        if self.ids[id] then table.insert(self.roots, self.ids[id]) end
    end
end

-- The labels the sort names under each address, for finding a row with no id.
function SettingsModel:knownChildren()
    if self.known then return self.known end
    local known = {}
    local function add(address)
        local parent, msgid = address:match("^(.*)" .. SEPARATOR:gsub("%p", "%%%0") .. "(.-)$")
        if parent then
            known[parent] = known[parent] or {}
            for _, m in ipairs(known[parent]) do if m == msgid then return end end
            table.insert(known[parent], msgid)
            add(parent)
        end
    end
    for _, place in ipairs(SettingsSort.PLACES) do add(place[1]) end
    for _, left in ipairs(SettingsSort.LEFT_OFF) do add(left[1]) end
    for address in pairs(SettingsSort.DEFAULTS) do add(address) end
    for address in pairs(SettingsSort.COUNTS) do add(address) end
    self.known = known
    return known
end

--- The address of `child`, a row of the item at `parent_address`: its id, or the
-- parent's address and the label the sort knows it by; nil when the sort does not name it.
function SettingsModel:childAddress(parent_address, child)
    if child.id then return child.id end
    if not parent_address then return nil end
    for _, msgid in ipairs(self:knownChildren()[parent_address] or {}) do
        if SettingsModel.matches(child, msgid) then return parent_address .. SEPARATOR .. msgid end
    end
end

--- The item at `address`, or nil where this device has none.
function SettingsModel:find(address)
    local parts = {}
    for part in (address .. SEPARATOR):gmatch("(.-)" .. SEPARATOR:gsub("%p", "%%%0")) do table.insert(parts, part) end
    local item
    if parts[1] == "house" then
        item = self.house[parts[2]]
        return item
    end
    item = self.ids[parts[1]]
    for k = 2, #parts do
        if not item then return nil end
        local found
        for _, child in ipairs(SettingsModel.childrenOf(item)) do
            if type(child) == "table" and SettingsModel.matches(child, parts[k]) then
                found = child
                break
            end
        end
        item = found
    end
    return item
end

-- Work out each section's rows.
function SettingsModel:resolve()
    self.placed, self.left_off = {}, {}
    for _, place in ipairs(SettingsSort.PLACES) do self.placed[place[1]] = place[2] end
    for _, left in ipairs(SettingsSort.LEFT_OFF) do self.left_off[left[1]] = left[2] end
    self.sections = {}
    local by_id = {}
    for _, s in ipairs(SettingsSort.SECTIONS) do
        local section = { id = s.id, title = s.title, hint = s.hint, rows = {} }
        table.insert(self.sections, section)
        by_id[s.id] = section
    end
    self.by_id = by_id
    for _, place in ipairs(SettingsSort.PLACES) do
        local section = by_id[place[2]]
        local item = section and self:find(place[1])
        if item and not self.left_off[place[1]] then
            table.insert(section.rows, { item = item, address = place[1] })
        elseif not section then
            logger.warn("Settings page: no section", place[2], "for", place[1])
        end
    end
    -- Rows in a group that no line names: at the end of the group's section.
    self.unnamed = {}
    local seen = {}
    local function visit(group_item, group_address, depth)
        if depth > MAX_DEPTH or seen[group_item] then return end
        seen[group_item] = true
        local section = by_id[SettingsSort.GROUPS[group_address]]
        for _, child in ipairs(SettingsModel.childrenOf(group_item)) do
            if type(child) == "table" then
                local address = self:childAddress(group_address, child)
                if address and (self.placed[address] or self.left_off[address]) then -- luacheck: ignore 542
                    -- Placed, or left off: handled.
                elseif child.id and SettingsSort.GROUPS[child.id] then
                    visit(child, child.id, depth + 1)
                elseif section then
                    table.insert(section.rows, { item = child, address = address })
                    table.insert(self.unnamed, child)
                end
            end
        end
    end
    for _, root in ipairs(self.roots) do visit(root, root.id, 1) end
end

--- The sections, in order: `{ id, title, hint, rows = { node, ... } }`.
function SettingsModel:allSections()
    return self.sections
end

function SettingsModel:section(id)
    return self.by_id[id]
end

--[[--
The rows of the page a deeper `node` opens: the rows its item holds in stock, less those
the sort places elsewhere or leaves off. Read afresh each time (stock may build them
afresh).
]]
function SettingsModel:pageRows(node)
    local rows = {}
    for _, child in ipairs(SettingsModel.childrenOf(node.item)) do
        if type(child) == "table" then
            local address = self:childAddress(node.address, child)
            if not (address and (self.placed[address] or self.left_off[address])) then
                table.insert(rows, { item = child, address = address })
            end
        end
    end
    return rows
end

--- The reason an address is left off, if it is.
function SettingsModel:leftOffReason(address)
    return self.left_off[address]
end

-- Counting ------------------------------------------------------------------------------

local function sameValue(a, b)
    if type(a) == "table" or type(b) == "table" then return false end
    return a == b
end

--- Whether the setting at `address` is changed from its default: true or false, or nil
-- when its default is not known.
function SettingsModel.changed(address)
    local entry = address and SettingsSort.DEFAULTS[address]
    if not entry then return nil end
    local pairs_list = type(entry[1]) == "table" and entry or { entry }
    for _, pair in ipairs(pairs_list) do
        local key, default = pair[1], pair[2]
        local value = G_reader_settings:readSetting(key)
        if value ~= nil and not sameValue(value, default) then
            if type(value) == "table" then return nil end
            return true
        end
    end
    return false
end

-- Add one setting at `address` to a tally.
local function tallyOne(tally, address)
    tally.settings = tally.settings + 1
    local changed = SettingsModel.changed(address)
    if changed ~= nil then
        tally.known = tally.known + 1
        if changed then tally.changed = tally.changed + 1 end
    end
end

--[[--
How many settings `nodes` (the rows of one page) hold, and how many are changed:
`{ settings, changed, known }` (`known`: how many have a default the page knows).
]]
function SettingsModel:count(nodes, depth, tally)
    depth = depth or 1
    tally = tally or { settings = 0, changed = 0, known = 0 }
    if depth > MAX_DEPTH then return tally end
    local has_choice = false
    for _, node in ipairs(nodes) do
        local item = node.item
        local override = node.address and SettingsSort.COUNTS[node.address]
        local d = SettingsModel.describe(item)
        if override then
            for _ = 1, override do tallyOne(tally, node.address) end
        elseif d.kind == "choose_one" then
            has_choice = true
        elseif d.kind == "switch" or d.kind == "select" or d.kind == "cells" or d.kind == "choices" then
            tallyOne(tally, node.address)
        elseif d.kind == "deeper" then
            if d.value then
                tallyOne(tally, node.address)
            else
                self:count(self:pageRows(node), depth + 1, tally)
            end
        elseif d.kind == "action" or d.kind == "dialog" or d.kind == "number" or d.kind == "slider" then
            if d.value then tallyOne(tally, node.address) end
        end
    end
    if has_choice then tallyOne(tally, nil) end
    return tally
end

--- The count for a whole section.
function SettingsModel:countSection(section)
    return self:count(section.rows)
end

--[[--
Every stock item the page replaces, by the way stock reaches it: the rows under the
file browser's Display and Settings tabs and Search's Settings, walked through the
tables stock holds (a row whose rows stock builds when it opens is reached with itself).
Returns a list of `{ item, path }`; the groups the page dissolves (`SettingsSort.GROUPS`)
are not themselves rows.
]]
function SettingsModel:stockItems(roots)
    local out = {}
    local function walk(item, path, depth, address)
        if depth > MAX_DEPTH then return end
        for _, child in ipairs(item.sub_item_table or {}) do
            if type(child) == "table" then
                local child_address = self:childAddress(address, child)
                local here = path .. SEPARATOR .. SettingsModel.labelOf(child)
                if not (child.id and SettingsSort.GROUPS[child.id]) then
                    table.insert(out, { item = child, path = here })
                end
                walk(child, here, depth + 1, child_address)
            end
        end
    end
    for _, root in ipairs(roots or self.roots) do walk(root, root.id or "", 1, root.id) end
    return out
end

--- Every stock item under `item` (a deeper item, or a pseudo-item `{ sub_item_table = tab }`),
-- walked as `stockItems` walks the Settings trees.
function SettingsModel:stockItemsUnder(item)
    return self:stockItems({ item })
end

--- Every item the page reaches, walked as the page opens it: a set.
function SettingsModel:reachable()
    local set = {}
    for _, section in ipairs(self.sections) do self:reachableFrom(section.rows, set) end
    return set
end

--- Every item reached from `nodes` (a page's rows) and the pages they open: added to
-- `set` (a new one if not given), which is returned.
function SettingsModel:reachableFrom(nodes, set)
    set = set or {}
    local function walk(rows, depth)
        if depth > MAX_DEPTH then return end
        for _, node in ipairs(rows) do
            if not set[node.item] then
                set[node.item] = true
                if SettingsModel.isDeeper(node.item) then
                    -- A select's choices are the item's own rows, and a page shows the rest.
                    walk(self:pageRows(node), depth + 1)
                end
            end
        end
    end
    walk(nodes, 1)
    return set
end

--- Every item the sort leaves off, with all it holds (but what it places elsewhere): a set.
function SettingsModel:leftOffItems()
    local set = {}
    local function walk(item, address, depth)
        if depth > MAX_DEPTH or set[item] then return end
        set[item] = true
        for _, child in ipairs(item.sub_item_table or {}) do
            if type(child) == "table" then
                local child_address = self:childAddress(address, child)
                if not (child_address and self.placed[child_address]) then walk(child, child_address, depth + 1) end
            end
        end
    end
    for _, left in ipairs(SettingsSort.LEFT_OFF) do
        local item = self:find(left[1])
        if item then walk(item, left[1], 1) end
    end
    return set
end

return SettingsModel
