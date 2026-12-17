# Working in this repo

Notes for whoever changes the code in this fork. The [README](../README.md) is the fork's
own page: what it is, what it looks like, and a link to KOReader's original README. It
replaced upstream's README, so a merge from upstream that touches `README.md` will
conflict there. Keep the fork's page.

The README's screenshots are in `doc/readme/`. Each is a copy of a render from the
scripts below, made with public-domain books, so to refresh one, run its set and copy
the file over:

| Screenshot | Render |
|---|---|
| `home.png` | `library-home/01-home.png` |
| `all-books.png` | `library-list/29-the-strip-with-its-chevron.png` |
| `grid.png` | `library-list/25-the-grid.png` |
| `book-actions.png` | `library-list/07-book-actions.png` |
| `information.png` | `library-list/16-information.png` |
| `reading-bars.png` | `reading-bars/02-l1-after-tap.png` |
| `text-menu.png` | `library-text-menu/01-the-text-menu.png` |
| `screen-appearance.png` | `reading-bars/04-l1-sun-opens-the-light-popover.png` |
| `contents.png` | `library-contents/02-contents-at-rest.png` |
| `question.png` | `library-messages/17-choose-from-three.png` |

How the fork's interface is meant to look and behave, and why, is in
[Interface_leans.md](Interface_leans.md). Read it before changing anything a reader sees.

## Running the emulator from a git worktree

A worktree has no build and its submodules (`base`, `resources/fonts`, `l10n`, `test`)
are empty. Don't rebuild: build once in the main checkout (`./kodev build`), then in the
worktree run

```
tools/emulator-from-worktree.sh
```

It makes `koreader-emulator-worktree/koreader` (ignored by git): the Lua parts link to
the worktree, the compiled parts and submodule content link to the main checkout's build.
It also links `spec/unit/data` to the main checkout's test data. Run it again if the main
checkout's build moves.

Windowless, at a Kobo Clara BW's size (zsh needs the `export`):

```
cd koreader-emulator-worktree/koreader
export SDL_VIDEODRIVER=dummy KO_HOME=/some/scratch/home EMULATE_READER_W=1072 EMULATE_READER_H=1448 EMULATE_READER_DPI=300
timeout 240 ./luajit reader.lua /path/to/book.epub
```

To drive it, put a Lua file in `$KO_HOME/patches/` named `2-<anything>.lua` (a user
patch, loaded after the UI is up), schedule taps with `UIManager:sendEvent(Event:new("Gesture", ...))`,
grab frames with `Screen.bb`, and end with `UIManager:quit()`.
`tools/readingbars-render.lua` is a worked example.

## Renders of the reading bars and the layered menu

```
tools/readingbars-render.sh [bars|layers] [book.epub]
```

`bars` (the default) renders the reading bars to `renders/reading-bars/`; `layers`
renders the layered menu opened from the bars' dots, and a hand-made menu with every
kind of row, to `renders/layered-menus/` (both ignored by git). PNGs are in 16 greys,
like the Clara BW's screen. The book defaults to `test/juliet.epub` (public domain).
`checks.txt` in each folder holds pixel checks: the page under the bars does not
move, opening a layer changes nothing outside it and the row that opened it, and
closing restores exactly. `emulator.log` there has local paths: don't publish it.

The renders run in about 30 seconds each. In an agent harness that moves long
commands to the background, wait for the notification instead of polling.

## Renders of the library screens

```
tools/library-render.sh <home|list|opening|modals|reader-taps|developer-mode> <library template>
```

The library screens need a lived-in library: a template folder holding `Books/`
(public-domain books) and `home/` (a KOReader home with history, collections and the
cover browser's `bookinfo_cache.sqlite3`). The script copies it next to the emulator,
rewrites the absolute paths inside the copy (Lua files and the cache's `directory`
column, with `sqlite3`), turns the new interface on, and runs the scenes in
`tools/library-render.lua`. Renders go to `renders/library-<set>/`. The template is
never written to. The clock is held at 9:41 and the battery at 77%, so frames compare.

The `home` set starts with Home's pages: the first, a swipe to the second (checking the
bar does not change), the scroll control, Settings lit at the tap, the Settings page,
and back on the first page; then the second page again, Tools lit at the tap (`01h-`),
the Tools page (`01i-`) and back on the first page (it prints what each page holds);
History is lit at the tap too (`shootAtTheTap` grabs the
screen as the lit row is sent). If `renders/home-before-this-change/` holds a master
run's `01-home.png` and `02-home-dots-ways-out.png`, it writes `30-` and `31-`, master at
the left.

## Other screen sizes and Screen DPI

The screen is 536 x 724 design units only on the Clara BW at its default scale. Screen DPI
(Settings > Screen) changes `Screen:scaleBySize`, so `px()` and the units a screen holds
(`DesignTokens.screenW()`, `screenH()`); another screen size changes them too. So a place
in a `D` table is a number from the left or the top, or `fromRight(n)` / `fromBottom(n)`,
`n` units in from that edge; `px()` turns either into the screen pixel, and `px(v, w)`
places it inside a box or row `w` px wide. A width between two places is
`px(right) - px(left)`. Things that repeat across fit the room: the count gives first
(`DesignTokens.fit`), then the spacing grows to the edge (Home's recent books,
`recentShape`; the grid, `gridShape`). Rows a page follow the height (`ScrollList`'s
`max_per_page` caps them where a design says "eight to a screen"). Specs:
`spec/unit/designtokens_screen_spec.lua`, `spec/unit/screenscale_spec.lua`.

The render scripts take `RENDER_W`, `RENDER_H`, `RENDER_DPI` (the emulated panel),
`RENDER_SCREEN_DPI` (written into the copied home's `settings.reader.lua` as
`screen_dpi`: `EMULATE_READER_DPI` alone does not change `scaleBySize`), `RENDER_OUT` (a
folder under `renders/`; each has its own work folder, so sets can run side by side) and
`KOREADER_EMULATOR` (an emulator folder to run instead, such as one whose Lua parts link
to a `git archive` of master, for a before run).

```
tools/dpi-render.sh <library template> [folder] [earlier folder]
```

renders the main screens (`tools/dpi-render.lua`) on the Clara BW at its default scale,
at Screen DPI 240 and 360, and on 758 x 1024 and 1264 x 1680 screens, to
`renders/<folder>/` (default `dpi`). `checks.txt` says "OFF THE SCREEN" for any place a
screen reports past the edge. `sizes/` puts the three screens side by side; given an
earlier run's folder, `before-and-after/` puts each scene at 240 and 360 beside it.

## The new interface in the code

One switch, `unified_interface` (`frontend/ui/unifiedinterface.lua`), turns on the
library home, the reading bars and the layered menus; `reading_bars_on_tap`, the
bars' earlier switch, still counts until the new one is set. Entry points go through
`UnifiedInterface.try()`, which logs an error and falls back to the old screen.

- Reading bars: `frontend/apps/reader/modules/readerreadingbars.lua` (a reader
  module, registered in `readerui.lua`) and `frontend/ui/widget/readingbarswidget.lua`.
  The module also owns taps on the page while the switch is on: one touch zone,
  `readingbars_rails`, runs before the stock tap zones (links, highlights, the status
  bar's strip, the menu strips, the page-turn zones, the gesture corners). A rail down
  each side turns the page; in the middle it asks `ReaderLink:onTap` and
  `ReaderHighlight:onTap` itself, then shows the bars. The way back after a jump reads
  `ReaderLink`'s location history on every page update.
- Library home: `frontend/apps/filemanager/filemanagerlibraryhome.lua` (a file
  browser module, registered in `filemanager.lua`) shows
  `frontend/ui/widget/libraryhomescreen.lua` over the file browser when the file
  browser appears. `reader.lua` starts on the file browser when the switch is on.
  The screen's name on the device is "Home"; the code still says library. Its top
  bar (`frontend/ui/widget/librarytopbar.lua`, shared with the book list) has a line
  and no shadow, and the bars' right end (below). Home's bar alone has search and the
  sun on it, left of the dots, and its dots open the main menu's rows alone (below). Under the
  bar, Home is one body of blocks on a `ScrollList` with one row a page, as the Files
  listing pages its rows (`LibraryHomeScreen.blocks`, `heightOf`, `paginate`): the
  book being read (234 units, with the rule under it), the recent books (241), then a
  row for each of `LibraryHomeScreen.ROWS` (44 each; a row draws the rule at its top
  where a block is above it on the page, and the page's last row closes with one).
  **The rows are one table, `LibraryHomeScreen.ROWS`**, in order; a row's `id` is what
  `FileManagerLibraryHome:openRow` opens. A block's places are from its own top
  (`D`), so a page is laid out by heights: at the Clara BW's size page 1 holds the book,
  the recent books and four rows (651 of 659 units), and page 2 holds Tools and Settings.
  `rowRect(i)`, `nowRegion()` and `targets()` give only what is on the page on screen
  (nil otherwise). `cutBlock()` is the next page's first block, drawn cut at the foot
  where the room is at least `ScrollList.D.cut.min_room`; a tap on it turns the page.
  A row lights at the tap (`litRow`). `setContent(content, first_page)`: the library
  home asks for the first page when Home comes back from a place it opened
  (`back_to_first_page`, set by `openOver` and the Tools and Settings rows), not when a late cover
  repaints it. Specs: `spec/unit/homescroll_spec.lua`.
- Books for the library: `frontend/apps/filemanager/librarybooks.lua`. `recent()`, which the
  home reads for "reading now" and its recent covers, leaves out a book marked New: it
  stays in history, and the home does not show it as being read.
- Ways out (Sleep, USB storage, Restart, Exit): `frontend/ui/waysout.lua`. `rows()` gives
  each by name, for Home's dots' menu to place them; `items()` and `appendTo` (the
  reader's dots) keep them as one group.
- Home's dots' menu (`FileManagerLibraryHome:menuItems`), with no thick line anywhere:
  Search (less its Settings), Bookmark browser and Help (More's own rows, copies without
  their separators), then System. Tools is Home's row (the Tools page); with the Tools
  page failed (`tools_failed`, `SettingsPage.fail_place_for_test`) the stock Tools layer
  is back after Bookmark browser. System (`systemRow`) holds Sleep, USB storage,
  Update (More's `ota_update`, then any row of More that `MORE_ROWS` does not name, a
  plug-in's), Restart KOReader, Exit KOReader, then More > Exit's Power off and Reboot
  the device (and Cervantes' `start_bq`), each only where stock builds it.
  `FileManagerLibraryHome.MORE_ROWS` says where each of More's rows went or why it was
  dropped (History, Open previous document, Favorites and Collections are Home's own;
  Start USB storage is USB storage). A row moved is stock's item, or a copy where its
  `separator` changes, so the file browser's own menu is as it was. With the Settings
  page failed, Display and the stock Settings come first again. Specs:
  `spec/unit/homemenu_spec.lua`.
- The book list and a book's actions: `frontend/ui/widget/librarybooklistscreen.lua`,
  `frontend/apps/filemanager/librarybookactions.lua`. Status has four choose-one rows,
  New first. A book with no settings file reads as "new" (`BookList.getBookStatus`);
  New on an opened book stores the status "new" in its summary and keeps the rest of
  its settings, and `readerui.lua` turns a stored "new" into "reading" when it opens.
  Collections ends with New…, the stock `InputDialog`; the layer's item table is filled
  again in place, so `refreshAll` sees its row count change and lays it out again. The
  stock keyboard is a window of its own, so the layered menu's `watchDialog` may watch
  it rather than the prompt: a row that opens a text prompt calls `layer:updateItems()`
  itself after it changes something. The emulator has a hardware keyboard, so a render
  of a prompt shows no on-screen keyboard unless the render says the device has none,
  as a Kobo has none: `Device.hasKeyboard = function() return false end` in the
  render's patch (`tools/keyboard-render.lua` does it). The list's rows sit on a `ScrollList`
  (below) with the screen's own row painter, 7 rows a page from the design's first row,
  so it pages and shows the scroll bar exactly as the contents page does. The filters
  across the top (All, Reading, New, On hold, Finished; `FILTERS`, named by
  `BookList.getBookStatusString`) are set by their measured widths at `init`
  (`layoutFilters`, kept in `filter_words`); `filterRect(i)` is a word's tap target and
  `barRect(i)` the ink bar under the chosen one. A collection is a filter too: its
  filter is `collectionFilter(name)` (`"collection:<name>"`, saved like a status), and a
  book matches it through `book.collections`, the set `loadBooks` fills from
  `ReadCollection:getCollectionsWithFile`. The screen is given the collections
  (`collections`, `setCollections`; `FileManagerLibraryHome.listCollections()`, in
  `LibraryBookActions.collectionNames()` order). The chosen one's name is a sixth entry
  in `filter_words`, cut to the room before the strip's thin line (`D.strip.line_x`, x 484); the chevron after
  the words or the name (`chevronMark`, `chevronRect`) opens
  `frontend/ui/widget/collectionfiltermenu.lua`, its own small widget, not a layered
  menu. The filter the list opens on is
  `FileManagerLibraryHome.listFilter(saved, books, collections)`. A swipe left or
  right does nothing; a long press on a row opens the book's actions, and on the bar it
  starts a drag of the handle. A row's dots cell wins over the bar's touch strip where
  the two overlap (the wider control, once shown, is drawn over the dots and takes
  their taps). A slot is a row's place on the page on screen (`i - list.first + 1`).
- The book list's grid (`layout = "grid"`, saved as `library_book_list_layout`, the
  list when unset): the same `ScrollList`, rebuilt by `setLayout` with `per_page = 8`
  and a `slot_rect(slot)` option that places each book itself, so the paging, the bar
  and the control stay one implementation. A slot is then a place in the grid,
  `cellRect(slot)`; `bookRect(slot)` is the part a tap opens and a long press acts on,
  and `rowRegion(slot)` follows the layout. The dots after the thin line at the strip's
  right end open the View menu (`FileManagerLibraryHome:showViewMenu`). Grid rects are
  made by `LibraryBookListScreen.span`, which rounds each edge where the design puts
  it, so places that meet in the design meet on the screen at any scale. In `Geom`,
  `intersectWith` means sharing area; `openIntersectWith` also counts a shared edge.
- History and a collection's books: the book list is one screen with a source
  (`frontend/apps/filemanager/librarybooksources.lua`): All books, the reading history,
  or one collection. A source gives the files in its order, its title, its default
  filter and where it saves the chosen one (`library_history_filter`, and
  `library_collection_filters` by collection name), whether the collections are
  filters too (not in History or inside a collection, so no chevron), and may add to a book's
  actions (`bookItems`: History's "Remove from history"), to the strip's dots
  (`viewItems`: "Clear history…") and to the way back (`back`: a collection's goes to
  the list of collections). `FileManagerLibraryHome:showSource(source)` shows it; a
  change to a book sets `list_stale` (`listChanged`) and the list reads its source
  again at its next paint (`reloadList`). `FileManagerHistory:onShowHist` and
  `FileManagerCollection:onShowColl` ask `frontend/apps/filemanager/booklisttakeovers.lua`
  first; its header lists what stays stock (the reader, a history search, a collection
  of search results). A book in History whose file is gone is `missing` (status
  "deleted", so only All shows it): it says "Not on device" where the meter would be,
  and a tap on it opens its actions, "Remove from history" alone. The stock list of
  collections goes straight to the default collection when one is set, unless
  `coming_back_from_books` is set, which the way back sets. Home's row for the file
  browser says "Files" (its id is still `folders`). Specs:
  `spec/unit/librarybooksources_spec.lua`.
- The Collections page: `frontend/apps/filemanager/collectionspage.lua`, a style for the
  generic list page (`list_page_style`, which `FileManagerCollection:onShowCollList` gives
  its stock `Menu` in the file browser with the new interface on, and not in select mode).
  The stock `Menu` stays what the stock actions change (`coll_list.item_table`,
  `updateCollListItemTable`), so New collection, rename, remove and arranging work
  unchanged; the style only draws the rows (82 tall: the name, "N books", a pile of up to
  three covers from `LibraryBookSources.collectionFiles(name, ui, true)`, which skips the
  folder scan) and says what the page's dots hold. A style has `adopt(page)` (it may
  throw: the stock menu is built), `rowHeight()`, `paintRow(page, bb, row, rect, i)`
  (`page:paintDots` draws the row's dots), `actions()` (Find… is added after them when the
  list scrolls), `reset()` (on every update and page turn, so covers are read for the page
  on screen) and `free()` (also when the menu closes: `ListPage:closed`, from
  `Menu:onCloseWidget`). A row the list is brought back to is shown but not filled: the
  style paints no `found` fill. Specs: `spec/unit/collectionspage_spec.lua`.
- An open control (a control whose popover, menu or screen is up):
  `DesignTokens.paintOpenControl(bb, cell)`, the dotted fill and a 1 px ink border,
  square, 46 by 40, centred on the control's cell. The library's top bar, the reading
  bars and a book list row's dots all draw it there; `DesignTokens.openControlRect(cell)`
  is the region to refresh when it comes or goes (the book list's `setActive` refreshes
  only that, as `setBarActive` does for a bar cell).
- The wait while a book opens or closes: `frontend/ui/bookwait.lua`. The engine holds
  the event loop while it loads, so the wait screen is painted straight to the screen
  from the progress reports in `readerrolling.lua`; no timer can fire then.
  `readerui.lua` still shows the old "Opening file" box, but invisible: it keeps a
  window open while the file browser closes, or the event loop finds no window and
  quits.

- The light popover: `frontend/ui/lightpopover.lua`, a layered menu opened by the
  sun in the reading bars and by Light at the head of the top bars' dots' menu. On the device it is titled
  "Screen appearance" and its first row is "Screen light". Its Brightness and Warmth rows are the layered menu's `slider` row kind
  (`menulayerrow.lua`), the one row taller than the rest; a layer with such a row lays
  its rows out one under another and never pages (`menulayer.lua`). Drags on a slider
  arrive as `swipe`, `pan` then `pan_release`, or `hold` then `hold_release`; the
  layered menu lands the knob where the finger lifts. Both sliders have a stepper
  (`slider.stepper`, see below), so their rails end at the same x. Turning the light off
  (minus from 10%, or a tap at the rail's start) keeps the level in `fl_intensity`, as
  `BasePowerD` does, so the knob and the value stay where they were. Brightness's
  stepper agrees through its `handle_step`: while the light is off, plus turns it on at
  that level without moving the knob, and minus does nothing (from 30%: minus, minus,
  minus, plus, plus reads 20%, 10%, off at 10%, on at 10%, 20%). "Night mode" broadcasts the
  reader's own `ToggleNightMode` event, as the stock menu's row does. The automatic
  warmth plugin is not in the popover; its menu is in the stock interface.
- The bars' right end: `frontend/ui/widget/barrightend.lua` draws it for the library's
  bar and every page's (`BarRightEnd.new{ developer_mark, home_controls }`): from the
  right margin (516), the clock (semibold 11, right-aligned there, as the reading bars'),
  the battery (20 by 10 with its nub) 6 before the clock's room, then the dots' cell (44
  by 40) 8 before the battery. The room is the widest text the clock setting can show
  (`BarRightEnd.clockRoom`, every hour as `DesignTokens.clockText` writes it and
  "00:00pm"/"00:00", cached by setting), so the battery and the dots stay put when the
  hour gains a digit, and sit further right with a 24-hour clock. Home's bar alone
  (`home_controls`, set by `LibraryHomeScreen`) has `cells.search` and `cells.light` left
  of the dots, the dots' size, 47 apart; the title and developer mode's mark stop short
  of search (`firstCell`). `startClock(tick)` repaints `statusRegion()` each minute
  until `tick` returns false: Home, a book list and every page keep time (a list page
  starts it in `ListPage:onShown`; `PageScreen:isOnScreen` says whether to go on). The
  dots open `frontend/ui/widget/bardotsmenu.lua`: a `LayeredMenu` 250 wide hung 22
  below the dots' cell, with a `head` (Light, Search) in place of the first layer's
  title (`MenuLayer` draws it: 56 tall, a cell per item, then a 1 unit line; a head with
  no rows ends under itself; `LayeredMenu:activateHead` lights the cell, closes the
  menu, then calls the cell's callback with the anchor, and keeps the cell in
  `head_choice`, so Light can leave the dots open for the popover). Search is
  `ui.filesearcher` with metadata, from `BarDotsMenu.currentUI()` (the reader while a
  book is open). Home's dots' menu is made with `head = false`: no head and no title
  (`LayeredMenu`'s `untitled`, rows from the box's top), `FileManagerLibraryHome:menuItems()`
  alone; Home's sun opens the light popover from its own cell
  (`FileManagerLibraryHome:showLightPopover(cell, nil, "light")`) and its search lights at
  the tap (`searchFromBar`). A book list's dots open the head alone. A page's rows are `PageScreen`'s `dots_items`;
  `on_dots(cell)` still replaces the menu for a page that needs it, without the head.
  `PageScreen:refresh` does nothing while the page is not shown. Specs:
  `spec/unit/barrightend_spec.lua`. Renders: `tools/library-render.sh bar-right-end`
  (scenes in `tools/barrightend-render.lua`), with before-and-after pairs when
  `renders/bar-right-end-before-this-change/` holds the same set's `01-home.png`,
  `04-all-books.png` and `16-contents-from-a-book.png` from a run on master.
- Pages: `frontend/ui/widget/pagescreen.lua`, a full screen that comes from somewhere
  (a chevron, the name of the place it goes back to small above the title, and the
  bars' right end: dots, battery, clock), and `frontend/ui/widget/scrolllist.lua`, a body for it: rows that scroll
  a page at a time, with the thin scroll bar at rest and the wider control in use.
  `frontend/ui/contentspage.lua` puts the book's contents on them; the bars' contents
  mark opens it. Another screen can use the scroll list for its own rows: pass
  `ScrollList.new(rows, on_select, { row_h, top_pad, per_page, paint_row, on_scroll })`,
  set `list.page` to an object with `refresh(rect)`, call `layout(rect)`, and pass it
  the gestures (the book list does this).
- The way back header: `frontend/ui/widget/waybackheader.lua` draws the left part of
  every bar with a way back, a page's and a book list's (`LibraryTopBar` with
  `show_back`): the chevron at x 17, the name of the place back goes to (regular 12,
  baseline `baselineOf(11, 12)`) above the title (bold 18, `baselineOf(27, 18)`), both
  from x 44, each cut on its own at the bar's `right` (the first control of the right
  end less 8: `BarRightEnd:titleRight()`, and the way back stops at `BarRightEnd:stop()`). The way back (`back_cell`) is the bar's
  full height from x 0 to 12 past the name, at least to x 40, never past `stop`. Home's
  bar has no header. Where back goes to Home (`back_home`) there is no small line: the
  title stands alone at x 44 on Home's title's baseline (`baselineOf(21, 18)`) and the
  way back is x 0 to 40. `back_home` is set where the name is worked out, never by
  comparing names: a source's `back_home` (All books, History), `ListPage:placeBelow`,
  `PageTakeovers.placeBelow` and `TextTakeovers.backName` (each returns true second
  for Home). A collection's name comes from its source (`back_text`,
  `LibraryBookSources.COLLECTIONS_TITLE`); the Collections page is titled through the
  list style's `pageTitle`. Developer mode's
  "Small line in capitals" is read when a header is made. Specs: `spec/unit/waybackheader_spec.lua`.
- A menu's or a box's shadow is `DesignTokens.paintBoxShadow`: 5 units of dots, or, with
  developer mode's "Black shadows" on (it is on unless switched off), 2 units of solid
  black as the 1-bit menu's. The layers still set aside 5 units for it, so nothing moves
  between the two. Specs: `spec/unit/designtokens_spec.lua`.
- Long values and long arrange lists: `frontend/ui/widget/pagetakeovers.lua` turns a
  stock `KeyValuePage` that the modal of values does not take (long, or with rows that
  can be tapped) into a `PageScreen` of values, and a `SortWidget` too long for the
  arrange box into a page of rows with up and down. The values' body lays the entries
  out one under another (two lines for a key and value too wide for one), breaks them
  into pages that never split an entry, and makes each page a row of a `ScrollList`
  (`per_page = 1`), as a book's Information does. A row's callback gets
  `(kv_page, item)` with `key`, `value` and `kv_pairs_idx`, as the stock page gave it;
  `removeKeyValueItem` works. A page made with `callback_return` goes back to the page
  closed just before it (its name is the way back's), and a page closed with
  `UIManager:close` and shown again is laid out again. A sort list that toggles its
  items (`checked_func`), has hold actions or is a pick (`sort_disabled`) stays stock,
  short or long (`PageTakeovers.arrangeSuits`). A `KeyValuePage` with `keep_stock`
  stays stock: `BookInfo:showStock` sets it. Specs:
  `spec/unit/longvaluesandarrange_spec.lua`.
- The Text menu: `frontend/ui/textmenu.lua`, a layered menu opened by "Aa" for a
  reflowable book (`TextMenu.isFor`; PDFs and other fixed layouts keep the stock bottom
  panel). Each control sets a stock option the way `configdialog.lua` does:
  `ConfigChange` with the option's value (the book's settings keep it), then the
  option's event with `args` at the value's place, or the value itself off the presets.
  `TextMenu.option(name)` reads the option from `creoptions.lua`, so stops, presets and
  defaults come from there. Watch for options whose argument is `false` (the
  `args_differ` ones): pick the argument with an `if`, not `and ... or`. Justify drives
  the stock text alignment style tweaks through `ReaderStyleTweak:onToggleStyleTweak`.
- A row of cells (`row_kind = "cells"`, `menulayerrow.lua`): a row 52 tall with a box
  of two or three cells at the right, each a mark (`MenuLayerRow.MARKS`: `list`,
  `grid`) or a short word, the one in force with the dotted fill alone. A tap on a
  cell calls `cells.set(value)` and the menu stays open (`LayeredMenu:activate` gets
  the cell from `Row:partAt`, which returns `"cell", k`); a tap on the cell in force
  does nothing. The book list's View menu uses it for Layout.
- Slider steppers: a slider row may have `slider.stepper = true`: one 60 by 30 box at
  the rail's right, with slightly round corners and a hairline border, minus on its
  left half and plus on its right (the rail takes the room, as for a door; a slider has one or the other, and the stepper wins
  if both are set). A press moves the knob to the next of the slider's `ticks` that way
  (`MenuLayerRow.stepPosition`; one position when there are no ticks), and at the
  lowest or highest tick does nothing. The layered menu handles it in `activate`
  (parts `minus` and `plus` of a slider row): it sets the slider and redraws the rows
  that changed, and the menu stays open. A slider may have `handle_step(direction)`,
  asked first: when it returns true it has dealt with the press and no step follows.
  It keeps what a press means beyond moving the knob (such as a light that is off) out
  of the row and the menu. Only the rail counts for a drag
  (`LayeredMenu:sliderAt`), so a drag from the stepper moves nothing. The light popover
  uses steppers.
- Slider doors: a slider row may have `slider.door`, a function returning the item
  table of a layer with finer control. The row draws a 30-wide square with a chevron
  at the rail's right end (the rail takes the room), and the layered menu opens that
  layer through `openSubLayer`, with the slider row as `opened_row`, after drawing the
  door open at the tap (`LayeredMenu:openDoor`). An open slider row is not filled
  across its width: `MenuLayer:isFilled` leaves the dotted fill to the door alone.
  The Text menu's doors (`TextMenu.numberRow`, `defaultRows`) step by the stock "more"
  spin's own step (`more_options_param`), go back to the reader's default
  (`G_reader_settings` `copt_<name>`, else the option's `default_value`, as
  `Configurable:loadDefaults` reads it) and make the book's value the default (the
  same key, as `ConfigDialog:onMakeDefault` writes it). Action rows show a value when
  `row_kind = "action"` is set outright. A short sub-layer's bottom edge goes level with
  the tip of the chevron that opened it: `Row:chevronTipY()` finds the middle of the
  chevron's painted ink (a deeper row's, or a door's), which `openSubLayer` passes to
  `placeSubLayer`. The slider knob has no shadow, so the ticks under it show.
- Modals: `frontend/ui/widget/modalbox.lua` (the box: a short bar with the title at the
  left and the close mark at the right, the body, and "big button" cells across the
  foot; with the bars down it brings the shade, `DesignTokens.paintShade`, and a tap on
  the shade is the close mark), `modalnumber.lua` (numbers), `modallist.lua` (values, arranging, long picks).
  `modaltakeovers.lua` turns a stock `SpinWidget`, `DoubleSpinWidget`, short
  `KeyValuePage` or short `SortWidget` into a modal from inside the stock widget's
  `init`, so none of their callers change; the widget object stays the one its
  callbacks receive. `translator.lua` opens its language lists as a long pick.
- A box's place and footer: `ModalBox` is centred and has a footer unless told
  otherwise. `design_top` and `design_bottom` (design units) fix its top and foot, and
  its content then gets all the room between them whatever height it asks for;
  `footer = false` drops the footer and the rule over it (the box's own border closes
  it). A box that only shows something has no footer: `ModalList.values` (so every
  short stock `KeyValuePage` it takes over) and a book's Information. A box that sets or
  asks something keeps its cells.
- Full-screen stock lists (`Menu`): `frontend/ui/widget/listtakeovers.lua` turns a menu
  into a page with the scroll list from the first line of `Menu:init`, and the menu keeps
  its class: its one child is the `PageScreen`, `menu._list_page` holds the page's state,
  and `Menu:updateItems`, `onNextPage`, `onPrevPage`, `onShowGotoDialog` and
  `getFirstVisibleItemIndex` hand over to it when that is set. `menu.title_bar` is a stand-in
  (callers set titles through it and hang their own menus from `title_bar.left_button.image.dimen`,
  which is the page's dots). The page is not a window, so it repaints through the window
  that holds the menu (`ListPage:window()`; some callers wrap the menu in a container).
  `ListTakeovers.suits` says which menus stay stock; a caller can ask for the stock list
  with `stock_list = true` (the Contents and the bookmarks do). A menu may say an item
  goes deeper with `itemGoesDeeper(item)` (the OPDS browser does). A page's actions are
  the rows of its dots' menu (`ListPage:dotsItems`, given to `PageScreen` as `dots_items`).
  Specs: `spec/unit/listpages_spec.lua`.
- A book's Information: `frontend/apps/filemanager/bookinformationbox.lua`, opened from
  the top of `BookInfo:show` (`filemanagerbookinfo.lua`) through `UnifiedInterface.try`,
  so the library's book actions, the reader's menu (More, Book information) and every
  stock caller get it; the old page is `BookInfo:showStock`, which its own edit flows
  call again. `factsFrom` turns plain values into the groups of facts (specs in
  `spec/unit/bookinformationbox_spec.lua`), `gather` reads them for a file. A deleted
  book (no file) still gets the stock page. The content is laid out as one tall column
  of pieces (a text line, a rule, a label), with the places a page may start; a page is
  a row of a `ScrollList` (`per_page = 1`, the row as tall as the body), which keeps the
  house paging and thin bar. Two `ScrollList` options came with it: `rail_x`, for a
  bar that is not at the screen's right edge, and `control = false`, for no wider
  control. A wrapped line is painted from its `TextBoxWidget`'s own render (`_bb`,
  `line_height_px` a line), so a paragraph can break between pages.
- Messages and questions: `frontend/ui/widget/toast.lua` (the toast) and
  `messagebox.lua` (Confirm, Choose, Error and Note boxes, on `ModalBox`).
  `messagetakeovers.lua` turns a stock `ConfirmBox`, `MultiConfirmBox`, `InfoMessage`
  or `Notification` into one of them from inside its `init`, the same way, and gives
  a `ConfirmBox` back to its stock class when a caller adds a widget to it
  (`addWidget`). A toast that goes away is a UIManager `toast` window: events pass on
  past it, so a tap reaches what is under it. Toasts do not stack (`Toast.current`).
  A toast floats under the bar of the topmost window that has `toastTop()`. Three
  callers reach into the stock InfoMessage's parts: `trapper.lua` and the cover
  browser's `bookinfomanager.lua` now call the toast's `setText` when there is one, and
  the sleep screen's message is `readonly`, which keeps the stock widget.
- Dates and choices: `modaltakeovers.lua` also turns a stock `DateTimeWidget` into the
  number box with a part per field (`ModalNumber.parts`: a column each, plus above the
  value and minus below, the date's parts in one row and the time's in the next when
  they do not share one), and a `RadioButtonWidget` into the short pick
  (`ModalList.pick` with `search = false`; more than `ModalList.MAX_ROWS` options get
  the long pick). These two keep a copy of the stock fields (`adoptRestoring`), so
  `ModalTakeovers.backToStock(widget)` can rebuild the stock widget later: the date
  picker does that when a caller adds a widget other than a `CheckButton` (check
  buttons become switch rows under the parts). The stock date picker calls
  `self:callback(self)`, so its callback gets the widget twice; a renamed Close
  ("Disable") is a row of its own and the close mark then only closes. Specs:
  `spec/unit/datesandchoices_spec.lua`.
- Long text: `frontend/ui/widget/texttakeovers.lua` turns a stock `TextViewer` into a
  page from inside its `init` (the same pattern; the module's header lists what stays
  stock: HTML and Markdown, an `anchor`ed note, a `modal` viewer, an unnamed symbol
  label). The body is `frontend/ui/widget/textpage.lua`: a `TextBoxWidget` one page
  tall, so only the page on screen is rendered, on a `ScrollList` with one row a page.
  The viewer's and the caller's buttons are the rows of the page's dots' menu
  (`PageScreen`'s `dots_items`), under its head. Sizes follow the
  stock viewer's font size setting (20 is the house's 14.5).
- The keyboard: `frontend/ui/widget/housekeyboard.lua`, asked first from
  `VirtualKeyboard:init`, gives the keyboard being built the house's keys and look in
  place (the instance's `addKeys` and `houseLayer`, and `kb.house`), so `InputText`
  and the dialogs need no change. Its keys are `VirtualKey`s (`VirtualKeyboard.VirtualKey`):
  the stock key's `init` is split into `initCallbacks`, `initLabel` and
  `initGestures`, and a house key takes the first and last and draws itself. English
  gets the rows in `HouseKeyboard.EN`, by stock layer (2 letters, 1 Shift, 4 the `123`
  layer, which a number field opens on, 3 `#+=`); other layouts keep their own rows.
  The whole keyboard is redrawn on a change of layer, as stock; a tap repaints only
  the key's cell inside its grid lines (`HouseKey:inside()`). "Keys show" is
  `keyboard_keys_show`, in the Keyboard menu only while the new interface is on.
  Specs: `spec/unit/housekeyboard_spec.lua`.

- The Settings page: `frontend/ui/settingspage.lua`, opened by Settings, a row on Home
  itself (`openRow("settings")`); it took the place of the Display and Settings layers of
  Home's dots (and Search's own Settings), and Home's dots' menu has no Settings row. Ten sections, each a page of full-width rows
  (`frontend/ui/widget/settingsrow.lua`). The rows are stock's own menu items, the ones
  `FileManagerMenu:setUpdateItemTable` builds, run by their own functions as the layered
  menu runs them; a stand-in `touchmenu_instance` (`RowsPage.touchmenu`) takes their
  `updateItems()`. `frontend/ui/settingsmodel.lua` works out which items are a section's
  rows, the rows of a deeper page, each row's kind, and the counts, from the sort.
  **The sort is one table, `frontend/ui/settingssort.lua`.** To move a setting, change
  the section word on its line in `PLACES`; its order in the new section follows the
  lines. To bring back a left-off setting, move its line from `LEFT_OFF` to `PLACES`. An
  address is a stock menu id (`filemanager_menu_order.lua`, or a plug-in's
  `menu_items.<id>`), or for a row with no id, the id it sits in and its label as the
  source writes it in `_()`, joined by `" > "` (`"time > Duration format: %1"`; `%1`
  stands for what the row fills in, and a label ending in `": "` matches by its start).
  Stock builds some ids only on some devices, so a line that finds nothing does
  nothing. A row in one of `GROUPS` that no line names shows at the end of that group's
  section (a plug-in's new row, stock's "NEW:" rows in General). A short choice of one
  (at most `SettingsModel.SELECT_MAX`, 8) is a select: its menu is a `LayeredMenu` with
  `untitled = true` (no title bar; `MenuLayer:rowsTop()`), hung from the select's open
  control, whose choices are proxies that close it. "N changed" knows a default only
  where `DEFAULTS` gives the key; `COUNTS` corrects the rows the count gets wrong. A
  layered menu's action row may ask for a deeper row's chevron with `chevron = true`.
  If the page cannot be built (`SettingsPage.fail_for_test`), a tap on Home's Settings
  row opens Home's dots' menu from the dots, with Display and Settings as before. Specs:
  `spec/unit/settingspage_spec.lua`, which also walks the stock trees, as the emulator
  and as a Clara BW (Device stubbed), to prove nothing is lost.

- The Tools page: `SettingsPage.showPlace` (`frontend/ui/settingspage.lua`), opened by
  Home's Tools row (`LibraryHomeScreen.ROWS`, after History and before Settings;
  `FileManagerLibraryHome:openRow("tools")`, `showToolsPage`), in place of the dots'
  Tools layers. One page of the file
  browser menu's Tools tab, read afresh on every refresh, in stock's order with stock's
  separators, as the Settings page's full-width rows and run the same way (`RowsPage`);
  deeper rows open pages named for them, as far as stock nests. It needs no sort: its
  model is `SettingsModel.unsorted()`, which places and leaves off nothing. A place is
  any tab: pass `title` and `items` (a function returning the tab). Its first page is big
  rows (`lines`, `RowsPage.paintBig`): 73 tall, eight to a screen, the tool's name and a
  line in plain words under it, a chevron on every row, the same rule under each (stock's
  separators are not drawn there); the pages under it keep the 52-unit rows. The lines
  are one table, `frontend/ui/toolslines.lua`, keyed by the stock item's id; a tool with
  no line (a plug-in's) shows its name alone. If it cannot be built
  (`SettingsPage.fail_place_for_test`, or it throws at the tap: `tools_failed`), Home's
  dots' menu opens from the dots with the stock Tools layer in it. Specs: the "Tools page" part of `spec/unit/settingspage_spec.lua`,
  whose walk (`stockItemsUnder`, `reachableFrom`) proves nothing under Tools is lost.

`tools/library-render.sh settings-page` (scenes in `tools/settingspage-render.lua`) draws
Home's dots, the Settings page and its second screen, each section's page, a select at
rest and opened (checking nothing outside its control and menu moves, and closing
restores the page), the sleep screen's page and one two levels down, a box from a row,
the Light row's light box, Library with the foot row, a made-up page of long labels and
values, and the stock nested menu for the same setting (`21-`, side by side with the page
in `30-`); then the Tools page (`40-`) and its second screen (`46-`), a row lit at the
tap (`47-`), Reading statistics' page and one two levels down, More tools' page, a tool
with no line (`48-`, in memory only), and the stock nested Tools layer beside the page
(`44-`, `45-`). It stubs the device as a Clara BW where the menus ask, and prints each section's
rows and counts to `checks.txt`.

`tools/library-render.sh keyboard` (scenes in `tools/keyboard-render.lua`) types into a
stock prompt over the home: the letters, a key held, Shift under each choice of "Keys
show", the `123` and `#+=` layers, a number field, the long-press pop-up, the language
key with two layouts, Russian, the setting's row in the dots menu, and the stock
keyboard beside the house one. It also builds the stock keyboard from the merge base's
`virtualkeyboard.lua` (`git show`) and checks it pixel for pixel against this branch's
with the new interface off.

`tools/library-render.sh modals` renders each modal over a page and the home, and the
stock screens with the new interface off. `tools/readingbars-render.sh` opens the light
popover with the light set as on a Clara BW (warmth 0 to 10) and checks that a tap on
the brightness rail, and a press on Brightness's plus, each repaint only that row. Its
scenes share one emulated power daemon and nothing resets it between them, so a scene
that needs a given level sets `fl_intensity` first.

`tools/library-render.sh messages` shows the toast (over the home, replaced by a second
one, under the reading bars) and each box over a page (Confirm from the real Restart
question, Error, Note, Choose from two, Choose from three with a tap that moves the
mark), then the stock widgets with the new interface off. Its checks: a toast changes
nothing outside its bar and its going restores the screen exactly; a box adds only
the shade's dots outside itself (`shadeOnly`); a tap on the shade cancels and closing
restores the page exactly. Steps run 1.5 s apart and a toast lasts 2 s, so a frame of
a toast is taken in the step after it is shown, and the check that it went two steps
after.

`tools/library-render.sh dates-and-choices` opens the "reading now" book and shows,
over its page, Set time (with a press on the minute's plus, checking that only that
value repaints), Set date (December's plus wraps to January), the read timer's alarm
with its two switch rows (a tap changes only that row), the autosuspend timeout with
its default and Disable rows, five parts in two rows, and the night-mode question as
a short pick (a tap moves the mark and repaints only the two rows); then each stock
widget with the new interface off.

`tools/library-render.sh lists` (scenes in `tools/listpages-render.lua`) shows the
collections list, Advanced settings and the OPDS catalog's first list with the new
interface off, opens the "reading now" book and shows a search's results the same way,
then all four again as pages, with a row's dots, the page's dots, a page down and a made-up
list going a level deeper and back, and writes each stock list beside its page
(`30-` to `33-`). Its checks: a page down changes nothing above the list, back up a level
and closing restore the frame exactly. The stock frames come first, so the same scenes on
master's code give comparable frames: copy them to `renders/lists-before-this-change/` and
it checks each stock list pixel for pixel. The OPDS scenes need no network
(`NetworkMgr.runWhenConnected` is a no-op there).

`tools/library-render.sh text-viewer` (scenes in `tools/textviewer-render.lua`) draws
three texts with the stock viewer and then as pages: Stave One of A Christmas Carol
(taken from the template's book and written to a `.txt` in the copy), a stylesheet in
fixed-width type, and a catalogue's download dialog with its buttons behind the dots.
It pages, shows the control, opens the dots and finds a word, checks that each step
changes nothing outside its own part, and saves `pair-*.png`, stock and page side by
side. The stock viewer titles a file with its whole path, so the script gives it the
file's name: a render must not show a local path.

`tools/library-render.sh opening` forces the slow path (a threshold of 0) and grabs
the wait screen from the `BookWait.on_painted` hook, since the emulator opens books in
a tenth of a second. It then paints the wait's mark at three fills and checks that
nothing outside the mark changes.

`tools/library-render.sh text-menu` opens the "reading now" book's Text menu from the
bars, sets the size from the rail (checking that inside the menu only the Size row
changes while the page re-renders under it), opens Size's door and steps it (checking
that outside the door's layer only the Size row changes in the menu), opens the
other sliders' doors, and opens each of the two doors at the foot.

- The layout mark: `frontend/ui/layoutmark.lua`. Stock's partial rerendering
  (`readerrolling.lua`, `RENDERING_STATE`, `_stepRerenderingAutomation`) marks its four
  steps with an icon in the page's corner (`readerflipping.lua`). With the new interface
  on, `ReaderFlipping:showsRenderingState()` is false, so `cornerWidget()` gives none of
  those four icons (the corner's other marks stay), and on a step ReaderRolling sends
  `RenderingStateChanged` in place of its corner refresh; the bars module asks the bars to
  refresh the mark's cell alone (`refreshLayoutMark`). The bars draw the step's stock icon
  at the sun's size in `cells.layout` (`layoutMarkCell()`: DEV's cell, or one cell right of
  it while DEV shows; worked out again at each paint and hit, since DEV comes and goes), and
  a tap opens `LayoutMark.box(state)` through `openOver`. Stock steps on only while
  `UIManager:getTopmostVisibleWidget()` is the reader, and the bars and any box are
  windows: with the bars up the layout stays at "only this chapter", and a ready book waits
  for them to close before it reloads. A `ModalBox` now takes `pass_outside_tap(pos)` as a
  layered menu does (handed a tap on the shade after the box closes), so a box opened
  from the bars goes back to the book in one tap. Specs: `spec/unit/layoutmark_spec.lua`
  (it sets `rolling.rendering_state` by hand, and calls `_stepRerenderingAutomation` with
  the ready step, which starts no background process).
- Files: `frontend/apps/filemanager/filespage.lua`, a `PageScreen` (`covers_fullscreen`)
  over the stock file browser, opened by Home's Files row (`FileManagerLibraryHome:showFiles`).
  The stock `file_chooser` stays the model: the page reads its `item_table`, moves with its
  `changeToPath`, and runs its actions; `FileChooser:refreshPath` sends the file browser
  `FileListRefreshed`, which the library home hands to the page. Rows and paging are
  `frontend/ui/widget/fileslisting.lua` (rows 40 or 82 tall, a page of whole rows is one row
  of a `ScrollList` with `per_page = 1`). The stock long-press sheet's buttons come from
  `file_chooser:fileDialogButtons(item)` (`house_role` marks the ones a book's house actions
  already hold) and the plus button's from `FileManager:getPlusDialogButtons()`; both become
  layered-menu rows (`FilesPage.rowsFromButtons`); the plus button's are the page's
  `dots_items`, under the dots' menu's head, as is the folder chooser's. A book opened from Files sets
  `FilesPage.return_to`; the library home's `onShow` and the bars' `leaveBook` read it.
  Choosing a folder: `frontend/ui/widget/folderchooserpage.lua`, adopted from
  `PathChooser:init` when the chooser cannot pick a file. Specs: `spec/unit/filespage_spec.lua`
  (it builds its own folder tree in a temporary folder).

`tools/library-render.sh files-page` (scenes in `tools/filespage-render.lua`) draws the stock
browser (Files made to fail), then Files: the Home folder, its second page, the scroll control,
a folder, a folder with a file KOReader cannot open, an empty folder, a long path, a book's
and a folder's dots, the page's dots, and choosing a folder; `30-` is the stock browser beside
Files. The script shows the copy's folder as `/mnt/onboard` (`FilesListing.pathText`), so no
local path reaches a render. Folders and the plain file are made in the copy only.

- Search: `frontend/apps/filemanager/searchpage.lua`, asked first from stock's
  `FileSearcher:onShowFileSearch` and `onShowSearchResults`, so the spyglass, the dots' Search
  and the menus' rows all get it. The field is stock's `InputText` painted by the page (no
  border of its own; the page draws the box, the spyglass and the clear mark), with the page
  as its `parent`, so typing repaints the page; taps in the field go to its `onTapTextBox`. The
  house keyboard is a modal window, so the page (`is_always_active`) and the menus it opens
  take the taps the keyboard leaves, as stock's `InputDialog` does; the bars' dots put the
  keyboard away first. Return calls `runSearch`: the options go onto the searcher's own fields
  (`applyOptions`), then stock's `doSearch` in a `Trapper:wrap`; `doSearch` hands its results to
  `searcher.search_page:searched()` when the page is up. The options are `SearchPage.options()`,
  kept for the session. **The options' mark is one file, `resources/icons/library/search-options.svg`
  (`SearchPage.OPTIONS_ICON`): to swap it, replace that file (20 by 18) or point the constant at
  another.** It sits on the page's bar left of the dots: `PageScreen`'s `bar_control` (`{ id,
  icon, icon_w, icon_h, on_tap }`, `barControlCell()`, `setBarControlOpen()`), drawn by
  `BarRightEnd`'s `page_control`; `dots_search = false` dims the head's Search. A row's dots use
  `FilesPage.actionItems` (Files' rows, Select left out); in a book there is no file browser,
  so they open stock's sheet through a stand-in list. A book opened from Search sets
  `SearchPage.return_to`, read by `FileSearcher:onShow` two ticks after the file browser shows,
  so Search goes over Home. Specs: `spec/unit/searchpage_spec.lua` (it runs stock's matching
  in-process by replacing `Trapper.dismissableRunInSubprocess`).

`tools/library-render.sh search-page` (scenes in `tools/searchpage-render.lua`) draws stock's box
and its list (the page made to fail), then the page from Home's spyglass, the options open with
the keyboard up, words typed, the search running (grabbed as stock's message is up), results of
the three kinds, the second page, a book's dots, nothing found, and the page opened again; `30-`
is stock's list beside the results. It says the device has no hardware keyboard, as the keyboard
set does, and makes a folder and a plain file in the copy.

`tools/library-render.sh layout-mark` (scenes in `tools/layoutmark-render.lua`) opens the
"reading now" book and, with the step set by hand so frames hold still, draws the page with
the bars down (no mark) beside stock's corner icon, the bars in each step with developer
mode off and on (`strip-...` stacks their top bars at 2x), the mark lit at the tap, and the
box in two steps; checks that each step changes only the mark's cell and DEV's pixels not
at all. Then it changes the font size for real with the bars up and logs each second's step
and top window until the book reloads: the layout holds while any window (the bars, a box)
is over the reader. A box left open by a failed step holds it too, and the log then shows
no progress.

`tools/library-render.sh contents` opens the "reading now" book's contents page from
the bars, scrolls it to the top, shows the scroll control, pages down, and taps an
entry, with pixel checks for the control and the page turn. If
`renders/contents-before-this-change/` holds an earlier run's PNGs (copy them there by
hand), it also checks each frame against them, pixel for pixel.

`tools/library-render.sh long-values-and-arrange` shows, over the home, a long page of
values whose rows open something and have hold actions (a swipe turns its page,
changing nothing in the bar; its dots run the hold action; a tap runs the callback),
the gestures overview with long values (headings bold, values on a second line, one
cut), and a long arrange list (a move repaints only its two rows; a move off the page
turns to it); closing restores the home exactly. Then the stock screens with the new
interface off.

`tools/library-render.sh list` ends with a book's Information: on the first book on
All books' first page whose box fits one screen (found by building each box unseen),
on the book with the longest title and its second page, on the same book with a
description added for the render (no book in the template has one), and from the
reader's menu. Its checks: the box is placed as drawn with no cells, the title drawn
is the whole title, and closing restores the list, and the bars, exactly. Tapping
Information closes the book's actions, as any dialog row does, so the screen under
the box is the list.

`tools/library-render.sh list` opens All books, swipes up a page and left (nothing),
shows the scroll control from the right edge and pages down with its arrow, swipes past
both ends (no wrap), marks a row's dots open with no menu over them, then opens a book's
actions for real, then chooses On hold and New. Its checks: a page turn changes nothing above the list, the control
changes nothing outside itself, marking the dots changes nothing outside their open
control, and a change of filter changes nothing in the strip outside the two bars. It
also writes `02b-the-strip-2x.png` and prints where each word and the bar landed. After
the grid's scenes (22 to 28), scenes 29 to 35 open the collections' menu from the
chevron, close it, pick Gothic, open the menu from the name, show Gothic in the grid,
add six collections in memory only (the template is not changed) and show the menu's
two pages; checks: the menu changes nothing outside it and its shadow and leaves the
strip's dots alone, the chevron's pixels stay the same, closing restores the list, and
the grid keeps the strip with the name and its bar. Swipes are sent as the gesture detector sends them: `pos` where the finger
came down, `end_pos` where it lifted.

`tools/library-render.sh book-sources` (scenes in `tools/booklistsources-render.lua`)
first draws the stock History, a book held down in it and the Gothic collection with
the new interface off, and Home as it was before the rename (the same screen with the
row's old word); then History in the list and the grid, its strip's dots, a book's
actions, a book whose file is gone (the script copies a book under another
public-domain title, adds it to the history and deletes it), Remove from history,
Clear history… and its question, the way back; and Gothic from the list of
collections, Reading in it, a book taken out of it, and the way back. `30-` to `33-`
are each stock screen beside the house one. It changes the template's copy only.

`tools/library-render.sh collections-page` (scenes in `tools/collectionspage-render.lua`)
draws today's generic page for the list of collections (the style switched off for one
scene), then the Collections page from Home's row, a row's dots open, the page's dots
open (both checked to restore the page exactly when closed), Gothic's books and back (the
page as it first was, pixel for pixel: no row marked), a one-book, a two-book and an
empty collection, and eleven collections with the scroll control and the second page.
Collections are added in memory only. `30-` is the generic page beside the new one. The
`lists` set's collections frames now show this page.

`tools/library-render.sh way-back-header` (scenes in `tools/waybackheader-render.lua`)
draws Home, All books, History, the Collections page, Gothic, a collection with a long name
(in memory only), Advanced settings, a long text page, a collection called Home and a page
over it (the small line stays: back goes to the collection), a made-up list over Home and
a level down in it, and Frankenstein's contents, then,
with developer mode on, the contents' bar with the small line in capitals (`10-` puts the
two bars one under the other). Its checks: each way back lands where it says, a bare
chevron's title stands on Home's title's baseline and a named one on the two-line
baseline, and capitals change nothing under the small line. `renders/` is ignored by git: to see what a change does to the
other sets, run them on `master` in a detached worktree too and compare the PNGs.

A collection's strip and History's are the funnel (`strip = "funnel"`, from the source):
`funnelCell`, `funnelRect` (the band up to the thin line), `funnelWords`. Its menu is
`FileManagerLibraryHome:showFilterMenu`; Clear filter is put into and taken out of the
first layer's item table in place, so choosing a status from All (or All from a status)
lays that layer out again and closes the Status layer, as the layered menu does for any
menu whose rows come and go. A sort is the collection's stock `collate` (`SORTS`,
`setCollectionSort`); the collection file now keeps each book's `order` under a sort too,
so Arranged brings it back. A deeper layer that has no room to step left steps right by
the menu's `sub_layer_step_right`. Specs: `spec/unit/collectionstrip_spec.lua`.
`tools/library-render.sh collection-strip` (scenes in `tools/collectionstrip-render.lua`)
draws Gothic's strip before and now, the menu, both layers, a status, Clear filter, each
sort (last read and modified times set in memory so each gives its own order), the grid
and the View menu, with pixel checks.
History's sorts are its own (`HISTORY_SORTS`: Recently read, its order, then Title and
Author by what each row shows, `historyOrder`), kept in `library_history_sort`, as History
has no stock sort. Specs: `spec/unit/historystrip_spec.lua`.
`tools/library-render.sh history-strip` (scenes in `tools/historystrip-render.lua`) draws
the same scenes for History.

`tools/library-render.sh foot-row` (scenes in `tools/footrow-render.lua`) draws All books,
the grid, the Collections page and a made-up long list with Scroll bar, then opens the
Settings page's General section from Home's dots' menu, hung over the book list from its dots, and chooses Foot row there, and draws them again with the foot
row: the first, a middle and the last page, a button lit at the tap (grabbed by wrapping
`UIManager.forceRePaint`), the rail's end, and a tap on the cut row. It prints, for each
list, the rows a page, the row height and the room under the last whole row. The setting
is `list_paging` (`ScrollList.PAGING_SETTING`); a screen opts in with the scroll list's
`foot_row` and `cut_row` options, and `paint_row` gets a fifth argument, true for the cut
row. The specs' screen is 600 x 800, shorter than the design (`px(724)` is 810 there), so
a spec that needs the design's shape stubs `Screen.getHeight` with a value worked out
before the stub (`px()` asks the screen its size): see `spec/unit/cutrow_spec.lua`.

`tools/library-render.sh reader-taps` opens the "reading now" book, finds its page of
contents links, draws the rails over it as a diagram (`02-the-rails-...`, made for the
pull request, not a screen), follows a link and checks the way back. Specs with links
under the rails are in `spec/unit/readertaps_spec.lua` (they write a small HTML book).

`tools/readingbars-render.sh` also writes `13-contents-mark-after-2x.png`, and a
`before` crop if `renders/bars-before-this-change/02-l1-after-tap.png` exists (copy an
earlier render there by hand), and prints the left edges of the bars' parts in pixels.

## Checks

Specs run with busted from the linked emulator. `fastforward_ui_events()` runs one
turn of the UI loop, which stops before it repaints when no window is left: a spec that
needs the repaint after a menu closes shows a plain widget under it first. macOS needs bash 4+ and GNU getopt
(Homebrew's `bash` and `gnu-getopt`):

```
PATH="/opt/homebrew/opt/gnu-getopt/bin:/opt/homebrew/bin:$PATH" \
  bash koreader-emulator-worktree/koreader/spec/runtests --busted front spec/front/unit/readingbars_spec.lua
```

Name spec files by their path under `spec/front/`. `spec/front/unit/data` links to the
main checkout's test data, so a spec that writes a book's settings works on a copy of
the book in a folder of its own (`bookCopy` in `librarybooklist_spec.lua`).

`make -o po pot` in a worktree fills its `l10n` submodule and rewrites
`l10n/templates/koreader.pot`; put it back with `git -C l10n checkout templates/koreader.pot`. The layered menu's specs are
`spec/front/unit/layeredmenu_spec.lua`; the toast's, the boxes' and each rule for which
stock message becomes what are `spec/front/unit/messages_spec.lua`.

## The Lint job (CI)

Pull requests run `.ci/check.sh` (`.github/workflows/lint.yml`). Read its result with
`gh pr checks <n> --repo lubelski/koreader` and
`gh run view <id> --repo lubelski/koreader --log-failed`. The Build job is skipped on
the fork. What it checks, and how to pass locally:

- **luacheck** on `frontend`, `plugins` and `spec`. It is not installed here; CI is the
  place it runs. `./luajit -bl <file> > /dev/null` checks syntax, and
  `./luajit -bl <file> | grep GSET` shows any accidental global.
- **shellcheck** (`shellcheck --enable=require-variable-braces --norc <file>`; Homebrew
  has it) and **shfmt** with `-i 4 -ci`: one statement per line (no one-line
  `if ...; then a; b; fi` or `|| { a; b; }`), case branches on their own lines, and
  redirects written `>"file"`. Use a glob loop, not `ls | head`, to find a folder
  (SC2012).
- **Unscaled sizes**: a grep for `padding|margin|bordersize|width|height|radius|linesize = <digits>`
  and for `Geom:new{... w = <digits>`. Design sizes in this fork's new UI are design
  units (drawn at 536 x 724, see `frontend/ui/designtokens.lua`), kept in a table `D` at
  the top of each file and turned into pixels with `px()`. Their keys never use the
  words the grep reserves for pixel sizes: write `w`, `h`, `corner` (for a radius),
  `inset`, `pad_x`, and `design_w` for a widget's width parameter.
- **gettext**: `make -o po pot` must give no xgettext warnings.

## Code and the device's KOReader

A plugin copied to a device runs against that device's KOReader, which may be older
than this fork's `master`. Check each core API a plugin calls against the release tag,
for example `git show v2026.07.2:frontend/ui/uimanager.lua`. To run a plugin against a
release's Lua, add a detached worktree at the tag, copy the plugin in, and run
`tools/emulator-from-worktree.sh` there (the compiled parts stay those of the main build).

## Developer mode

One switch, "Developer mode" (setting `developer_mode`, off by default), sits after the
new interface's switch at the end of the Settings tab, in the old menus and the reader's
dots, and is the last row of the Settings page's Device section with the new interface
on. It is for working on the device from a computer; leave it off for reading. The
code is `frontend/ui/developermode.lua`, registered as a module in the file browser and
the reader. When it is on:

- **SSH starts with KOReader**, key login only (dropbear `-s`), on the SSH plugin's
  port (2222 unless changed) and pid file, so the plugin's menu shows it and can stop
  it. A server already running (started by hand) is left alone, with a warning in
  `crash.log` in case it allows passwords. Developer mode starts its server before the
  plugins load, so the plugin's own "Start SSH server with KOReader" finds it running.
- **Keep awake** (`developer_mode_keep_awake`, on by default), on power or on battery:
  `UIManager:preventStandby()`, `PluginShare.pause_auto_suspend` (which the
  autosuspend plugin reads), and NetworkListener's "turn Wi-Fi off when idle" check
  taken off the schedule (`auto_disable_wifi`: five minutes with almost no traffic,
  which an idle SSH server is). If Wi-Fi was left on but is down 15 seconds after the
  hold starts or after a resume, it is restored in the background. The power button
  still puts the device to sleep. On battery that sleep is real: nothing reaches the
  device until a hand wakes it. **On the charger, an MTK Kobo (the Clara BW) stays
  reachable asleep**: its kernel cannot sleep while plugged in, so `Kobo:suspend` skips
  that part and tries again every 15 seconds while KOReader keeps running behind the
  sleep screen. The sleep still turns Wi-Fi off (`Device:onPowerEvent`, and again on each
  charger or cover event while asleep), so developer mode looks every 5 seconds while
  asleep (`DeveloperMode.watchSleep`) and brings it back if it was on before the sleep,
  the way it does after a resume. Expect SSH back within about half a minute of the
  sleep starting (an estimate from the scripts' own waits, not yet timed on a device). If the charger comes out, it turns that Wi-Fi off again (at once on the
  NotCharging event, else at its next look), so the real sleep that follows starts with
  Wi-Fi down, as KOReader's own code expects.
- **Remote requests** (`developer_mode_requests`, on by default): KOReader looks once a second in
  `/tmp/koreader-developer-mode/` for `restart` (restarts the way the menu's Restart
  does: closes the book, exits with code 85, and `koreader.sh` starts it again; the SSH
  server is a separate process and stays up), `shot` (writes the screen to
  `screen.png` there), `wake` (wakes the device the way the power button does; only when
  asleep) and `sleep` (puts it to sleep the way the power button, or the menu's Sleep,
  does; only when awake). It removes a request before acting on it, drops requests made
  while it was not looking, and writes `status` there: `pid=`, `watching=`, `asleep=`,
  `charging=` and `remote_wake=` (yes when a sleep now would leave the device reachable
  and a `wake` heard), rewritten when one of them changes. "Asleep" is what the power
  button reads (`screen_saver_mode` without `screen_saver_lock`): a sleep screen left up
  after a wake, waiting for a tap, counts as awake. No network
  listener: the HTTP inspector plugin has no password and binds every interface, and
  Kobos have no firewall to keep it to the device, so it is not used.
- **A "DEV" mark**, left of the first control in the library's top bar (search on Home,
  the dots on a book list; not on a page's bar) and at the left of the reading bars' second row. Nothing else moves when it shows. It is a control: a
  tap lights it and opens the developer menu (`frontend/ui/developermenu.lua`): Keep
  awake, Remote requests, SSH server (with the device's address in place of On while
  it runs; `developer_mode_ssh` says whether it starts with KOReader), Restart
  KOReader (at once), Take a screenshot (to KOReader's screenshot folder, as
  `developer_<date>.png`), and Developer mode, which turns it all off.
- **Menu drawing** (`developer_menu_drawing`, in the developer menu after SSH server):
  an experiment in how a layered menu asks the screen to show it, to be judged on the
  device. MENU DRAWING TRIAL: the code is `frontend/ui/menudrawingtrial.lua` (its module
  doc lists the six ways and how to take the trial out), with every hook elsewhere
  tagged `MENU DRAWING TRIAL`. As now ("ui" everywhere); DU (`one_bit`: "fast" while
  the menu is open, "ui" where a layer, a tooltip or the menu closes); GL16 (every
  refresh in "ui" while the screen's `waveform_ui` is held at GL16; `closeAll` sends its
  closing refreshes at once with `forceRePaint` and then puts it back, and a menu closed
  by something else puts it back in `onCloseWidget`; only on the Kobo MTK driver, and the
  row says "sends ui here" elsewhere. Not `tickAfterNext`: on CI its second tick ran in
  the same turn of the loop as the first, before the repaint, likely as the clock had
  not moved on); A2 (as DU with "a2");
  Trigger with the menu (`together`: the callers' early `forceRePaint` after lighting the
  control is skipped, and the first layer's refresh covers the control, `anchor`, so
  that UIManager merges the two into one); Wait for the trigger (`wait`: in
  `LayeredMenu:onShow`, the queue is sent if the lit control is still in it, then
  `UIManager:waitForVSync()`, then the menu). The way is read once, as a menu opens
  (`LayeredMenu.drawing`), so a choice applies to the next menu. The 1-bit developer
  menu obeys it too (`OneBitMenu.refresh`). `DeveloperMode.menuDrawing()` says which is
  saved ("as_now" while developer mode is off, or for a way no longer in the list). The
  emulator draws every mode the same, so `spec/unit/layeredmenu_spec.lua` ("menu
  drawing") records each `UIManager:setDirty` with a mode, each `forceRePaint` and each
  `waitForVSync`, by wrapping them, and checks what is asked of the screen; for GL16 it
  gives the trial a stand-in screen with the MTK driver's waveforms and the real
  `refreshUIImp` from `base/ffi/framebuffer_mxcfb.lua`.
- **Dither menus** (`developer_menu_dithering`, on unless set off, the row after Menu
  drawing; MENU DRAWING TRIAL): the record showed that a menu's refreshes nearly all
  carried the hardware dithering flag, because a menu repaints every window and
  `UIManager:_repaint` gives every refresh it sends the dither hint of any repainted
  window flagged `dithered` (the covers on Home and the book list). Off, the screen's
  `hw_dithering` is held false while the menu is open (`MenuDrawingTrial.holdNoDither`;
  UIManager drops the hint then), and put back as the GL16 hold is: `closeAll` sends its
  closing refreshes at once and then restores, other closes restore in `onCloseWidget`.
  `sw_dithering`, which images and text read as they draw, is not touched. Read once per
  menu (`LayeredMenu.dithering`); the record's line ends "nodither" for such a menu.
- **A record of the refreshes sent** (same module): while developer mode is on, the
  screen object's `refresh*Imp` methods, and on the MTK driver its `mech_refresh`, are
  wrapped on the instance (UIManager calls `Screen.refreshUI` and so on, which call
  `self:refresh*Imp`), and the last 200 refreshes are kept in memory. Developer mode
  off unwraps them and forgets the record. `tools/kobo-dev.sh refreshes [n]` reads it.

What can still take the device or its Wi-Fi down, from the code, and what Keep awake
does about each: before Keep awake, the hold applied only on power; on a Clara BW (MTK) a suspend request while plugged in still runs KOReader's
Suspend event, which shows the sleep screen and turns Wi-Fi off, and only the kernel's
part is skipped (`Kobo:suspend`, "device is plugged in and would otherwise crash"):
Keep awake brings that Wi-Fi back; and
`auto_disable_wifi` turns Wi-Fi off after five idle minutes whatever the power.

One change outside `developermode.lua` serves this: `NetworkListener:onResume` no longer
restarts Wi-Fi (`auto_restore_wifi`) when it is already connected, as `NetworkMgr:init`
already does at start, nor while a restore is still under way
(`NetworkMgr.pending_connectivity_check`, set from the restore's start until it connects,
gives up after 45 seconds, or Wi-Fi is turned off). Without the first, waking from a
sleep on the charger would rerun the whole Wi-Fi bring-up under a live connection;
without the second, a wake by hand in the seconds while developer mode is bringing Wi-Fi
back would start a second `restore-wifi-async.sh` beside the first. Developer mode's own
restores (`checkWifi`, `watchSleep`) skip a restore under way the same way.

When it is off none of this runs, and an SSH server developer mode started is stopped.
Every step is guarded: an error is logged and KOReader still starts
(`spec/unit/developermode_spec.lua`).

### First time on a device

KOReader writes its settings file when it exits, so do not edit `settings.reader.lua`
while it runs: use the switch, which saves at once.

1. Put your public key (the `.pub` file, never the private one) in
   `.adds/koreader/settings/SSH/authorized_keys` on the device: over USB storage, or
   from an SSH session if one already works.
2. Copy the build over (USB, or `tools/kobo-dev.sh push` if SSH already works), then
   restart KOReader from its menu.
3. Turn on Settings > Developer mode. If you had started the SSH server by hand, check
   "Login with key only" in its menu, or restart KOReader so developer mode starts its own.
4. Check from the computer: `tools/kobo-dev.sh status`.

### From the computer: `tools/kobo-dev.sh`

Give the device's address with `--host <address>` or `KOBO_HOST` (also `KOBO_PORT`,
default 2222, `KOBO_USER`, default root, `KOBO_KOREADER_DIR`). It uses your own ssh
setup and never reads or prints a key; accept the device's host key once by hand first.

```
tools/kobo-dev.sh status          # reachable, installed git-rev, developer mode, power
tools/kobo-dev.sh push [base]     # copy what differs from the device's build (default 0fddd7f56), checksum each
tools/kobo-dev.sh restart         # restart KOReader and wait for it to come back
tools/kobo-dev.sh shot screen.png # the device's screen, as a PNG here
tools/kobo-dev.sh wake            # wake it (asleep on the charger) and wait until it says it is awake
tools/kobo-dev.sh sleep           # put it to sleep, only where it stays reachable asleep
tools/kobo-dev.sh log [lines]     # the end of crash.log
tools/kobo-dev.sh refreshes [n]   # the last n refreshes sent to the screen (default 40)
```

`push` also removes `plugins/readingbars.koplugin` on the device (it moved into core
and would load twice), and lists files deleted here that stay there. `restart`,
`shot`, `wake`, `sleep` and `refreshes` need developer mode and its Remote requests
switch on. `refreshes` prints one line a refresh, oldest first: the time to the
millisecond, the milliseconds since the one before, the mode, the rectangle given to
the driver code and how long the call took; on the MTK driver, the waveform asked for
and what the panel's driver was passed (waveform, update mode, flags, dither mode, the
rectangle after rounding, in the panel's own orientation, and the marker), or
"dropped" for a rectangle the driver code threw away; then the Menu drawing way saved
and the way of a menu open then. A `wait` line is the wait of "Wait for the trigger".
`status` also says whether the device is awake or asleep, and whether a sleep now keeps
it reachable (`Remote wake`). `sleep` refuses where it does not (on battery, Keep awake
off, or a device whose kernel sleeps on the charger too), since only the power button
would wake it; `sleep --allow-real-sleep` does it anyway. After a deploy, `wake` first
and `sleep` at the end leave the device as it was found.

To try the script's logic without a device, put a stand-in `ssh` first on `PATH` that
runs its last argument with `sh -c` here, with `/tmp/koreader-developer-mode` and
`/proc/` rewritten into a scratch folder, and write a `status` file there by hand.

Renders of the mark and its menu: `tools/library-render.sh developer-mode <library
template>` (scenes in `tools/developermode-render.lua`): the home and the reading bars
with the mark off and on, the mark lit at the tap (grabbed by wrapping
`DeveloperMenu.show`, before the menu is drawn), the menu open, Menu drawing open on
the home (`04b-home-menu-drawing.png`), and closed again. With
no dropbear in the emulator, the SSH server row is drawn disabled.

ONE-BIT TRIAL: the developer menu has a "1-bit menu" switch (`developer_one_bit_menu`,
off unless set), a trial that draws that menu, and only it, in black and white only, in
PxOS's pixel fonts, on the driver's 16 px grid, refreshed "fast" while open. It lives in
`frontend/ui/onebit/` (its module doc says what it does), `resources/pixelfonts/` and
`spec/unit/onebitmenu_spec.lua`; every hook elsewhere is marked `ONE-BIT TRIAL`. A
layered menu with `one_bit` set hands each layer to `OneBitMenu.adopt`, which replaces
the layer's `paintTo`, `outerRegion` and `fitTo` on that instance only, so no other menu
runs a line of it. The render set above also draws the trial's scenes (frames 13 to 19);
copy a run of master's frames to `renders/developer-menu-before-this-change/` first, and
it checks that the menu with the switch off, its row left out, is master's pixel for
pixel. A folder under `resources/` must not start with `fonts`: the Makefile's release
excludes (`resources/fonts*`) would leave it out of the package.
