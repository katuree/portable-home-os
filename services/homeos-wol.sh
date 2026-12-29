#!/bin/sh
# homeos-wol — Wake-on-LAN for the home PC, run from the portable stick.
#   1) TrueNAS trigger (primary): ssh to TrueNAS -> 'sh /root/wakepc.sh'
#      TrueNAS broadcasts the magic packet on the home LAN — proven working.
#   2) direct magic packet (fallback, only same-LAN): busybox-safe, no python.
# Config (homeos.conf): HOME_PC_MAC, WOL_TRUENAS_SSH (e.g. root@<TRUENAS_IP>),
#   TRUENAS_SSH_KEY (default /etc/homeos/truenas_key)
MAC=${1:-}
MACC=$(echo "$MAC" | tr 'a-f' 'A-F' | sed 's/[^0-9A-F]//g')
WOL_TRUENAS_SSH=${WOL_TRUENAS_SSH:-}
TRUENAS_SSH_KEY=${TRUENAS_SSH_KEY:-/etc/homeos/truenas_key}

# 1) TrueNAS trigger (most reliable) — only when a target is configured
if [ -n "$WOL_TRUENAS_SSH" ] && [ -f "$TRUENAS_SSH_KEY" ]; then
  out=$(ssh -i "$TRUENAS_SSH_KEY" -o ConnectTimeout=6 -o BatchMode=yes \
        -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile=/run/homeos/ssh_known_hosts \
        "$WOL_TRUENAS_SSH" 'sh /root/wakepc.sh' 2>&1)
  if [ $? -eq 0 ]; then
    echo "$out" | sed 's/^/[wol-truenas] /'
    echo "[wol] TrueNAS wake triggered via $WOL_TRUENAS_SSH"
    exit 0
  fi
  echo "[wol] TrueNAS ssh failed, trying direct magic packet"
else
  echo "[wol] TrueNAS trigger not configured (WOL_TRUENAS_SSH + key), trying direct magic packet"
fi

# 2) direct magic packet (busybox-safe: hex->octal, printf octal escapes only)
if [ ${#MACC} -eq 12 ]; then
  oct=""
  i=0
  while [ $i -lt 12 ]; do
    b=$(echo "$MACC" | cut -c$((i*2+1))-$((i*2+2)))
    d=$(printf '%d' "0x$b")
    oct="$oct\\$(printf '%03o' "$d")"
    i=$((i+1))
  done
  {
    printf '\377\377\377\377\377\377'
    i=0
    while [ $i -lt 16 ]; do printf "$oct"; i=$((i+1)); done
  } | nc -w 2 -u 255.255.255.255 9 2>/dev/null \
    && echo "[wol] direct magic packet sent via nc" \
    || echo "[wol] direct packet failed (expected off-LAN)"
fi
