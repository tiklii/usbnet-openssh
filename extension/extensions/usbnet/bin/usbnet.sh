#!/bin/sh
#
# KUAL menu actions for USBNet (OpenSSH)
#

KH_HACKNAME="usbnet"
_COMMON="/mnt/base-us/${KH_HACKNAME}/bin/common.sh"

if [ -f "${_COMMON}" ] ; then
	. "${_COMMON}"
else
	[ -f "/etc/upstart/functions" ] && . /etc/upstart/functions
	command -v f_log >/dev/null 2>&1 && f_log W usbnet kual "" "couldn't source common.sh from '${_COMMON}'"
	exit 0
fi

if [ "$(id -u)" -ne 0 ] ; then
	kh_msg "unprivileged user, aborting" E v
	exit 1
fi

edit_hack_config()
{
	cfg="${USBNET_IFCONFIG}"
	if [ ! -f "${cfg}" ] && [ -f "${cfg}.default" ] ; then
		cp "${cfg}.default" "${cfg}"
	fi
	switch="${1}"
	value="${2}"

	if ! grep -q "^${switch}=" "${cfg}" ; then
		kh_msg "invalid config switch (${switch})" W v "invalid config switch"
		return 1
	fi

	sed -r -e "s/^(${switch})=[\"'][^\"']*[\"']$/\1=\"${value}\"/" -i "${cfg}"
}

toggle_sshd()
{
	sh "${USBNET_BINDIR}/usbnetwork" sshd-toggle
}

toggle_usbnet()
{
	# Turning ON on PW6 must be unplugged (mtpgadget holds the USB controller while plugged in).
	# Turning OFF for KOA2/KOA3/PW6 is enforced in bin/usbnetwork.
	# Other models are left unguarded until tested (older USBMS models prefer unplugged; newer MTP models may match PW6).
	if [ ! -e /sys/class/net/usb0 ] && [ "${IS_PW6}" = "true" ] && is_usb_connected ; then
		kh_msg "unplug your kindle before turning on usbnet" W v "unplug kindle first"
		return 1
	fi
	kh_msg "Toggle USBNetwork" I a
	sh "${USBNET_BINDIR}/usbnetwork" usbnet-toggle
}

usbnet_status()
{
	local wifi_state="ON"
	local port="2224"
	local cfg_ip="192.168.15.244"
	if [ -f "${USBNET_IFCONFIG}" ] ; then
		. "${USBNET_IFCONFIG}"
		if [ "${USE_WIFI}" = "false" ] ; then
			wifi_state="OFF"
		fi
		[ -n "${PORT}" ] && port="${PORT}"
		[ -n "${KINDLE_IP}" ] && cfg_ip="${KINDLE_IP}"
	fi

	local sshd_state="DOWN"
	is_sshd_running && sshd_state="UP"

	if [ -e /sys/class/net/usb0 ] ; then
		local usb_ip
		usb_ip=$(ifconfig usb0 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
		local ip_line="       USB IP: ${usb_ip:-none}"
		if [ -n "${usb_ip}" ] && [ "${usb_ip}" != "${cfg_ip}" ] ; then
			ip_line="${ip_line} (config: ${cfg_ip})"
		fi
		kh_msg_lines \
			"       USBNet: ON" \
			"${ip_line}" \
			"         SSHD: ${sshd_state} (port ${port})" \
			"SSH over WiFi: ${wifi_state}"
	else
		kh_msg_lines \
			"       USBNet: OFF (USBMS/MTP)" \
			"         SSHD: ${sshd_state} (port ${port})" \
			"SSH over WiFi: ${wifi_state}"
	fi
}

toggle_wifi()
{
	if is_sshd_running ; then
		kh_msg "stop sshd before changing WiFi setting" W v
		return 1
	fi

	local current="true"
	if [ -f "${USBNET_IFCONFIG}" ] ; then
		. "${USBNET_IFCONFIG}"
		[ "${USE_WIFI}" = "false" ] && current="false"
	fi

	if [ "${current}" = "true" ] ; then
		edit_hack_config "USE_WIFI" "false" && kh_msg "SSH over WiFi is now OFF" I v
	else
		edit_hack_config "USE_WIFI" "true" && kh_msg "SSH over WiFi is now ON" I v
	fi
}

show_version()
{
	if [ -f "${USBNET_BASEDIR}/etc/VERSION" ] ; then
		kh_msg "$(cat "${USBNET_BASEDIR}/etc/VERSION")" I v
	else
		kh_msg "No version file" W v
	fi
}

case "${1}" in
	toggle_sshd|toggle_usbnet|usbnet_status|toggle_wifi|show_version)
		"${1}"
		;;
	*)
		kh_msg "invalid action (${1})" W v "invalid action"
		;;
esac
