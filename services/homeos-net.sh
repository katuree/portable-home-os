#!/bin/sh
# Network bring-up for homeos (headless): wait for link, DHCP, set route.
# Used by homeos-init stage 1 as fallback when NM has no connection.
dev=${1:-eth0}
tries=0
while true; do
  ip link set "$dev" up 2>/dev/null
  if udhcpc -i "$dev" -n -q -t 5 >/dev/null 2>&1; then exit 0; fi
  tries=$((tries+1))
  sleep 5
done
