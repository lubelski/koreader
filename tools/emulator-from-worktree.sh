#!/usr/bin/env bash
# Make a runnable emulator folder inside a git worktree, without rebuilding.
#
# A worktree has no build of its own and its submodules (base, fonts, l10n) are
# empty. This script makes `koreader-emulator-worktree/koreader` in the worktree:
# the Lua parts (frontend, plugins, reader.lua, resources, ...) link to the
# worktree, so your edits run, and the compiled parts (luajit, libs, ffi, data,
# fonts, l10n, ...) link to the emulator already built in the main checkout.
#
# Usage: tools/emulator-from-worktree.sh   (run from anywhere in the worktree)
# Then:  cd koreader-emulator-worktree/koreader && ./luajit reader.lua <book>
# Specs: koreader-emulator-worktree/koreader/spec/runtests --busted front <spec names>
set -euo pipefail

worktree="$(git rev-parse --show-toplevel)"
main_checkout="$(cd "$(git rev-parse --git-common-dir)/.." && pwd)"
built=""
for candidate in "${main_checkout}"/koreader-emulator-*/koreader; do
    if [ -d "${candidate}" ]; then
        built="${candidate}"
        break
    fi
done
if [ -z "${built}" ]; then
    echo "No built emulator in ${main_checkout}. Build it there first (./kodev build)." >&2
    exit 1
fi

out="${worktree}/koreader-emulator-worktree/koreader"
rm -rf "${worktree}/koreader-emulator-worktree"
mkdir -p "${out}"

# Entries that come from the worktree, so that changes there are what runs.
from_worktree="COPYING datastorage.lua defaults.lua frontend plugins reader.lua README.md resources setupkoenv.lua tools"
# Empty folders KOReader writes to.
mkdir -p "${out}/cache" "${out}/settings" "${out}/ota" "${out}/screenshots" "${out}/styletweaks"

for entry in "${built}"/*; do
    name="$(basename "${entry}")"
    case " ${from_worktree} " in
        *" ${name} "*)
            ln -s "${worktree}/${name}" "${out}/${name}"
            continue
            ;;
    esac
    if [ "${name}" = "spec" ]; then
        # The test runner and its rocks from the build, the specs from the worktree.
        mkdir -p "${out}/spec"
        for part in "$(realpath "${entry}")"/*; do
            [ "$(basename "${part}")" = "front" ] && continue
            ln -s "$(realpath "${part}")" "${out}/spec/$(basename "${part}")"
        done
        ln -s "${worktree}/spec" "${out}/spec/front"
        # Test data (the test-data submodule), as the build links it.
        [ -e "${worktree}/spec/unit/data" ] || ln -s "${main_checkout}/test" "${worktree}/spec/unit/data"
    elif [ -L "${entry}" ]; then
        # Compiled or submodule content: point at the main checkout's real file.
        ln -s "$(realpath "${entry}")" "${out}/${name}"
    elif [ "${name}" = "data" ]; then
        # Generated at build time, holds links into base: share it as it is.
        ln -s "${entry}" "${out}/${name}"
    elif [ -f "${entry}" ]; then
        cp "${entry}" "${out}/${name}"
    fi
done

echo "${out}"
