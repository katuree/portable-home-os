#!/bin/sh
# homeos-wol — Send Wake-on-LAN magic packet to wake the home PC.
#
# Usage: homeos-wol <MAC> <IP_ADDRESS>
#
# Wake-on-LAN methods (in order of preference):
#   1. TrueNAS SSH trigger (if WOL_TRUENAS_SSH is configured) — works across subnets
#   2. Direct magic packet (always available) — works only on same LAN/subnet
#
# The direct magic packet uses the MAC address and broadcasts on port 9 (or 7).
# This is a fallback when TrueNAS is not configured or unreachable.

set -u

if [ $# -lt 1 ]; then
  echo "Usage: $0 <MAC> [IP_ADDRESS]" >&2
  exit 1
fi

MAC="$1"
IP="${2:-}"

# Validate MAC address format (XX:XX:XX:XX:XX:XX or XX-XX-XX-XX-XX-XX)
case "$MAC" in
  [0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f] | \
  [0-9A-Fa-f][0-9A-Fa-f]-[0-9A-Fa-f][0-9A-Fa-f]-[0-9A-Fa-f][0-9A-Fa-f]-[0-9A-Fa-f][0-9A-Fa-f]-[0-9A-Fa-f][0-9A-Fa-f]-[0-9A-Fa-f][0-9A-Fa-f]) ;;
  *)
    echo "[wol] invalid MAC address: $MAC" >&2
    exit 1
    ;;
esac

# Normalize MAC to uppercase with colons
MAC_UPPER=$(echo "$MAC" | tr 'a-f' 'A-F' | sed 's/-/:/g')

# Try TrueNAS SSH trigger first (if configured)
TRUENAS_SSH="${WOL_TRUENAS_SSH:-}"
TRUENAS_KEY="${TRUENAS_SSH_KEY:-/etc/homeos/truenas_key}"

if [ -n "$TRUENAS_SSH" ] && [ -r "$TRUENAS_KEY" ]; then
  echo "[wol] trying TrueNAS SSH trigger: $TRUENAS_SSH"
  # Use sshpass or ssh with key to trigger WoL on TrueNAS
  # TrueNAS should have a script or command to send WoL
  if ssh -i "$TRUENAS_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 "$TRUENAS_SSH" \
      "wakeonlan $MAC_UPPER" 2>/dev/null; then
    echo "[wol] TrueNAS trigger succeeded"
    exit 0
  elif ssh -i "$TRUENAS_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=5 "$TRUENAS_SSH" \
      "etherwake -i <LAN_INTERFACE> $MAC_UPPER" 2>/dev/null; then
    echo "[wol] TrueNAS trigger succeeded (etherwake)"
    exit 0
  else
    echo "[wol] TrueNAS trigger failed, falling back to direct magic packet"
  fi
fi

# Direct magic packet fallback (same LAN only)
echo "[wol] sending direct magic packet to $MAC_UPPER"

# Construct magic packet: 6x FF + 16x MAC
# Convert MAC to hex bytes
MAC_HEX=$(echo "$MAC_UPPER" | sed 's/://g')

# Use printf to construct the packet
# 6 bytes of 0xFF, then 16 repetitions of the 6-byte MAC
printf '\xff\xff\xff\xff\xff\xff' > /tmp/wol-packet
i=0
while [ $i -lt 16 ]; do
  # Convert hex to binary and append
  printf "$(echo "$MAC_HEX" | sed 's/\(..\)/\\x\1/g' | tr -d '\n')" >> /tmp/wol-packet
  i=$((i + 1))
done

# Send via broadcast (port 9 or 7)
# Try common broadcast addresses
for bcast in 255.255.255.255 192.168.1.255 192.168.0.255 10.0.0.255; do
  # Use nc or bash /dev/udp to send UDP packet
  if command -v nc >/dev/null 2>&1; then
    nc -u -w1 "$bcast" 9 < /tmp/wol-packet 2>/dev/null || true
    nc -u -w1 "$bcast" 7 < /tmp/wol-packet 2>/dev/null || true
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c "import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1); s.sendto(open('/tmp/wol-packet','rb').read(), ('$bcast', 9))" 2>/dev/null || true
  fi
done

rm -f /tmp/wol-packet

echo "[wol] direct magic packet sent (may not work if not on same LAN)"
exit 0
