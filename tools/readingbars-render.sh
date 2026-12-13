#!/usr/bin/env bash
# Windowless renders of the reading bars plugin at the Kobo Clara BW's size.
#
# Usage: tools/readingbars-render.sh [book.epub]
#   The book defaults to test/juliet.epub (public domain) from the test-data
#   submodule, looked up in this checkout and then in the main checkout.
# Writes PNGs and checks.txt to renders/reading-bars/ in this checkout.
#
# Needs a built emulator (see tools/emulator-from-worktree.sh for worktrees).
set -euo pipefail

root="$(git rev-parse --show-toplevel)"
main_checkout="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
book="${1:-}"
if [ -z "${book}" ]; then
    for candidate in "${root}/test/juliet.epub" "${main_checkout}/test/juliet.epub"; do
        if [ -f "${candidate}" ]; then book="${candidate}"; break; fi
    done
fi
[ -f "${book}" ] || { echo "No book: pass an epub, or fetch the test submodule." >&2; exit 1; }

# The emulator: this checkout's own build, else one linked from the main checkout.
emulator="$(ls -d "${root}"/koreader-emulator-*/koreader 2>/dev/null | head -n 1 || true)"
if [ -z "${emulator}" ]; then
    "${root}/tools/emulator-from-worktree.sh" >/dev/null
    emulator="${root}/koreader-emulator-worktree/koreader"
fi

out="${root}/renders/reading-bars"
home="${emulator}/../readingbars-render-home"
rm -rf "${out}" "${home}"
mkdir -p "${out}" "${home}/patches" "${home}/Books"
cp "${book}" "${home}/Books/book.epub"
cp "${root}/tools/readingbars-render.lua" "${home}/patches/2-readingbars-render.lua"
# A grayscale screen, like the Clara BW, and no first-run notices.
cat > "${home}/settings.reader.lua" <<'EOF'
return {
    ["color_rendering"] = false,
    ["quickstart_shown_version"] = 999999999,
}
EOF

cd "${emulator}"
SDL_VIDEODRIVER=dummy KO_HOME="${home}" \
    EMULATE_READER_W=1072 EMULATE_READER_H=1448 EMULATE_READER_DPI=300 \
    READINGBARS_RENDER_DIR="${out}" \
    timeout 300 ./luajit reader.lua "${home}/Books/book.epub" > "${out}/emulator.log" 2>&1 || true

cat "${out}/checks.txt"
echo "Renders in ${out}"
