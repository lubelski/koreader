describe("A book's information as a box", function()
    local BookInformationBox, DesignTokens, ModalBox, UIManager

    setup(function()
        require("commonrequire")
        disable_plugins()
        require("document/canvascontext"):init(require("device"))
        BookInformationBox = require("apps/filemanager/bookinformationbox")
        DesignTokens = require("ui/designtokens")
        ModalBox = require("ui/widget/modalbox")
        UIManager = require("ui/uimanager")
    end)

    -- Text as read, without the marks that keep a run of text's direction to itself.
    local function plain(text) return (text:gsub("\u{2068}", ""):gsub("\u{2069}", "")) end

    -- The groups' facts, as { group id = { "Name: value", ... } }.
    local function factsOf(facts)
        local out = {}
        for _, group in ipairs(facts.groups) do
            local list = {}
            for _, fact in ipairs(group.facts) do table.insert(list, fact.name .. ": " .. plain(fact.value)) end
            out[group.id] = list
        end
        return out
    end

    local function groupIds(facts)
        local ids = {}
        for _, group in ipairs(facts.groups) do table.insert(ids, group.id) end
        return ids
    end

    local a_book = {
        title = "Frankenstein; or, The Modern Prometheus", authors = "Mary Wollstonecraft Shelley",
        keywords = "Science fiction\nHorror tales\nGothic fiction", language = "en", pages = 465,
        status = "reading", percent = 0.68, page = 316, collections = { "Favorites" },
        filename = "Frankenstein.epub", filetype = "epub", size = 440123, folder = "Home/Books",
        modified = os.time{ year = 2026, month = 12, day = 12, hour = 12 },
    }
    local function with(changes)
        local o = {}
        for k, v in pairs(a_book) do o[k] = v end
        for k, v in pairs(changes) do o[k] = v end
        return o
    end

    describe("its facts", function()
        it("shows a book's facts in three groups, in order", function()
            local facts = BookInformationBox.factsFrom(a_book)
            assert.are.same({ "book", "reading", "file" }, groupIds(facts))
            assert.are.same({
                book = { "Subjects: Science fiction, Horror tales, Gothic fiction", "Language: English", "Length: 465 pages" },
                reading = { "Status: Reading", "Place: Page 316 of 465", "Collections: Favorites" },
                file = { "Name: Frankenstein.epub", "Kind: EPUB, 440 kB", "Folder: Home/Books", "Modified: 12 December 2026" },
            }, factsOf(facts))
            assert.are.equal("68%", facts.progress_text)
        end)

        it("leaves out a fact with nothing to say, never N/A", function()
            local facts = BookInformationBox.factsFrom(with{ keywords = "", language = "", collections = {} })
            local all = factsOf(facts)
            assert.are.same({ "Length: 465 pages" }, all.book)
            assert.are.same({ "Status: Reading", "Place: Page 316 of 465" }, all.reading)
            for _, group in ipairs(facts.groups) do
                for _, fact in ipairs(group.facts) do assert.is_falsy(fact.value:find("N/A", 1, true)) end
            end
        end)

        it("leaves out a group with no facts", function()
            local facts = BookInformationBox.factsFrom(with{ keywords = false, language = false, pages = false, page = false })
            assert.are.same({ "reading", "file" }, groupIds(facts))
        end)

        it("shows a series with its number, and without one", function()
            assert.are.equal("Series: The Gothic Novels #2",
                factsOf(BookInformationBox.factsFrom(with{ series = "The Gothic Novels", series_index = 2 })).book[1])
            assert.are.equal("Series: The Gothic Novels",
                factsOf(BookInformationBox.factsFrom(with{ series = "The Gothic Novels" })).book[1])
            assert.are.equal("Subjects: Science fiction, Horror tales, Gothic fiction",
                factsOf(BookInformationBox.factsFrom(a_book)).book[1])
        end)

        it("shows a rating as stars and a review, only when set", function()
            local reading = factsOf(BookInformationBox.factsFrom(with{ rating = 4, review = "A long night's read." })).reading
            assert.are.same({ "Status: Reading", "Place: Page 316 of 465", "Rating: ★★★★☆",
                "Review: A long night's read.", "Collections: Favorites" }, reading)
            reading = factsOf(BookInformationBox.factsFrom(with{ rating = 0, review = "" })).reading
            assert.are.same({ "Status: Reading", "Place: Page 316 of 465", "Collections: Favorites" }, reading)
        end)

        it("names every collection holding the book", function()
            local reading = factsOf(BookInformationBox.factsFrom(with{ collections = { "Favorites", "Short reads" } })).reading
            assert.are.equal("Collections: Favorites, Short reads", reading[3])
        end)

        it("keeps a description as plain text, and has none when the book has none", function()
            local facts = BookInformationBox.factsFrom(with{ description = "<p>A miser is visited on <i>Christmas Eve</i>.</p>" })
            assert.are.equal("A miser is visited on Christmas Eve.", facts.description)
            assert.is_nil(BookInformationBox.factsFrom(with{ description = "  " }).description)
            assert.is_nil(BookInformationBox.factsFrom(a_book).description)
        end)

        it("leaves out the place of a book never opened, and says New", function()
            local facts = BookInformationBox.factsFrom(with{ status = "new", percent = false, page = false, collections = {} })
            assert.are.same({ "Status: New" }, factsOf(facts).reading)
            assert.are.equal("New", facts.progress_text)
        end)

        it("rounds a file's size", function()
            assert.are.equal("440 kB", BookInformationBox.sizeText(440123))
            assert.are.equal("2.5 MB", BookInformationBox.sizeText(2512000))
            assert.are.equal("3 MB", BookInformationBox.sizeText(3010000))
        end)

        it("names a language by its code's name, or shows the code", function()
            assert.are.equal("English", BookInformationBox.languageName("en"))
            assert.are.equal("English", BookInformationBox.languageName("en-US"))
            assert.are.equal("xx-QQ", BookInformationBox.languageName("xx-QQ"))
            assert.is_nil(BookInformationBox.languageName(""))
        end)
    end)

    describe("the box", function()
        local function boxFor(o)
            local box = BookInformationBox.box(BookInformationBox.factsFrom(o))
            UIManager:show(box)
            return box
        end
        local px = function(v) return DesignTokens.px(v) end

        it("is the house box with no footer, placed as drawn", function()
            local box = boxFor(a_book)
            assert.are.equal(ModalBox, getmetatable(box))
            assert.are.equal(0, #box.buttons)
            assert.are.equal("Information", box.title)
            assert.are.equal(px(40), box.y)
            -- Its foot is held 72 above the screen's foot (652 as drawn).
            assert.are.equal(box.dimen.h - px(72), box.y + box.h)
            assert.are.equal(px(28), box.x)
            assert.are.equal(box.dimen.w - 2 * px(28), box.w)
            box:onClose()
            assert.is_false(UIManager:isWidgetShown(box))
        end)

        it("closes on a tap on the shade", function()
            local box = boxFor(a_book)
            box:onTap(nil, { pos = require("ui/geometry"):new{ x = 1, y = box.dimen.h - 2, w = 0, h = 0 } })
            assert.is_false(UIManager:isWidgetShown(box))
        end)

        it("keeps a long title whole, over as many lines as it needs", function()
            local title = "A Christmas Carol in Prose; Being a Ghost Story of Christmas, with a Title Long Enough to Need Three Lines"
            local box = boxFor(with{ title = title })
            local content = box.content
            local widget = content.widgets[1]
            assert.are.equal(title, plain(widget.text))
            assert.is_true(#widget.vertical_string_list >= 3)
            assert.is_nil(widget.line_with_ellipsis)
            assert.is_nil(widget.height) -- as tall as its lines
            box:onClose()
        end)

        it("fits a book with a few facts on one page, with no scroll bar", function()
            local box = boxFor(a_book)
            assert.are.equal(1, #box.content.pages)
            assert.is_false(box.content:list(box:contentArea()):scrolls())
            box:onClose()
        end)

        describe("paging", function()
            local long = with{
                description = string.rep("A miser is visited on Christmas Eve by the ghost of his old partner. ", 14),
                review = string.rep("Read it again every winter. ", 10),
                series = "The Ghost Stories", series_index = 1, rating = 5,
                collections = { "Favorites", "Short reads", "Winter" },
            }

            it("turns by the page, with a swipe up and down, when the content is taller than the box", function()
                local box = boxFor(long)
                local content = box.content
                local area = box:contentArea()
                assert.is_true(#content.pages > 1)
                local list = content:list(area)
                assert.is_true(list:scrolls())
                local mid = require("ui/geometry"):new{ x = area.x + math.floor(area.w / 2),
                    y = area.y + math.floor(area.h / 2), w = 0, h = 0 }
                box:onSwipe(nil, { direction = "north", pos = mid, end_pos = mid })
                assert.are.equal(2, list.first)
                box:onSwipe(nil, { direction = "south", pos = mid, end_pos = mid })
                assert.are.equal(1, list.first)
                box:onSwipe(nil, { direction = "south", pos = mid, end_pos = mid })
                assert.are.equal(1, list.first) -- no wrap
                box:onClose()
            end)

            it("breaks a page before a group that does not fit whole, and between a description's lines", function()
                local box = boxFor(long)
                local content = box.content
                local starts = {}
                for _, b in ipairs(content.breaks) do starts[b.y] = b.kind end
                for i = 2, #content.pages do
                    local kind = starts[content.pages[i].from]
                    assert.is_truthy(kind == "group" or kind == "line")
                end
                -- Every piece is on exactly one page, and inside the body.
                local room = box.content_h
                for _, piece in ipairs(content.pieces) do
                    local on = 0
                    for _, page in ipairs(content.pages) do
                        if piece.top >= page.from and piece.top < page.to then
                            on = on + 1
                            assert.is_true(piece.bottom - page.from + page.pad <= room)
                        end
                    end
                    assert.are.equal(1, on)
                end
                box:onClose()
            end)

            it("keeps each group whole on a page when it fits on one", function()
                local box = boxFor(long)
                local content = box.content
                for _, b in ipairs(content.breaks) do
                    if b.kind == "forced" then
                        for i = 2, #content.pages do assert.are_not.equal(b.y, content.pages[i].from) end
                    end
                end
                box:onClose()
            end)
        end)
    end)
end)
