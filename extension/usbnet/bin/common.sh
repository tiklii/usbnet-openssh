#!/bin/sh
#
# Shared paths, logging, and helpers for usbnet-openssh.
# Replaces the legacy ~920-line libkh5 with only what we actually use.
#

[ -f "/etc/upstart/functions" ] && . /etc/upstart/functions

USBNET_BASEDIR="/mnt/base-us/usbnet"
USBNET_BINDIR="${USBNET_BASEDIR}/bin"
USBNET_IFCONFIG="${USBNET_BASEDIR}/etc/config"

SSH_DAEMON="${USBNET_BASEDIR}/sbin/sshd"
SSH_CONFIG="${USBNET_BASEDIR}/etc/ssh/sshd_config"
SSH_PID="${USBNET_BASEDIR}/run/sshd.pid"
SSH_DAEMON_OPTS="-f ${SSH_CONFIG} -o PidFile=${SSH_PID}"

# Detect Oasis 2/3 and Paperwhite 6 (require being plugged in when switching USBNet -> USBMS/MTP)
IS_KOA2="false"
IS_KOA3="false"
IS_PW6="false"
NEEDS_PLUGGED_FOR_USBMS="false"
case "$(cut -c4-6 /proc/usid 2>/dev/null)" in
    0LM|0LN|0LP|0LQ|0P1|0P2|0P6|0P7|0P8|0S1|0S2|0S3|0S4|0S7|0SA)
        IS_KOA2="true"
        NEEDS_PLUGGED_FOR_USBMS="true"
        ;;
    11L|0WQ|0WP|0WN|0WM|0WL)
        IS_KOA3="true"
        NEEDS_PLUGGED_FOR_USBMS="true"
        ;;
    33W|33X|346|349|3H3|3H5|3H8|3HA|3J5|3JS)
        IS_PW6="true"
        NEEDS_PLUGGED_FOR_USBMS="true"
        ;;
esac

# Returns 0 if connected to a USB host, 1 otherwise.
is_usb_connected() {
    if [ -d "/etc/kdb" ] ; then
        local sys_conn
        sys_conn=$(kdb get system/driver/usb/SYS_CONNECTED 2>/dev/null)
        if [ -n "${sys_conn}" ] && [ -f "${sys_conn}" ] ; then
            [ "$(cat "${sys_conn}" 2>/dev/null)" = "1" ]
            return $?
        fi
    fi

    # Modern kernels (e.g. PW6 / mtu3) lack .../connected and expose /sys/class/udc/*/state
    local s
    for s in /sys/class/udc/*/state ; do
        [ -f "${s}" ] || continue
        [ "$(cat "${s}" 2>/dev/null)" = "configured" ] && return 0
    done

    [ "$(cat /sys/devices/platform/charger/charging 2>/dev/null)" = "1" ]
}

# Returns 0 if a USB cable is attached even before reaching 'configured' state.
# Used for the PW6 ON-while-plugged guard so we don't race mtpgadget mid-enumeration.
is_usb_attached() {
    is_usb_connected && return 0
    local s st
    for s in /sys/class/udc/*/state ; do
        [ -f "${s}" ] || continue
        st=$(cat "${s}" 2>/dev/null)
        [ -n "${st}" ] && [ "${st}" != "not attached" ] && return 0
    done
    return 1
}

# Prefer FBInk if installed somewhere standard; fall back to built-in eips
FBINK_BIN=""
for _d in linkss linkfonts libkh usbnet ; do
    if [ -x "/mnt/us/${_d}/bin/fbink" ] ; then
        FBINK_BIN="/mnt/us/${_d}/bin/fbink"
        break
    fi
done

is_sshd_running() {
    [ -f "${SSH_PID}" ] || return 1
    local pid
    pid=$(cat "${SSH_PID}" 2>/dev/null)
    [ -n "${pid}" ] && ps -fp "${pid}" 2>/dev/null | grep -q "sshd"
}

# Log to /var/log/messages (via f_log) and optionally print to the e-ink screen.
# Args: <message> <level: I|W|E> [mode: v|q|a] [screen_message]
kh_msg() {
    local msg="$1"
    local lvl="${2:-I}"
    local mode="${3:-a}"
    local screen_msg="${4:-$msg}"

    if command -v f_log >/dev/null 2>&1 ; then
        f_log "${lvl}" "${KH_HACKNAME:-usbnet}" kh_msg "" "${msg}"
        # Also mirror to stderr in quiet-screen mode (KOReader / boot logs)
        [ "${USBNET_QUIET_SCREEN:-0}" = "1" ] && echo "[${lvl}] ${msg}" >&2
    else
        echo "[${lvl}] ${msg}" >&2
    fi

    local show="false"
    case "${mode}" in
        v|V) show="true" ;;
        q|Q) show="false" ;;
        *)   [ -f "${USBNET_BASEDIR}/verbose" ] && show="true" ;;
    esac

    if [ "${show}" = "true" ] && [ "${USBNET_QUIET_SCREEN:-0}" != "1" ] ; then
        local out="${screen_msg}"
        [ "${lvl}" != "I" ] && out="[${lvl}] ${screen_msg}"
        if [ -n "${FBINK_BIN}" ] ; then
            "${FBINK_BIN}" -qpmL -y -4 " " >/dev/null 2>&1
            "${FBINK_BIN}" -qpm -y -4 "${out}" >/dev/null 2>&1
        elif command -v eips >/dev/null 2>&1 ; then
            eips 0 38 " ${out} " >/dev/null 2>&1
        fi
    fi
}

# Display multiple lines on screen with an empty row between each line for readability.
# Also logs each line via f_log.
kh_msg_lines() {
    local count="$#"
    [ "${count}" -eq 0 ] && return 0

    local line
    for line in "$@" ; do
        if command -v f_log >/dev/null 2>&1 ; then
            f_log I "${KH_HACKNAME:-usbnet}" kh_msg "" "${line}"
        else
            echo "[I] ${line}" >&2
        fi
    done

    [ "${USBNET_QUIET_SCREEN:-0}" = "1" ] && return 0

    if [ -n "${FBINK_BIN}" ] ; then
        # Place lines bottom-up starting at row -5 with 2-row step (1 blank row between lines).
        # Clear full width using -pmL (col=0, MAXCOLS), then print left-aligned at -x 4 (no -m/-p).
        local row=$(( -5 - (count - 1) * 2 ))
        local clear_row=$(( row - 1 ))
        while [ "${clear_row}" -le -4 ] ; do
            "${FBINK_BIN}" -qpmL -y "${clear_row}" " " >/dev/null 2>&1
            clear_row=$(( clear_row + 1 ))
        done
        for line in "$@" ; do
            "${FBINK_BIN}" -q -x 4 -y "${row}" "${line}" >/dev/null 2>&1
            row=$(( row + 2 ))
        done
    elif command -v eips >/dev/null 2>&1 ; then
        local row=$(( 35 - (count - 1) * 2 ))
        for line in "$@" ; do
            eips 2 "${row}" "${line}" >/dev/null 2>&1
            row=$(( row + 2 ))
        done
    fi
}
