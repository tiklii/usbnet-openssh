# usbnet-openssh

Minimal OpenSSH-based USBNet setup for Kindle with key-only authentication, loosely based on [kindle-usbnetlite](https://github.com/notmarek/kindle-usbnetlite).

## Features

- **OpenSSH + SFTP server** — static OpenSSH & OpenSSL (LTS) compiled with musl (pinned versions in [versions.env](versions.env)), key-only authentication
- **Fast transfers** — comparable to MTP speed (~23.5 MB/s over USB on PW6); the main reason this project was made
- **KUAL extension & KOReader plugin** — works from KUAL or directly inside KOReader
- **Built-in USB DHCP** — plug-and-play USB connections via stock BusyBox `udhcpd`, with manual static IP fallback
- **SSH over WiFi** — automatically opens and closes the `wlan0` firewall (`iptables`) rule when SSHD starts/stops
- **Drag-and-drop install** — single `usbnet-openssh-<version>.zip` extracting to `/mnt/base-us/` (default port **`2224`**); config, `authorized_keys`, and host keys persist across upgrades
- **Optional `Start on boot`** — standalone Upstart job (`/etc/upstart/usbnet-openssh.conf`, zero edits to stock Amazon files) to automatically start USBNetwork and SSHD on boot for convenience and boot-loop recovery; still fully usable userstore-only when left off
- **Reproducible build** — single `./build.sh` with pinned SHA-256 checksums and [shell.nix](shell.nix) for NixOS

## Compatibility

> **Only tested on:** **Kindle Paperwhite 6 (PW6, `33X`)** running firmware **`5.17.1.0.4`** (`hf` / `kindlehf`).

- **May work on (untested):** Other **ARMv7 Kindles**, including both **`hf`** and **`sf`** (`kindlesf`) firmware (e.g. K5/Touch, PW1–PW5, KT2–KT6, Voyage, Oasis 1–3, Scribe, Colorsoft). The OpenSSH/OpenSSL binaries are statically linked with musl, so they don't depend on the OS userspace float ABI — only on the CPU having VFP hardware.
- **Not supported by this build:** Pre-ARMv7 Kindles (K2, K3, K4, DX), which would require a separate soft-float (`armv5-eabi--musl`) build.
- **Opt-in boot integration:** Extracting the zip only writes to `/mnt/base-us/`. Enabling **Start on boot** installs one standalone file (`/etc/upstart/usbnet-openssh.conf`) without modifying any stock Amazon files.

## 1. Install

1. Plug your Kindle into your PC (normal USB/MTP mode).
2. Extract **`usbnet-openssh-<version>.zip`** directly to the **root of your Kindle drive** (at `/mnt/base-us/`). You should end up with:
   - `usbnet/`
   - `extensions/usbnet/` *(KUAL extension)*
   - `koreader/plugins/usbnetopenssh.koplugin/` *(KOReader plugin — harmless if you don't use KOReader)*
3. Create `usbnet/etc/ssh/authorized_keys` and paste your SSH public key into it (one key per line).
   - *Password login is disabled — keys only.*
   - *If skipped or empty, first run creates a placeholder `authorized_keys` and refuses to start SSHD until you add a key.*
4. Eject and unplug your Kindle.
5. Open **KUAL → USBNet (OpenSSH) → `* Toggle SSHD *`** *(or **Settings → Network → USBNet (OpenSSH)** in KOReader)*.
   - First run automatically creates `/var/empty`, `usbnet/run/`, copies `config.default` → `config`, creates `authorized_keys` if missing, and generates an ed25519 host key.

*Already have another SSH session to the Kindle? Append your key directly from your PC:*
```bash
cat ~/.ssh/id_ed25519.pub | ssh root@<kindle-ip> 'mkdir -p /mnt/base-us/usbnet/etc/ssh && cat >> /mnt/base-us/usbnet/etc/ssh/authorized_keys'
```

**Using alongside `kindle-usbnetlite`:** You can try `usbnet-openssh` without uninstalling `kindle-usbnetlite` — they use separate folders (`usbnet/` + `extensions/usbnet/` vs. `usbnetlite/` + `extensions/usbnetlite/`) and ports (`2224` vs. `22`). Just make sure `kindle-usbnetlite`'s USBNetwork is **OFF** (USBMS/MTP mode — including after a reboot if `usbnetlite` starts on boot) before turning USBNetwork on here, so both don't manage `usb0` at the same time. *(Note: legacy NiLuJe USBNetwork shares `usbnet/` and `extensions/usbnet/` paths, so it cannot be kept alongside this.)*

**Upgrade:** Stop `SSHD` (and switch back to USBMS/MTP if USBNet is on), then extract the new zip over the root of your Kindle drive. `etc/config`, `etc/ssh/authorized_keys`, and your host key are **not** in the zip, so they are preserved. *(Note: `etc/ssh/sshd_config` **is** in the zip and will be overwritten.)*

**Uninstall:** Delete `usbnet/`, `extensions/usbnet/`, and `koreader/plugins/usbnetopenssh.koplugin/` from your Kindle drive.

## 2. KUAL menu

Open **KUAL → USBNet (OpenSSH)**:

<img src="docs/kual-menu.png" width="450" alt="KUAL menu showing USBNet (OpenSSH) options and Status output">

- **`Show current version`** — prints `/mnt/base-us/usbnet/etc/VERSION`
- **`* Toggle USBNetwork *`** — switches USB gadget between USBNet (`usb0`) and USBMS/MTP.
  - **PW6:** unplug to turn ON; plug into a PC to turn OFF.
  - **Oasis 2/3:** plug into a PC to turn OFF.
  - **All other models (untested):** no forced guard (see [Troubleshooting](#5-troubleshooting) for reboot details).
- **`* Toggle SSHD *`** — starts or stops OpenSSH and manages the `wlan0` `iptables` rule (does **not** touch `volumd` or USB mode)
- **`* Toggle SSH over WiFi *`** — flips `USE_WIFI` in `etc/config` (requires SSHD stopped)
- **`* Toggle Start on boot *`** — installs or removes `/etc/upstart/usbnet-openssh.conf` (tap twice within 15s to disable)
- **`Status`** — prints USB mode, live USB IP (when on), SSHD state, port, WiFi setting, and Start on boot state

> **USBMS vs. MTP:** On **MTP** Kindles (e.g. PW6), `/mnt/base-us` stays mounted when plugged into a PC in MTP mode, so SSH over WiFi works alongside MTP. On older **USBMS** Kindles *(not yet tested)*, plugging into a PC in USBMS mode exports/unmounts `/mnt/base-us`, so new SSH logins are expected to fail until you unplug (or switch to USBNet first).

> **USB-only mode (`USE_WIFI="false"`):** `sshd` binds strictly to `KINDLE_IP` (`usb0`). Turn on USBNetwork before starting SSHD; turning USBNetwork off automatically stops SSHD.

### Configuration (`usbnet/etc/config`)

Created from `config.default` on first run (preserved across upgrades):

| Key | Default | Description |
|---|---|---|
| `KINDLE_IP` | `192.168.15.244` | IPv4 address assigned to `usb0` in USBNet mode |
| `PORT` | `"2224"` | SSH listening port |
| `USE_WIFI` | `"true"` | Allow SSH over `wlan0` (auto-manages the `iptables` rule) |
| `USE_DHCP` | `"true"` | Run BusyBox `udhcpd` on `usb0` (no gateway/DNS) when available |

## 3. KOReader plugin

Useful if you run KOReader in no-framework mode and don't want to exit to KUAL.

Restart KOReader, then open **Settings → Network → USBNet (OpenSSH)** (live checkmarks for `OpenSSH server`, `USBNetwork`, and `SSH over WiFi`, plus `Status`, `SSH public key path`, `Version`, and gesture actions via Dispatcher). It calls `/mnt/base-us/usbnet/bin/usbnetwork` directly and works even without KUAL installed.

<img src="docs/koreader-menu.png" width="450" alt="KOReader USBNet (OpenSSH) menu">

## 4. Connect

### Over WiFi (default: `USE_WIFI="true"`)
```bash
ssh -p 2224 root@<kindle-wifi-ip>
sftp -P 2224 root@<kindle-wifi-ip>
```
*(Kindle's firewall only filters `wlan0`, which starting/stopping SSHD opens/closes automatically. `usb0` is unfiltered.)*

*Also works with SFTP clients on desktop or mobile (e.g. Android file managers):*

<img src="docs/android-file-manager.png" width="300" alt="Browsing Kindle storage over WiFi SFTP in an Android file manager">

### Over USB cable
Turn on **USBNetwork** and **SSHD** (from KUAL or KOReader), then plug the Kindle into your PC.

By default (`USE_DHCP="true"`), the Kindle runs BusyBox `udhcpd` on `usb0` and automatically gives **your PC** an IP in the same subnet (e.g. `192.168.15.100–110/24`), with **no gateway and no DNS** so your normal internet stays untouched. Wait a couple of seconds, then connect to **the Kindle's IP** (`KINDLE_IP`, default `192.168.15.244`):

```bash
ssh -p 2224 root@192.168.15.244
sftp -P 2224 root@192.168.15.244
```

*If plug-and-play DHCP doesn't work on your PC (common on modern Linux where `systemd` defaults the Kindle's `0525:a4a2` USB gadget to `link-local`), either switch the auto-created profile to `auto` (see [Troubleshooting](#5-troubleshooting)) or use a manual static IP below — manual is often the most reliable option.*

#### Manual static IP (optional — skip this if DHCP works)
Only needed if DHCP isn't working plug-and-play, you set `USE_DHCP="false"`, your Kindle's BusyBox lacks `udhcpd`, or you prefer a static IP. Configure the PC's new USB Ethernet / RNDIS interface in `192.168.15.x` (no gateway, no DNS):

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
- **Windows:** (I'm not a windows user; not tested)
  1. Press `Win + R`, type `ncpa.cpl`, and press Enter (**Network Connections**).
  2. Find the new **USB Ethernet / RNDIS** adapter (often labeled *Ethernet 2* or *Remote NDIS...*).
     - *Missing or yellow warning in **Device Manager**?* Right-click it → **Update driver** → **Browse my computer** → **Let me pick from a list** → **Network adapters** → **Microsoft** → **USB RNDIS6 Adapter** (or **Remote NDIS Compatible Device**).
  3. Right-click the adapter → **Properties** → **Internet Protocol Version 4 (TCP/IPv4)** → **Properties**.
  4. Select **Use the following IP address**:
     - IP address: `192.168.15.201`
     - Subnet mask: `255.255.255.0`
     - Default gateway & DNS: *(leave blank)*
  5. Click **OK** → **OK**.
- **macOS:** System Settings → Network → select the new **RNDIS/Ethernet Gadget** interface → Configure IPv4: **Manually**, IP `192.168.15.201`, Subnet mask `255.255.255.0`, Router/DNS blank.

> **Multiple Kindles:**
> - **One at a time:** You can leave both at `192.168.15.244`, or change just the last octet (e.g. `.244` / `.245`) to avoid SSH `known_hosts` clashes.
> - **Plugged in simultaneously:** Give each Kindle a different `/24` subnet in `usbnet/etc/config` (e.g. `192.168.15.244`, `192.168.16.244`) so both USB links don't conflict on the same `192.168.15.0/24` route. With `USE_DHCP="true"`, each Kindle automatically assigns your PC an IP in its own subnet on any USB port; with manual static IPs, match each PC-side IP to its Kindle (e.g. `192.168.15.244` ↔ PC `192.168.15.201/24`, `192.168.16.244` ↔ PC `192.168.16.201/24`).
> - **Same USB MAC (`ee:49:00:00:00:00`):** PW6 Kindles share the same hardcoded USB MAC address. On Linux distros using USB-port naming (e.g. `enp0s20f0u9` vs. `enp0s20f0u10`), both work together: with **DHCP**, you can swap ports freely (once each port is set to `auto`); with **manual static `nmcli` profiles**, keep each Kindle on its matching USB port. *(Distros using MAC-based `enx...` naming may collide.)*

## 5. Troubleshooting

- **`No SSH key in authorized_keys`:** Add at least one non-comment line (your `.pub` key) to `/mnt/base-us/usbnet/etc/ssh/authorized_keys` and start SSHD again.
- **`Permission denied (publickey)`:** Confirm the key in `authorized_keys` matches the private key your PC is sending (`ssh -i ~/.ssh/<key> -p 2224 root@<kindle-ip>`).
- **`Connection refused`:** Check `Status` to verify `SSHD UP`. Turning on USBNetwork alone does not start SSHD.
- **`Turn on USBNet or SSH over WiFi first`:** `USE_WIFI="false"` binds `sshd` strictly to `KINDLE_IP` (`usb0`), so USBNetwork must be on first.
- **PC gets `169.254.x.x` (`link-local`) instead of `192.168.15.x` (modern Linux / NetworkManager):** Recent `systemd` (`82-net-auto-link-local.hwdb`) tags the Kindle's `0525:a4a2` USB gadget as `ID_NET_AUTO_LINK_LOCAL_ONLY=1`, so NetworkManager auto-creates its profile (e.g. `Wired connection 1`) with `ipv4.method: link-local` and ignores DHCP. Check the profile name with `nmcli -f NAME,TYPE,DEVICE connection show` and switch it to DHCP once (modify it — don't delete it):
  ```bash
  nmcli connection modify "Wired connection 1" ipv4.method auto
  nmcli connection up "Wired connection 1"
  ```
  *(If you still prefer not to troubleshoot DHCP, configure a [manual static IP](#manual-static-ip-optional--skip-this-if-dhcp-works) instead.)*
- **USB interface stays `disconnected` after deleting a NetworkManager profile:** Deleting a Kindle profile adds `mac:EE:49:00:00:00:00` to `/var/lib/NetworkManager/no-auto-default.state`, blocking auto-created profiles on all USB ports for Kindles sharing that MAC. Either run `nmcli device connect <iface>` once, or remove the line and restart NetworkManager:
  ```bash
  sudo sed -i '/EE:49:00:00:00:00/Id' /var/lib/NetworkManager/no-auto-default.state
  sudo systemctl restart NetworkManager
  ```
- **`usb0 is still not up (another USB gadget may be holding UDC)`:** On MTP Kindles, unplug the cable before turning USBNetwork on (PW6 enforces this automatically; newer untested MTP models may behave the same).
- **Kindle reboots when turning USBNetwork off after unplugging:** Confirmed on **PW6** (`33X`) and known on **Oasis 2/3** — calling `volumd useUsbForNetwork 0` after the cable has been enumerated and unplugged triggers a kernel/driver reboot. Guards are enforced for Oasis 2/3 and all known PW6 codes (`33W`, `33X`, `346`, `349`, `3H3`, `3H5`, `3H8`, `3HA`, `3J5`, `3JS`). Other models are currently unguarded — if yours reboots when turning USBNetwork off unplugged, plug it into a PC before turning off. *(Check your code with `cut -c4-6 /proc/usid` or chars 4–6 of Settings → Device Info → Serial Number.)*
- **Logs:** Actions triggered from KOReader log to `/tmp/usbnet-openssh.log` (in RAM, capped at 100 KB, cleared on reboot). All actions (and DHCP leases) also log to `/var/log/messages` (`grep -iE "usbnet|udhcpd" /var/log/messages | tail -n 30`).

## 6. Start on boot & reboots

By default, extracting the zip installs nothing into `/` or Upstart:
- Kindle boots cleanly into normal USBMS/MTP mode with `sshd` stopped and temporary `iptables` rules cleared.
- `/var/empty` (tmpfs) disappears and is recreated automatically the next time SSHD starts.
- All files under `usbnet/`, `extensions/usbnet/`, and `koreader/plugins/usbnetopenssh.koplugin/` persist; any stale `run/sshd.pid` is cleaned up automatically.

### Enabling / disabling Start on boot
- **From KUAL:** tap **`* Toggle Start on boot *`** (tap twice within 15s to disable).
- **From KOReader:** toggle **`Start on boot`** (shows a confirmation warning when disabling).
- **From SSH (scripts):**
  ```sh
  sh /mnt/base-us/usbnet/boot/enable-boot.sh
  sh /mnt/base-us/usbnet/boot/disable-boot.sh
  ```

### How it behaves when enabled
- Installs one standalone Upstart job at `/etc/upstart/usbnet-openssh.conf` (`start on started volumd`; **no** edits to stock Amazon files and **no** `post-stop` switching back to USBMS).
- When `USE_WIFI="true"`, starts `sshd` **first** (so WiFi starts working as soon as `wifid` connects) and then brings up `usb0` + `udhcpd`. When `USE_WIFI="false"`, brings up `usb0` first so `sshd` can bind to `KINDLE_IP`.
- Logs to `/tmp/usbnet-boot.log` (in RAM, cleared on reboot).
- **Safety:** Always exits `0` without blocking boot, never mounts `/` read-write during boot, and becomes a silent no-op if `usbnet/bin/usbnetwork` is missing or if `/mnt/base-us/usbnet/DISABLE_AUTOSTART_USBNET` exists (kill-switch you can create from a PC over USBMS/MTP without SSH).
- **OTA firmware updates:** Updates replace `/` and remove `/etc/upstart/usbnet-openssh.conf` (while `usbnet/` persists) — simply re-enable **Start on boot** after updating.

## 7. Build from source

**Prerequisites:**
- [Bootlin `armv7-eabihf--musl`](https://toolchains.bootlin.com/) extracted at `~/toolchains/armv7-eabihf--musl` or `/opt/toolchains/armv7-eabihf--musl`
- Host tools: `bash`, `curl`, `tar`, `make`, `perl`, `file`, `sed`, `sha256sum`, `zip`
- **NixOS:** run inside `nix-shell` (uses [shell.nix](shell.nix) for an FHS environment with no global config changes)

```bash
./build.sh openssl   # static OpenSSL into deps/openssl/ (version in versions.env)
./build.sh openssh   # static OpenSSH into out/usbnet/ (version in versions.env)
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

- Verify **Start on boot** behavior across other Kindle models (tested on PW6 `33X` — works on both unplugged and plugged-in reboots).
- Consider optional recovery-only boot mode (`> 3` fast reboots) or paused boot recovery in a later release.
- Verify compatibility on other Kindle models and firmwares (both ARMv7 `hf` and `sf` / `kindlesf`), and consider adding a separate soft-float (`armv5-eabi--musl`) build for pre-ARMv7 Kindles (K2, K3, K4, DX).
- Test USBNet ON/OFF plugged vs. unplugged behavior on other Kindles (both older USBMS models like PW4/PW5/Basic and newer MTP models like Colorsoft, Basic 5 / KT6, Scribe 2/3). Decide whether to restore the unplug guard on older USBMS models and/or switch the PW6 `useUsbForNetwork 0` guard to a capability check (`[ -d /sys/kernel/config/usb_gadget/mtpgadget ]`).
