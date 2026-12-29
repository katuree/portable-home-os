# ARCHITECTURE — Portable RAM-Based OS with Automatic Home-PC Access

Project: portable-home-os
Owner: Ganesh Katuri · Engineer: Ira
Status: Phase 1 (research & architecture)
Priority order: RELIABILITY → SECURITY → RAM OPERATION → HW COMPAT → RDP PERF → SIZE → BOOT SPEED → COSMETICS

---

## 1. Machine inspection (measured 2026-09-15, host ZANGETSU)

| Item | Value |
|---|---|
| OS | Windows 11 Pro N (build 26200) |
| CPU | 12th Gen Intel i5-12400F, 12 logical cores |
| RAM | 64 GB (68,523,761,664 bytes) |
| Hypervisor | `HypervisorPresent = True` (VMcompute running) — but BIOS reports `VirtualizationFirmwareEnabled = False`; nested virtualization is unreliable here |
| WSL | **excluded by decision** (user directive; previous WSL distros corrupted) |
| Docker Desktop | not installed |
| VirtualBox | not installed |
| QEMU | installing via winget (`org.Qemu-project.Qemu`) |
| Tailscale | **v1.102.2 already installed on this PC** (`C:\Program Files\Tailscale`) |
| Package managers | choco 2.7.1 (currently broken — stale NuGet lock in `C:\ProgramData\chocolatey\lib` requiring admin to clear), winget v1.29.290 |
| Project disk | G: (299 GB, ~120 GB free) |

Consequences:
- No nested VM acceleration assumed → QEMU will run with `-accel msl`/TCG. Correctness tests pass; boot-time measurements on QEMU will be slower than real hardware and will be labeled as such.
- Shell here is non-elevated; anything needing admin will be requested once and batched.

## 2. Base distribution comparison (Phase 1 requirement)

| Criterion | Alpine | Buildroot | Debian minimal | Arch minimal |
|---|---|---|---|---|
| Diskless/RAM-root mode | **First-class supported feature** (netboot/diskless images, `root=ram` conventions) | Possible but hand-rolled | Possible (live-build `vmlinuz+initrd+squashfs` is RAM-first, but heavyweight) | Manual mkinitcpio hooks |
| Image size | ~600 MB ISO; installed base can be <200 MB | Smallest possible but full toolchain build | ~650 MB+ | ~500 MB+ |
| RAM at idle | ~150–200 MB | <100 MB | ~300 MB | ~200 MB |
| Package availability | apk, full x86_64 repo (freerdp, tailscale, networkmanager, weston) | Must port every package (painful for FreeRDP/Tailscale) | Excellent | Excellent |
| Wi-Fi | linux-firmware + iwlwifi/ath in kernel; NetworkManager packaged | driver porting burden | good | good |
| GPU (Intel/AMD/NVIDIA) | kernel modesetting works; NVIDIA possible but heavier | painful | good | good |
| UEFI+BIOS USB | ISO boots both; `setup-disk`/manual copy well documented | must build GRUB both modes | easy | easy |
| Maintainability for this project | **Best: static config overlay + apk add in a chroot = fully scriptable, reproducible** | High effort | Medium | Medium; rolling release risk |
| Build speed on this machine | Minutes (apk chroot) | Hours (cross-compile everything) | Tens of minutes (debootstrap ok too) | Slow-ish |

**Decision: Alpine Linux (latest stable, `alpine-virt` net-image as kernel/boot file donor).**

Rationale: Alpine's diskless mode is exactly this project's use case — the initramfs loads a read-only squashfs into RAM and the running system never touches the medium again except for GRUB files. FreeRDP, Tailscale, NetworkManager, Weston (for the status UI) all exist in the official x86_64 community repo, so no package porting. Buildroot only wins on size, which is priority 6, and would cost days porting FreeRDP+Tailscale. Debian is the runner-up (live-build would also work) but consumes more RAM and has no advantage for our needs.

## 3. Boot chain (final design)

```
Power-on → firmware (UEFI or legacy BIOS)
  → GRUB (both modes installed on the USB, via Alpine ISO layout)
      menu entry 1 (default): HOMEOS normal boot
      menu entry 2: HOMEOS recovery (local shell, no remote session)
  → Linux kernel (from USB) + Alpine initramfs
  → initramfs reads HOMEOS_ROOT=sda:/image/homeos.sqhs
  → squashfs copied/decompressed into RAM (tmpfs at /newroot)
    + writable overlay: tmpfs (RAM)
  → switch_root into RAM root
  → /init.d/homeos sequence (state machine, §5)
```

What lives where (must-know answers):
1. **On USB (persistent, read-mostly):** GRUB (`EFI/BOOT/BOOTX64.EFI`, `boot/`), kernel `vmlinuz`, initramfs, `image/homeos.sqhs` (squashfs, read-only), `efi/` partition.
2. **In RAM:** entire root filesystem (unpacked squashfs), `/tmp`, `/run`, logs — everything writable.
3. **Writable files:** tmpfs overlay. Config comes from `homeos.conf` on the USB **read once at boot** into RAM. Nothing else is written to USB.
4. **Power removed:** all runtime state is lost (by design). Reboot restores from the immutable squashfs + USB config. Zero fsck risk — squashfs is read-only, no journal on USB is written.
5. **USB removable after boot?** The design *targets* yes (initramfs reads everything before switch_root; Alpine's squashfs-copy mode does exactly this). Will be physically verified (TEST 7). **Until verified: NOT CLAIMED.**

## 4. System services layout

- **Network:** NetworkManager (headless, `no-logs` to RAM). Wired DHCP automatic. Wi-Fi via pre-placed config file `wifi.conf` (SSID + PSK, file on USB, not in source). Retry loop forever with backoff (5s→60s cap).
- **VPN/overlay:** **Tailscale** (chosen; see §6). Starts after network ready, `tailscale up --ssh=false`, retry on failure.
- **Reachability probe:** `ping` + TCP probe of the home PC's Tailscale IP:port; retry every 10s forever, never fatal.
- **Remote desktop:** FreeRDP `xfreerdp` (runtime-detected: `xfreerdp3` or `xfreerdp`) → full-screen to `HOME_PC_ADDRESS:3389` over Tailscale. Credentials via FreeRDP `/from-stdin` (password piped in, never in argv), read from a protected file at runtime (never in the image), NLA on, TLS verification on (`/cert:tofu`). Reconnect loop with delay (`RECONNECT_DELAY=5`), crash-restart with exponential backoff (max 60s) to avoid tight loops; backoff resets after a session lasting >60s, and every client exit returns to HOME_PC_CHECK so Wake-on-LAN re-runs.
- **Status UI:** framebuffer console UI (`homeos-ui`, a tiny C/shell+fb or Weston-free direct-fb renderer) drawn during connect phases; once xfreerdp grabs the screen it *is* the desktop. Recovery: GRUB entry + runtime hotkey documented in README.
| **Recovery:** boot param `homeos.recovery=1` (GRUB menu option, press `e` or pick entry 2) → drops to local shell with all diagnostics (`homeos-status`, `homeos-log`).
| **homeos-mount.sh behavior:** mounts the FIRST FAT32 partition containing `homeos.conf` (checks `/dev/sdb1`, `/dev/sdc1`, `/dev/sda1`, `/dev/vda1`, `/dev/mmcblk0p1` in order). On a single-disk boot (USB stick = `/dev/sda`), this mounts the ESP (`/dev/sda1`). Config files (`tailscale.key`, `rdp.creds`, `truenas_key`, `system-connections/`) live on the ESP root. The ESP is partition 1 of the image — it's not a separate physical partition.

## 5. State machine (runs in `/usr/bin/homeos-init`, supervised)

```
BOOT → SYSTEM_READY → NETWORK_CONNECTING → NETWORK_READY
     → VPN_CONNECTING → VPN_READY → HOME_PC_CHECK → HOME_PC_REACHABLE
     → REMOTE_DESKTOP_START → CONNECTED
Any failure → retry same stage with delay; HOME_PC_CHECK failure shows
"HOME PC OFFLINE / Retry #N" screen and keeps probing.
Remote client exit → wait RECONNECT_DELAY → restart client (backoff ×2 up to 60s).
```

## 6. Secure connection decision — Tailscale (not raw WireGuard)

Both are correct; Tailscale wins on *simplest secure* per spec §8:
- Already installed on this very PC (home network demonstrably reachable by the tailnet) — one fewer unknown.
- NAT traversal (hole punching) works without any port forwarding, no exposed endpoints, no cert/PSK hand-management per client. ACLs per device.
- WireGuard would need: endpoint exposure or a cloud rendezvous anyway, manual key rotation, more config in a headless image. Documented as future hardening option: run Tailscale in userspace-networking mode inside the image so no kernel-module assumption.
- RDP is never exposed to the internet: FreeRDP connects to the **Tailscale private address (100.x.y.z)** only. Windows firewall untouched beyond default; tailnet interface is the only ingress.

Home PC requirement: Tailscale client installed and logged into the same tailnet + "Use RDP"/Remote Desktop enabled (Windows Pro/N — check §8), RDP restricted to the Tailscale interface (documented firewall rule).

## 7. Remote desktop decision — FreeRDP (RDP)

Home PC is Windows. RDP gives best perceived latency/quality (gfx pipeline, compression, no server software beyond Windows itself). VNC/RustDesk considered:
- RustDesk = best fallback if Windows Home (no RDP server). **Documented as Plan B in HOME-PC-SETUP.md.** (Note: this dev machine is Win11 **Pro N**, so RDP server exists; final home-PC edition must be confirmed by the setup guide checklist.)
- SPICE/VNC = worse over WAN, needs extra server install. Rejected for v1.

FreeRDP flags (v1 defaults, tuned in Phase 11; reworked for the single-loop supervisor): `/f` fullscreen, `/network:auto`, `/gfx:rfx` fallback h264, `/sec-nla`, `/cert:tofu` (trust-on-first-use — not "ignore certs"), `/from-stdin` for the password. No `+auto-reconnect`: the client exits on disconnect so the state machine can re-probe and re-send WoL.

## 8. Build environment (non-WSL, reproducible)

**Decision: Docker is not installed; nested VMs unreliable; therefore build = native tooling on Windows driving Alpine artifacts:**
1. Download official `alpine-virt-<ver>-x86_64.iso` (checksum-verified).
2. Extract kernel/initrd + use Alpine's own `mkinitfs`-based flow via a **chroot inside QEMU**? No — simpler reproducible path chosen:
   - Stage the squashfs rootfs **without needing Linux user-mode tools** by using `mkalpine`-style approach: run an Alpine Linux VM under QEMU (from the net ISO, with a virtio data disk attached = the project dir) and run all rootfs-building commands inside it. Windows side only orchestrates scripts + curl.
   - This keeps every build command reproducible on any machine with QEMU, no WSL, no cloud build server.
3. ISO/USB image assembly with `xorriso`/`mkisofs` equivalents performed inside the same Alpine VM.
4. `scripts/build.sh` = one command from Windows PowerShell/git-bash; it launches the Alpine VM build and drops the artifact in `output/`.

All exact commands get recorded in BUILD.md as they execute (deliverable 14).

## 9. Security posture

- No plaintext credentials in source or image. `wifi.conf`, `tailscale auth` state, and RDP credential file live on the USB in a **config partition**, read into RAM at boot, file permissions 0600, root-only. (Encryption-at-rest of the USB config: future version; documented honestly as a gap.)
- Zero inbound services on the portable OS: firewall deny-by-default (iptables INPUT policy DROP; only Tailscale's outbound wire).
- No SSH server. No avahi. No getty except recovery boot.
- Read-only squashfs root + RAM overlay = malware persistence impossible across reboots.
- Tailscale ACLs: deny all except portable-OS ↔ home PC.

## 10. Phase gate table

| Phase | Gate test | Status |
|---|---|---|
|| 1 Architecture | this doc | ✅ this commit |
|| 2 Minimal bootable Alpine ISO in QEMU | boots to login in QEMU | pending |
|| 3 RAM-root (squashfs→tmpfs) | `df /` shows tmpfs; USB untouched after boot | pending |
|| 4 Network | DHCP in QEMU; retry loop exercised | pending |
|| 5 Tailscale | device visible in tailnet from QEMU VM | pending |
|| 6 FreeRDP | session to home PC via tailnet IP | pending |
|| 7 State machine/reconnect | kill rdp → auto reconnect observed | pending |
|| 8 Status UI | screenshot from QEMU | pending |
|| 9 QEMU full matrix | TEST 2–5 logs | pending |
|| 10 Physical USB | TEST 6–7 (incl. USB-removal test) — **requires physical hardware** | pending |
|| 11 Optimization | measured size/boot/RAM table in TESTING.md | pending |

## 10b. Stage 50 — Integration into the image (2026-09-28)

HomeOS software crossed the integration boundary: binaries, OpenRC services, and config are now **inside** the running image, not just on the build host.

### What Stage 50 delivered
- **7 binaries** installed to `/usr/bin/`: `homeos-init`, `homeos-mount`, `homeos-net`, `homeos-rdp`, `homeos-statusd`, `homeos-wol`, `homeos-esp-repair`
- **3 OpenRC service scripts** in `/etc/init.d/`: `homeos-init`, `homeos-rdp`, `homeos-statusd`
- **Default config** at `/etc/homeos/homeos.conf` (deployment values, not secrets)
- **OpenRC enablement**: all three services registered in `default` runlevel

### Packages verified
| Package | Binary | Version | Status |
|---|---|---|---|
| FreeRDP | `/usr/bin/xfreerdp` | 3.31.0 | ✅ |
| NetworkManager | `/usr/bin/nmcli` | 1.52.2 | ✅ |
| Tailscale | `/usr/bin/tailscale` | 1.98.10 | ✅ |

### Configuration boundary (Stage 50D)
The image does **not** contain:
- `tailscale.key` (→ USB config)
- `rdp.creds` (→ USB config)
- `system-connections/` (→ USB config)
- `truenas_key` (→ USB config)

All deployment-specific secrets remain on the configuration USB.

### Image state (Stage 50E)
- Image: `output/alpine-ram.img` (1,677,721,600 bytes) — intact
- All golden images preserved
- VM shut down cleanly via `poweroff`

## 10c. Stage 50+ — Integrated-image boot test (2026-09-28)

Purpose: Prove the software baked into `alpine-ram.img` survives the boot transition and executes from the image itself, without any development overlay push.

### Boot chain verified
UEFI (OVMF) → GRUB → kernel 6.18.53-virt → initramfs → ext4 root → OpenRC → HomeOS services

### State machine execution from image

| State          | Expected                          | Result |
| -------------- | --------------------------------- | ------ |
| BOOT           | homeos-init starts                | ✅ Ran (PID 1884) |
| NETWORK        | DHCP + network available          | ✅ `eth0 via udhcpc` |
| VPN            | Tailscale starts                  | ⏳ **NeedsLogin** — correct, no auth key in image (USB-only) |
| HOME_PC_CHECK  | Target PC checked                 | ⏳ Not reached (VPN not connected) |
| REMOTE_DESKTOP | xfreerdp launched/attempted       | ⏳ Not reached (VPN not connected) |

### Key findings
- homeos-init started from `/usr/bin/homeos-init` in the image ✅
- homeos-rdp started from `/usr/bin/homeos-rdp` in the image ✅
- NetworkManager running, DHCP via `udhcpc` on `eth0` ✅
- Tailscale daemon (`tailscaled`) needs an `authkey` to connect to the tailnet
  - Without the USB config partition, `tailscale up` reaches `NeedsLogin` state
  - This is **correct behavior** — the auth key is USB-only
- The state machine correctly stopped at VPN_CONNECTING because no auth key was available
- **This does NOT mean integration failed** — the software ran, attempted VPN, and stopped at the correct security boundary

### Tailscale service fix
Alpine's tailscale package installs:
- Binary: `/usr/bin/tailscale` (symlink → `/usr/sbin/tailscaled`)
- Daemon: `/usr/sbin/tailscaled` (NOT in `/usr/bin/`)
- **Missing**: No OpenRC init script, no symlink for `tailscaled`

Fix applied (in `stage50-integrate.sh` updated v2):
1. Created `services/tailscaled.openrc` init script
2. Added `ln -sf /usr/sbin/tailscaled /usr/bin/tailscaled`
3. Added `apk add iptables` (needed by tailscaled for firewall rules)
4. Added `rc-update add tailscaled default`

### Image integrity
- `output/alpine-ram.img`: 1,677,721,600 bytes — intact
- Golden images preserved: `stage22-golden-efi`, `stage32-golden`
- QEMU stopped cleanly

## 10d. Stage 51 — Physical USB build plan (draft)

Full details in `output/STAGE51-PLAN.md`.

### USB layout (2 partitions)
```
HP v100w (8 GB)
├── p1: ESP (160 MB, FAT32, type 0xEF)
│   ├── GRUB boot files + kernel + initramfs
│   ├── image/homeos.sqhs (squashfs rootfs)
│   └── config files (homeos.conf, tailscale.key, rdp.creds, etc.)
└── p2: ext4 root (1.5 GB, Linux type 0x83)
    └── HomeOS image (from alpine-ram.img p2)
```

### Key change in Stage 51
- `homeos-mount.sh` updated: now verifies FAT32 type via `blkid` and checks
  for `homeos.conf` before mounting, distinguishing the ESP from other FAT
  partitions. Config files live on the ESP (p1) alongside GRUB boot files.

### Stages 51A–51G
Commands are documented and ready but **not executed** — waiting for confirmation
before writing anything to the physical HP v100w stick.

### Services fix from Stage 50 (baked into image)
- `services/tailscaled.openrc` — new OpenRC init script
- `ln -sf /usr/sbin/tailscaled /usr/bin/tailscaled` — Alpine compatibility
- `apk add iptables` — needed by tailscaled firewall
- `rc-update add tailscaled default` — enabled in default runlevel
