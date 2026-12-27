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

# Detect Oasis 2 & 3 (require staying plugged in when switching USBNet -> USBMS)
IS_KOA2="false"
IS_KOA3="false"
case "$(cut -c4-6 /proc/usid 2>/dev/null)" in
    0LM|0LN|0LP|0LQ|0P1|0P2|0P6|0P7|0P8|0S1|0S2|0S3|0S4|0S7|0SA)
        IS_KOA2="true"
        ;;
    11L|0WQ|0WP|0WN|0WM|0WL)
        IS_KOA3="true"
        ;;
esac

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
