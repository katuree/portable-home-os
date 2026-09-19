#!/bin/sh
# homeos-wol — Wake-on-LAN for the home PC, run from the portable stick.
#   1) TrueNAS trigger: ssh to TrueNAS (LAN address; add it to your tailnet
#      or a site-to-site VPN so the stick can reach it) → run /root/wakepc.sh.
#      TrueNAS broadcasts the magic packet on the home LAN — proven working.
#   2) direct magic packet from the stick (works only when on the same LAN;
#      routers usually drop directed broadcasts otherwise).
# Config keys (homeos.conf):
#   HOME_PC_MAC            — MAC of home PC NIC (used by direct fallback)
#   WOL_TRUENAS_SSH       — root@host for TrueNAS (default root@<TRUENAS_IP>)
#   TRUENAS_SSH_KEY       — private key path (default /etc/homeos/truenas_key)
MAC=${1:-}
MACC=$(echo "$MAC" | sed 's/[^0-9A-Fa-f]//g')
WOL_TRUENAS_SSH=${WOL_TRUENAS_SSH:-root@<TRUENAS_IP>}
TRUENAS_SSH_KEY=${TRUENAS_SSH_KEY:-/etc/homeos/truenas_key}

# 1) TrueNAS trigger (most reliable)
if [ -f "$TRUENAS_SSH_KEY" ]; then
  if ssh -i "$TRUENAS_SSH_KEY" -o ConnectTimeout=6 -o BatchMode=yes \
       -o StrictHostKeyChecking=accept-new \
       -o UserKnownHostsFile=/run/homeos/ssh_known_hosts \
       "$WOL_TRUENAS_SSH" 'sh /root/wakepc.sh' 2>&1 | sed 's/^/[wol-truenas] /'; then
    echo "[wol] TrueNAS wake triggered via $WOL_TRUENAS_SSH"
  else
    echo "[wol] TrueNAS ssh path failed, trying direct magic packet"
  fi
else
  echo "[wol] no ssh key at $TRUENAS_SSH_KEY, trying direct magic packet"
fi

# 2) direct magic packet (LAN-local best effort)
if [ ${#MACC} -eq 12 ]; then
  python3 - "$MACC" <<'PY'
import sys, socket
mac = sys.argv[1]
pkt = b'\xff'*6 + bytes.fromhex(mac)*16
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
try:
    s.sendto(pkt, ("255.255.255.255", 9)); print("[wol] direct magic packet sent")
except Exception as e:
    print("[wol] direct packet failed:", e)
PY
fi
