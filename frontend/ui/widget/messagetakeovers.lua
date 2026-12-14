--[[--
Where the new interface's toast and box take over from the stock message widgets. Each
stock widget's `init` asks here first; while the new interface is on (see
@{ui.unifiedinterface}) and the message suits them, the widget being built is turned
into a @{ui.widget.toast} or a @{ui.widget.messagebox} box, so none of its callers
change: they `new` it, `show` it and `UIManager:close` it as before.

* `Notification`, and `InfoMessage` with a `timeout`: a toast that goes away.
* `InfoMessage` with no `timeout`, its text fitting three lines of the toast: a toast
  that stays, with the "!" mark.
* `InfoMessage` with `icon = "notice-warning"`: an "Error" box with one cell, "OK".
* `InfoMessage` with longer text: a "Note" box with one cell, "OK".
* `ConfirmBox`: a "Confirm" box, one cell with `ok_text`. The close mark and a tap on
  the shade run `cancel_callback`.
* `ConfirmBox` with `other_buttons`, and `MultiConfirmBox`: a "Choose" box. Two
  answers are cells; three or more are a choose-one list and one "OK" cell.

What the toast and the box cannot show keeps the stock widget for now: an image,
fixed-width text, a custom widget added by the caller (`ConfirmBox:addWidget`), a
fixed `height` with scrolling, a message the caller marked `readonly` (the sleep
screen's), a text too long for the screen. If building the new piece throws, the
error is logged and the stock widget is built as it would have been.

@module ui.widget.messagetakeovers
]]

local UnifiedInterface = require("ui/unifiedinterface")
local _ = require("gettext")

local MessageTakeovers = {
    fail_for_test = nil,
}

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
    -- The new piece may have added to the event tables: the stock init starts afresh.
    widget.ges_events, widget.key_events = nil, nil
    setmetatable(widget, class)
    if widget._init then widget:_init() end
    widget._stock_only = true -- its own later re-inits stay stock
end

--[[--
Turn `widget` into the new piece with `build(widget)`, or leave it be. `build` returns
false when the message turns out not to suit the new piece (it does not fit). Returns
true if adopted.
]]
local function adopt(what, widget, applies, build)
    if widget._stock_only or not UnifiedInterface.isEnabled() then return false end
    local class = getmetatable(widget)
    local copy = rawCopy(widget)
    return UnifiedInterface.try(what, function()
        if MessageTakeovers.fail_for_test then error("made to fail by a test") end
        if not applies() then return false end
        if build() == false then
            restore(widget, copy, class)
            return false
        end
        widget._stock_copy, widget._stock_class = copy, class
        return true
    end, function()
        restore(widget, copy, class)
        return false
    end)
end

--[[--
Give an adopted widget back to its stock class and build it there: for a caller that
reaches into the stock widget's parts after building it (`ConfirmBox:addWidget`).
]]
function MessageTakeovers.backToStock(widget)
    if not widget._stock_copy then return end
    restore(widget, widget._stock_copy, widget._stock_class)
    widget:init()
end

-- Toasts ---------------------------------------------------------------------------------

local function toast(widget, o)
    local Toast = require("ui/widget/toast")
    for k, v in pairs(o) do widget[k] = v end
    setmetatable(widget, Toast)
    widget:init()
end

-- The fields of InfoMessage the toast and the box carry over.
local TEXT_FIELDS = { "lang", "para_direction_rtl", "auto_para_direction" }

local function textOptions(widget)
    local o = {}
    for _, k in ipairs(TEXT_FIELDS) do o[k] = widget[k] end
    return o
end

-- Notification ---------------------------------------------------------------------------

function MessageTakeovers.adoptNotification(notification)
    return adopt("the toast (for a notification)", notification, function() return true end, function()
        local Notification = getmetatable(notification)
        local text = tostring(notification.text or "")
        local timeout = notification.timeout
        local passing = notification.toast ~= false
        toast(notification, {
            text = text, stays = false, timeout = timeout,
            honor_silent_mode = Notification.honor_silent_mode,
            -- A notification made not to be a toast (`toast = false`) keeps the tap
            -- that dismisses it.
            takes_taps = not passing, dismissable = true,
        })
        -- The stock notification keeps the last messages, for its "past messages" list.
        local past = Notification._past_messages
        notification.on_shown = function()
            if not past then return end
            if #past >= 20 then table.remove(past) end
            table.insert(past, 1, os.date("%X: ") .. text)
        end
    end)
end

-- InfoMessage ----------------------------------------------------------------------------

--- What an InfoMessage becomes: "toast", "stays", "error", "note", or nil for the stock widget.
function MessageTakeovers.infoKind(info)
    if info.readonly or info.height or info.monospace_font then return nil end
    if info.image and info.show_icon ~= false then return nil end
    local text = tostring(info.text or "")
    local Toast = require("ui/widget/toast")
    if info.show_icon ~= false and info.icon == "notice-warning" then
        if info.show_delay or info.is_infomessage then return nil end
        return "error"
    end
    -- ui/trapper's messages ("please wait", with changing words) are always toasts.
    if info.is_infomessage then return "stays" end
    if Toast.fits(text, textOptions(info)) then
        return info.timeout and "toast" or "stays"
    end
    -- A long message the reader cannot dismiss, or one shown after a delay, stays stock.
    if info.dismissable == false or info.show_delay then return nil end
    return "note"
end

function MessageTakeovers.adoptInfoMessage(info)
    local kind
    return adopt("the toast or box (for an info message)", info, function()
        kind = MessageTakeovers.infoKind(info)
        return kind ~= nil
    end, function()
        local text = tostring(info.text or "")
        local dismiss = info.dismiss_callback
        if kind == "toast" or kind == "stays" then
            local o = textOptions(info)
            o.text = text
            o.stays = kind == "stays"
            o.timeout = info.timeout
            o.dismissable = info.dismissable ~= false
            o.no_refresh_on_close = info.no_refresh_on_close
            o.show_delay = info.show_delay
            o.flush_events_on_show = info.flush_events_on_show
            -- ui/trapper's messages grow with their words, as the stock box did.
            o.max_lines = not info.is_infomessage and require("ui/widget/toast").D.max_lines or false
            toast(info, o)
            return true
        end
        local MessageBox = require("ui/widget/messagebox")
        local o = textOptions(info)
        o.kind = kind
        o.timeout = info.timeout
        o.flush_events_on_show = info.flush_events_on_show
        o.dismissable = info.dismissable ~= false
        if kind == "note" then
            o.line = text -- a note's text is all line, no headline
        else
            o.text = text
        end
        o.answers = { { text = _("OK") } }
        o.on_closed = function()
            if dismiss then dismiss() end
        end
        local box = MessageBox.new(o, info)
        return MessageBox.fits(box)
    end)
end

-- ConfirmBox -----------------------------------------------------------------------------

-- The answers of a ConfirmBox, in the order shown: the usual answer (OK) last among
-- cells, first among rows; and the index of the one to mark.
function MessageTakeovers.confirmAnswers(f)
    local others = {}
    for _, row in ipairs(f.other_buttons or {}) do
        for _, button in ipairs(row) do
            table.insert(others, { text = button.text, callback = button.callback })
        end
    end
    local ok = not f.no_ok_button and { text = f.ok_text, callback = f.ok_callback, is_ok = true } or nil
    -- A Cancel the caller renamed ("Continue", "Keep") is an answer of its own.
    local cancel = f.cancel_text and f.cancel_text ~= _("Cancel")
        and { text = f.cancel_text, callback = f.cancel_callback } or nil
    local answers = {}
    local count = #others + (ok and 1 or 0) + (cancel and 1 or 0)
    if count <= 2 then
        if cancel then table.insert(answers, cancel) end
        for _, a in ipairs(others) do table.insert(answers, a) end
        if ok then table.insert(answers, ok) end
    else
        if ok and not f.other_buttons_first then table.insert(answers, ok) end
        for _, a in ipairs(others) do table.insert(answers, a) end
        if ok and f.other_buttons_first then table.insert(answers, ok) end
        if cancel then table.insert(answers, cancel) end
    end
    local marked = 1
    for i, a in ipairs(answers) do
        if a.is_ok then marked = i end
    end
    return answers, marked
end

local CONFIRM_FIELDS = { "text", "ok_text", "cancel_text", "ok_callback", "cancel_callback", "other_buttons",
    "other_buttons_first", "no_ok_button", "keep_dialog_open", "dismissable", "flush_events_on_show" }

function MessageTakeovers.adoptConfirmBox(confirm)
    return adopt("the box (for a question)", confirm, function() return not confirm._added_widgets end, function()
        local f = {}
        for _, k in ipairs(CONFIRM_FIELDS) do f[k] = confirm[k] end
        local answers, marked = MessageTakeovers.confirmAnswers(f)
        local MessageBox = require("ui/widget/messagebox")
        local box = MessageBox.new({
            kind = #answers > 1 and "choose" or "confirm",
            text = tostring(f.text or ""),
            answers = answers, marked = marked,
            keep_open = f.keep_dialog_open,
            dismissable = f.dismissable ~= false,
            flush_events_on_show = f.flush_events_on_show,
            on_cancel = function() if f.cancel_callback then f.cancel_callback() end end,
        }, confirm)
        if not MessageBox.fits(box) then return false end
        -- A caller that adds its own widget (a check box) gets the stock box.
        confirm.getAddedWidgetAvailableWidth = function(this)
            MessageTakeovers.backToStock(this)
            return this:getAddedWidgetAvailableWidth()
        end
        confirm.addWidget = function(this, widget)
            MessageTakeovers.backToStock(this)
            return this:addWidget(widget)
        end
    end)
end

-- MultiConfirmBox ------------------------------------------------------------------------

local MULTI_FIELDS = { "text", "choice1_text", "choice1_text_func", "choice1_callback", "choice1_enabled",
    "choice2_text", "choice2_text_func", "choice2_callback", "choice2_enabled",
    "cancel_text", "cancel_callback", "dismissable" }

function MessageTakeovers.multiAnswers(f)
    local answers = {}
    if f.cancel_text and f.cancel_text ~= _("Cancel") then
        table.insert(answers, { text = f.cancel_text, callback = f.cancel_callback })
    end
    for i = 1, 2 do
        local p = "choice" .. i
        if f[p .. "_enabled"] ~= false then
            local text = f[p .. "_text_func"] and f[p .. "_text_func"]() or f[p .. "_text"]
            table.insert(answers, { text = text, callback = f[p .. "_callback"] })
        end
    end
    return answers
end

function MessageTakeovers.adoptMultiConfirmBox(multi)
    return adopt("the box (for a question with choices)", multi, function() return true end, function()
        local f = {}
        for _, k in ipairs(MULTI_FIELDS) do f[k] = multi[k] end
        local MessageBox = require("ui/widget/messagebox")
        local box = MessageBox.new({
            kind = "choose",
            text = tostring(f.text or ""),
            answers = MessageTakeovers.multiAnswers(f), marked = 1,
            dismissable = f.dismissable ~= false,
            on_cancel = function() if f.cancel_callback then f.cancel_callback() end end,
        }, multi)
        if not MessageBox.fits(box) then return false end
    end)
end

return MessageTakeovers
