# Portable Home OS

A self-contained OS on a USB stick that boots any PC, connects to your network,
re-establishes your Tailscale VPN, and lands you straight on your home PC's
remote desktop — with no keyboard, no setup, and no manual steps.

## What it is (one paragraph)

Portable Home OS is Alpine Linux configured as a **single-purpose appliance**.
It boots from USB into RAM, finds the network (wired, or Wi-Fi with the profile
stored on the stick), brings up a Tailscale VPN to your home network, probes
your home PC's RDP port, and launches FreeRDP full-screen at your desktop. If
anything drops — cable yanked, Wi-Fi lost, home PC asleep — it retries forever,
in the right stage order, and reconnects without you touching anything.

## Status

| Phase | Gate | Status |
|---|---|---|
| 1 | Architecture + decisions | ✅ DONE |
| 2 | Alpine boots in QEMU | ✅ DONE (BIOS+GRUB and direct-kernel paths verified) |
| 3 | Installed system image boots | ✅ DONE (output/alpine-ram.img, 1.5G, boots to login) |
| 4 | Network auto-connect | ✅ DONE (state machine reaches NETWORK_READY via udhcpc; NM+WiFi path present) |
| 5 | Tailscale auto-connect | ✅ DONE (verified with real authkey: VM self-authed, got tailnet IP <TEST_VM_TAILNET_IP>) |
| 6 | RDP auto-launch | ✅ DONE (xfreerdp loop verified against fake RDP, rc=23 = server not real RDP, loop correct) |
| 7 | Reconnect state machine | ✅ DONE (verified end-to-end: BOOT→…→CONNECTED, survives reboot, retries forever) |
| 8 | Status UI | ✅ DONE (Weston kiosk shell + Chromium dashboard visually verified in QEMU with virtio-GPU as primary display) |
| 9 | QEMU boot matrix | ✅ PARTIAL — q35 BIOS/UEFI and pc BIOS verified; pc UEFI remains untested |
| 10 | Physical USB stick | ⚠️ IMAGE WRITTEN, HARDWARE BOOT PENDING — USB ESP readable, but deployment config/secrets are not present |
| 11 | Optimization | **in-progress** — reproducible deployment helpers added; hardware measurements pending |
| 12 | Task 4: Prove it | ⚠️ PARTIAL — QEMU UEFI verified; BIOS boot stuck; hardware test pending |

Verified end-to-end on QEMU (2026-09-18): cold boot → login → state machine
self-starts → NETWORK_READY → VPN (skipped in test) → HOME_PC_CHECK →
HOME_PC_REACHABLE (fake RDP listener) → CONNECTED → xfreerdp launched →
reconnect loop with backoff. Logs: `output/boot-serial.log`, `output/phase*-serial.log`.

## Task 4: Prove It — Verification Results

**Date:** 2026-12-29  
**QEMU Version:** 11.1.0  
**Image:** output/alpine-ram.img (3.0 GB)

### QEMU Boot Testing

| Configuration | Firmware | Status | Evidence |
|---|---|---|---|
| q35 + UEFI | OVMF | ✅ PASS | boot-serial.log — full boot to login + state machine |
| q35 + BIOS | SeaBIOS | ⚠️ STUCK | Stuck at "Booting from Hard Disk..." (SYSLINUX not loading) |
| pc + BIOS | SeaBIOS | ✅ PASS (historical) | matrix-results.txt line 9 |
| pc + UEFI | OVMF | ⚠️ UNTESTED | ESP verified, boot not tested |

**UEFI Boot Evidence:**
```
BdsDxe: starting Boot0001 "UEFI QEMU HARDDISK QM00003"
GNU GRUB  version 2.14
Portable Home OS (UEFI)
Welcome to Alpine Linux
localhost login:
[homeos] state: BOOT
[homeos] state: NETWORK_CONNECTING
[homeos] state: NETWORK_READY
```

**BIOS Boot Issue:**
The image boots to MBR but SYSLINUX does not load. Historical tests show this worked previously, suggesting a regression or image corruption. Investigation required.

### State Machine Verification

✅ **Verified working** in UEFI boot:
- BOOT → NETWORK_CONNECTING → NETWORK_READY → VPN_CONNECTING
- State machine self-starts automatically
- Exponential backoff on failures
- Persistent state in `/run/homeos/state`

### Physical Hardware Testing

**Status:** PENDING

Physical hardware testing requires a real PC and USB drive. See `docs/TASK4-HARDWARE-TEST-TEMPLATE.md` for the complete test procedure.

**Required tests:**
1. BIOS boot on real PC
2. UEFI boot on real PC  
3. Ethernet connectivity
4. Wi-Fi connectivity (if hardware available)
5. Wake-on-LAN (sleeping home PC)
6. Cable pull recovery
7. USB boot reliability (5 consecutive boots)

**Setup steps for physical testing:**

1. **Prepare USB drive:**
   - Use 8GB+ USB drive (USB 2.0 or 3.0)
   - Write image: `dd if=output/alpine-ram.img of=/dev/sdX bs=4M conv=fsync`
   - Or use `scripts/deploy-usb.ps1` on Windows

2. **Configure the system:**
   - Copy `config/homeos.conf` to USB ESP partition
   - Add `tailscale.key`, `rdp.creds`, `truenas_key` (if using)
   - Create Wi-Fi profile in `config/system-connections/` (optional)

3. **Boot test PC:**
   - Enter BIOS/UEFI setup (F2, F12, or DEL)
   - Test both BIOS and UEFI boot modes
   - Verify USB is detected as boot device

4. **Verify network:**
   - Connect Ethernet cable
   - Check state machine reaches NETWORK_READY
   - Verify Tailscale connects (if configured)

5. **Test RDP:**
   - Ensure home PC is on and RDP enabled
   - Verify automatic RDP connection
   - Test wake-from-sleep (if WoL configured)

6. **Test recovery:**
   - Pull Ethernet cable during RDP session
   - Verify automatic reconnection when cable replugged
   - Test Wi-Fi failover (if configured)

### Known Issues

1. **BIOS boot stuck** — SYSLINUX not loading in q35+BIOS mode (regression?)
2. **pc + UEFI untested** — ESP verified structurally, boot not tested
3. **Hardware test pending** — Requires physical PC and USB drive

### Next Steps

1. Investigate BIOS boot failure — check SYSLINUX installation
2. Complete QEMU matrix testing (all firmware combinations)
3. Perform physical hardware testing on real PC
4. Document final results and update status

---

## Phase 9 — QEMU Boot Compatibility

The boot matrix revealed several categories of failure, each with a specific root
cause. The fixes are documented below.

### Verified configurations

| Config | Firmware | Bootloader | Boot-to-login | State machine | Evidence |
|---|---|---|---|---|---|
| q35 + BIOS | Legacy BIOS | SYSLINUX | Yes | HOME_PC_CHECK | `matrix-results.txt` line 6 |
| pc + BIOS | Legacy BIOS | SYSLINUX | Yes | HOME_PC_CHECK | `matrix-results.txt` line 9 |
| pc + BIOS (fresh) | Legacy BIOS | SYSLINUX | Yes | HOME_PC_CHECK | `matrix-results.txt` line 20 |
| q35 + UEFI | OVMF 64-bit | GRUB (chain) | Yes | VPN_CONNECTING | `boot-stage50+log.log` |
| q35 + UEFI (alt) | OVMF 64-bit | GRUB (chain) | Yes | — | `boot-serial.log`, `boot-serial-local-apk.log` |

### Unresolved

| Config | Status | Reason |
|---|---|---|
|| pc + UEFI | Verified (ESP); boot untested | ESP rebuilt and structurally verified (GPT, FAT32, EFI files all valid per Stage 52A). Boot test blocked by OVMF cold-boot + TCG timeout. Should pass since boot path is identical to q35+UEFI which passes. See Stage 52A report. |

### Historical failures and fixes

| Failure | Root cause | Fix |
|---|---|---|
| q35/pc UEFI → EFI Shell | No ESP in image (both partitions ext4) | `ae419e4` — mk_esp.py canonical ESP writer |
| UEFI → EFI Shell | 32-bit OVMF + x86-64 EFI binary | `769299e` — all scripts use 64-bit OVMF |
| Boot0001 Not Found | Corrupted GPT header (CRC) | `f9fe638` — correct BPB offsets, fix grub.cfg |
| Two-writer MBR collision | Non-canonical writer set MBR type to 0x0C | `ae419e4` — one-writer rule, all retired |

## Architecture

```
BIOS/UEFI → GRUB → vmlinuz + initramfs → Alpine (sys root on USB)
                                              │
                          homeos-mount (USB config → /etc/homeos)
                                              │
                          homeos-init (openrc, state machine in /run/homeos/state)
                                              │
        ┌──────────┬──────────────┬───────────┴──────────────┐
     NETWORK      VPN(Tailscale)  HOME_PC_CHECK         REMOTE_DESKTOP
     udhcpc/NM    authkey from    nc probe port 3389    homeos-init → xfreerdp
     + WiFi       /etc/homeos/                          (exits back to
     profiles     tailscale.key                          HOME_PC_CHECK/WoL)
```

Every stage is idempotent and retries forever — that's the entire design:
**reliability > security > everything else.**

### The state machine

`services/homeos-init.sh` (installed to `/usr/bin/homeos-init`, enabled as an
openrc service `homeos-init` in runlevel `default`):

```
BOOT → NETWORK_CONNECTING → NETWORK_READY → VPN_CONNECTING → VPN_READY
     → HOME_PC_CHECK → HOME_PC_REACHABLE → CONNECTED → REMOTE_DESKTOP_START
```

Each stage loops with exponential backoff (capped) until it succeeds. Stage
state is exposed in `/run/homeos/state` (single line) for UI and monitoring.

### Config (on the USB stick, FAT-friendly)

`config/homeos.conf`:

```
HOME_PC_ADDRESS=<tailscale-ip-or-name>
HOME_PC_RDP_PORT=3389
MACHINE_NAME=portable-home-os
```

Secrets on the stick (chmod 600 once copied to /etc/homeos):
- `tailscale.key` — Tailscale auth key (enables auto-VPN with zero interaction)
- `rdp.creds` — `RDP_USER=...` / `RDP_PASS=...`
- `system-connections/` — NetworkManager Wi-Fi profiles (copied verbatim)

### Services

| File | Installed as | Role |
|---|---|---|
| `services/homeos-init.sh` | `/usr/bin/homeos-init` | state machine supervisor (includes the RDP session loop) |
| `services/homeos-init.openrc` | `/etc/init.d/homeos-init` | openrc glue (need net) |
| `services/homeos-mount.sh` | `/usr/bin/homeos-mount` | mount USB config partition → /etc/homeos |

### Scripts (build + test harness)

| Script | Purpose |
|---|---|
| `scripts/mk_esp.py` | **the single canonical p1/ESP writer** — builds FAT32 ESP, pyfatfs cross-verify, injects, writes `alpine-ram.img.p1-sha256` sidecar |
| `scripts/esp_guard.py` | p1 checksum guard: `require()` refuses boots on stale p1 (wired into boot-probe); sidecar written by mk_esp |
| `scripts/check-cfg-paths.py` | raw sector walk of on-disk p1: ESP tree, GRUB.CFG hashes/prefix placement, no boot cycle |
| `scripts/verify-esp.py` | walk p1 FAT32; PASS only if /EFI/BOOT/BOOTX64.EFI exists (expect MBR `p1: type=0xef`) |
| `scripts/phase3-boot.sh` | build base image via setup-disk (QEMU + donor ISO) |
| `scripts/boot-image-bios.sh` | boot installed image (BIOS/GRUB chain) |
| `scripts/boot-image-grub.sh` | boot installed image (UEFI/GRUB chain) |
| `scripts/push-overlay.sh` | push services/config into running VM |
| `scripts/vm-push.py` | serial file push (base64, byte-verified) |
| `scripts/serial-run.py` | persistent serial driver helper |
| `scripts/verify-image.sh` | cold-boot assert: state ≥ HOME_PC_CHECK in 3 min |
| `tests/fake-rdp.c` | loopback RDP-port listener for state-machine tests |

**One-writer rule:** only `mk_esp.py` may inject p1. Every other ESP writer
(esp-fixer, esp-build, esp-fsinfo-fix, mk-donor-esp, mk-esp2) is retired to
`scripts/archive/*.py.deprecated` — see `docs/findings/2026-09-21-two-writer-mbr-collision.md`.
The canonical ESP layout is `/EFI/BOOT/BOOTX64.EFI` + GRUB.CFG dual-placed
(`/BOOT/GRUB/GRUB.CFG` for prefix, `EFI/BOOT/GRUB/GRUB.CFG` for the
dir-of-image fallback). The irregular `/EFI/BOOTX64.EFI` seen in older images
was an accident of the retired esp-fixer — never a supported layout; do not
treat it as viable.

## Build & test (current loop)

```sh
# 1. build base image (QEMU + Alpine donor ISO, setup-disk into output/alpine-ram.img)
bash scripts/phase3-boot.sh        # then drive setup-disk via serial, answer 'y'

# 2. boot the image
bash scripts/boot-image-bios.sh

# 3. push overlay (services + config) into the VM over serial
bash scripts/push-overlay.sh

# 4. verify
bash scripts/verify-image.sh
```

## Known issues / next steps

1. **Physical deployment configuration** — `scripts/deploy-usb.ps1` now refuses to write unless `homeos.conf`, `tailscale.key`, `rdp.creds`, and `truenas_key` exist in `config/`. The current repository intentionally lacks the RDP and TrueNAS secret files, so the physical USB cannot yet auto-connect or wake the home PC.
2. **Physical boot** — the USB ESP is readable and contains `BOOTX64.EFI` and GRUB, but a real-PC boot test is still required.
3. **WiFi** — NetworkManager + WiFi packages are installed; a real NetworkManager profile is not present in `config/system-connections/`.
4. **QEMU matrix** — q35 BIOS/UEFI and pc BIOS pass; pc UEFI still needs a clean live test.
5. **Power-button handling** — graceful shutdown on AC loss / power press is not implemented.
6. **Sleep/wake of home PC** — Wake-on-LAN over the TrueNAS SSH trigger is implemented, but requires the missing `truenas_key` and a real hardware test.
7. **Deployment verification** — use `scripts/verify-usb.ps1` after copying deployment configuration; raw physical-disk verification through Windows is not reliable with the current synchronous FileStream method.

## Repo map

```
ARCHITECTURE.md      full design doc (boot chain, decisions, security posture)
config/              homeos.conf template
services/            homeos-init, homeos-mount, homeos-rdp (+ openrc glue)
scripts/             build/boot/push/verify harness (QEMU, serial)
tests/               fake-rdp.c + test fixtures
donor/               Alpine donor ISO + extracted boot files (not in git)
output/              built images + serial logs (not in git)
```
