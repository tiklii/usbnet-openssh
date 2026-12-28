# usbnet-openssh

Minimal OpenSSH-based USBNet setup for Kindle with key-only authentication, loosely based on [kindle-usbnetlite](https://github.com/notmarek/kindle-usbnetlite).

- Static **OpenSSL 3.5.10 (LTS)** + static **OpenSSH 10.6p2** (musl, server-only)
- Single drag-and-drop **`out/usbnet-openssh-<version>.zip`**
- Lives at `/mnt/base-us/usbnet` on port **`2224`**
- Independent **SSHD** and **USBNetwork** toggles in KUAL and KOReader

## Compatibility

> **Only tested on:** **Kindle Paperwhite 6 (PW6, `33X`)** running firmware **`5.17.1.0.4`** (`hf` / `kindlehf`).

- **May work on (untested):** Other **ARMv7 Kindles**, including both **`hf`** and **`sf`** (`kindlesf`) firmware (e.g. K5/Touch, PW1–PW5, KT2–KT6, Voyage, Oasis 1–3, Scribe, Colorsoft). The OpenSSH/OpenSSL binaries are statically linked with musl, so they don't depend on the OS userspace float ABI — only on the CPU having VFP hardware.
- **Not supported by this build:** Pre-ARMv7 Kindles (K2, K3, K4, DX), which would require a separate soft-float (`armv5-eabi--musl`) build.
- **USBNet toggling caveat:** Plug/unplug behavior differs between older USBMS and newer MTP Kindles (see [KUAL menu](#2-kual-menu) and [Troubleshooting](#5-troubleshooting)).
- **No boot integration in `1.x`:** Current `1.x` versions do not install anything into Upstart or `/`, so there is minimal chance of boot-looping or bricking your device (boot integration may be added in `2.x`).

## 1. Install

1. Plug your Kindle into your PC (normal USB/MTP mode).
2. Extract **`out/usbnet-openssh-<version>.zip`** directly to the **root of your Kindle drive** (at `/mnt/base-us/`). You should end up with:
   - `usbnet/`
   - `extensions/usbnet/` *(KUAL extension)*
   - `koreader/plugins/usbnetopenssh.koplugin/` *(KOReader plugin — harmless if you don't use KOReader)*
3. Create `usbnet/etc/ssh/authorized_keys` and paste your SSH public key into it (one key per line).
   - *Password login is disabled — keys only.*
   - *If skipped or empty, first run creates a placeholder `authorized_keys` and refuses to start SSHD until you add a key.*
4. Eject and unplug your Kindle.
5. Open **KUAL → USBNet (OpenSSH) → `* Toggle SSHD *`**.
   - First run automatically creates `/var/empty`, `usbnet/run/`, copies `config.default` → `config`, creates `authorized_keys` if missing, and generates an ed25519 host key.

*Already have another SSH session to the Kindle? Append your key directly from your PC:*
```bash
cat ~/.ssh/id_ed25519.pub | ssh root@<kindle-ip> 'mkdir -p /mnt/base-us/usbnet/etc/ssh && cat >> /mnt/base-us/usbnet/etc/ssh/authorized_keys'
```

**Upgrade:** Stop `SSHD` (and switch back to USBMS/MTP if USBNet is on), then extract the new zip over the root of your Kindle drive. `etc/config`, `etc/ssh/authorized_keys`, and your host key are **not** in the zip, so they are preserved.

**Uninstall:** Delete `usbnet/`, `extensions/usbnet/`, and `koreader/plugins/usbnetopenssh.koplugin/` from your Kindle drive.

## 2. KUAL menu

Open **KUAL → USBNet (OpenSSH)**:

- **`Show current version`** — prints `/mnt/base-us/usbnet/etc/VERSION`
- **`* Toggle USBNetwork *`** — switches USB gadget between USBNet (`usb0`) and USBMS/MTP.
  - **PW6:** must be **unplugged** to turn ON (`mtpgadget` holds the USB controller while plugged in) and **plugged into a PC** to turn OFF (avoids a kernel/driver reboot).
  - **Oasis 2/3:** must be **plugged into a PC** to turn OFF (avoids a known kernel/driver reboot).
  - **Other untested models:** no forced guard (on older USBMS Kindles, unplugging before toggling is generally safer; newer MTP Kindles may behave like PW6).
- **`* Toggle SSHD *`** — starts or stops OpenSSH and manages the `wlan0` `iptables` rule (does **not** touch `volumd` or USB mode)
- **`* Toggle SSH over WiFi *`** — flips `USE_WIFI` in `etc/config` (requires SSHD stopped)
- **`Status`** — prints USB mode, live USB IP (when on), SSHD state, port, and WiFi setting

> **USBMS vs. MTP note:** On **MTP** Kindles (e.g. PW6), `/mnt/base-us` stays mounted while plugged into a PC, so `Toggle SSHD` over WiFi works alongside MTP. On older **USBMS** Kindles, plugging into a PC unmounts `/mnt/base-us` while exported — running `sshd` from `/mnt/base-us` is fine while unplugged, but new SSH logins fail while the PC owns the storage (switch to USBNet first if you need USB access).

> **USB-only mode (`USE_WIFI="false"`):** `sshd` binds strictly to `KINDLE_IP` (`usb0`). Turn on USBNetwork before starting SSHD; turning USBNetwork off automatically stops SSHD.

## 3. KOReader plugin

Included in the zip (installed to `koreader/plugins/usbnetopenssh.koplugin/`). Useful if you run KOReader in no-framework mode and don't want to exit to KUAL.

Restart KOReader, then open **Settings → Network → USBNet (OpenSSH)** (live checkmarks for `OpenSSH server`, `USBNetwork`, and `SSH over WiFi`, plus `Status`, `SSH public key path`, `Version`, and gesture actions via Dispatcher). It calls `/mnt/base-us/usbnet/bin/usbnetwork` directly and works even without KUAL installed.

## 4. Connect

### Over WiFi (default: `USE_WIFI="true"`)
```bash
ssh -p 2224 root@<kindle-wifi-ip>
sftp -P 2224 root@<kindle-wifi-ip>
```
*(Kindle's firewall only filters `wlan0`, which `Toggle SSHD` opens/closes automatically. `usb0` is unfiltered.)*

### Over USB cable
Turn on **Toggle USBNetwork** and **Toggle SSHD**. The Kindle has **no DHCP server** on `usb0`, so set the PC's new USB Ethernet / RNDIS interface to a static IP in `192.168.15.x` (no gateway, no DNS):

- **Linux — find the new interface name first** (after plugging in, look for a newly added `usb0`, `enp...`, or `enx...` entry):
  ```bash
  ip link
  # or with NetworkManager: nmcli device status
  ```
  Replace `<iface>` below with that interface name (e.g. `enp0s20f0u2` or `usb0`).
- **Linux (temporary):**
  ```bash
  sudo ip addr add 192.168.15.201/24 dev <iface>
  sudo ip link set <iface> up
  ```
- **Linux (persistent, NetworkManager):**
  ```bash
  nmcli connection add type ethernet ifname <iface> con-name kindle-usb \
      ipv4.method manual ipv4.addresses 192.168.15.201/24 ipv4.never-default yes
  ```
  *(`ifname` is NetworkManager's flag for that interface name.)*
- **Windows / macOS:** IPv4 Manual, IP `192.168.15.201`, Netmask `255.255.255.0`, Gateway/DNS blank.

```bash
ssh -p 2224 root@192.168.15.244
sftp -P 2224 root@192.168.15.244
```

> **Multiple Kindles:**
> - **One at a time:** You can leave both at `192.168.15.244`, or change just the last octet (e.g. `.244` / `.245`) to avoid SSH `known_hosts` clashes.
> - **Plugged in simultaneously:** Give each Kindle a different `/24` subnet in `usbnet/etc/config` and a matching PC-side IP (e.g. `192.168.15.244` ↔ PC `192.168.15.201/24`, `192.168.16.244` ↔ PC `192.168.16.201/24`), so both USB links don't conflict on the same `192.168.15.0/24` route.

## 5. Troubleshooting

- **`No SSH key in authorized_keys`:** Add at least one non-comment line (your `.pub` key) to `/mnt/base-us/usbnet/etc/ssh/authorized_keys` and tap `* Toggle SSHD *` again.
- **`Permission denied (publickey)`:** Confirm the key in `authorized_keys` matches the private key your PC is sending (`ssh -i ~/.ssh/<key> -p 2224 root@<kindle-ip>`).
- **`Connection refused`:** Run `Status` in KUAL to verify `SSHD UP`. Turning on USBNetwork alone does not start SSHD.
- **`Turn on USBNet or SSH over WiFi first`:** `USE_WIFI="false"` binds `sshd` strictly to `KINDLE_IP` (`usb0`), so USBNetwork must be on first.
- **Kindle reboots when turning USBNetwork off after unplugging:** Confirmed on **PW6** (`33X`) and known on **Oasis 2/3** — calling `volumd useUsbForNetwork 0` after the cable has been enumerated and unplugged triggers a kernel/driver reboot. Guards are enforced for Oasis 2/3 and all known PW6 codes (`33W`, `33X`, `346`, `349`, `3H3`, `3H5`, `3H8`, `3HA`, `3J5`, `3JS`). Other models are currently unguarded — if yours reboots when turning USBNetwork off unplugged, plug it into a PC before turning off. *(Check your code with `cut -c4-6 /proc/usid` or chars 4–6 of Settings → Device Info → Serial Number.)*
- **Logs:** Actions triggered from KOReader log to `/tmp/usbnet-openssh.log` (in RAM, capped at 100 KB, cleared on reboot). All actions also log to `/var/log/messages` (`grep -i usbnet /var/log/messages | tail -n 30`).

## 6. What happens on reboot?

Nothing is installed in `/` or Upstart in `1.x` (boot integration may be added in `2.x`):
- Kindle boots cleanly into normal USBMS/MTP mode with `sshd` stopped and temporary `iptables` rules cleared.
- `/var/empty` (tmpfs) disappears and is recreated automatically on the next `Toggle SSHD`.
- All files under `usbnet/` and `extensions/usbnet/` persist; any stale `run/sshd.pid` is cleaned up automatically.

## 7. Build from source

**Prerequisites:**
- [Bootlin `armv7-eabihf--musl`](https://toolchains.bootlin.com/) extracted at `~/toolchains/armv7-eabihf--musl` or `/opt/toolchains/armv7-eabihf--musl`
- Host tools: `bash`, `curl`, `tar`, `make`, `perl`, `file`, `zip`
- **NixOS:** run inside `nix-shell` (uses [shell.nix](shell.nix) for an FHS environment with no global config changes)

```bash
./build.sh openssl   # static OpenSSL 3.5.10 into deps/openssl/
./build.sh openssh   # static OpenSSH 10.6p2 into out/usbnet/
./build.sh package   # creates out/usbnet-openssh-<version>.zip
# or simply: ./build.sh
```

```bash
./build.sh clean      # remove build/, deps/, out/ (keep cached downloads/)
./build.sh distclean  # also remove downloads/
```

### Versions & checksums
Release versions (including `USBNET_VERSION`) and SHA-256 checksums live in [versions.env](versions.env) — edit that single file to bump a version. `build.sh` verifies both tarballs automatically and stamps `USBNET_VERSION` into `etc/VERSION` and `config.xml` during packaging.

### Optional environment overrides

| Variable | Default | Description |
|---|---|---|
| `OPENSSL_VERSION` | from `versions.env` | Override OpenSSL version (skips pinned SHA-256) |
| `OPENSSH_VERSION` | from `versions.env` | Override OpenSSH version (skips pinned SHA-256) |
| `PREFIX` | `/mnt/base-us/usbnet` | Runtime base path baked into OpenSSH |
| `PRIVSEP_USER` | `nobody` | Unprivileged user for `sshd-auth` |
| `PRIVSEP_PATH` | `/var/empty` | Empty chroot dir for `sshd-auth` |
| `SANDBOX` | `no` | OpenSSH sandbox mode (`no` or `seccomp_filter`) |
| `JOBS` | `$(nproc)` | Parallel build jobs |

### Why these configure flags?
- **`--without-pam`**: Kindle has no PAM (and no `UsePAM` in `sshd_config`).
- **`--without-shadow`**: Avoids OpenSSH rejecting `root` as "locked" (`!` in `/etc/shadow`) for key-only login without patching source or editing `/etc/shadow`.
- **`--with-sandbox=no`**: `rlimit` fails OpenSSH's cross-compile `select()` check, and older Kindle kernels may lack seccomp.
- **`LDFLAGS="-static" --without-pie`**: Standalone musl binaries with no glibc dependency.
- **`StrictModes no`** (`sshd_config`): Required because `/mnt/base-us` is FAT32.

## TODO

- Verify compatibility on other Kindle models and firmwares (both ARMv7 `hf` and `sf` / `kindlesf`), and consider adding a separate soft-float (`armv5-eabi--musl`) build for pre-ARMv7 Kindles (K2, K3, K4, DX).
- Test USBNet ON/OFF plugged vs. unplugged behavior on other Kindles (both older USBMS models like PW4/PW5/Basic and newer MTP models like Colorsoft, Basic 5 / KT6, Scribe 2/3). Decide whether to restore the unplug guard on older USBMS models and/or switch the PW6 `useUsbForNetwork 0` guard to a capability check (`[ -d /sys/kernel/config/usb_gadget/mtpgadget ]`).
