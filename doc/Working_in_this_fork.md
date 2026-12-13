# Working in this repo

Notes for this fork, kept out of the upstream README so merges from upstream stay clean.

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
tools/library-render.sh <home|list|opening> <library template>
```

The library screens need a lived-in library: a template folder holding `Books/`
(public-domain books) and `home/` (a KOReader home with history, collections and the
cover browser's `bookinfo_cache.sqlite3`). The script copies it next to the emulator,
rewrites the absolute paths inside the copy (Lua files and the cache's `directory`
column, with `sqlite3`), turns the new interface on, and runs the scenes in
`tools/library-render.lua`. Renders go to `renders/library-<set>/`. The template is
never written to. The clock is held at 9:41 and the battery at 77%, so frames compare.

## The new interface in the code

One switch, `unified_interface` (`frontend/ui/unifiedinterface.lua`), turns on the
library home, the reading bars and the layered menus; `reading_bars_on_tap`, the
bars' earlier switch, still counts until the new one is set. Entry points go through
`UnifiedInterface.try()`, which logs an error and falls back to the old screen.

- Reading bars: `frontend/apps/reader/modules/readerreadingbars.lua` (a reader
  module, registered in `readerui.lua`) and `frontend/ui/widget/readingbarswidget.lua`.
- Library home: `frontend/apps/filemanager/filemanagerlibraryhome.lua` (a file
  browser module, registered in `filemanager.lua`) shows
  `frontend/ui/widget/libraryhomescreen.lua` over the file browser when the file
  browser appears. `reader.lua` starts on the file browser when the switch is on.
- Books for the library: `frontend/apps/filemanager/librarybooks.lua`.
- Ways out (Sleep, USB storage, Restart, Exit): `frontend/ui/waysout.lua`.
- The book list and a book's actions: `frontend/ui/widget/librarybooklistscreen.lua`,
  `frontend/apps/filemanager/librarybookactions.lua`.
- The wait while a book opens or closes: `frontend/ui/bookwait.lua`. The engine holds
  the event loop while it loads, so the wait screen is painted straight to the screen
  from the progress reports in `readerrolling.lua`; no timer can fire then.
  `readerui.lua` still shows the old "Opening file" box, but invisible: it keeps a
  window open while the file browser closes, or the event loop finds no window and
  quits.

- Modals: `frontend/ui/widget/modalbox.lua` (the box, its header, footer and closing
  rule), `modalnumber.lua` (numbers), `modallist.lua` (values, arranging, long picks).
  `modaltakeovers.lua` turns a stock `SpinWidget`, `DoubleSpinWidget`, short
  `KeyValuePage` or short `SortWidget` into a modal from inside the stock widget's
  `init`, so none of their callers change; the widget object stays the one its
  callbacks receive. `translator.lua` opens its language lists as a long pick.

`tools/library-render.sh modals` renders each modal over a page and the home, and the
stock screens with the new interface off.

`tools/library-render.sh opening` forces the slow path (a threshold of 0) and grabs
the wait screen from the `BookWait.on_painted` hook, since the emulator opens books in
a tenth of a second.

## Checks

Specs run with busted from the linked emulator. macOS needs bash 4+ and GNU getopt
(Homebrew's `bash` and `gnu-getopt`):

```
PATH="/opt/homebrew/opt/gnu-getopt/bin:/opt/homebrew/bin:$PATH" \
  bash koreader-emulator-worktree/koreader/spec/runtests --busted front spec/front/unit/readingbars_spec.lua
```

Name spec files by their path under `spec/front/`. The layered menu's specs are
`spec/front/unit/layeredmenu_spec.lua`.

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
