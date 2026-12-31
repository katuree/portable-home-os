#!/bin/sh
# homeos-init — Portable Home OS state machine supervisor.
# BOOT -> NETWORK -> VPN -> HOME_PC_CHECK -> CONNECTED -> REMOTE_DESKTOP (loop)
# Every failure retries its own stage forever with backoff; never fatal.
# When an RDP session ends (logout, crash, or the PC fell asleep) control
# returns to HOME_PC_CHECK so Wake-on-LAN runs again.
# Runs under OpenRC (homeos-init service) as PID 1's supervised child.
#
# Test hook: set HOMEOS_LIB_MODE=1 and *source* this file to get the stage
# functions without starting the supervisor (used by tests/run-tests.sh).

# ---------- paths (env-overridable for tests; defaults are production) ----------
# All settings read from HOMEOS_CFG partition mounted at /mnt/cfg
CONF=${HOMEOS_CONF:-/mnt/cfg/homeos.conf}
STATE_DIR=${HOMEOS_STATE_DIR:-/run/homeos}
STATE=$STATE_DIR/state
RDP_CREDS=${HOMEOS_RDP_CREDS:-/mnt/cfg/rdp.creds}   # file with RDP_USER=/RDP_PASS= lines
TSKEY=${HOMEOS_TS_KEY:-/mnt/cfg/tailscale.key}      # Tailscale auth key
TS_BIN=${HOMEOS_TS_BIN:-/usr/bin/tailscale}
WOL_BIN=${HOMEOS_WOL_BIN:-/usr/bin/homeos-wol}
UI_LOG=${HOMEOS_UI_LOG:-/dev/console}
LOGDIR=${HOMEOS_LOG_DIR:-/var/log/homeos}
LOGFILE="$LOGDIR/homeos.log"
# A session must last longer than this many seconds for the reconnect
# backoff to reset (a session that long was a real desktop session, not a
# failed connect). Default 60s per spec; overridable for fast tests.
SESSION_RESET_SECS=${HOMEOS_SESSION_RESET_SECS:-60}

mkdir -p "$LOGDIR" 2>/dev/null || true

say() {
  msg="[homeos] $*"
  echo "$msg" > "$UI_LOG" 2>/dev/null || true
  printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$msg" >> "$LOGFILE" 2>/dev/null || true
}
set_state() { echo "$1" > "$STATE" 2>/dev/null; say "state: $1"; }

# Mount the USB config/diagnostic partition before any state or log recording.
# homeos-mount is intentionally invoked here because older images may not have
# an OpenRC entry for it; without this call USB diagnostics cannot persist.
if [ -x /usr/bin/homeos-mount ] && [ ! -f /run/homeos-usb-log-dir ]; then
  /usr/bin/homeos-mount >> "$LOGDIR/mount.log" 2>&1 || true
fi
if [ -f "$LOGFILE" ] && [ "$(wc -c < "$LOGFILE" 2>/dev/null || echo 0)" -gt 524288 ]; then
  mv -f "$LOGFILE" "$LOGFILE.1" 2>/dev/null || true
fi

# config: /mnt/cfg/homeos.conf (read directly from HOMEOS_CFG partition)
# Parse safely — never execute config as shell code (prevents injection)
if [ -r "$CONF" ]; then
  # Safe KEY=value parser: handles spaces, quotes, $ in values
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|\#*) continue ;;
      *=*) ;;
      *) continue ;;
    esac
    
    key="${line%%=*}"
    value="${line#*=}"
    
    # Validate key (must be valid shell identifier)
    case "$key" in
      [A-Za-z_]*[A-Za-z0-9_]*) ;;
      *) continue ;;
    esac
    
    # Trim whitespace
    key=$(echo "$key" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    value=$(echo "$value" | sed 's/^[[:space:]]*//')
    
    # Remove surrounding quotes
    case "$value" in
      \"*\") value="${value#\"}"; value="${value%\"}" ;;
      \'*\') value="${value#\'}"; value="${value%\'}" ;;
    esac
    
    # Export safely (printf %q escapes special chars)
    export "$key=$(printf '%q' "$value")"
  done < "$CONF"
fi

# Extract HOME_PC_ADDRESS from config if present (for display in dashboard)
if [ -z "${HOME_PC_ADDRESS:-}" ]; then
  HOME_PC_ADDRESS=$(grep -E '^[[:space:]]*HOME_PC_ADDRESS[[:space:]]*=' "$CONF" 2>/dev/null | sed 's/^[^=]*=[[:space:]]*//' | sed 's/^"\(.*\)"$/\1/' | sed "s/^'\(.*\)'$/\1/" | head -1)
fi

HOME_PC_ADDRESS=${HOME_PC_ADDRESS:-}
HOME_PC_RDP_PORT=${HOME_PC_RDP_PORT:-3389}
RECONNECT_DELAY=${RECONNECT_DELAY:-5}
RECONNECT_BACKOFF_MAX=${RECONNECT_BACKOFF_MAX:-60}
NET_RETRY_MIN=${NET_RETRY_MIN:-5}
NET_RETRY_MAX=${NET_RETRY_MAX:-60}

# ---------- FreeRDP client detection ----------
# The image (Alpine, freerdp 3.31.0) provides /usr/bin/xfreerdp; Debian-style
# packages provide /usr/bin/xfreerdp3. Use whichever the system actually has
# instead of hardcoding one path.
detect_rdp_bin() {
  for c in xfreerdp3 xfreerdp; do
    p=$(command -v "$c" 2>/dev/null) && [ -n "$p" ] && { echo "$p"; return 0; }
  done
  return 1
}
RDP_BIN=${HOMEOS_RDP_BIN:-$(detect_rdp_bin || true)}

# ---------- status UI (framebuffer text console) ----------
draw_status() {
  # Clear-ish banner on the console; xfreerdp will own the screen once connected.
  printf '\033[2J\033[H' > "$UI_LOG" 2>/dev/null
  {
    echo "  ===================  HOME OS  ==================="
    echo "  State:   $(cat "$STATE" 2>/dev/null)"
    echo "  Network: $(cat "$STATE_DIR/net" 2>/dev/null || echo pending)"
    echo "  VPN:     $("$TS_BIN" ip -4 2>/dev/null || echo pending)"
    echo "  Home PC: ${HOME_PC_ADDRESS:-unset}"
    echo "  ================================================="
  } > "$UI_LOG" 2>/dev/null
}

# ---------- stage 1: network ----------
wait_network() {
  set_state NETWORK_CONNECTING
  tries=0; delay=$NET_RETRY_MIN
  while true; do
    # NetworkManager connected? `nmcli -t -f DEVICE,STATE device status`
    # prints terse lines like "eth0:connected" — match ':connected$' and
    # ignore lo, which is never the uplink.
    if command -v nmcli >/dev/null 2>&1 && \
       nmcli -t -f DEVICE,STATE device status 2>/dev/null \
       | grep -v '^lo:' | grep -qE ':connected$'; then
      echo nmcli > "$STATE_DIR/net"
      set_state NETWORK_READY; return 0
    fi
    # Fallback: manual link+DHCP on first ethernet (headless, no NM connection)
    for dev in /sys/class/net/e*; do
      d=${dev##*/}
      [ "$d" = "lo" ] && continue
      ip link set "$d" up 2>/dev/null
      if udhcpc -i "$d" -n -q -t 5 >/dev/null 2>&1; then
        echo "$d via udhcpc" > "$STATE_DIR/net"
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
  tries=0
  while true; do
    if [ -s "$TSKEY" ]; then
      KEY=$(cat "$TSKEY")
      "$TS_BIN" up --authkey="$KEY" --ssh=false >/dev/null 2>&1
    else
      "$TS_BIN" up >/dev/null 2>&1
    fi
    TSIP=$("$TS_BIN" ip -4 2>/dev/null | head -1)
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
      "$WOL_BIN" "$HOME_PC_MAC" "$HOME_PC_ADDRESS" 2>&1 | while read -r l; do say "$l"; done
      sleep "${HOME_PC_WAKE_WAIT:-40}"   # give it time to boot
    fi
    printf '  HOME PC OFFLINE / Retry #%d\n' "$tries" > "$UI_LOG" 2>/dev/null
    sleep 10
  done
}

# ---------- stage 4: one remote desktop session ----------
# Runs the FreeRDP client once and returns when it exits. The supervisor loop
# in main sends us back to wait_homepc, so Wake-on-LAN runs again if the PC
# fell asleep during the session.
#
# Security/robustness rules (do not regress):
#   - Password goes in via stdin (/from-stdin), NEVER /p: — argv is readable
#     by every process via /proc.
#   - /cert:tofu always. NEVER /cert:ignore.
#   - No +auto-reconnect: the client must EXIT on disconnect so the state
#     machine can re-probe and re-send WoL; internal reconnect would sit
#     forever against a sleeping PC.
run_rdp() {
  set_state REMOTE_DESKTOP_START
  if [ -z "$RDP_BIN" ]; then
    say "no FreeRDP client found (looked for xfreerdp3, xfreerdp) — cannot start RDP"
    RDP_SESSION_SECS=0
    return 127
  fi
  if [ -r "$RDP_CREDS" ]; then . "$RDP_CREDS"; fi
  RDP_T0=$(date +%s)
  printf '%s\n' "${RDP_PASS:-}" | "$RDP_BIN" \
      /v:"$HOME_PC_ADDRESS" /port:"$HOME_PC_RDP_PORT" \
      /u:"${RDP_USER:-}" /from-stdin \
      /f /gfx:rfx /network:auto \
      /sec-nla /cert:tofu /size:1920x1080 /bpp:32 \
      2>>"$LOGDIR/rdp.err"
  rc=$?
  RDP_SESSION_SECS=$(( $(date +%s) - RDP_T0 ))
  say "rdp client exited rc=$rc after ${RDP_SESSION_SECS}s"
  return "$rc"
}

# ---------- USB diagnostics logger ----------
record_usb_logs() {
  USBLOG=$(cat /run/homeos-usb-log-dir 2>/dev/null || true)
  [ -n "$USBLOG" ] && [ -d "$USBLOG" ] || return 0
  tmp="$USBLOG/.homeos-state.tmp"
  {
    date '+timestamp=%Y-%m-%dT%H:%M:%S%z'
    echo "state=$(cat "$STATE" 2>/dev/null || echo BOOT)"
    echo "network=$(cat "$STATE_DIR/net" 2>/dev/null || echo pending)"
    echo "step=$(cat "$STATE_DIR/step" 2>/dev/null || true)"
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

# ---------- test hook ----------
if [ "${HOMEOS_LIB_MODE:-0}" = "1" ]; then
  # Sourced by tests/run-tests.sh: functions are defined, supervisor not started.
  return 0 2>/dev/null || exit 0
fi

# ---------- main ----------
mkdir -p "$STATE_DIR"
set_state BOOT

record_usb_logs
(
  while :; do sleep 3; record_usb_logs; done
) &
USB_LOGGER_PID=$!
cleanup() { kill "$USB_LOGGER_PID" 2>/dev/null || true; }
trap cleanup EXIT
trap 'cleanup; exit 143' INT TERM

# resolve home PC address (tailnet fallback)
if [ -z "$HOME_PC_ADDRESS" ] || [ "$HOME_PC_ADDRESS" = "home-pc" ]; then
  HOME_PC_ADDRESS=${HOME_PC_TAILNET_IP:-$HOME_PC_ADDRESS}
fi

# Check if configured: config file must exist and have required settings
if [ ! -r "$CONF" ]; then
  set_state NOT_CONFIGURED
  say "No configuration found at $CONF"
  say "System is not configured. Create $CONF with HOME_PC_ADDRESS, HOME_PC_MAC, etc."
  # Stay in NOT_CONFIGURED state, don't try to connect
  while true; do
    sleep 10
  done
fi

# Check for required config values
if [ -z "$HOME_PC_ADDRESS" ] && [ -z "$HOME_PC_TAILNET_IP" ]; then
  set_state NOT_CONFIGURED
  say "Configuration incomplete: HOME_PC_ADDRESS or HOME_PC_TAILNET_IP required"
  say "Edit $CONF to configure the system"
  while true; do
    sleep 10
  done
fi

if [ "${HOMEOS_RECOVERY:-0}" = "1" ]; then
  set_state RECOVERY
  say "recovery shell"
  exec /bin/sh
fi

wait_network
wait_vpn
draw_status

# ---------- supervisor loop ----------
# Every RDP exit returns to HOME_PC_CHECK so Wake-on-LAN runs again. Backoff
# doubles after quick failures and resets after a session longer than
# SESSION_RESET_SECS (a real session just ended — reconnect fast).
backoff=$RECONNECT_DELAY
while true; do
  # Dashboard pause: the logout button holds the stick here until reconnect.
  if [ -e "$STATE_DIR/logout" ]; then
    set_state LOGGED_OUT
    sleep 2
    continue
  fi
  wait_homepc
  set_state CONNECTED
  run_rdp
  if [ "$RDP_SESSION_SECS" -gt "$SESSION_RESET_SECS" ]; then
    backoff=$RECONNECT_DELAY          # real session — reset backoff
  else
    backoff=$((backoff * 2))
    [ "$backoff" -gt "$RECONNECT_BACKOFF_MAX" ] && backoff=$RECONNECT_BACKOFF_MAX
  fi
  say "session ended; back to HOME_PC_CHECK (next probe in ${backoff}s)"
  sleep "$backoff"
done