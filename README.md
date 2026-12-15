> [!IMPORTANT]
> **This is a fork of [KOReader](https://github.com/koreader/koreader).** It is built for one device, the Kobo Clara BW, and it reworks large parts of KOReader's menus and of how the reader is used.
>
> **FYI: the changes in this fork are AI-generated code.** One person directs the work and tries it on the device, and AI coding agents write it. This is said here, first, so that anyone who would rather not engage with AI-generated code can decide how far to go.
>
> For KOReader as its authors ship it, read [the original README](https://github.com/koreader/koreader/blob/master/README.md).
>
> To support the authors, they accept donations at [their Liberapay page](https://liberapay.com/KOReader).

# KOReader, reworked for the Kobo Clara BW

KOReader is a document viewer for e-ink readers. It runs on many devices and it can be set up in a great many ways. This fork goes the other way. It picks one device and tries to make the everyday paths short and quiet on it: find a book, read it, change how the page looks, look something up.

Everything under the interface is KOReader's own: the formats it opens, the rendering, the plugins, the dictionaries. What changes is what is on the screen and what a tap does.

## What is different

- **A home screen and a library.** KOReader starts on Home: the book being read, the recent ones, and rows for All books, Collections, Folders and History. All books is a list or a grid of covers, filtered by status or by collection. Each book has its actions behind three dots, so nothing needs a long press, and its Information is one box with the whole title and the facts in plain words.
- **Two quiet bars in place of the top menu and the bottom panel.** A tap on the page brings up a bar above and a bar below. Above: the book, text settings, the screen's light, and everything else. Below: the contents, the chapter, and where the page is in the book.
- **Menus that open on the control that opened them.** A menu is a small layer beside its control. Going deeper adds a layer on the row that was tapped, and one tap on the page closes them all.
- **One way to say a thing and one way to ask.** A message that passes is a toast. A question, an error or a choice is a box with its answers across the foot. Setting a number, reading a short list of values and arranging a list are boxes too.
- **Drawn for the panel.** The aim is that whatever comes, goes or changes under a finger is black, white and dot patterns, so the screen can use its fast refresh. Nothing is animated.
- **The stock interface is still there.** The new one is a single setting, "New home, menus and reading bars". With it off, KOReader looks and works as it always has. If a new screen fails to build, the stock screen for that step opens in its place.

## Screenshots

Taken with the emulator at the Clara BW's size (1072 by 1448, 16 greys), with public-domain books.

<table>
  <tr>
    <td><img src="doc/readme/home.png" width="160" alt="Home: the book being read, recent books, and rows for All books, Collections, Folders and History"></td>
    <td><img src="doc/readme/all-books.png" width="160" alt="All books as a list, with filters by status across the top and a bar under the chosen one"></td>
    <td><img src="doc/readme/grid.png" width="160" alt="All books as a grid of covers, four across"></td>
    <td><img src="doc/readme/book-actions.png" width="160" alt="A book's actions, open from the dots on its row"></td>
    <td><img src="doc/readme/information.png" width="160" alt="A book's Information as a box: the cover, the whole title, and facts in groups"></td>
  </tr>
  <tr>
    <td>Home</td>
    <td>All books</td>
    <td>The grid</td>
    <td>A book's actions</td>
    <td>Information</td>
  </tr>
  <tr>
    <td><img src="doc/readme/reading-bars.png" width="160" alt="The reading bars over a page of a book"></td>
    <td><img src="doc/readme/text-menu.png" width="160" alt="The Text menu: font, size, margins and line spacing"></td>
    <td><img src="doc/readme/screen-appearance.png" width="160" alt="Screen appearance: screen light, brightness, warmth and night mode"></td>
    <td><img src="doc/readme/contents.png" width="160" alt="The contents page of a book, with its scroll bar"></td>
    <td><img src="doc/readme/question.png" width="160" alt="A question as a box over the page, with three choices and one OK"></td>
  </tr>
  <tr>
    <td>The reading bars</td>
    <td>Text</td>
    <td>Screen appearance</td>
    <td>Contents</td>
    <td>A question</td>
  </tr>
</table>

## What to expect

- **AI-generated code.** Everything that differs from KOReader was written by AI coding agents, and each pull request says so. One person decides what gets built and judges it on the device.
- **One device.** Sizes, type and refresh choices are made for the Kobo Clara BW. The interface scales on other screens, and nobody has tried it on one.
- **A work in progress.** Many screens are still KOReader's own, and they look it: text entry and the keyboard, long lists such as History and bookmarks, the dictionary window, and most of what plugins draw.
- **No releases.** There is nothing to download. See below for how it gets onto a device.
- **Not headed upstream.** The fork changes KOReader's defaults for one person's reading. Nothing here is proposed to KOReader.

## Running it

It builds the way KOReader does. Start with [Setting up a build environment](doc/Building.md) and [Building targets](doc/Building_targets.md).

On a Kobo that already runs a matching build of KOReader, the fork's Lua files can be copied over it from a computer. `tools/kobo-dev.sh` does that over SSH, and it can also restart KOReader, take a screenshot, and put the device to sleep and wake it. [Working in this repo](doc/Working_in_this_fork.md) has the steps, under "Developer mode".

Then turn on "New home, menus and reading bars" in KOReader's settings menu and restart.

## Reading more

- [Interface leans](doc/Interface_leans.md): how the fork's interface is meant to look and behave, and why. Read it before changing anything a reader sees.
- [Working in this repo](doc/Working_in_this_fork.md): where the new interface lives in the code, how to run the emulator from a worktree, and how the screenshots and their pixel checks are made.
- [The original README](https://github.com/koreader/koreader/blob/master/README.md): what KOReader is, the devices and formats it supports, and how to install it.

## Thanks and licence

All of this stands on KOReader and the people who wrote it. The fork keeps KOReader's licence, the [GNU Affero General Public License, version 3](COPYING).
