#!/usr/bin/env bash
# Windowless renders of the new interface's main screens at other scales, side by side.
#
# Usage: tools/dpi-render.sh <library template> [folder name] [earlier folder name]
#   Runs the scenes in tools/dpi-render.lua (through tools/library-render.sh dpi) at the
#   Kobo Clara BW's size (1072 x 1448) with no Screen DPI setting, at Screen DPI 240 and
#   360, and on a 758 x 1024 screen and a 1264 x 1680 one with no setting. Writes each run
#   to renders/<folder>/<run>/ (the folder defaults to dpi), and its checks to
#   renders/<folder>/checks.txt: a line "OFF THE SCREEN" is a place a screen reports that
#   lies past the screen's edge.
#   Then it puts the frames side by side, at half size: renders/<folder>/sizes/ holds each
#   scene at the default scale on the three screens; given the name of an earlier run's
#   folder (a run of master's code, say), renders/<folder>/before-and-after/ holds each
#   scene at Screen DPI 240 and 360, that run's frame beside this one's.
set -euo pipefail

template="${1:?library template}"
name="${2:-dpi}"
earlier="${3:-}"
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

sheets() { # sheets <folder> <name=path;...>
    RENDER_OUT="${name}-$1" DPI_RENDER_SHEETS="$2" "${root}/tools/library-render.sh" dpi "${template}" >/dev/null
    mv "${root}/renders/${name}-$1" "${out}/$1"
    rm -f "${out}/$1/emulator.log"
}
sheets sizes "1072 x 1448=${out}/clara-default;758 x 1024=${out}/small-758x1024;1264 x 1680=${out}/large-1264x1680"
if [ -n "${earlier}" ]; then
    e="${root}/renders/${earlier}"
    sheets before-and-after "240 before=${e}/clara-dpi-240;240 after=${out}/clara-dpi-240;360 before=${e}/clara-dpi-360;360 after=${out}/clara-dpi-360"
fi
echo "Renders in ${out}"
