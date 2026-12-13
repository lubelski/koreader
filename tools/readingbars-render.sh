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

out="${root}/renders/${out_name}"
home="${emulator}/../readingbars-render-home"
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

cd "${emulator}"
SDL_VIDEODRIVER=dummy KO_HOME="${home}" \
    EMULATE_READER_W=1072 EMULATE_READER_H=1448 EMULATE_READER_DPI=300 \
    READINGBARS_RENDER_DIR="${out}" \
    timeout 300 ./luajit reader.lua "${home}/Books/book.epub" >"${out}/emulator.log" 2>&1 || true

cat "${out}/checks.txt"
echo "Renders in ${out}"
