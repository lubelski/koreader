#!/usr/bin/env bash
# Windowless renders of the new interface's main screens at other scales, side by side.
#
# Usage: tools/dpi-render.sh <library template> [folder name]
#   Runs the scenes in tools/dpi-render.lua (through tools/library-render.sh dpi) at the
#   Kobo Clara BW's size (1072 x 1448) with no Screen DPI setting, at Screen DPI 240 and
#   360, and on a 758 x 1024 screen and a 1264 x 1680 one with no setting. Writes each run
#   to renders/<folder>/<run>/ (the folder defaults to dpi), and its checks to
#   renders/<folder>/checks.txt: a line "OFF THE SCREEN" is a place a screen reports that
#   lies past the screen's edge.
set -euo pipefail

template="${1:?library template}"
name="${2:-dpi}"
root="$(git rev-parse --show-toplevel)"
out="${root}/renders/${name}"
rm -rf "${out}"
mkdir -p "${out}"

run() { # run <folder> <w> <h> <panel dpi> [screen dpi]
    RENDER_OUT="${name}-$1" RENDER_W="$2" RENDER_H="$3" RENDER_DPI="$4" RENDER_SCREEN_DPI="${5:-}" \
        "${root}/tools/library-render.sh" dpi "${template}" >/dev/null
    mv "${root}/renders/${name}-$1" "${out}/$1"
}
run clara-default 1072 1448 300 &
run clara-dpi-240 1072 1448 300 240 &
run clara-dpi-360 1072 1448 300 360 &
wait
run small-758x1024 758 1024 212 &
run large-1264x1680 1264 1680 300 &
wait
for d in clara-default clara-dpi-240 clara-dpi-360 small-758x1024 large-1264x1680; do
    echo "== ${d}"
    cat "${out}/${d}/checks.txt"
done | tee "${out}/checks.txt"
echo "Renders in ${out}"
