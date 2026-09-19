#!/bin/bash
# push-overlay.sh — push all repo services/config into the running VM via serial,
# then install them. Usage: VM must be running (scripts/boot-image-bios.sh).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
PY=python
PUSHER="$ROOT/scripts/vm-push.py"

for f in services/homeos-init.sh services/homeos-mount.sh config/homeos.conf; do
  echo "push $f"
  $PY "$PUSHER" "$f" "/tmp/$(basename "$f")"
done

# install into image
$PY - <<'EOF'
import importlib.util, time
spec=importlib.util.spec_from_file_location("sr", "scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
def send(cmd, wait=15, settle=6):
    s=sr.connect(); sr.drain(s,0.5,0.3)
    s.sendall((cmd+"\r").encode())
    o=sr.drain(s, wait, settle); s.close(); return o
for c in [
 "install -m 0755 /tmp/homeos-init.sh /usr/bin/homeos-init",
 "install -m 0755 /tmp/homeos-mount.sh /usr/bin/homeos-mount",
 "mkdir -p /etc/homeos && cp /tmp/homeos.conf /etc/homeos/homeos.conf",
 "rc-update add homeos-init default 2>/dev/null; echo OVERLAY_DONE",
]:
    print(send(c, wait=15, settle=6)[-150:])
EOF
echo "overlay pushed"
