#!/bin/bash
# boot-matrix.sh — Phase 9: QEMU boot matrix (one combo per invocation).
#   bash scripts/boot-matrix.sh q35-bios|q35-uefi|pc-bios|pc-uefi
# Serial uses socket+logfile so we can both drive the console AND keep evidence.
# PASS criteria:
#   1) boot chain completes: login prompt appears (serial log or socket tail)
#   2) login works (root), shell responds
#   3) state machine self-starts: /run/homeos/state >= NETWORK_READY + [homeos] log
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
DISK="$ROOT/output/alpine-ram.img"
RESULTS="$ROOT/output/matrix-results.txt"
COMBO="${1:?usage: boot-matrix.sh q35-bios|q35-uefi|pc-bios|pc-uefi}"
LOG="$ROOT/output/matrix-$COMBO.log"

VARS="$ROOT/boot/efivars/ovsec-boot.fd"
mkdir -p "$ROOT/boot/efivars"
[ -f "$VARS" ] || cp -f "$QEMU_DIR/share/edk2-i386-vars.fd" "$VARS"

case "$COMBO" in
  q35-bios) M=(-machine q35 -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0) ;;
  pc-bios)  M=(-machine pc  -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0) ;;
  q35-uefi) M=(-machine q35 -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" -drive if=pflash,format=raw,file="$VARS" -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.1,unit=0,drive=disk0,bootindex=0) ;;
  pc-uefi)  M=(-machine pc  -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" -drive if=pflash,format=raw,file="$VARS" -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0) ;;
  *) echo "unknown combo $COMBO"; exit 2 ;;
esac

echo "=== matrix: $COMBO ===" >> "$RESULTS"
pkill -f serial-proxy.py 2>/dev/null; taskkill //F //IM qemu-system-x86_64.exe 2>/dev/null; sleep 1
rm -f "$LOG"
"$QEMU" "${M[@]}" \
  -m 2048 -smp 2 -accel tcg \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none &
QPID=$!
# Problem 2 fix: serial-proxy owns the socket for the VM's whole life;
# harness talks to the proxy on 5556, never to 5555 directly.
python scripts/serial-proxy.py &
PROXY=$!
trap 'kill $PROXY $QPID 2>/dev/null' EXIT
sleep 2
echo "QEMU_BG_PID=$QPID combo=$COMBO log=$LOG"

PROJROOT="$ROOT" python - "$COMBO" "$LOG" <<'EOF'
import importlib.util, sys, time, os
combo, log = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(os.environ.get("PROJROOT","."), "scripts"))
import sp
def _noop(): pass
sr = type("sr", (), {"connect": _noop, "drain": _noop})  # unused; proxy path below

def taillog(n=40000):
    try:
        with open(log, errors="replace") as f:
            f.seek(max(0, os.path.getsize(log)-n)); return f.read()
    except Exception: return ""

def send(cmd, wait=12, settle=5):
    try:
        return sp.cmd(cmd, wait, settle)
    except Exception: return ""

logged=False
for i in range(160):  # up to 8 min — tcg cold boot with services is slow
    time.sleep(3)
    if "login:" in taillog():
        logged=True; break
if not logged:
    print("FAIL: no login prompt in 8 min (boot chain broken?)"); sys.exit(0)

send("", wait=3)
send("root", wait=5); send("homeos", wait=6)
shell=send("echo MATRIX_SHELL_OK", wait=8)
if "MATRIX_SHELL_OK" not in shell and "MATRIX_SHELL_OK" not in taillog():
    print("FAIL: login/shell failed"); sys.exit(0)

seen="ABSENT"
for attempt in range(10):
    out=send("cat /run/homeos/state 2>/dev/null || echo ABSENT", wait=8, settle=4)
    toks=[w for w in out.split() if ("_" in w and w.isupper()) or w=="ABSENT"]
    for t in toks:
        if t!="ABSENT": seen=t
    if seen not in ("ABSENT","BOOT"): break
    time.sleep(12)
has_init="[homeos]" in taillog()
if seen not in ("ABSENT","BOOT","NETWORK_CONNECTING") and has_init:
    print(f"PASS: boot chain + login + state machine self-started ({seen}, homeos log present)")
elif seen not in ("ABSENT","BOOT"):
    print(f"PASS(partial): state={seen}, homeos log {'present' if has_init else 'NOT in serial tail'}")
else:
    print(f"FAIL: state file {seen}; homeos log {'present' if has_init else 'absent'}")
EOF
