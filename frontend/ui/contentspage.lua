--[[--
The book's contents as a page (@{ui.widget.pagescreen}) with a vertical scroll bar
(@{ui.widget.scrolllist}), opened from the reading bars' contents mark while the new
interface is on. The page goes back to the book, and says so with the book's title.
With the setting "Lists" on "Foot row", it pages with the scroll list's foot row instead.

Every entry is listed, indented by its depth; the chapter being read is grey and the
page opens on it. A tap on an entry goes there, as the stock contents list does
(adding the place left to the location history), and closes the page.

@module ui.contentspage
]]

local Event = require("ui/event")
local _ = require("gettext")

local ContentsPage = {}

--- The rows for `ui`'s table of contents.
function ContentsPage.rows(ui)
    local toc = ui.toc
    toc:fillToc()
    local current = toc:getTocIndexByPage(ui:getCurrentPage())
    local rows = {}
    for i, entry in ipairs(toc.toc) do
        rows[i] = {
            text = toc:cleanUpTocTitle(entry.title, true),
            value = entry.page,
            depth = entry.depth,
            current = i == current,
            entry = entry,
        }
    end
    return rows, current
end

--- Go to `entry`, as the stock contents list does.
function ContentsPage.goTo(ui, entry)
    ui.link:addCurrentLocationToStack()
    if entry.xpointer then
        ui:handleEvent(Event:new("GotoXPointer", entry.xpointer, entry.xpointer))
    else
        ui:handleEvent(Event:new("GotoPage", entry.page))
    end
end

--- Show the contents page for `ui`. Returns it, or nil if the book has no contents.
function ContentsPage.show(ui)
    local PageScreen = require("ui/widget/pagescreen")
    local ScrollList = require("ui/widget/scrolllist")
    local UIManager = require("ui/uimanager")
    local rows, current = ContentsPage.rows(ui)
    if #rows == 0 then return nil end
    local page
    local list = ScrollList.new(rows, function(i)
        page:close()
        ContentsPage.goTo(ui, rows[i].entry)
    end, { foot_row = ScrollList.footRowChosen(), cut_row = 1 })
    page = PageScreen:new{
        title = _("Contents"),
        back_text = ui.doc_props and ui.doc_props.display_title or "",
        body = list,
    }
    if current then
        list:goToRow(current)
    end
    UIManager:show(page)
    return page
end

return ContentsPage
