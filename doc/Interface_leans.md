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
   over something else. The home screen's top bar lies over nothing, so it has its
   line and no shadow.
4. **Menus, boxes and tooltips have square corners.** Their shadow is a drop shadow,
   down and to the right.
5. **One full refresh when the reader goes back to reading after a menu was open.** A
   plain look at the bars does not earn one.

### Saying what state things are in

6. **Open is a border and a dotted fill. Chosen is the dotted fill alone.** A control in
   a bar whose menu is open gets both. A row in a menu that is selected, or whose
   sub-menu is open, gets the fill.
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
18. **A list scrolls by whole pages,** with a thin bar in the layout at rest and a wider
    control on touch. A tap on the bar's rail goes to that place in the list, not to
    the next page. A menu too long for its room has a strip at each end, shorter than
    a row, with a chevron alone when there is more that way. A swipe up or down turns
    the page in both. No words count what is out of view.

### Closing things

19. **A box's close mark is always there and always cancels.** There is no Cancel
    button. Its bar is short, with the title at the left and the close mark at the
    right. Its footer is one row of big cells: one for a setting (Done, Set or Apply),
    one or two for a question.
20. **A page says where it goes back to.** Its bar has a back chevron with the name of
    the place beside it, and the title centred. No battery and no clock.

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
