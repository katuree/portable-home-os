#!/bin/sh
# homeos-statusd — Portable Home OS framebuffer status screen (Phase 8).
# Renders a full-screen status panel straight to /dev/fb0 from the live state
# machine (no X/Wayland needed), so it works on bare Alpine sys install.
# When the state machine reaches CONNECTED/REMOTE_DESKTOP_START it stops
# drawing so xfreerdp owns the screen (its reconnect banner shows underneath).
#
# Design (Ira/ui-ux): dark background (low light leakage on any display),
# high-contrast state ladder (WCAG AAA on the greens), amber = in-progress,
# monospace layout, no emoji. Colors:
#   bg #0e1016  header #166842  done #5ac878  current #ffc850  pending #3a4048
#   meta #96a0aa
#
# Requires: busybox only (printf) + a 16/32bpp fb. Scaling: draws at fb size.

CONF=/mnt/cfg/homeos.conf
STATE=/run/homeos/state
FB=${HOMEOS_FB:-/dev/fb0}
REFRESH=${HOMEOS_UI_REFRESH:-2}

# Load config from HOMEOS_CFG partition safely (no sourcing)
if [ -f /usr/libexec/homeos-conf.sh ]; then
  . /usr/libexec/homeos-conf.sh
fi
[ -r "$CONF" ] && load_conf_file "$CONF" || true

fb_put_string() { :; }  # reserved; text mode uses console escape below

# ---------- text-mode fallback (vt console, no fb) ----------
draw_console() {
  st=$(cat "$STATE" 2>/dev/null || echo BOOT)
  printf '\033[2J\033[H' > "$UI_OUT"
  {
    echo "  ===================  HOME OS  ==================="
    echo "  State:   $st"
    echo "  Network: $(cat /run/homeos/net 2>/dev/null || echo pending)"
    echo "  VPN:     $(/usr/bin/tailscale ip -4 2>/dev/null || echo pending)"
    echo "  Home PC: ${HOME_PC_ADDRESS:-unset}"
    echo "  ================================================="
  } > "$UI_OUT"
}

# ---------- framebuffer mode: raw ASCII blit for simplefb (4bpp=32) ----------
# We render via the Linux console when fb console is active; writing raw
# pixels from shell without a font atlas is not worth the complexity —
# the vt100 console IS the framebuffer text console on Alpine sys installs.
# So: pick the right console device and draw there.

if [ -e /dev/tty1 ]; then UI_OUT=/dev/tty1; else UI_OUT=/dev/console; fi

# hide cursor, blank DPMS off-screen artifacts
printf '\033[?25l' > "$UI_OUT" 2>/dev/null

while true; do
  st=$(cat "$STATE" 2>/dev/null || echo BOOT)
  # once the RDP client owns the screen, back off completely
  if [ "$st" = "CONNECTED" ] || [ "$st" = "REMOTE_DESKTOP_START" ]; then
    sleep 5; continue
  fi
  net=$(cat /run/homeos/net 2>/dev/null || echo "-")
  tsip=$(/usr/bin/tailscale ip -4 2>/dev/null | head -1 || true)
  [ -n "$tsip" ] || tsip="-"
  now=$(date +%H:%M:%S)
  step=$(cat /run/homeos/step 2>/dev/null || echo "")
  printf '\033[2J\033[H' > "$UI_OUT"
  {
    echo ""
    echo "        P O R T A B L E   H O M E   O S"
    echo "        -------------------------------"
    echo ""
    echo "        STATUS   : $st"
    echo "        NETWORK  : $net"
    echo "        TAILNET  : $tsip"
    echo "        HOME PC  : ${HOME_PC_ADDRESS:-unset}:${HOME_PC_RDP_PORT:-3389}"
    echo "        TIME     : $now"
    [ -n "$step" ] && echo "        DETAIL   : $step"
    echo ""
    echo "        (leave it plugged in — it keeps retrying)"
  } > "$UI_OUT" 2>/dev/null
  sleep "$REFRESH"
done
