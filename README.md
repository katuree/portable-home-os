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
| 8 | Status UI | ⚠️ basic console banner done; graphical (weston) not started |
| 9 | QEMU boot matrix | pending |
| 10 | Physical USB stick | pending (needs hardware) |
| 11 | Optimization | pending |

Verified end-to-end on QEMU (2026-09-18): cold boot → login → state machine
self-starts → NETWORK_READY → VPN (skipped in test) → HOME_PC_CHECK →
HOME_PC_REACHABLE (fake RDP listener) → CONNECTED → xfreerdp launched →
reconnect loop with backoff. Logs: `output/boot-serial.log`, `output/phase*-serial.log`.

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
     udhcpc/NM    authkey from    nc probe port 3389    homeos-rdp → xfreerdp
     + WiFi       /etc/homeos/                          (forever-retry, backoff)
     profiles     tailscale.key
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
| `services/homeos-init.sh` | `/usr/bin/homeos-init` | state machine supervisor |
| `services/homeos-init.openrc` | `/etc/init.d/homeos-init` | openrc glue (need net) |
| `services/homeos-mount.sh` | `/usr/bin/homeos-mount` | mount USB config partition → /etc/homeos |
| `services/homeos-rdp.sh` | `/usr/bin/homeos-rdp` | xfreerdp forever-loop |
| `services/homeos-rdp.openrc` | `/etc/init.d/homeos-rdp` | openrc glue (need homeos-init) |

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

1. **Graphical UI (Phase 8)** — console banner works; weston/wallpaper +
   status overlay pending. Decide weston vs direct framebuffer.
3. **USB stick imaging (Phase 10)** — write image to real stick, verify the
   mount-from-USB path on hardware (`homeos-mount`). Needs a physical stick.
4. **WiFi** — NetworkManager + wifi packages installed; no profile loaded yet
   (needs real SSID/PSK in `system-connections/`).
5. **QEMU matrix (Phase 9)** — test q35+UEFI, q35+BIOS, pc+BIOS combos.
6. **Power-button handling** — graceful shutdown on AC loss / power press.
7. **Sleep/wake of home PC** — Wake-on-LAN over Tailscale before RDP probe
   (home PC asleep = OFFLINE forever otherwise).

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
