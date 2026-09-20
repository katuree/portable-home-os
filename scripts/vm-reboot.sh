#!/bin/bash
# vm-reboot.sh — sync, unmount everything we can, then reboot the VM via QEMU monitor (Ctrl-Alt-Del).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
python - "$ROOT" <<'EOF'
import sys, importlib.util, time, socket
root=sys.argv[1]
spec=importlib.util.spec_from_file_location("sr", root+"/scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
s=sr.connect(); sr.drain(s,0.5,0.3)
for c in ["umount -R /mnt/root 2>/dev/null; umount -R /mnt/esp 2>/dev/null; umount /work 2>/dev/null; sync; sync",
          "systemctl stop homeos-init 2>/dev/null; kill $(pgrep -f homeos) 2>/dev/null; umount -l /boot 2>/dev/null; sync; echo READY_TO_REBOOT"]:
    s.sendall((c+"\r").encode()); print(sr.drain(s,10,4)[-80:])
s.close()
m=socket.create_connection(("127.0.0.1",8888), timeout=5)
m.sendall(b"system_reset\n"); time.sleep(1); m.close()
print("RESET_SENT")
EOF