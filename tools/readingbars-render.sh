#!/usr/bin/env bash
# Windowless renders of the reading bars and the layered menu at the Kobo Clara BW's size.
#
# Usage: tools/readingbars-render.sh [bars|layers] [book.epub]
#   bars (the default): the reading bars, tools/readingbars-render.lua,
#     written to renders/reading-bars/.
#   layers: the layered menu opened from the bars, tools/layeredmenu-render.lua,
#     written to renders/layered-menus/.
#   The book defaults to test/juliet.epub (public domain) from the test-data
#   submodule, looked up in this checkout and then in the main checkout.
# Writes PNGs and checks.txt to the folder above, in this checkout.
#
# Needs a built emulator (see tools/emulator-from-worktree.sh for worktrees).
set -euo pipefail

root="$(git rev-parse --show-toplevel)"
main_checkout="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
set_name="bars"
case "${1:-}" in
    bars | layers)
        set_name="$1"
        shift
        ;;
esac
if [ "${set_name}" = "layers" ]; then
    script="layeredmenu-render.lua"
    out_name="layered-menus"
else
    script="readingbars-render.lua"
    out_name="reading-bars"
fi
book="${1:-}"
if [ -z "${book}" ]; then
    for candidate in "${root}/test/juliet.epub" "${main_checkout}/test/juliet.epub"; do
        if [ -f "${candidate}" ]; then
            book="${candidate}"
            break
        fi
    done
fi
[ -f "${book}" ] || {
    echo "No book: pass an epub, or fetch the test submodule." >&2
    exit 1
}

# The emulator: this checkout's own build, else one linked from the main checkout.
# KOREADER_EMULATOR: an emulator folder to run in place of this checkout's (for a run of
# another commit's code, made as tools/emulator-from-worktree.sh makes one).
emulator="${KOREADER_EMULATOR:-}"
[ -n "${emulator}" ] || for candidate in "${root}"/koreader-emulator-*/koreader; do
    if [ -d "${candidate}" ]; then
        emulator="${candidate}"
        break
    fi
done
if [ -z "${emulator}" ]; then
    "${root}/tools/emulator-from-worktree.sh" >/dev/null
    emulator="${root}/koreader-emulator-worktree/koreader"
fi

# Another screen: RENDER_W, RENDER_H and RENDER_DPI (the emulated panel), and RENDER_SCREEN_DPI
# (KOReader's Screen DPI setting, which scales the interface). RENDER_OUT names another
# folder under renders/. Each folder has its own home, so runs can go side by side.
screen_w="${RENDER_W:-1072}" screen_h="${RENDER_H:-1448}" panel_dpi="${RENDER_DPI:-300}"
out_name="${RENDER_OUT:-${out_name}}"
out="${root}/renders/${out_name}"
home="${emulator}/../readingbars-render-home-${out_name}"
rm -rf "${out}" "${home}"
mkdir -p "${out}" "${home}/patches" "${home}/Books"
cp "${book}" "${home}/Books/book.epub"
cp "${root}/tools/${script}" "${home}/patches/2-${script}"
# A grayscale screen, like the Clara BW, and no first-run notices.
cat >"${home}/settings.reader.lua" <<'EOF'
return {
    ["color_rendering"] = false,
    ["quickstart_shown_version"] = 999999999,
}
EOF
if [ -n "${RENDER_SCREEN_DPI:-}" ]; then
    perl -0pi -e 's/^return \{\n/return {\n    ["screen_dpi"] = $ENV{RENDER_SCREEN_DPI},\n/m' "${home}/settings.reader.lua"
fi

cd "${emulator}"
SDL_VIDEODRIVER=dummy KO_HOME="${home}" \
    EMULATE_READER_W="${screen_w}" EMULATE_READER_H="${screen_h}" EMULATE_READER_DPI="${panel_dpi}" \
    READINGBARS_RENDER_DIR="${out}" \
    timeout 300 ./luajit reader.lua "${home}/Books/book.epub" >"${out}/emulator.log" 2>&1 || true

cat "${out}/checks.txt"
echo "Renders in ${out}"
