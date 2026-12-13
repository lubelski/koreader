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
  `inset`, `pad_x`, and `design_width` for a widget's width parameter.
- **gettext**: `make -o po pot` must give no xgettext warnings.

## Plugins and the device's KOReader

A plugin copied to a device runs against that device's KOReader, which may be older
than this fork's `master`. Check each core API a plugin calls against the release tag,
for example `git show v2026.07.2:frontend/ui/uimanager.lua`. To run a plugin against a
release's Lua, add a detached worktree at the tag, copy the plugin in, and run
`tools/emulator-from-worktree.sh` there (the compiled parts stay those of the main build).
