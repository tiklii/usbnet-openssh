#!/bin/sh
#
# Remove /etc/upstart/usbnet-openssh.conf so USBNetwork and OpenSSH no longer start on boot.
# Uses a trap to ensure / is always remounted read-only on exit.
#

DEST="/etc/upstart/usbnet-openssh.conf"

if [ "$(id -u)" -ne 0 ] ; then
    echo "error: must run as root" >&2
    exit 1
fi

if [ ! -f "${DEST}" ] ; then
    echo "Start on boot is already DISABLED"
    exit 0
fi

trap 'mntroot ro >/dev/null 2>&1 || true' EXIT INT TERM

if ! mntroot rw >/dev/null 2>&1 ; then
    echo "error: failed to remount / read-write" >&2
    exit 1
fi

rm -f "${DEST}" || exit 1

echo "Start on boot DISABLED (removed ${DEST})"
exit 0
