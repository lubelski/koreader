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
#   wake                wake the device, as the power button does, and wait until
#                       it says it is awake
#   sleep [--allow-real-sleep]
#                       put the device to sleep, as the power button does. Only
#                       where it stays reachable asleep (on the charger, on an MTK
#                       Kobo such as the Clara BW, with Keep awake on), unless
#                       --allow-real-sleep: then only the power button wakes it
#   log [lines]         the end of KOReader's crash.log (default 100 lines)
#   refreshes [n]       the last n refreshes KOReader sent to the screen (default
#                       40, at most 200 are kept), oldest first, one line each: the
#                       Menu drawing trial's record, kept while developer mode is on
#   status              reachable or not, the installed git-rev, developer mode,
#                       awake or asleep, and whether a sleep keeps it reachable
#
# Asleep on battery, a device cannot be reached at all. Asleep on the charger, an MTK
# Kobo keeps KOReader running, and developer mode brings its Wi-Fi back (expect about
# half a minute), so SSH, status, log and wake work.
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

# The status file KOReader's developer mode writes, or nothing if it cannot be read.
read_status() {
    remote "cat ${request_dir}/status 2>/dev/null" 2>/dev/null || true
}

# The value of one name=value line of a status text: status_field <text> <name>.
status_field() {
    printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -n 1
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

cmd_wake() {
    local status asleep deadline
    if ! remote true >/dev/null 2>&1; then
        die "cannot reach ${user}@${host}:${port}. Asleep on battery, only the power button wakes it; on the charger, Keep awake keeps an MTK Kobo reachable (try: $0 status)"
    fi
    need_requests >/dev/null
    status="$(read_status)"
    asleep="$(status_field "${status}" asleep)"
    [ -n "${asleep}" ] || die "this KOReader does not report whether it is asleep: push this checkout and restart it first"
    if [ "${asleep}" = "no" ]; then
        printf 'The device is already awake.\n'
        return 0
    fi
    remote "touch ${request_dir}/wake"
    printf 'Asked KOReader to wake the device; waiting'
    deadline=$((SECONDS + 30))
    while [ "${SECONDS}" -lt "${deadline}" ]; do
        sleep 1
        printf '.'
        status="$(read_status)"
        if [ "$(status_field "${status}" asleep)" = "no" ]; then
            printf '\nThe device is awake.\n'
            return 0
        fi
    done
    printf '\n' >&2
    # Do not leave a request behind for a later run to find.
    remote "rm -f ${request_dir}/wake" 2>/dev/null || true
    die "the device did not say it is awake within 30 seconds (a closed sleep cover keeps it asleep, as with the power button; try: $0 log)"
}

cmd_sleep() {
    local allow="no" status asleep remote_wake deadline
    while [ $# -gt 0 ]; do
        case "$1" in
            --allow-real-sleep)
                allow="yes"
                shift
                ;;
            *)
                die "sleep takes only --allow-real-sleep"
                ;;
        esac
    done
    need_device
    need_requests >/dev/null
    status="$(read_status)"
    asleep="$(status_field "${status}" asleep)"
    remote_wake="$(status_field "${status}" remote_wake)"
    [ -n "${asleep}" ] || die "this KOReader does not report whether it is asleep: push this checkout and restart it first"
    if [ "${asleep}" = "yes" ]; then
        printf 'The device is already asleep.\n'
        return 0
    fi
    if [ "${remote_wake}" != "yes" ] && [ "${allow}" != "yes" ]; then
        die "not putting the device to sleep: asleep it could not be reached, and only the power button would wake it. It stays reachable only on the charger, on an MTK Kobo, with Keep awake on. To sleep it anyway: $0 sleep --allow-real-sleep"
    fi
    remote "touch ${request_dir}/sleep"
    if [ "${remote_wake}" != "yes" ]; then
        printf 'Asked KOReader to put the device to sleep. It will not answer until woken with the power button.\n'
        return 0
    fi
    # The sleep turns Wi-Fi off; developer mode brings it back a few seconds later.
    printf 'Asked KOReader to put the device to sleep; Wi-Fi drops and comes back; waiting'
    deadline=$((SECONDS + 90))
    while [ "${SECONDS}" -lt "${deadline}" ]; do
        sleep 3
        printf '.'
        status="$(read_status)"
        if [ "$(status_field "${status}" asleep)" = "yes" ]; then
            printf '\nThe device is asleep and still answers over SSH. Wake it with: %s wake\n' "$0"
            return 0
        fi
    done
    printf '\n' >&2
    remote "rm -f ${request_dir}/sleep" 2>/dev/null || true
    die "the device did not answer as asleep within 90 seconds: it may be asleep with Wi-Fi still down, or awake (try: $0 status)"
}

cmd_refreshes() {
    local count="${1:-40}"
    [[ "${count}" =~ ^[0-9]+$ ]] || die "refreshes takes a number of lines"
    need_device
    need_requests >/dev/null
    # shellcheck disable=SC2016
    remote "rm -f ${request_dir}/refreshes.txt && touch ${request_dir}/refreshes && i=0 && while [ ! -f ${request_dir}/refreshes.txt ]; do i=\$((i + 1)); if [ \$i -gt 15 ]; then rm -f ${request_dir}/refreshes; exit 3; fi; sleep 1; done" ||
        die "KOReader did not write the record within 15 seconds: a build without it? (try: $0 log)"
    printf '# time, ms since the one before, mode, rectangle given to the driver code, how long the call took\n'
    printf '# | the waveform asked for | what the panel driver was sent: waveform, update mode, flags, dither, rectangle (panel orientation), marker\n'
    printf '# | the Menu drawing way saved, and the way of a menu open then (nodither: its Dither menus was off)\n'
    remote "tail -n ${count} ${request_dir}/refreshes.txt"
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
            echo \"Requests:        taken (KOReader pid \$pid): restart, shot, wake and sleep work\"
            case \"\$(sed -n 's/^asleep=//p' ${request_dir}/status)\" in
                yes) echo 'State:           asleep' ;;
                no) echo 'State:           awake' ;;
                *) echo 'State:           not reported by this build' ;;
            esac
            if grep -qx 'remote_wake=yes' ${request_dir}/status; then
                echo 'Remote wake:     yes (asleep, it stays reachable: on the charger, with Keep awake)'
            else
                echo 'Remote wake:     no (a sleep now is real: only the power button wakes it)'
            fi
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
    wake)
        cmd_wake
        ;;
    sleep)
        cmd_sleep "$@"
        ;;
    log)
        cmd_log "$@"
        ;;
    refreshes)
        cmd_refreshes "$@"
        ;;
    status)
        cmd_status
        ;;
    *)
        usage
        ;;
esac
