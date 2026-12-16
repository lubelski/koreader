# Interface leans

How this fork's reading interface is meant to look and behave, and why. These are
leans, not rules: each is the default to reach for, and a case that needs something
else can have it, with the reason written down. Most were settled by trying a build
on a Kobo Clara BW, and the last section lists what only the device can settle.

The code that carries them is in `frontend/ui/designtokens.lua` and the widgets
beside it.

## The layers

| Name | What it is |
|---|---|
| L0 | The book page. |
| L1 | The two bars a tap on the page brings up, and the shade over the page between them. |
| L2 and up | A popover or menu opened from a control in a bar, and the layers stacked on it. |
| Box | A box over the page for one setting or one question, closed with its close mark or a cell in its footer. |
| Toast | A short message that passes. It floats at the top and asks for nothing. |
| Page | A full screen that came from somewhere, with a way back that names where. |

## What the panel can do

An e-ink panel has a fast way to draw and a slow way.

- **The fast way makes only black and white.** It is quick and does not flash.
- **Any real grey needs the slow way.** On the Clara BW a grey, even one flat light
  grey, is reached through a black flash. Clearing a grey back to white is slow too.
- **The panel's driver picks the way for each update** from what is in the area being
  drawn. One grey thing in that area puts the whole area on the slow way.
- **A dot pattern at 300 dpi reads as grey** and is still only black and white.

## The leans

### Drawing

1. **What comes, goes or changes under a finger is black, white and dots.** Real grey
   is for things that sit still, such as a book cover. A row that is redrawn at every
   step, such as a slider, holds no grey at all.
2. **A shadow is dots, and it only darkens.** Black dots on paper. A letter's grey edge
   goes to black, since nothing is darker than black. Light fills under a shadow keep
   their tone. In night mode the screen shows the negative, so a shadow and the shade
   are drawn in paper there: they take light out of the letters and leave the dark
   ground alone. They never lighten.
3. **The row of a shadow that touches an edge is the lightest,** so a line stays a line
   and the shadow reads as a region beside it. A shadow is for something that lies
   over something else. The home screen's top bar and a page's bar lie over nothing,
   so each has its line and no shadow.
4. **Menus, boxes and tooltips have square corners.** Their shadow is a drop shadow,
   down and to the right.
5. **One full refresh when the reader goes back to reading after a menu was open.** A
   plain look at the bars does not earn one.

### Saying what state things are in

6. **Open is a border and a dotted fill. Chosen is the dotted fill alone.** A control in
   a bar whose menu is open gets both. A row in a menu that is selected, or whose
   sub-menu is open, gets the fill. A tab is the one exception: the chosen tab has a
   bar under its word and no fill (see 26).
7. **Respond at the tap.** A control lights the moment it is tapped, before what it
   opens is built and drawn.
8. **The shade says the page is set back.** While the bars are up the whole page is
   dimmed a little, in place of a shadow under each bar.

### What a tap does

9. **A tap on the shade goes back to the book, and does nothing else.** It turns no
   page and follows no link. This holds however many menus are open: one tap, back to
   reading.
10. **A tap on a bar's control does that control's thing.** With another control's menu
    open, it switches straight to the tapped one, with no closing tap first.
11. **Nothing is reachable only by a hidden gesture.** No function lives only behind a
    long press or an unmarked corner of the screen. The stock corner taps are off.
12. **Page turns are rails:** the left edge goes back, the right edge goes forward, and
    the middle brings up the bars. A jump leaves a way back to the page it left.

### Layout

13. **Nothing jumps.** When something changes state, what stayed the same stays still,
    to the pixel. Room is kept for the part that varies, such as the clock's widest
    value.
14. **Do not narrate the interface.** No text that explains a control or repeats what a
    control already shows. A scroll handle that shows "2 of 3" by its position needs no
    label saying so.
15. **A row says what kind it is by how it looks:** deeper, switch, choose one, number,
    slider, action.
16. **Where two rows differ, the reason should show.** Where nothing differs, they
    match. In the screen's menu Brightness and Warmth each have a rail and a minus and
    plus, so the two rails line up. A press moves one tick mark, and a tap on the rail
    lands on one. Steps finer than a tick have no home there yet (see 22).
17. **A slider does not follow the finger.** The panel cannot keep up. A tap on the rail
    sets the value at once, and a dragged knob moves when the finger lifts.
18. **A list scrolls by whole pages.** By default a thin bar sits in the layout at
    rest and a wider control comes on touch. A tap on the bar's rail goes to that
    place in the list, not to the next page. A setting puts a foot row in the bar's
    place: where the page is in words ("8 – 14 of 21"), a rail, and first, back,
    forward and last together at the right. A button with nowhere to go is not
    drawn, and its cell keeps its place. Where a page has room under its last whole
    row and more follows, the next row shows there, cut off at the list's edge. White
    under the last row means the end. A menu too long for its room has a strip at
    each end, shorter than a row, with a chevron alone when there is more that way.
    A swipe up or down turns the page in all of them.

### Closing things

19. **A box's close mark is always there and always cancels.** There is no Cancel
    button. Its bar is short, with the title at the left and the close mark at the
    right. A box that sets something or asks something has a footer of one row of big
    cells: one for a setting (Done, Set or Apply), one or two for a question. A box
    that only shows something has no footer and no Done. The close mark is its way
    out. A book's Information and a short list of values are boxes of that kind.
20. **A page says where it goes back to.** Every screen with a way back has the same
    header: a back chevron at the left, the name of the place it goes back to small
    above the page's title, and the title under it. Both lines start at the same
    left edge and each is cut on its own, so a long name never squeezes the title.
    The chevron and the name are one control, the bar's full height. Where the way
    back goes to Home the chevron stands alone, and the title sits where Home's own
    title sits: a bare chevron means Home. Home has no way back. Every top bar ends
    the same way: one set of dots, then a small battery and the clock, with the
    title cut short of the dots. Home's bar alone also has search and the light on
    it.

### Going deeper

21. **A deeper layer opens on the row that opened it.** The first aim is a short path
    for the finger from that row onto the new layer. The second is to cover as much of
    the layer beneath as the first allows. So a tall layer starts near the top of its
    parent, and a short one sits beside its row, with its bottom edge level with the
    row's chevron.
22. **A slider's door was tried, and it missed on the screen's menu.** A door is one
    cell with a chevron at the end of the rail. It opens a small layer with single
    steps, the default, and any presets worth having. On the device, a chevron beside
    a rail read as a control that moves the value, not as a way in. Brightness and
    Warmth went back to a minus and a plus. The Text menu's sliders still have doors,
    not yet judged. How finer steps and defaults are reached is open. Something like a
    tooltip has been named, and nothing is built.

### Messages

23. **A message that passes is a toast.** A solid black bar that floats at the top. It
    takes no tap and brings no shade or bars. A new one takes the place of the one
    showing, so toasts never stack. One that reports work in progress stays until the
    work ends, and its words can change in place.
24. **A message that needs an answer is a box.** A question, an error, a note or a
    choice. One or two answers are cells across the foot, the usual answer last. Three
    or more are a choose-one list with one OK cell, so a tap on a row only moves the
    mark.
25. **A box brings the shade when the bars are down,** since it blocks reading. A tap
    on the shade cancels it, as the close mark does. A toast never brings the shade.

### The library's lists

26. **A tab strip is words in one weight, with a bar under the chosen one.** The bar
    is ink, as wide as its word plus a little at each end, and never a stub under a
    short word. It sits on the strip's rule. No word changes weight or place when
    the choice changes, so only the bar moves. Nothing on the strip is filled,
    rounded or bordered.
27. **What does not fit on a tab strip waits behind a bare chevron, in a menu of the
    tabs' own.** Plain words in the strip's type, with no title, no rules and no
    marks. It is lifted a little over the foot of the strip, with a caret at the
    chevron, and it runs left. The chevron looks the same open as closed. The picked
    word then stands on the strip where the chevron stood, with the bar. In All
    books these are the collections: a collection is a filter. A strip's own settings
    sit behind dots at its far end, past a thin line.
28. **A book in a grid has a hairline on three sides and a thick left side, its
    spine.** No shadow. Its actions are behind dots under its cover, as a list row's
    are behind dots at its end, so one rule holds in both layouts.
29. **Inside a list of one kind, the strip is a funnel and a count.** A collection
    and History hold one kind of thing, so their strip does not list every way to
    filter them. One control at the left, the funnel, opens a menu of what changes
    which books show and in what order. It is filled while a filter is on, and the
    filter's name then comes first on the strip. After it comes the count of what is
    shown. How the list is drawn stays behind the dots at the strip's far end, as on
    every list.
30. **"N of M" is for a place in pages.** A foot row's "8 – 14 of 21" says where the
    page is in the list. A count of what a filter left is the count alone ("1 book"),
    never set beside the total.

### The bars' dots

31. **A bar's dots open the page's own rows, under a head that is the same on every
    page.** The head is two icons with a word under each, Light and Search. A tap on
    one lights it, closes the menu and opens what it names, hung where the menu was.
    A page with no rows of its own still has the dots, holding the head alone. Home
    has search and the light on its bar, so its dots' menu has no head. It holds
    what has no place of its own, and one layer, System, for the device: sleep,
    storage, updates and the ways out. Nothing in it repeats what Home shows.

### Typing

32. **The keyboard is one grid, not a field of buttons.** Keys have no frames. Light
    lines of dots divide them, and nothing on it is a real grey, so typing stays on
    the fast update. A tapped key takes the dotted fill and does not invert. Only the
    layer in use shows: the letters, with numbers and symbols one key away, and no
    number row always there. What the letter keys show, lower case, capitals or what
    Shift will give, is the reader's choice, and never changes what they type.

### Places of their own

33. **Files is the one place that shows the file system, and it looks like one.**
    Names and paths are fixed-width, a folder ends in a slash, `../` goes up, and a
    strip under the bar holds the path and how many things are in it. A row is as
    tall as its kind needs: a menu's row for a folder or a plain file, a book list's
    row for a book's file, with its cover, title and author. So a page holds as many
    whole rows as fit. The bar's way back always leaves Files for Home, and `../` is
    the only way up. Choosing a folder anywhere is the same listing with folders
    only and one cell at its foot, Choose.
34. **Settings are a page, not a menu.** A row on Home opens a page of sections,
    each a big row with a short hint and a count of its settings and, lighter, of
    those changed. A section is a page of full-width rows, each one of stock's own
    settings, drawn as the menus draw its kind. A short choice of one is a select:
    the value in force and a chevron pointing down. A tap draws them as an open
    control in place and hangs the choices from it, and nothing else moves.
    Anything nested opens a page named for its row. Which setting sits in which
    section is one table, made to be changed.

### The page

35. **Nothing is drawn on the page but the book.** Something that says the book's
    state shows in the bars, as a control that opens words saying what it means, and
    only while the bars are up. The mark of a book being laid out again is the
    first: stock drew it in the page's corner, with no words.

### Home, Search and Tools

36. **Home is a list of blocks, not a fixed screen.** The book being read, the
    recent books, then its places as rows of one kind: All books, Collections,
    Files, History, Tools, Settings. It turns by whole pages like every list, its
    bar never moves, and it opens on its first page. Nothing on it is placed so
    exactly that a block cannot be added or changed.
37. **Search is a place, not a box.** A field across the top holds the last words
    searched for, with the cursor after them and the keyboard up. Its options are
    one control on the bar beside the dots, opening a menu that never moves the
    field or the keyboard. Return searches. Under the field one line says how many
    were found, and every result is one row of one height whatever it is: a box of
    a cover's shape at the left (the cover, a page, a folder), a name, and one line
    under it. A result's dots open what the same thing's dots open anywhere else.
38. **Tools is a page of tools, each saying what it is.** A big row for each tool,
    with a line in plain words under its name, since a tool's name often says
    nothing to someone who has not used it. A tool with more inside opens a page of
    its own, as a row of Settings does.

## The dot patterns in use

All are even lattices of single black pixels, anchored to the screen so that two that
meet line up.

| Use | Density | Where |
|---|---|---|
| The shade over the page | 1 in 8 | `DesignTokens.paintShade` |
| Open and chosen fill | 1 in 4 | `DesignTokens.paintActiveFill` |
| A shadow's region | 1 in 3 | `DesignTokens.paintBarShadow`, `paintBoxShadow` |
| A shadow's row against its edge | 1 in 8 | the same |

A shadow is 10 screen pixels deep on the Clara BW.

## Being tried

Trials are in the developer menu, built to be taken out again. The first three come
from one observation: when a menu opens over a page, the part of the page it will
cover goes dark first, and then the menu appears. A menu's rectangle holds grey (soft
edges on its letters, grey values, the page under its shadow), which the panel draws
the slow way. But the 1-bit menu below, with no grey at all, goes dark first too, so
grey is not the whole cause.

- **Menu drawing.** Six ways to ask the screen for a menu, each changing one thing: as
  now; the fast way (DU); a 16 grey way made not to flash (GL16), on the Clara BW's
  driver only; the fastest way (A2); the lit control and the menu sent as one; and the lit control
  sent first, with the menu held back until the panel has finished it. The 1-bit menu
  follows the same choice, so each way can be seen on a rectangle with no grey.
- **Dither menus.** A switch beside Menu drawing: off, a menu's refreshes go to the
  panel without the hardware dithering it otherwise asks for whenever covers are under it.
- **1-bit menu.** The developer menu alone, drawn with no grey at all: pixel fonts, a
  one pixel switch box, a solid black shadow, on the driver's 16 pixel grid.
- **Black shadows.** A switch: on, the shadow of every menu and box is a solid black
  band at its right and its foot, as the 1-bit menu's is, in place of the dots of
  lean 2.
- **Small line in capitals.** A switch: on, the name above a page's title (lean 20)
  is set in capitals.

A record of the last refreshes sent to the screen goes with them, so what the panel was
told can be read back next to what was seen.

None is a lean. If one holds up on the panel it becomes one, and lean 1 grows to
cover what a menu is made of.

## What only the device settles

A render shows the pixels. It does not show how the panel draws them. These were
judged by eye on the Clara BW and may differ on another panel:

- Whether a grey flashes, and how slow clearing one is.
- Which dot density reads as an even tone and which shows as a pattern.
- Whether a drag reaches a slider the way the emulator's gestures do.
- How wide an edge strip has to be for a finger to find it.
- Whether a short layer's edge across its row reads as a join or as a fault.
- How any of this draws in night mode, where the panel's driver picks other ways to
  draw, and whether dimmer letters are enough to say the page is set back.
