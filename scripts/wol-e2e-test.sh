#!/bin/bash
# wol-e2e-test.sh — end-to-end Wake-on-LAN test of the stick's state machine,
# against YOUR real home PC (<HOME_PC_NAME> @ <HOME_PC_TAILNET_IP>).
#
# Prereqs: VM running (boot-image-bios.sh), python, serial helpers in scripts/.
# Test flow:
#   1. push config (tailnet IP, MAC, TrueNAS trigger) + ssh key to VM
#   2. restart state machine -> should sit at HOME_PC_CHECK (PC asleep)
#   3. after ~6 probes state machine fires homeos-wol
#   4. homeos-wol ssh's TrueNAS -> /root/wakepc.sh -> magic packet on LAN
#   5. PC wakes -> state machine sees RDP open -> CONNECTED -> xfreerdp
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -W)"
PY=python

# 1) push key + config
$PY scripts/vm-push.py config/homeos.conf /tmp/homeos.conf
# push truenas ssh key (private key used by homeos-wol; 600 on stick)
$PY scripts/vm-push.py ~/.ssh/hermes_truenas /tmp/truenas_key || true
$PY - <<'EOF'
import importlib.util
spec=importlib.util.spec_from_file_location("sr","scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
def send(cmd, wait=12, settle=5):
    s=sr.connect(); sr.drain(s,0.5,0.3)
    s.sendall((cmd+"\r").encode())
    o=sr.drain(s, wait, settle); s.close(); return o
print(send("install -m 644 /tmp/homeos.conf /etc/homeos/homeos.conf && install -m 600 /tmp/truenas_key /etc/homeos/truenas_key && echo CFG_OK", wait=12, settle=5))
print(send("rc-service homeos-init restart 2>&1 | tail -1", wait=30, settle=12))
print(send("sleep 70; echo STATE=$(cat /run/homeos/state); grep wol /tmp/homeos.log 2>/dev/null || cat /run/homeos/log 2>/dev/null | tail -5", wait=80, settle=15))
EOF
