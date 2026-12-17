-- The house screens on a screen of another size or Screen DPI: places held to the right
-- edge stay on the screen, and what repeats or stacks follows the room there is.
describe("The house screens at another scale", function()
    local DesignTokens, LibraryBookListScreen, LibraryHomeScreen, LibraryTopBar, ScrollList, Screen
    local saved

    setup(function()
        require("commonrequire")
        disable_plugins()
        DesignTokens = require("ui/designtokens")
        LibraryBookListScreen = require("ui/widget/librarybooklistscreen")
        LibraryHomeScreen = require("ui/widget/libraryhomescreen")
        LibraryTopBar = require("ui/widget/librarytopbar")
        ScrollList = require("ui/widget/scrolllist")
        Screen = require("device").screen
    end)

    -- A screen `w` by `h` px with a Screen DPI setting of `dpi` (nil: none).
    local function screen(w, h, dpi)
        Screen.getWidth = function() return w end
        Screen.getHeight = function() return h end
        Screen.dpi_override = dpi ~= nil or nil
        Screen.dpi = dpi or Screen.dpi
        require("ui/widget/barrightend").forgetClockRoom()
    end

    before_each(function()
        saved = { getWidth = rawget(Screen, "getWidth"), getHeight = rawget(Screen, "getHeight"),
            dpi = Screen.dpi, dpi_override = Screen.dpi_override }
    end)
    after_each(function()
        Screen.getWidth, Screen.getHeight = saved.getWidth, saved.getHeight
        Screen.dpi, Screen.dpi_override = saved.dpi, saved.dpi_override
        require("ui/widget/barrightend").forgetClockRoom()
    end)

    local function book(n)
        return { file = "/books/book" .. n .. ".epub", title = "Book " .. n, authors = "A. Writer", percent = 0.5 }
    end
    local function home()
        return LibraryHomeScreen:new{
            content = { now = book(1), recent = { book(2), book(3), book(4), book(5) }, counts = { all_books = 20 } },
            actions = {},
        }
    end
    local function books(n)
        local list = {}
        for i = 1, n do list[i] = book(i) end
        return list
    end
    local function list(layout)
        return LibraryBookListScreen:new{ books = books(30), filter = "all", layout = layout, actions = {} }
    end
    local function onScreen(rect)
        return rect.x >= 0 and rect.y >= 0 and rect.x + rect.w <= Screen:getWidth() and rect.y + rect.h <= Screen:getHeight()
    end

    for _, case in ipairs({
        { name = "the Clara BW at Screen DPI 360", w = 1072, h = 1448, dpi = 360 },
        { name = "the Clara BW at Screen DPI 240", w = 1072, h = 1448, dpi = 240 },
        { name = "a 758 x 1024 screen", w = 758, h = 1024 },
        { name = "a 1264 x 1680 screen", w = 1264, h = 1680 },
    }) do
        describe("on " .. case.name, function()
            before_each(function() screen(case.w, case.h, case.dpi) end)

            it("keeps the bar's clock, battery and dots on the screen, 20 units in from the right", function()
                local bar = LibraryTopBar.new{ title = "Home", width = Screen:getWidth(), home_controls = true }
                assert.are.equal(Screen:getWidth() - DesignTokens.px(20), bar.right_end.clock_right)
                for _, cell in pairs(bar.cells) do assert.is_true(onScreen(cell)) end
                assert.is_true(onScreen(bar.right_end.battery))
                bar:free()
            end)

            it("keeps Home's targets on the screen", function()
                local s = home()
                for _, rect in pairs(s:targets()) do assert.is_true(onScreen(rect)) end
                s:free()
            end)

            it("keeps the book list's dots and the grid's places on the screen, and fills the height", function()
                local s = list("list")
                for slot = 1, s.list.per_page do assert.is_true(onScreen(s:dotsRect(slot))) end
                -- As many rows as fit: the last whole row ends on the screen, one more would not.
                local last = s:rowRect(s.list.per_page)
                assert.is_true(last.y + last.h <= Screen:getHeight())
                assert.is_true(last.y + 2 * last.h > Screen:getHeight())
                s:onCloseWidget()
                s = list("grid")
                for slot = 1, s.list.per_page do
                    assert.is_true(onScreen(s:cellRect(slot)))
                    assert.is_true(onScreen(s:dotsRect(slot)))
                end
                s:onCloseWidget()
            end)
        end)
    end

    describe("on the Clara BW at its default scale", function()
        before_each(function() screen(1072, 1448) end)

        it("is drawn as designed: four recent books 126 apart, seven rows, a grid of four by two", function()
            local s = home()
            local count, step = s:recentShape()
            assert.are.equal(4, count)
            assert.are.equal(126, step)
            local bar = LibraryTopBar.new{ title = "Home", width = Screen:getWidth() }
            assert.are.equal(DesignTokens.px(516), bar.right_end.clock_right)
            bar:free()
            local l = list("list")
            assert.are.equal(7, l.list.per_page)
            l:onCloseWidget()
            l = list("grid")
            local shape = l:gridShape()
            assert.are.same({ columns = 4, rows = 2, step_x = 129 }, shape)
            assert.are.equal(8, l.list.per_page)
            l:onCloseWidget()
        end)
    end)

    describe("what gives", function()
        it("at Screen DPI 360, Home shows three recent books and the grid three columns", function()
            screen(1072, 1448, 360)
            local count = home():recentShape()
            assert.are.equal(3, count)
            local l = list("grid")
            assert.are.equal(3, l:gridShape().columns)
            l:onCloseWidget()
        end)

        it("on a 758 x 1024 screen, a fraction of a pixel short of the design's width, Home keeps four recent books", function()
            screen(758, 1024)
            assert.are.equal(4, (home():recentShape()))
        end)

        it("at Screen DPI 240, the four recent books and the grid's four columns spread to the right margin", function()
            screen(1072, 1448, 240)
            local count, step = home():recentShape()
            assert.are.equal(4, count)
            assert.is_true(step > 126)
            local l = list("grid")
            local shape = l:gridShape()
            assert.are.equal(4, shape.columns)
            assert.is_true(shape.step_x > 129)
            l:onCloseWidget()
        end)

        it("a list capped by max_per_page shows as many rows as fit, up to the cap", function()
            local Geom = require("ui/geometry")
            local function area(h) return Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = h } end
            local rows = {}
            for i = 1, 30 do rows[i] = { text = "Row " .. i } end
            local l = ScrollList.new(rows, function() end, { row_h = 100, top_pad = 0, max_per_page = 8 })
            l:layout(area(1000))
            assert.are.equal(8, l.per_page)
            l:layout(area(650))
            assert.are.equal(6, l.per_page)
        end)
    end)
end)
