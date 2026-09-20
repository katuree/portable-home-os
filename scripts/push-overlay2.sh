#!/bin/bash
# push-overlay2.sh — push the WoL fix + Phase 8 statusd into the running VM.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
PY=python
PUSHER="$ROOT/scripts/vm-push.py"

for f in services/homeos-wol.sh services/homeos-statusd.sh services/homeos-statusd.openrc config/homeos.conf; do
  echo "push $f"
  $PY "$PUSHER" "$f" "/tmp/$(basename "$f")" || echo "push FAILED: $f"
done

$PY - <<'EOF'
import importlib.util, time
spec=importlib.util.spec_from_file_location("sr", "scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
def send(cmd, wait=15, settle=6):
    s=sr.connect(); sr.drain(s,0.5,0.3)
    s.sendall((cmd+"\r").encode())
    o=sr.drain(s, wait, settle); s.close(); return o
cmds = [
 "install -m 0755 /tmp/homeos-wol.sh /usr/bin/homeos-wol",
 "install -m 0755 /tmp/homeos-statusd.sh /usr/bin/homeos-statusd",
 "cp /tmp/homeos-statusd.openrc /etc/init.d/homeos-statusd",
 "mkdir -p /etc/homeos && cp /tmp/homeos.conf /etc/homeos/homeos.conf",
 "sh -n /usr/bin/homeos-wol && sh -n /usr/bin/homeos-statusd && echo SYNTAX_OK",
 "/usr/bin/homeos-wol <HOME_PC_MAC>; echo WOL_TEST_EXIT=$?",
 "echo OVERLAY2_DONE",
]
for c in cmds:
    print(send(c, wait=20, settle=8)[-220:])
EOF
echo "overlay2 pushed"
