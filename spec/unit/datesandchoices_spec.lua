-- The date and time picker and the radio-button dialog, taken over by the box
-- (ui/widget/modaltakeovers): the parts of a date, a time or a duration, and the
-- short choose-one list.
describe("Dates and choices", function()
    local CheckButton, DateTimeWidget, Geom, ModalBox, ModalTakeovers, RadioButtonWidget, UIManager, UnifiedInterface

    setup(function()
        require("commonrequire")
        disable_plugins()
        CheckButton = require("ui/widget/checkbutton")
        DateTimeWidget = require("ui/widget/datetimewidget")
        Geom = require("ui/geometry")
        ModalBox = require("ui/widget/modalbox")
        ModalTakeovers = require("ui/widget/modaltakeovers")
        RadioButtonWidget = require("ui/widget/radiobuttonwidget")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
    end)

    before_each(function()
        UnifiedInterface.setEnabled(true)
    end)

    after_each(function()
        ModalTakeovers.fail_for_test = nil
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function at(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function tapAt(widget, x, y)
        widget:onTap(nil, { pos = at(x, y) })
    end
    local function press(box, id)
        if id == "close" then
            tapAt(box, box.close_rect.x + math.floor(box.close_rect.w / 2), box.close_rect.y + math.floor(box.close_rect.h / 2))
            return
        end
        for _, button in ipairs(box.buttons) do
            if button.id == id or button.text == id then
                tapAt(box, button.rect.x + 1, button.rect.y + 1)
                return
            end
        end
        error("no button " .. id)
    end
    -- A tap on part `i`'s plus (1) or minus (-1).
    local function stepPart(box, i, direction)
        local area = box:contentArea()
        local value = box.content:valueRegion(i, area)
        local x = value.x + math.floor(value.w / 2)
        if direction > 0 then tapAt(box, x, value.y - 10) else tapAt(box, x, value.y + value.h + 10) end
    end
    local function values(box)
        return box.content:values()
    end

    describe("the date and time picker", function()
        local function date(o)
            local t = { year = 2026, month = 1, day = 31, title_text = "Set date", ok_text = "Set date" }
            for k, v in pairs(o or {}) do t[k] = v end
            return DateTimeWidget:new(t)
        end

        it("is the stock picker while the new interface is off", function()
            UnifiedInterface.setEnabled(false)
            local picker = date()
            assert.are.equal(DateTimeWidget, getmetatable(picker))
            assert.is_not_nil(picker.date_frame)
        end)

        it("falls back to the stock picker, and logs, when the box fails", function()
            ModalTakeovers.fail_for_test = true
            local picker = date()
            assert.are.equal(DateTimeWidget, getmetatable(picker))
            assert.is_not_nil(picker.date_frame)
            assert.are.equal("Set date", picker.title_text)
            assert.are.equal(2026, picker.year)
        end)

        it("becomes the box, with a part for each field in the stock order, and Set", function()
            local picker = date()
            assert.are.equal(ModalBox, getmetatable(picker))
            assert.are.same({ 2026, 1, 31 }, values(picker))
            assert.are.equal(1, #picker.buttons) -- the close mark cancels; one cell
            assert.are.equal("Set", picker.buttons[1].text)
            assert.are.equal(1, #picker.content.rows) -- a date fits one row
        end)

        it("wraps a month, and the day follows the month and the year", function()
            local picker = date()
            UIManager:show(picker)
            stepPart(picker, 2, -1) -- January back to December
            assert.are.equal(12, values(picker)[2])
            stepPart(picker, 2, 1) -- December to January
            stepPart(picker, 2, 1) -- January 31 to February: the day comes back to 28
            assert.are.same({ 2026, 2, 28 }, values(picker))
            stepPart(picker, 3, 1) -- February 28 wraps to the 1st
            assert.are.equal(1, values(picker)[3])
            stepPart(picker, 3, -1) -- and back to the 28th
            assert.are.equal(28, values(picker)[3])
            stepPart(picker, 1, 1) -- 2027
            stepPart(picker, 1, 1) -- 2028, a leap year: the 29th is there now
            stepPart(picker, 3, 1)
            assert.are.same({ 2028, 2, 29 }, values(picker))
            stepPart(picker, 1, 1) -- 2029: back to the 28th
            assert.are.same({ 2029, 2, 28 }, values(picker))
            picker:close()
        end)

        it("keeps a field's own range and wraps at its ends, as the stock picker does", function()
            local picker = DateTimeWidget:new{ hour = 17, min = 0, hour_max = 17, min_max = 50, min_step = 10,
                min_hold_step = 30 }
            UIManager:show(picker)
            stepPart(picker, 1, 1)
            assert.are.equal(0, values(picker)[1]) -- 17 is the most: it wraps to 0
            stepPart(picker, 2, -1)
            assert.are.equal(50, values(picker)[2]) -- 0 back by 10 wraps to the top (the statistics' daily timeline)
            picker:close()
        end)

        it("steps by the hold step on a long press", function()
            local picker = DateTimeWidget:new{ hour = 10, min = 30 }
            UIManager:show(picker)
            local area = picker:contentArea()
            local value = picker.content:valueRegion(2, area)
            picker:onHold(nil, { pos = at(value.x + math.floor(value.w / 2), value.y - 10) })
            assert.are.equal(40, values(picker)[2])
            picker:close()
        end)

        it("gives the callback what the stock picker gave it, on Set", function()
            local got = {}
            local picker = DateTimeWidget:new{ hour = 9, min = 41, title_text = "Set time",
                callback = function(time, again) got.time, got.again = time, again end }
            UIManager:show(picker)
            stepPart(picker, 2, 1)
            press(picker, "main")
            assert.are.equal(picker, got.time) -- the same object as before
            assert.are.equal(picker, got.again) -- `self:callback(self)`
            assert.are.equal(9, got.time.hour)
            assert.are.equal(42, got.time.min)
            assert.is_nil(got.time.year)
            assert.is_false(UIManager:isWidgetShown(picker))
        end)

        it("leaves the setting alone on the close mark, and runs the stock cancel callback", function()
            local set, cancelled = false, nil
            local picker = DateTimeWidget:new{ hour = 9, min = 41, callback = function() set = true end,
                cancel_callback = function(this) cancelled = this end }
            UIManager:show(picker)
            stepPart(picker, 1, 1)
            press(picker, "close")
            assert.is_false(set)
            assert.are.equal(picker, cancelled)
            assert.is_false(UIManager:isWidgetShown(picker))
        end)

        it("keeps a renamed Close as a button of its own, and the close mark only closes", function()
            local disabled = 0
            local picker = DateTimeWidget:new{ min = 2, sec = 30, min_max = 60 * 24, keep_shown_on_apply = true,
                cancel_text = "Disable", cancel_callback = function() disabled = disabled + 1 end,
                callback = function() end }
            UIManager:show(picker)
            press(picker, "main") -- keep_shown_on_apply: Set applies and the box stays
            assert.is_true(UIManager:isWidgetShown(picker))
            press(picker, "close")
            assert.are.equal(0, disabled)
            picker = DateTimeWidget:new{ min = 2, sec = 30, cancel_text = "Disable",
                cancel_callback = function() disabled = disabled + 1 end }
            UIManager:show(picker)
            press(picker, "Disable")
            assert.are.equal(1, disabled)
            assert.is_false(UIManager:isWidgetShown(picker))
        end)

        it("carries the default and extra buttons, and update() sets the parts", function()
            local got, extra_on
            local picker
            picker = DateTimeWidget:new{ hour = 0, min = 15, keep_shown_on_apply = true,
                default_value = "15m", default_callback = function(t)
                    got = t
                    picker:update(nil, nil, nil, 0, 20)
                end,
                extra_text = "Disable", extra_callback = function(this) extra_on = this; this:onClose() end }
            UIManager:show(picker)
            stepPart(picker, 1, 1)
            press(picker, "Default value: 15m")
            assert.are.same({ hour = 1, minute = 15 }, got)
            assert.are.same({ 0, 20 }, values(picker))
            assert.is_true(UIManager:isWidgetShown(picker)) -- keep_shown_on_apply
            press(picker, "Disable")
            assert.are.equal(picker, extra_on)
            assert.is_false(UIManager:isWidgetShown(picker))
        end)

        it("shows a caller's check buttons as switch rows", function()
            local toggled = 0
            local picker = DateTimeWidget:new{ hour = 23, min = 8 }
            local h = picker.h
            picker:addWidget(CheckButton:new{ text = "Show timer in status bar", checked = false, parent = picker,
                callback = function() toggled = toggled + 1 end })
            assert.are.equal(ModalBox, getmetatable(picker))
            assert.is_true(picker.h > h)
            UIManager:show(picker)
            local rect = picker.content:checkRect(1, picker:contentArea())
            tapAt(picker, rect.x + 40, rect.y + 10)
            assert.are.equal(1, toggled)
            assert.is_true(picker.content.checks[1].checked)
            picker:close()
        end)

        it("goes back to the stock picker for a widget it cannot show", function()
            local picker = DateTimeWidget:new{ hour = 23, min = 8, title_text = "Alarm" }
            local TextWidget = require("ui/widget/textwidget")
            picker:addWidget(TextWidget:new{ text = "x", face = require("ui/font"):getFace("cfont") })
            assert.are.equal(DateTimeWidget, getmetatable(picker))
            assert.is_not_nil(picker.date_frame)
            assert.are.equal("Alarm", picker.title_text)
            assert.are.equal(23, picker.hour)
        end)

        it("lays five parts in two rows, the date's and the time's, without shrinking the type", function()
            local picker = DateTimeWidget:new{ year = 2026, month = 12, day = 15, hour = 9, min = 41 }
            assert.are.equal(2, #picker.content.rows)
            assert.are.same({ 1, 2, 3 }, picker.content.rows[1])
            assert.are.same({ 4, 5 }, picker.content.rows[2])
            local area = picker:contentArea()
            for i = 1, 5 do
                local r = picker.content:valueRegion(i, area)
                assert.is_true(r.x >= picker.x and r.x + r.w <= picker.x + picker.w)
            end
            -- A part's value keeps its room whatever the value: nothing moves.
            local before = picker.content:valueRegion(4, area)
            picker.content:step(4, 1)
            assert.are.same(before, picker.content:valueRegion(4, area))
        end)
    end)

    describe("the radio-button dialog", function()
        local function dialog(o)
            local t = {
                title_text = "Night mode changed", info_text = "The plugin might change it again.",
                radio_buttons = {
                    { { text = "Show this warning again", provider = "again" } },
                    { { text = "Hide it until the next book", provider = "book" } },
                    { { text = "Hide it for good", provider = "never" } },
                },
            }
            for k, v in pairs(o or {}) do t[k] = v end
            return RadioButtonWidget:new(t)
        end

        it("is the stock dialog while the new interface is off", function()
            UnifiedInterface.setEnabled(false)
            local d = dialog()
            assert.are.equal(RadioButtonWidget, getmetatable(d))
            assert.is_not_nil(d.widget_frame)
        end)

        it("falls back to the stock dialog when the box fails", function()
            ModalTakeovers.fail_for_test = true
            local d = dialog()
            assert.are.equal(RadioButtonWidget, getmetatable(d))
            assert.is_not_nil(d.widget_frame)
        end)

        it("becomes the short pick: every option in order, the first marked when none is, no search", function()
            local d = dialog()
            assert.are.equal(ModalBox, getmetatable(d))
            assert.is_nil(d.content.input)
            assert.are.equal(3, #d.content.items)
            assert.are.equal("Show this warning again", d.content.items[1].text)
            assert.are.equal(1, d.content.chosen)
            assert.are.equal("Set", d.buttons[1].text)
        end)

        it("marks the current choice, and a tap only moves the mark", function()
            local called = false
            local rows = {
                { { text = "A", provider = "a" } }, { { text = "B", provider = "b", checked = true } },
                { { text = "C", provider = "c" } },
            }
            local d = dialog{ radio_buttons = rows, callback = function() called = true end }
            assert.are.equal(2, d.content.chosen)
            UIManager:show(d)
            local rect = d.content:rowRect(3, d:contentArea())
            tapAt(d, rect.x + 40, rect.y + 10)
            assert.are.equal(3, d.content.chosen)
            assert.is_false(called)
            d:close()
        end)

        it("gives the callback the dialog with provider, row and col, on Set", function()
            local got
            local d = dialog{ callback = function(radio) got = radio end }
            UIManager:show(d)
            local rect = d.content:rowRect(2, d:contentArea())
            tapAt(d, rect.x + 40, rect.y + 10)
            press(d, "main")
            assert.are.equal(d, got)
            assert.are.equal("book", got.provider)
            assert.are.equal(2, got.row)
            assert.are.equal(1, got.col)
            assert.is_false(UIManager:isWidgetShown(d))
        end)

        it("cancels on the close mark, and runs the close callback however it closes", function()
            local set, cancelled, closed = false, false, 0
            local d = dialog{ callback = function() set = true end, cancel_callback = function() cancelled = true end,
                close_callback = function() closed = closed + 1 end }
            UIManager:show(d)
            press(d, "close")
            assert.is_false(set)
            assert.is_true(cancelled)
            assert.are.equal(1, closed)
        end)

        it("carries the extra button and marks the default", function()
            local extra
            local d = dialog{ default_provider = "book", extra_text = "Use for this book",
                extra_callback = function(radio) extra = radio.provider end }
            assert.are.equal("Hide it until the next book\u{A0}\u{A0}★", d.content.items[2].text)
            UIManager:show(d)
            press(d, "Use for this book")
            assert.are.equal("again", extra)
            assert.is_false(UIManager:isWidgetShown(d))
        end)

        it("keeps a long list as the long pick, with its search", function()
            local rows = {}
            for i = 1, 30 do table.insert(rows, { { text = "Layout " .. i, provider = i } }) end
            local d = dialog{ radio_buttons = rows }
            assert.are.equal(ModalBox, getmetatable(d))
            assert.is_not_nil(d.content.input)
            d:onCloseWidget()
        end)
    end)
end)
