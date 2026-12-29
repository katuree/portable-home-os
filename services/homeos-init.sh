#!/bin/sh
# homeos-init — Portable Home OS state machine supervisor.
# BOOT -> NETWORK -> VPN -> HOME_PC_CHECK -> REMOTE_DESKTOP -> CONNECTED
# Every failure retries its own stage forever with backoff; never fatal.
# Runs under OpenRC (homeos-init service) as PID 1's supervised child.

CONF=/etc/homeos/homeos.conf
STATE=/run/homeos/state
RDP_CREDS=/etc/homeos/rdp.creds   # file with USER= and PASS= lines (0600, on USB)
UI_LOG=/dev/console
LOGDIR=/var/log/homeos
LOGFILE="$LOGDIR/homeos.log"
mkdir -p "$LOGDIR"
# Mount the USB config/diagnostic partition before any state or log recording.
# homeos-mount is intentionally invoked here because older images may not have
# an OpenRC entry for it; without this call USB diagnostics cannot persist.
if [ -x /usr/bin/homeos-mount ] && [ ! -f /run/homeos-usb-log-dir ]; then
  /usr/bin/homeos-mount >> "$LOGDIR/mount.log" 2>&1 || true
fi
if [ -f "$LOGFILE" ] && [ "$(wc -c < "$LOGFILE" 2>/dev/null || echo 0)" -gt 524288 ]; then
  mv -f "$LOGFILE" "$LOGFILE.1" 2>/dev/null || true
fi
record_usb_logs() {
  USBLOG=$(cat /run/homeos-usb-log-dir 2>/dev/null || true)
  [ -n "$USBLOG" ] && [ -d "$USBLOG" ] || return 0
  tmp="$USBLOG/.homeos-state.tmp"
  {
    date '+timestamp=%Y-%m-%dT%H:%M:%S%z'
    echo "state=$(cat "$STATE" 2>/dev/null || echo BOOT)"
    echo "network=$(cat /run/homeos/net 2>/dev/null || echo pending)"
    echo "step=$(cat /run/homeos/step 2>/dev/null || true)"
    echo "cmdline=$(cat /proc/cmdline 2>/dev/null || true)"
    echo "kernel=$(uname -a 2>/dev/null || true)"
    echo "usb_device=$(cat /run/homeos-usb-device 2>/dev/null || true)"
    echo '--- mounts ---'
    mount 2>/dev/null || true
    echo '--- graphics ---'
    ls -la /dev/dri /dev/fb0 2>&1 || true
    echo '--- modules ---'
    lsmod 2>/dev/null || true
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$USBLOG/state.txt" 2>/dev/null || true
  dmesg > "$USBLOG/dmesg.log" 2>/dev/null || true
  cp -f "$LOGFILE" "$USBLOG/homeos.log" 2>/dev/null || true
  cp -f /var/log/homeos/*.log "$USBLOG/" 2>/dev/null || true
  sync
}
record_usb_logs
(
  while :; do sleep 3; record_usb_logs; done
) &
USB_LOGGER_PID=$!
say() {
  msg="[homeos] $*"
  echo "$msg" > "$UI_LOG" 2>/dev/null || true
  printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$msg" >> "$LOGFILE" 2>/dev/null || true
}
set_state() { echo "$1" > "$STATE" 2>/dev/null; say "state: $1"; }

[ -r "$CONF" ] && . "$CONF"

HOME_PC_ADDRESS=${HOME_PC_ADDRESS:-}
HOME_PC_RDP_PORT=${HOME_PC_RDP_PORT:-3389}
RECONNECT_DELAY=${RECONNECT_DELAY:-5}
RECONNECT_BACKOFF_MAX=${RECONNECT_BACKOFF_MAX:-60}
NET_RETRY_MIN=${NET_RETRY_MIN:-5}
NET_RETRY_MAX=${NET_RETRY_MAX:-60}

# ---------- status UI (framebuffer text console) ----------
draw_status() {
  # Clear-ish banner on the console; xfreerdp will own the screen once connected.
  printf '\033[2J\033[H' > "$UI_LOG" 2>/dev/null
  {
    echo "  ===================  HOME OS  ==================="
    echo "  State:   $(cat "$STATE" 2>/dev/null)"
    echo "  Network: $(cat /run/homeos/net 2>/dev/null || echo pending)"
    echo "  VPN:     $(/usr/bin/tailscale ip -4 2>/dev/null || echo pending)"
    echo "  Home PC: ${HOME_PC_ADDRESS:-unset}"
    echo "  ================================================="
  } > "$UI_LOG" 2>/dev/null
}

# ---------- stage 1: network ----------
wait_network() {
  set_state NETWORK_CONNECTING
  tries=0; delay=$NET_RETRY_MIN
  while true; do
    # NetworkManager connected?
    if command -v nmcli >/dev/null 2>&1 && nmcli -t -f DEVICE,STATE device status 2>/dev/null | grep -qE ': connected'; then
      echo nmcli > /run/homeos/net
      set_state NETWORK_READY; return 0
    fi
    # Fallback: manual link+DHCP on first ethernet (headless, no NM connection)
    for dev in /sys/class/net/e*; do
      d=${dev##*/}
      [ "$d" = "lo" ] && continue
      ip link set "$d" up 2>/dev/null
      if udhcpc -i "$d" -n -q -t 5 >/dev/null 2>&1; then
        echo "$d via udhcpc" > /run/homeos/net
        set_state NETWORK_READY; return 0
      fi
    done
    tries=$((tries+1))
    say "network retry #$tries (wait ${delay}s)"
    sleep "$delay"
    delay=$((delay*2)); [ "$delay" -gt "$NET_RETRY_MAX" ] && delay=$NET_RETRY_MAX
  done
}

# ---------- stage 2: tailscale ----------
wait_vpn() {
  set_state VPN_CONNECTING
  # dev/test hook: HOMEOS_SKIP_VPN=1 in homeos.conf bypasses Tailscale
  # (e.g. LAN-only rigs). Never set this in a portable deployment.
  if [ "${HOMEOS_SKIP_VPN:-0}" = "1" ]; then
    say "HOMEOS_SKIP_VPN=1 — VPN stage bypassed (dev mode)"
    set_state VPN_READY; return 0
  fi
  # auth key file on USB (/etc/homeos is mounted from USB config partition)
  TSKEY=/etc/homeos/tailscale.key
  tries=0
  while true; do
    if [ -s "$TSKEY" ]; then
      KEY=$(cat "$TSKEY")
      /usr/bin/tailscale up --authkey="$KEY" --ssh=false >/dev/null 2>&1
    else
      /usr/bin/tailscale up >/dev/null 2>&1
    fi
    TSIP=$(/usr/bin/tailscale ip -4 2>/dev/null | head -1)
    if [ -n "$TSIP" ]; then
      say "tailscale ip: $TSIP"
      set_state VPN_READY; return 0
    fi
    tries=$((tries+1)); say "vpn retry #$tries"
    sleep 10
  done
}

# ---------- stage 3: home pc reachable (with Wake-on-LAN) ----------
# Config keys: HOME_PC_MAC (required for WoL), HOME_PC_WOL (default on),
# HOME_PC_WAKE_WAIT (seconds to wait after sending magic packet).
wait_homepc() {
  set_state HOME_PC_CHECK
  tries=0
  while true; do
    if nc -z -w 3 "$HOME_PC_ADDRESS" "$HOME_PC_RDP_PORT" 2>/dev/null; then
      set_state HOME_PC_REACHABLE; return 0
    fi
    tries=$((tries+1))
    # after a few probes, assume the PC is asleep → send WoL magic packet
    if [ "${HOME_PC_WOL:-1}" = "1" ] && [ -n "${HOME_PC_MAC:-}" ] \
       && [ $((tries % 6)) -eq 0 ]; then
      say "home PC not answering — sending Wake-on-LAN (${HOME_PC_MAC})"
      /usr/bin/homeos-wol "$HOME_PC_MAC" "$HOME_PC_ADDRESS" 2>&1 | while read -r l; do say "$l"; done
      sleep "${HOME_PC_WAKE_WAIT:-40}"   # give it time to boot
    fi
    printf '  HOME PC OFFLINE / Retry #%d\n' "$tries" > "$UI_LOG" 2>/dev/null
    sleep 10
  done
}

# ---------- stage 4: remote desktop loop ----------
run_rdp() {
  set_state REMOTE_DESKTOP_START
  delay=$RECONNECT_DELAY
  while true; do
    # The dashboard can pause the remote session without powering off the OS.
    if [ -e /run/homeos/logout ]; then
      set_state LOGGED_OUT
      sleep 2
      continue
    fi
    if [ -r "$RDP_CREDS" ]; then . "$RDP_CREDS"; fi
    # FreeRDP 3: /g: pass via pass:file? Use /u /p from env; NLA on, TOFU cert.
    /usr/bin/xfreerdp3 /v:"$HOME_PC_ADDRESS:$HOME_PC_RDP_PORT" \
        /u:"$RDP_USER" /p:"$RDP_PASS" \
        /f /gfx:rfx /network:auto +auto-reconnect \
        /sec-nla /cert:tofu /size:1920x1080 /bpp:32 2>>/var/log/homeos/rdp.err
    rc=$?
    say "rdp client exited rc=$rc; reconnect in ${delay}s"
    sleep "$delay"
    delay=$((delay*2)); [ "$delay" -gt "$RECONNECT_BACKOFF_MAX" ] && delay=$RECONNECT_BACKOFF_MAX
  done
}

# ---------- main ----------
mkdir -p /run/homeos
set_state BOOT

# config: /etc/homeos/homeos.conf (normally copied from USB by homeos-mount)
[ -r /etc/homeos/homeos.conf ] && . /etc/homeos/homeos.conf
# resolve home PC address (tailnet fallback)
HOME_PC_ADDRESS=${HOME_PC_ADDRESS:-}
if [ -z "$HOME_PC_ADDRESS" ] || [ "$HOME_PC_ADDRESS" = "home-pc" ]; then
  HOME_PC_ADDRESS=${HOME_PC_TAILNET_IP:-$HOME_PC_ADDRESS}
fi
HOME_PC_RDP_PORT=${HOME_PC_RDP_PORT:-3389}

if [ "$HOMEOS_RECOVERY" = "1" ]; then
  set_state RECOVERY
  say "recovery shell"
  exec /bin/sh
fi

wait_network
wait_vpn
draw_status
wait_homepc
set_state CONNECTED
run_rdp
