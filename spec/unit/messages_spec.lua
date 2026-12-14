describe("Messages and questions", function()
    local ConfirmBox, DesignTokens, Event, Geom, GestureRange, InfoMessage, InputContainer, MessageBox
    local MessageTakeovers, ModalBox, MultiConfirmBox, Notification, Toast, UIManager, UnifiedInterface

    setup(function()
        require("commonrequire")
        disable_plugins()
        ConfirmBox = require("ui/widget/confirmbox")
        DesignTokens = require("ui/designtokens")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        GestureRange = require("ui/gesturerange")
        InfoMessage = require("ui/widget/infomessage")
        InputContainer = require("ui/widget/container/inputcontainer")
        MessageBox = require("ui/widget/messagebox")
        MessageTakeovers = require("ui/widget/messagetakeovers")
        ModalBox = require("ui/widget/modalbox")
        MultiConfirmBox = require("ui/widget/multiconfirmbox")
        Notification = require("ui/widget/notification")
        Toast = require("ui/widget/toast")
        UIManager = require("ui/uimanager")
        UnifiedInterface = require("ui/unifiedinterface")
    end)

    before_each(function()
        UnifiedInterface.setEnabled(true)
    end)

    after_each(function()
        MessageTakeovers.fail_for_test = nil
        -- Close whatever a test left up.
        local left = {}
        for w in UIManager:topdown_widgets_iter() do table.insert(left, w) end
        for _, w in ipairs(left) do UIManager:close(w) end
        G_reader_settings:delSetting("unified_interface")
        G_reader_settings:delSetting("reading_bars_on_tap")
    end)

    local function pos(x, y) return Geom:new{ x = x, y = y, w = 0, h = 0 } end
    local function tapAt(widget, x, y)
        return widget:onTap(nil, { pos = pos(x, y) })
    end
    local function cellOf(box, text)
        for _, button in ipairs(box.buttons) do
            if button.cell and button.text == text then return button end
        end
        error("no cell " .. text)
    end
    local function tapCell(box, text)
        local rect = cellOf(box, text).rect
        tapAt(box, rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2))
    end
    local function tapClose(box)
        local r = box.close_rect
        tapAt(box, r.x + math.floor(r.w / 2), r.y + math.floor(r.h / 2))
    end
    local function cellTexts(box)
        local texts = {}
        for _, button in ipairs(box.buttons) do
            if button.cell then table.insert(texts, button.text) end
        end
        return texts
    end

    describe("splitting a message into a headline and a line", function()
        it("makes a short first paragraph the headline and the rest the line", function()
            local headline, line = MessageBox.splitText("This book could not be opened\nThe file is damaged.")
            assert.are.equal("This book could not be opened", headline)
            assert.are.equal("The file is damaged.", line)
        end)
        it("makes a single short paragraph a headline alone", function()
            local headline, line = MessageBox.splitText("Restart KOReader?")
            assert.are.equal("Restart KOReader?", headline)
            assert.is_nil(line)
        end)
        it("makes a long first paragraph all line, with no headline", function()
            local text = string.rep("A rather long sentence. ", 5) .. "\nMore."
            local headline, line = MessageBox.splitText(text)
            assert.is_nil(headline)
            assert.are.equal(text:gsub("%s+$", ""), line)
        end)
        it("skips the blank lines between the paragraphs", function()
            local headline, line = MessageBox.splitText("Saved.\n\n\nIt is in the screenshots folder.")
            assert.are.equal("Saved.", headline)
            assert.are.equal("It is in the screenshots folder.", line)
        end)
    end)

    describe("with the new interface off", function()
        it("builds every stock widget", function()
            UnifiedInterface.setEnabled(false)
            assert.are.equal(ConfirmBox, getmetatable(ConfirmBox:new{ text = "Go?" }))
            assert.are.equal(MultiConfirmBox, getmetatable(MultiConfirmBox:new{ text = "Which?" }))
            assert.are.equal(InfoMessage, getmetatable(InfoMessage:new{ text = "Saved" }))
            assert.are.equal(Notification, getmetatable(Notification:new{ text = "Saved" }))
        end)
    end)

    describe("the toast", function()
        it("takes the place of a notification, goes away by itself, and takes no tap", function()
            local note = Notification:new{ text = "Screenshot saved" }
            assert.are.equal(Toast, getmetatable(note))
            assert.is_true(note.toast)
            assert.is_false(note.stays)
            assert.are.equal(2, note.timeout)
        end)

        it("is 488 wide at x 24, 14 under the top edge, and 44 high for one line", function()
            local note = Notification:new{ text = "Screenshot saved" }
            UIManager:show(note)
            local px = DesignTokens.px
            local screen_w = require("device").screen:getWidth()
            assert.are.equal(px(24), note.region.x)
            assert.are.equal(screen_w - 2 * px(24), note.region.w)
            assert.are.equal(px(14), note.region.y)
            assert.are.equal(px(44), note.region.h)
        end)

        it("floats 14 under the line of a bar on top", function()
            local bars = InputContainer:new{ name = "bars", toastTop = function() return 300 end }
            UIManager:show(bars)
            local note = Notification:new{ text = "Screenshot saved" }
            UIManager:show(note)
            assert.are.equal(300 + DesignTokens.px(14), note.region.y)
        end)

        it("passes a tap on to what is under it, and goes", function()
            local tapped = false
            local screen = require("device").screen
            local under = InputContainer:new{}
            under.ges_events.Tap = { GestureRange:new{ ges = "tap",
                range = Geom:new{ x = 0, y = 0, w = screen:getWidth(), h = screen:getHeight() } } }
            under.onTap = function() tapped = true return true end
            UIManager:show(under)
            local note = Notification:new{ text = "Screenshot saved" }
            UIManager:show(note)
            UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = pos(note.region.x + 5, note.region.y + 5) }))
            assert.is_true(tapped)
            assert.is_false(UIManager:isWidgetShown(note))
        end)

        it("takes the place of an info message with a time limit", function()
            local info = InfoMessage:new{ text = "Saved", timeout = 3 }
            assert.are.equal(Toast, getmetatable(info))
            assert.is_true(info.toast)
            assert.are.equal(3, info.timeout)
        end)

        describe("that stays", function()
            it("takes the place of a short info message with no time limit, with the ! mark", function()
                local info = InfoMessage:new{ text = "Please wait…" }
                assert.are.equal(Toast, getmetatable(info))
                assert.is_true(info.stays)
                assert.is_falsy(info.toast)
                assert.is_nil(info.timeout)
            end)

            it("is dismissed by a tap anywhere, which goes no further, and runs the dismiss callback", function()
                local dismissed = 0
                local info = InfoMessage:new{ text = "Please wait…", dismiss_callback = function() dismissed = dismissed + 1 end }
                UIManager:show(info)
                assert.is_true(info:onTapClose())
                assert.is_false(UIManager:isWidgetShown(info))
                assert.are.equal(1, dismissed)
                -- Code that closes it again, as many "please wait" callers do, changes nothing.
                UIManager:close(info)
                assert.are.equal(1, dismissed)
            end)

            it("closes from code, running the dismiss callback", function()
                local dismissed = false
                local info = InfoMessage:new{ text = "Please wait…", dismiss_callback = function() dismissed = true end }
                UIManager:show(info)
                UIManager:close(info)
                assert.is_true(dismissed)
            end)

            it("stays through taps when it may not be dismissed", function()
                local info = InfoMessage:new{ text = "Please wait…", dismissable = false }
                UIManager:show(info)
                assert.is_nil(info.ges_events.TapClose)
                assert.is_true(UIManager:isWidgetShown(info))
            end)
        end)

        describe("never stacking", function()
            it("replaces the toast showing, in the same place", function()
                local first = Notification:new{ text = "Screenshot saved" }
                UIManager:show(first)
                local second = Notification:new{ text = "Bookmark added" }
                UIManager:show(second)
                assert.is_false(UIManager:isWidgetShown(first))
                assert.is_true(UIManager:isWidgetShown(second))
                assert.are.equal(first.region.y, second.region.y)
                assert.are.equal(first.region.x, second.region.x)
            end)

            it("replaces a toast that stays, running its dismiss callback as if dismissed", function()
                local dismissed = false
                local wait = InfoMessage:new{ text = "Please wait…", dismiss_callback = function() dismissed = true end }
                UIManager:show(wait)
                local done = Notification:new{ text = "Done" }
                UIManager:show(done)
                assert.is_false(UIManager:isWidgetShown(wait))
                assert.is_true(dismissed)
                assert.are.equal(wait.region.y, done.region.y)
            end)

            it("redraws the same toast with new words", function()
                local wait = InfoMessage:new{ text = "Indexing 1 / 40…", is_infomessage = true }
                UIManager:show(wait)
                local region = wait.region
                wait:setText("Indexing 2 / 40…")
                assert.is_true(UIManager:isWidgetShown(wait))
                assert.are.equal("Indexing 2 / 40…", wait.text)
                assert.are.equal(region.y, wait.region.y)
                assert.are.equal(region.h, wait.region.h)
            end)
        end)
    end)

    describe("the box", function()
        it("takes the place of an info message with the warning icon, as an Error with one OK cell", function()
            local info = InfoMessage:new{ text = "This book could not be opened\nThe file is damaged.", icon = "notice-warning" }
            assert.are.equal(ModalBox, getmetatable(info))
            assert.are.equal("Error", info.title)
            assert.are.same({ "OK" }, cellTexts(info))
            assert.are.equal("This book could not be opened", info.content.headline)
            assert.are.equal("The file is damaged.", info.content.line)
        end)

        it("takes the place of a long info message, as a Note whose text is all line", function()
            local text = string.rep("Highlights and notes are kept in a file beside the book. ", 4)
            local dismissed = false
            local info = InfoMessage:new{ text = text, dismiss_callback = function() dismissed = true end }
            assert.are.equal(ModalBox, getmetatable(info))
            assert.are.equal("Note", info.title)
            assert.is_nil(info.content.headline)
            UIManager:show(info)
            tapCell(info, "OK")
            assert.is_false(UIManager:isWidgetShown(info))
            assert.is_true(dismissed)
        end)

        it("leaves what it cannot show to the stock info message", function()
            assert.are.equal(InfoMessage, getmetatable(InfoMessage:new{ text = "x = 1", monospace_font = true }))
            assert.are.equal(InfoMessage, getmetatable(InfoMessage:new{ text = "Long", height = require("device").screen:scaleBySize(200) }))
            assert.are.equal(InfoMessage, getmetatable(InfoMessage:new{ text = "Asleep", readonly = true }))
        end)

        describe("for a question with one answer", function()
            local function restart(extra)
                local log = {}
                local o = { text = "Restart KOReader?", ok_text = "Restart",
                    ok_callback = function() table.insert(log, "ok") end,
                    cancel_callback = function() table.insert(log, "cancel") end }
                for k, v in pairs(extra or {}) do o[k] = v end
                return ConfirmBox:new(o), log
            end

            it("is a Confirm box with one cell, the answer, across the foot", function()
                local box = restart()
                assert.are.equal(ModalBox, getmetatable(box))
                assert.are.equal("Confirm", box.title)
                assert.are.same({ "Restart" }, cellTexts(box))
                assert.are.equal(box.w, cellOf(box, "Restart").rect.w)
                assert.are.equal(DesignTokens.px(400), box.w)
            end)

            it("answers with its cell", function()
                local box, log = restart()
                UIManager:show(box)
                tapCell(box, "Restart")
                assert.are.same({ "ok" }, log)
                assert.is_false(UIManager:isWidgetShown(box))
            end)

            it("cancels with the close mark", function()
                local box, log = restart()
                UIManager:show(box)
                tapClose(box)
                assert.are.same({ "cancel" }, log)
                assert.is_false(UIManager:isWidgetShown(box))
            end)

            it("cancels with a tap on the shade", function()
                local box, log = restart()
                UIManager:show(box)
                assert.is_true(box:bringsShade())
                tapAt(box, 2, 2)
                assert.are.same({ "cancel" }, log)
                assert.is_false(UIManager:isWidgetShown(box))
            end)

            it("ignores a tap on the shade when it may not be dismissed, and still cancels with the close mark", function()
                local box, log = restart{ dismissable = false }
                UIManager:show(box)
                tapAt(box, 2, 2)
                assert.are.same({}, log)
                assert.is_true(UIManager:isWidgetShown(box))
                tapClose(box)
                assert.are.same({ "cancel" }, log)
            end)

            it("brings no shade of its own while the reading bars are up", function()
                local bars = InputContainer:new{ name = "readingbars" }
                UIManager:show(bars)
                local box = restart()
                UIManager:show(box)
                assert.is_false(box:bringsShade())
            end)

            it("runs its close once when an answer's callback closes it too", function()
                local closed = 0
                local box
                box = ConfirmBox:new{ text = "Paused", ok_text = "Abort",
                    ok_callback = function() UIManager:close(box) end }
                box.on_closed = function() closed = closed + 1 end
                UIManager:show(box)
                tapCell(box, "Abort")
                assert.are.equal(1, closed)
                assert.is_false(UIManager:isWidgetShown(box))
            end)

            it("keeps the box open when the caller asks", function()
                local box, log = restart{ keep_dialog_open = true }
                UIManager:show(box)
                tapCell(box, "Restart")
                assert.are.same({ "ok" }, log)
                assert.is_true(UIManager:isWidgetShown(box))
            end)

            it("gives a caller that adds its own widget the stock box", function()
                local box = restart()
                local CheckButton = require("ui/widget/checkbutton")
                local check = CheckButton:new{ text = "Also delete the notes", parent = box }
                box:addWidget(check)
                assert.are.equal(ConfirmBox, getmetatable(box))
                assert.is_not_nil(box.movable)
            end)

            it("falls back to the stock box, and logs, when the box fails", function()
                MessageTakeovers.fail_for_test = true
                local box = restart()
                assert.are.equal(ConfirmBox, getmetatable(box))
                assert.is_not_nil(box.movable)
            end)
        end)

        describe("for a question with two answers", function()
            it("is a Choose box with two cells, the usual answer last", function()
                local box = ConfirmBox:new{ text = "Delete the book?", ok_text = "Delete",
                    other_buttons = { { { text = "Move to trash" } } } }
                assert.are.equal("Choose", box.title)
                assert.are.same({ "Move to trash", "Delete" }, cellTexts(box))
            end)

            it("takes the place of a three-button question, the second choice last", function()
                local chose
                local box = MultiConfirmBox:new{ text = "Set as the fallback font?",
                    choice1_text = "Default", choice1_callback = function() chose = 1 end,
                    choice2_text = "Fallback", choice2_callback = function() chose = 2 end }
                assert.are.equal(ModalBox, getmetatable(box))
                assert.are.equal("Choose", box.title)
                assert.are.same({ "Default", "Fallback" }, cellTexts(box))
                UIManager:show(box)
                tapCell(box, "Fallback")
                assert.are.equal(2, chose)
            end)

            it("keeps a renamed Cancel as an answer of its own", function()
                local box = ConfirmBox:new{ text = "Paused", cancel_text = "Continue", ok_text = "Abort" }
                assert.are.same({ "Continue", "Abort" }, cellTexts(box))
            end)
        end)

        describe("for a question with three or more answers", function()
            local function removeBook()
                local log = {}
                local box = ConfirmBox:new{ text = "Remove this book?\nTreasure Island",
                    ok_text = "Remove from the library", ok_callback = function() table.insert(log, "library") end,
                    cancel_callback = function() table.insert(log, "cancel") end,
                    other_buttons = { {
                        { text = "Remove, and delete its notes", callback = function() table.insert(log, "notes") end },
                        { text = "Mark as finished instead", callback = function() table.insert(log, "finished") end },
                    } } }
                return box, log
            end

            it("lists the answers to choose one from, the stock OK's answer marked, and one OK cell", function()
                local box = removeBook()
                assert.are.equal("Choose", box.title)
                assert.are.equal(3, #box.content.rows)
                assert.are.equal("Remove from the library", box.content.rows[box.content.marked].text)
                assert.are.same({ "OK" }, cellTexts(box))
            end)

            it("only moves the mark on a tap on a row", function()
                local box, log = removeBook()
                UIManager:show(box)
                local area = box:contentArea()
                local row = box.content:rowRect(3, area)
                tapAt(box, row.x + 40, row.y + math.floor(row.h / 2))
                assert.are.equal(3, box.content.marked)
                assert.are.same({}, log)
                assert.is_true(UIManager:isWidgetShown(box))
            end)

            it("runs the marked answer with the OK cell", function()
                local box, log = removeBook()
                UIManager:show(box)
                local area = box:contentArea()
                local row = box.content:rowRect(2, area)
                tapAt(box, row.x + 40, row.y + math.floor(row.h / 2))
                tapCell(box, "OK")
                assert.are.same({ "notes" }, log)
                assert.is_false(UIManager:isWidgetShown(box))
            end)

            it("cancels with the close mark, whatever is marked", function()
                local box, log = removeBook()
                UIManager:show(box)
                box.content:mark(2)
                tapClose(box)
                assert.are.same({ "cancel" }, log)
            end)

            it("marks the first answer when there is no stock OK", function()
                local box = ConfirmBox:new{ text = "Which?", no_ok_button = true,
                    other_buttons = { { { text = "One" }, { text = "Two" }, { text = "Three" } } } }
                assert.are.equal(1, box.content.marked)
                assert.are.equal("One", box.content.rows[1].text)
            end)
        end)
    end)
end)
