#!/usr/bin/env bash
# shellcheck disable=SC2029 # remote commands are built here on purpose, from checked values
# Work on a Kobo running this fork from a computer, over SSH.
#
# The device needs developer mode on (Settings tab, last rows) and your public key in
# KOReader's settings/SSH/authorized_keys. See "Developer mode" in
# doc/Working_in_this_fork.md.
#
# Usage: tools/kobo-dev.sh [--host <host>] <command> [arguments]
#   push [base-commit]  copy every file under frontend, resources, plugins and
#                       reader.lua that differs from the device's base build
#                       (default 0fddd7f56), check each by checksum, and remove the
#                       old plugins/readingbars.koplugin (now in core)
#   restart             restart KOReader and wait until it is back
#   shot <file>         write the device's screen to a PNG on this computer
#   log [lines]         the end of KOReader's crash.log (default 100 lines)
#   status              reachable or not, the installed git-rev, developer mode
#
# Settings, from the environment:
#   KOBO_HOST           the device's address (or pass --host)
#   KOBO_PORT           SSH port (default 2222, KOReader's)
#   KOBO_USER           SSH user (default root)
#   KOBO_KOREADER_DIR   KOReader on the device (default /mnt/onboard/.adds/koreader)
#
# The script uses your own ssh setup and agent. It never reads, prints or copies a
# key. The first connection to a device must be made by hand (ssh -p 2222 root@<host>)
# to accept its host key.
set -euo pipefail

host="${KOBO_HOST:-}"
port="${KOBO_PORT:-2222}"
user="${KOBO_USER:-root}"
koreader_dir="${KOBO_KOREADER_DIR:-/mnt/onboard/.adds/koreader}"
default_base="0fddd7f56"
# Where KOReader's developer mode looks for requests (frontend/ui/developermode.lua).
request_dir="/tmp/koreader-developer-mode"

die() {
    printf 'kobo-dev: %s\n' "$*" >&2
    exit 1
}

usage() {
    sed -n '/^# Usage:/,/^#$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --host)
            [ $# -ge 2 ] || die "--host needs an address"
            host="$2"
            shift 2
            ;;
        --host=*)
            host="${1#--host=}"
            shift
            ;;
        -h | --help)
            usage
            ;;
        *)
            break
            ;;
    esac
done

[ $# -ge 1 ] || usage
command_name="$1"
shift

[ -n "${host}" ] || die "no device: pass --host <address> or set KOBO_HOST"
[[ "${port}" =~ ^[0-9]+$ ]] || die "KOBO_PORT is not a number: ${port}"
[[ "${koreader_dir}" =~ ^[A-Za-z0-9._/-]+$ ]] || die "KOBO_KOREADER_DIR has characters this script does not quote: ${koreader_dir}"

remote() {
    ssh -p "${port}" \
        -o BatchMode=yes \
        -o ConnectTimeout=8 \
        -o ServerAliveInterval=5 \
        -o ServerAliveCountMax=3 \
        "${user}@${host}" "$@"
}

# Fails with a clear message when the device cannot be reached.
need_device() {
    local err
    if ! err="$(remote true 2>&1)"; then
        printf 'kobo-dev: cannot reach %s@%s on port %s over SSH.\n' "${user}" "${host}" "${port}" >&2
        printf '  ssh said: %s\n' "${err}" >&2
        printf '  Is the device awake, on Wi-Fi, with developer mode on (or the SSH server started by hand)?\n' >&2
        exit 2
    fi
}

# Prints the pid of the KOReader that is taking requests, or fails with the reason.
need_requests() {
    local status pid
    status="$(remote "cat ${request_dir}/status 2>/dev/null || true")"
    pid="$(printf '%s\n' "${status}" | sed -n 's/^pid=\([0-9][0-9]*\)$/\1/p')"
    if [ -z "${pid}" ] || ! printf '%s\n' "${status}" | grep -qx 'watching=yes'; then
        die "KOReader is not taking requests: developer mode or its Remote requests switch is off, or KOReader is not running (try: $0 status)"
    fi
    if ! remote "[ -d /proc/${pid} ]"; then
        die "KOReader (pid ${pid}) is not running (try: $0 log)"
    fi
    printf '%s\n' "${pid}"
}

cmd_push() {
    local base="${1:-${default_base}}"
    local root list deleted count bad
    root="$(git rev-parse --show-toplevel)"
    cd "${root}"
    git rev-parse --verify --quiet "${base}^{commit}" >/dev/null ||
        die "base commit ${base} is not in this clone (fetch it from upstream KOReader)"

    list="$(mktemp)"
    deleted="$(mktemp)"
    # shellcheck disable=SC2064
    trap "rm -f '${list}' '${deleted}' '${list}.local' '${list}.remote'" EXIT

    # Committed or not, against the base, plus new files git does not ignore.
    {
        git diff -z --name-only --diff-filter=ACMRT "${base}" -- frontend resources plugins reader.lua
        git ls-files -z --others --exclude-standard -- frontend resources plugins reader.lua
    } | while IFS= read -r -d '' file; do
        # Submodules (resources/fonts) show up as paths; only files are copied.
        if [ -f "${file}" ]; then
            printf '%s\n' "${file}"
        fi
    done | sort -u >"${list}"
    git diff --name-only --diff-filter=D "${base}" -- frontend resources plugins reader.lua |
        grep -v '^plugins/readingbars.koplugin/' >"${deleted}" || true

    count="$(wc -l <"${list}" | tr -d ' ')"
    printf '%s files differ from %s (this checkout: %s)\n' "${count}" "${base}" "$(git rev-parse --short HEAD)"
    need_device

    local tar_flags=()
    if tar --version 2>/dev/null | grep -q bsdtar; then
        # No ._ files, extended attributes or pax headers for busybox tar to trip on.
        tar_flags=(--format=ustar --no-xattrs --no-mac-metadata)
    fi
    if [ "${count}" -gt 0 ]; then
        COPYFILE_DISABLE=1 tar ${tar_flags[@]+"${tar_flags[@]}"} -cf - -T "${list}" |
            remote "cd ${koreader_dir} && rm -rf plugins/readingbars.koplugin && tar -x -o -f - && sync"
    else
        remote "cd ${koreader_dir} && rm -rf plugins/readingbars.koplugin && sync"
    fi

    if [ "${count}" -gt 0 ]; then
        while IFS= read -r file; do
            printf '%s  %s\n' "$(shasum -a 256 "${file}" | cut -d' ' -f1)" "${file}"
        done <"${list}" >"${list}.local"
        # shellcheck disable=SC2016
        remote "cd ${koreader_dir} && while IFS= read -r f; do sha256sum \"\$f\" || echo \"missing  \$f\"; done" \
            <"${list}" >"${list}.remote"
        bad="$(diff <(sort "${list}.local") <(sort "${list}.remote") | sed -n 's/^< [0-9a-f]*  //p' || true)"
        if [ -n "${bad}" ]; then
            printf 'kobo-dev: these files did not arrive intact:\n%s\n' "${bad}" >&2
            exit 1
        fi
        printf 'All %s files match by checksum.\n' "${count}"
    fi
    if [ -s "${deleted}" ]; then
        printf 'Deleted here since %s but left on the device (usually harmless):\n' "${base}"
        sed 's/^/  /' "${deleted}"
    fi
    printf 'Restart KOReader to load them: %s restart\n' "$0"
}

cmd_restart() {
    need_device
    local old new status tries
    old="$(need_requests)"
    remote "touch ${request_dir}/restart"
    printf 'Asked KOReader (pid %s) to restart; waiting' "${old}"
    tries=0
    while [ "${tries}" -lt 45 ]; do
        sleep 2
        tries=$((tries + 1))
        printf '.'
        status="$(remote "cat ${request_dir}/status 2>/dev/null" 2>/dev/null || true)"
        new="$(printf '%s\n' "${status}" | sed -n 's/^pid=\([0-9][0-9]*\)$/\1/p')"
        if [ -n "${new}" ] && [ "${new}" != "${old}" ] && printf '%s\n' "${status}" | grep -qx 'watching=yes'; then
            printf '\nKOReader is back (pid %s), and SSH still answers.\n' "${new}"
            return 0
        fi
    done
    printf '\n' >&2
    # Do not leave a request behind for a later run to find.
    remote "rm -f ${request_dir}/restart" 2>/dev/null || true
    die "KOReader did not come back taking requests within 90 seconds (try: $0 log)"
}

cmd_shot() {
    local out="${1:-}"
    [ -n "${out}" ] || die "shot needs a file to write, like screen.png"
    need_device
    need_requests >/dev/null
    # shellcheck disable=SC2016
    remote "rm -f ${request_dir}/screen.png && touch ${request_dir}/shot && i=0 && while [ ! -f ${request_dir}/screen.png ]; do i=\$((i + 1)); if [ \$i -gt 15 ]; then rm -f ${request_dir}/shot; exit 3; fi; sleep 1; done" ||
        die "KOReader did not write the screen within 15 seconds (try: $0 log)"
    local tmp="${out}.part"
    remote "cat ${request_dir}/screen.png" >"${tmp}"
    if [ "$(dd if="${tmp}" bs=1 skip=1 count=3 2>/dev/null)" != "PNG" ]; then
        rm -f "${tmp}"
        die "what came back is not a PNG"
    fi
    mv "${tmp}" "${out}"
    printf 'Wrote %s\n' "${out}"
}

cmd_log() {
    local lines="${1:-100}"
    [[ "${lines}" =~ ^[0-9]+$ ]] || die "log takes a number of lines"
    need_device
    remote "tail -n ${lines} ${koreader_dir}/crash.log"
}

cmd_status() {
    local err
    if ! err="$(remote true 2>&1)"; then
        printf 'Device:          %s@%s:%s unreachable\n' "${user}" "${host}" "${port}"
        printf '  ssh said: %s\n' "${err}"
        exit 2
    fi
    printf 'Device:          %s@%s:%s reachable\n' "${user}" "${host}" "${port}"
    # One call: the installed build, the saved switch, the running state, the power.
    # shellcheck disable=SC2016
    remote "cd ${koreader_dir} || exit 1
        printf 'Installed build: %s\n' \"\$(cat git-rev 2>/dev/null || echo unknown)\"
        if grep -q '\[\"developer_mode\"\] = true' settings.reader.lua 2>/dev/null; then
            echo 'Developer mode:  on in the settings file'
        else
            echo 'Developer mode:  off in the settings file (it is written when KOReader exits or the switch is used)'
        fi
        pid=\$(sed -n 's/^pid=\([0-9][0-9]*\)\$/\1/p' ${request_dir}/status 2>/dev/null)
        if [ -n \"\$pid\" ] && [ -d /proc/\$pid ] && grep -qx 'watching=yes' ${request_dir}/status; then
            echo \"Requests:        taken (KOReader pid \$pid): restart and shot work\"
        else
            echo 'Requests:        not taken (developer mode or Remote requests off, or KOReader not running)'
        fi
        for s in /sys/class/power_supply/*/status; do
            [ -f \"\$s\" ] && printf 'Power:           %s (%s)\n' \"\$(cat \"\$s\")\" \"\$(basename \"\$(dirname \"\$s\")\")\"
        done; true"
}

case "${command_name}" in
    push)
        cmd_push "$@"
        ;;
    restart)
        cmd_restart
        ;;
    shot)
        cmd_shot "$@"
        ;;
    log)
        cmd_log "$@"
        ;;
    status)
        cmd_status
        ;;
    *)
        usage
        ;;
esac
