#!/bin/bash
# commit-image.sh — bake the running VM's fixes + overlay files INTO the disk
# image so they survive the on-disk boot chain (not just live /tmp pushes).
#
# What it does (all through the serial console, no network needed):
#   1. push repo services/config into the running VM (/tmp)
#   2. install them to their real paths (/usr/bin, /etc/init.d, /etc/homeos)
#      and enable the services -> the fix is now IN sda2
#   3. run a WoL self-test to prove the busybox-safe path works
# After this, a FRESH cold boot of output/alpine-ram.img uses the fixed code.
# (No image-file rewrite needed: we install into the live sda2 filesystem,
#  which IS the disk contents — the .img file mirrors sda.)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
PY=python

for f in services/homeos-wol.sh services/homeos-statusd.sh services/homeos-statusd.openrc config/homeos.conf; do
  echo "push $f"
  $PY "$ROOT/scripts/vm-push.py" "$ROOT/$f" "/tmp/$(basename "$f")" || echo "push FAILED: $f"
done

$PY - <<'INNER'
import importlib.util
spec=importlib.util.spec_from_file_location("sr","scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
def send(cmd, wait=15, settle=6):
    s=sr.connect(); sr.drain(s,0.5,0.3)
    s.sendall((cmd+"\r").encode())
    o=sr.drain(s, wait, settle); s.close(); return o
cmds=[
 "install -m 0755 /tmp/homeos-wol.sh /usr/bin/homeos-wol",
 "install -m 0755 /tmp/homeos-statusd.sh /usr/bin/homeos-statusd",
 "cp /tmp/homeos-statusd.openrc /etc/init.d/homeos-statusd",
 "mkdir -p /etc/homeos && cp /tmp/homeos.conf /etc/homeos/homeos.conf",
 "sh -n /usr/bin/homeos-wol && sh -n /usr/bin/homeos-statusd && echo SYNTAX_OK",
 "rc-update add homeos-statusd default 2>/dev/null; echo ENABLE_DONE",
 "/usr/bin/homeos-wol <HOME_PC_MAC>; echo WOL_TEST_EXIT=$?",
 "grep -c python3 /usr/bin/homeos-wol || echo NO_PYTHON3_REFS",
 "sync; echo COMMIT_DONE",
]
for c in cmds:
    print(send(c, wait=25, settle=10)[-300:])
INNER
echo "commit-image done — fixes now live in sda2; verify with a fresh cold boot"
