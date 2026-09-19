#!/bin/sh
# homeos-rdp.sh — launch xfreerdp in a loop against the config.
# Runs as a service (or spawned by homeos-init REMOTE_DESKTOP_START).
# Never blocks the state machine; reconnects forever with backoff.
CFG=/etc/homeos/homeos.conf
[ -r "$CFG" ] && . "$CFG"
HOME_PC_ADDRESS=${HOME_PC_ADDRESS:-home-pc}
HOME_PC_RDP_PORT=${HOME_PC_RDP_PORT:-3389}
CREDS=/etc/homeos/rdp.creds
[ -r "$CREDS" ] && . "$CREDS"

# build xfreerdp args (authfile keeps password off the process list)
FLAGFILE=/run/homeos/rdp.flags
umask 077
printf 'username=%s\npassword=%s\n' "${RDP_USER:-}" "${RDP_PASS:-}" > "$FLAGFILE"

delay=5
while true; do
  # wait until HOME_PC reachable
  while ! nc -z -w 3 "$HOME_PC_ADDRESS" "$HOME_PC_RDP_PORT" 2>/dev/null; do sleep 5; done
  # wait for a VT/console (weston/direct framebuffer). For now: console freerdp.
  xfreerdp /v:"$HOME_PC_ADDRESS" /port:"$HOME_PC_RDP_PORT" /authfile:"$FLAGFILE" \
      /size:workarea /dynamic-resolution /audio-mode:0 /cert:ignore \
      /glyph-cache /cache:bitmap:1024 -grab-mouse /scale-desktop:150 2>&1 | \
      sed 's/^/[rdp] /'
  rc=$?
  echo "[homeos-rdp] exited rc=$rc, retry in ${delay}s"
  sleep "$delay"
  delay=$((delay*2)); [ $delay -gt 60 ] && delay=60
done
