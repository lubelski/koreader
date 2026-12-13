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

## Renders of the reading bars plugin

```
tools/readingbars-render.sh [book.epub]
```

Writes PNGs in 16 greys (like the Clara BW's screen) and `checks.txt` to
`renders/reading-bars/` (ignored by git). The book defaults to `test/juliet.epub`
(public domain). `checks.txt` includes pixel checks that the page under the bars does
not move. `emulator.log` there has local paths: don't publish it.

## Checks

Specs run with busted from the linked emulator. macOS needs bash 4+ and GNU getopt
(Homebrew's `bash` and `gnu-getopt`):

```
PATH="/opt/homebrew/opt/gnu-getopt/bin:/opt/homebrew/bin:$PATH" \
  bash koreader-emulator-worktree/koreader/spec/runtests --busted front spec/front/unit/readingbars_spec.lua
```

Name spec files by their path under `spec/front/`. `luacheck` is not part of the build;
without it, `./luajit -bl <file> > /dev/null` at least checks syntax.

## Plugins and the device's KOReader

A plugin copied to a device runs against that device's KOReader, which may be older
than this fork's `master`. Check each core API a plugin calls against the release tag,
for example `git show v2026.07.2:frontend/ui/uimanager.lua`. To run a plugin against a
release's Lua, add a detached worktree at the tag, copy the plugin in, and run
`tools/emulator-from-worktree.sh` there (the compiled parts stay those of the main build).
