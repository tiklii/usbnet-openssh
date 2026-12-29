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

	local boot_state="OFF"
	[ -f /etc/upstart/usbnet-openssh.conf ] && boot_state="ON"

	if [ -e /sys/class/net/usb0 ] ; then
		local usb_ip
		usb_ip=$(ifconfig usb0 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
		local ip_line="       USB IP: ${usb_ip:-none}"
		if [ -n "${usb_ip}" ] && [ "${usb_ip}" != "${cfg_ip}" ] ; then
			kh_msg_lines \
				"       USBNet: ON" \
				"${ip_line} (config: ${cfg_ip})" \
				"  (Is another USBNet tool running?)" \
				"         SSHD: ${sshd_state} (port ${port})" \
				"SSH over WiFi: ${wifi_state}" \
				"Start on boot: ${boot_state}"
		else
			kh_msg_lines \
				"       USBNet: ON" \
				"${ip_line}" \
				"         SSHD: ${sshd_state} (port ${port})" \
				"SSH over WiFi: ${wifi_state}" \
				"Start on boot: ${boot_state}"
		fi
	else
		kh_msg_lines \
			"       USBNet: OFF (USBMS/MTP)" \
			"         SSHD: ${sshd_state} (port ${port})" \
			"SSH over WiFi: ${wifi_state}" \
			"Start on boot: ${boot_state}"
	fi
}

toggle_boot()
{
	local confirm="/tmp/usbnet-boot-confirm"
	if [ -f /etc/upstart/usbnet-openssh.conf ] ; then
		# Require a second tap within 15s to prevent accidentally losing boot-loop SSH
		local now ts
		now=$(date +%s)
		ts=$(cat "${confirm}" 2>/dev/null || echo 0)
		case "${ts}" in
			''|*[!0-9]*) ts=0 ;;
		esac
		if [ $((now - ts)) -gt 15 ] ; then
			echo "${now}" > "${confirm}"
			kh_msg "tap again to disable Start on boot (loses boot-loop SSH)" W v "Tap again to disable Start on boot"
			return 0
		fi
		rm -f "${confirm}"
		if sh "${USBNET_BASEDIR}/boot/disable-boot.sh" ; then
			kh_msg "Start on boot is now OFF" I v
		else
			kh_msg "Failed to disable Start on boot" E v
		fi
	else
		rm -f "${confirm}"
		if sh "${USBNET_BASEDIR}/boot/enable-boot.sh" ; then
			kh_msg "Start on boot is now ON" I v
		else
			kh_msg "Failed to enable Start on boot" E v
		fi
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
	toggle_sshd|toggle_usbnet|usbnet_status|toggle_wifi|toggle_boot|show_version)
		"${1}"
		;;
	*)
		kh_msg "invalid action (${1})" W v "invalid action"
		;;
esac
