#!/bin/sh
#
# Install /etc/upstart/usbnet-openssh.conf so USBNetwork and OpenSSH start on boot.
# Uses a trap to ensure / is always remounted read-only on exit.
#

BASE="/mnt/base-us/usbnet"
SRC="${BASE}/boot/usbnet-openssh.conf"
DEST="/etc/upstart/usbnet-openssh.conf"

if [ "$(id -u)" -ne 0 ] ; then
    echo "error: must run as root" >&2
    exit 1
fi

if [ ! -f "${SRC}" ] ; then
    echo "error: ${SRC} not found" >&2
    exit 1
fi

trap 'mntroot ro >/dev/null 2>&1 || true' EXIT INT TERM

if ! mntroot rw >/dev/null 2>&1 ; then
    echo "error: failed to remount / read-write" >&2
    exit 1
fi

cp -f "${SRC}" "${DEST}" || exit 1
chmod 644 "${DEST}" || exit 1
rm -f "${BASE}/DISABLE_AUTOSTART_USBNET"

echo "Start on boot ENABLED (${DEST})"
exit 0
