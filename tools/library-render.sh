#!/usr/bin/env bash
# Windowless renders of the new interface's library screens, at the Kobo Clara BW's size.
#
# Usage: tools/library-render.sh <scene set> <library template>
#   scene set: a set of scenes in tools/library-render.lua (home, list, opening, modals, messages,
#     reader-taps, contents, text-menu or dates-and-choices), or developer-mode, lists,
#     text-viewer, book-sources, collections-page, way-back-header, collection-strip,
#     history-strip, foot-row, files-page, bar-right-end, settings-page, layout-mark or
#     search-page, whose
#     scenes are in tools/developermode-render.lua, tools/listpages-render.lua,
#     tools/textviewer-render.lua, tools/booklistsources-render.lua,
#     tools/collectionspage-render.lua, tools/waybackheader-render.lua,
#     tools/collectionstrip-render.lua, tools/historystrip-render.lua, tools/footrow-render.lua,
#     tools/filespage-render.lua, tools/barrightend-render.lua, tools/settingspage-render.lua
#     tools/layoutmark-render.lua and tools/searchpage-render.lua;
#     or keyboard (tools/keyboard-render.lua), the house keyboard.
#   library template: a folder holding `Books/` (public-domain books) and `home/` (a
#     KOReader home with history, collections and the cover cache). It is copied, and
#     the paths inside the copy are rewritten, so the template is never written to.
# Writes PNGs and checks.txt to renders/library-<scene set>/ in this checkout.
#
# Needs a built emulator (see tools/emulator-from-worktree.sh for worktrees) and sqlite3.
set -euo pipefail

set_name="${1:?scene set: home, list, opening, modals, messages, reader-taps, contents, text-menu, developer-mode, lists or text-viewer}"
template="${2:-${LIBRARY_TEMPLATE:-}}"
[ -d "${template}/Books" ] && [ -d "${template}/home" ] || {
    echo "Pass a library template folder holding Books/ and home/." >&2
    exit 1
}

root="$(git rev-parse --show-toplevel)"
emulator=""
for candidate in "${root}"/koreader-emulator-*/koreader; do
    if [ -d "${candidate}" ]; then
        emulator="${candidate}"
        break
    fi
done
if [ -z "${emulator}" ]; then
    "${root}/tools/emulator-from-worktree.sh" >/dev/null
    emulator="${root}/koreader-emulator-worktree/koreader"
fi

out="${root}/renders/library-${set_name}"
work="$(cd "${emulator}/.." && pwd)/library-render-work"
rm -rf "${out}" "${work}"
mkdir -p "${out}" "${work}"
cp -R "${template}/Books" "${template}/home" "${work}/"
rm -rf "${work}/home/patches"
mkdir -p "${work}/home/patches"

# The template's own location, from its home_dir setting, becomes the copy's.
orig="$(sed -n 's/^ *\["home_dir"\] = "\(.*\)\/Books",$/\1/p' "${template}/home/settings.reader.lua")"
[ -n "${orig}" ] || {
    echo "No home_dir in the template's settings.reader.lua." >&2
    exit 1
}
export ORIG_PREFIX="${orig}" NEW_PREFIX="${work}"
grep -rlF "${orig}" "${work}" --include='*.lua' | while read -r file; do
    perl -pi -e 's/\Q$ENV{ORIG_PREFIX}\E/$ENV{NEW_PREFIX}/g' "${file}"
done
sqlite3 "${work}/home/settings/bookinfo_cache.sqlite3" \
    "UPDATE bookinfo SET directory = replace(directory, '${orig}', '${work}');"

patch="${root}/tools/library-render.lua"
if [ "${set_name}" = "developer-mode" ]; then
    patch="${root}/tools/developermode-render.lua"
fi
if [ "${set_name}" = "lists" ]; then
    patch="${root}/tools/listpages-render.lua"
fi
if [ "${set_name}" = "text-viewer" ]; then
    patch="${root}/tools/textviewer-render.lua"
fi
if [ "${set_name}" = "book-sources" ]; then
    patch="${root}/tools/booklistsources-render.lua"
fi
if [ "${set_name}" = "collections-page" ]; then
    patch="${root}/tools/collectionspage-render.lua"
fi
if [ "${set_name}" = "way-back-header" ]; then
    patch="${root}/tools/waybackheader-render.lua"
fi
if [ "${set_name}" = "collection-strip" ]; then
    patch="${root}/tools/collectionstrip-render.lua"
fi
if [ "${set_name}" = "history-strip" ]; then
    patch="${root}/tools/historystrip-render.lua"
fi
if [ "${set_name}" = "foot-row" ]; then
    patch="${root}/tools/footrow-render.lua"
fi
if [ "${set_name}" = "files-page" ]; then
    patch="${root}/tools/filespage-render.lua"
fi
if [ "${set_name}" = "search-page" ]; then
    patch="${root}/tools/searchpage-render.lua"
fi
if [ "${set_name}" = "bar-right-end" ]; then
    patch="${root}/tools/barrightend-render.lua"
fi
if [ "${set_name}" = "settings-page" ]; then
    patch="${root}/tools/settingspage-render.lua"
fi
if [ "${set_name}" = "layout-mark" ]; then
    patch="${root}/tools/layoutmark-render.lua"
fi
master_keyboard=""
if [ "${set_name}" = "keyboard" ]; then
    patch="${root}/tools/keyboard-render.lua"
    # The stock keyboard as on master, to check it pixel for pixel with the new interface off.
    if base="$(git -C "${root}" merge-base HEAD origin/master 2>/dev/null)"; then
        master_keyboard="${work}/master-virtualkeyboard.lua"
        git -C "${root}" show "${base}:frontend/ui/widget/virtualkeyboard.lua" >"${master_keyboard}"
    fi
fi
cp "${patch}" "${work}/home/patches/2-library-render.lua"

cd "${emulator}"
SDL_VIDEODRIVER=dummy KO_HOME="${work}/home" \
    EMULATE_READER_W=1072 EMULATE_READER_H=1448 EMULATE_READER_DPI=300 \
    LIBRARY_RENDER_DIR="${out}" LIBRARY_RENDER_SET="${set_name}" KEYBOARD_RENDER_MASTER="${master_keyboard}" \
    timeout 300 ./luajit reader.lua >"${out}/emulator.log" 2>&1 || true

cat "${out}/checks.txt"
echo "Renders in ${out}"
