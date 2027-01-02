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

# ---------- safe config loader ----------
# Load config from HOMEOS_CFG partition. Parse safely — never execute config
# as shell code (prevents injection). Values with spaces, quotes, $ are literal.
load_conf_file() {
  _conf_file="$1"
  [ -r "$_conf_file" ] || return 1

  while IFS= read -r _conf_line || [ -n "$_conf_line" ]; do
    case "$_conf_line" in
      ''|\#*) continue ;;
      *=*) ;;
      *) continue ;;
    esac

    _conf_key="${_conf_line%%=*}"
    _conf_value="${_conf_line#*=}"

    case "$_conf_key" in
      [A-Za-z_]*[A-Za-z0-9_]*) ;;
      *) continue ;;
    esac

    # Trim whitespace from key (pure parameter expansion, no subshells)
    while [ "${_conf_key#"${_conf_key%%[![:space:]]*}"}" != "$_conf_key" ]; do
      _conf_key="${_conf_key#"${_conf_key%%[![:space:]]*}"}"
    done
    while [ "${_conf_key%"${_conf_key##*[![:space:]]}"}" != "$_conf_key" ]; do
      _conf_key="${_conf_key%"${_conf_key##*[![:space:]]}"}"
    done

    # Trim leading whitespace from value (preserve trailing)
    while [ "${_conf_value#"${_conf_value%%[![:space:]]*}"}" != "$_conf_value" ]; do
      _conf_value="${_conf_value#"${_conf_value%%[![:space:]]*}"}"
    done

    # Remove one layer of surrounding quotes if present
    case "$_conf_value" in
      \"*\") _conf_value="${_conf_value#\"}"; _conf_value="${_conf_value%\"}" ;;
      \'*\') _conf_value="${_conf_value#\'}"; _conf_value="${_conf_value%\'}" ;;
    esac

    # Assign directly — value is literal, never shell-expanded.
    export "$_conf_key=$_conf_value"
  done < "$_conf_file"

  return 0
}

# Load main config
if [ -r "$CONF" ]; then
  load_conf_file "$CONF"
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

# ---------- Wi-Fi profile loader ----------
# Load NetworkManager profiles from HOMEOS_CFG/system-connections/*.nmconnection
# and activate them. Called once per wait_network retry loop.
load_wifi_profiles() {
  CFG_DIR=${HOMEOS_CFG_DIR:-/mnt/cfg}
  NM_CONNS="$CFG_DIR/system-connections"
  
  [ -d "$NM_CONNS" ] || return 0  # No Wi-Fi profiles directory — not an error
  
  # Check if NetworkManager is available
  command -v nmcli >/dev/null 2>&1 || return 0  # No NM — skip silently
  
  # Wait for NM to be ready (max 10 seconds)
  i=0
  while [ "$i" -lt 10 ]; do
    if nmcli -t -f DEVICE,STATE device status >/dev/null 2>&1; then
      break
    fi
    sleep 1
    i=$((i + 1))
  done
  
  # Import each .nmconnection file (idempotent — nmcli handles duplicates)
  for f in "$NM_CONNS"/*.nmconnection; do
    [ -f "$f" ] || continue
    
    # Use nmcli connection import to load the keyfile
    # This is idempotent and safe to call repeatedly
    nmcli connection import type keyfile file "$f" >/dev/null 2>&1 || true
  done
  
  # Try to bring up each profile (idempotent — already-connected profiles are no-ops)
  for conn in $(nmcli -t -f NAME connection show 2>/dev/null); do
    nmcli connection up "$conn" >/dev/null 2>&1 || true
  done
  
  return 0
}

# ---------- Wayland session discovery ----------
# homeos-init runs as an OpenRC service and does NOT inherit Weston's
# environment. Discover the live Wayland session (socket + runtime dir) at
# RDP time instead of assuming env vars are set. Weston (started by
# homeos-ui) creates $XDG_RUNTIME_DIR/wayland-<n> sockets; the default
# runtime dir for root is /run/user/0 (exported by homeos-ui) or /run/user/1000.
# Sets: WAYLAND_DISPLAY, XDG_RUNTIME_DIR (only if found and valid).
find_wayland_session() {
  _ws_dirs="/run/user/0 /run/user/1000 ${XDG_RUNTIME_DIR:-}"
  for _ws_d in $_ws_dirs; do
    [ -n "$_ws_d" ] && [ -d "$_ws_d" ] || continue
    # Prefer the lowest-numbered live wayland socket
    for _ws_s in "$_ws_d"/wayland-*; do
      [ -S "$_ws_s" ] || continue
      _ws_name=${_ws_s##*/}
      export WAYLAND_DISPLAY="$_ws_name"
      export XDG_RUNTIME_DIR="$_ws_d"
      return 0
    done
  done
  return 1
}

# ---------- FreeRDP client detection ----------
# Alpine v3.25 freerdp package provides: xfreerdp3 (X11), sdl-freerdp3 (SDL2,
# runs on Wayland via SDL_VIDEODRIVER=wayland), wlfreerdp3 (native Wayland).
# Under Wayland prefer sdl-freerdp3; fall back to wlfreerdp3, then X11 clients
# (which need Xwayland or a real X server). The client is chosen inside run_rdp
# AFTER find_wayland_session so the correct binary is used for the live session.
detect_rdp_bin() {
  if [ -n "${WAYLAND_DISPLAY:-}" ]; then
    for c in sdl-freerdp3 wlfreerdp3 xfreerdp3 xfreerdp; do
      p=$(command -v "$c" 2>/dev/null) && [ -n "$p" ] && { echo "$p"; return 0; }
    done
  else
    for c in xfreerdp3 xfreerdp sdl-freerdp3 wlfreerdp3; do
      p=$(command -v "$c" 2>/dev/null) && [ -n "$p" ] && { echo "$p"; return 0; }
    done
  fi
  return 1
}

# RDP_BIN is set at script start for initial status display only.
# The actual client used by run_rdp is chosen AFTER find_wayland_session.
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
  wifi_loaded=0
  while true; do
    # Load Wi-Fi profiles from HOMEOS_CFG once at startup (not every retry)
    if [ "$wifi_loaded" -eq 0 ]; then
      load_wifi_profiles
      wifi_loaded=1
    fi
    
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
# in main sends us back to HOME_PC_CHECK, so Wake-on-LAN runs again if the PC
# fell asleep during the session.
#
# Security/robustness rules (do not regress):
#   - Password goes in via stdin (/from-stdin), NEVER /p: — argv is readable
#     by every process via /proc.
#   - /cert:tofu always. NEVER /cert:ignore.
#   - No +auto-reconnect: the client must EXIT on disconnect so the state
#     machine can re-probe and re-send WoL; internal reconnect would sit
#     forever against a sleeping PC.
#
# The RDP client is chosen AFTER find_wayland_session so the correct binary is
# used for the live session. If no Wayland session is found yet, we wait and
# retry instead of falling back to X11 (which would fail under Weston).
run_rdp() {
  set_state REMOTE_DESKTOP_START
  
  # Parse RDP credentials safely (no sourcing, no printf %q)
  if [ -r "$RDP_CREDS" ]; then
    load_conf_file "$RDP_CREDS"
  fi
  
  # Trim trailing whitespace from RDP_USER and HOME_PC_ADDRESS (not password)
  # Trailing spaces in username broke login on some Windows machines
  if [ -n "${RDP_USER:-}" ]; then
    RDP_USER="${RDP_USER%"${RDP_USER##*[![:space:]]}"}"
  fi
  if [ -n "${HOME_PC_ADDRESS:-}" ]; then
    HOME_PC_ADDRESS="${HOME_PC_ADDRESS%"${HOME_PC_ADDRESS##*[![:space:]]}"}"
  fi
  
  # Wait for a Wayland session (Weston) to appear, then choose the client.
  # homeos-init runs as an OpenRC service and does not inherit Weston's env,
  # so we must discover the live session at RDP time. If no session is found
  # within the timeout, fall back to X11 (for headless/debug use).
  rdp_bin=""
  wl_wait_secs=${HOMEOS_WL_WAIT_SECS:-30}
  wl_waited=0
  while [ "$wl_waited" -lt "$wl_wait_secs" ]; do
    if find_wayland_session; then
      # We have a Wayland session — choose the Wayland-native client
      rdp_bin=$(detect_rdp_bin || true)
      break
    fi
    say "waiting for Wayland session (${wl_waited}s/${wl_wait_secs}s)..."
    sleep 2
    wl_waited=$((wl_waited + 2))
  done
  
  # No Wayland session after timeout — fall back to X11 (headless/debug only)
  if [ -z "$rdp_bin" ]; then
    say "no Wayland session after ${wl_wait_secs}s — falling back to X11 (headless/debug)"
    rdp_bin=$(detect_rdp_bin || true)
  fi
  
  if [ -z "$rdp_bin" ]; then
    say "no FreeRDP client found (looked for sdl-freerdp3, wlfreerdp3, xfreerdp3, xfreerdp) — cannot start RDP"
    RDP_SESSION_SECS=0
    return 127
  fi
  
  RDP_T0=$(date +%s)
  
  # Build the FreeRDP command line. Under Wayland use the SDL client with
  # SDL_VIDEODRIVER=wayland; it renders inside Weston. The client was chosen
  # after find_wayland_session, so it matches the live session.
  if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -d "${XDG_RUNTIME_DIR:-}" ]; then
    say "RDP via Wayland: $rdp_bin (WAYLAND_DISPLAY=$WAYLAND_DISPLAY, XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR)"
    export SDL_VIDEODRIVER=wayland
    export XDG_RUNTIME_DIR
    export WAYLAND_DISPLAY
  else
    say "RDP via X11: $rdp_bin (no Wayland session — headless/debug mode)"
  fi
  
  # SDL/Wayland client: /from-stdin reads password from stdin (FreeRDP 3.x shared parser)
  # Build FreeRDP command with optional RDP_DOMAIN (prevents domain prompt)
  if [ -n "${RDP_DOMAIN:-}" ]; then
    say "RDP with domain: $RDP_DOMAIN"
    printf '%s\n' "${RDP_PASS:-}" | "$rdp_bin" \
        /v:"$HOME_PC_ADDRESS" /port:"$HOME_PC_RDP_PORT" \
        /u:"${RDP_USER:-}" /d:"$RDP_DOMAIN" /from-stdin \
        /f /gfx:rfx /network:auto \
        /sec:nla /cert:tofu /size:1920x1080 /bpp:32 \
        2>>"$LOGDIR/rdp.err"
  else
    printf '%s\n' "${RDP_PASS:-}" | "$rdp_bin" \
        /v:"$HOME_PC_ADDRESS" /port:"$HOME_PC_RDP_PORT" \
        /u:"${RDP_USER:-}" /from-stdin \
        /f /gfx:rfx /network:auto \
        /sec:nla /cert:tofu /size:1920x1080 /bpp:32 \
        2>>"$LOGDIR/rdp.err"
  fi
  rc=$?
  RDP_SESSION_SECS=$(( $(date +%s) - RDP_T0 ))
  
  # Write RDP errors to dashboard-visible location (not dialog)
  if [ "$rc" -ne 0 ]; then
    # Extract last error from rdp.err log and write to dashboard
    if [ -f "$LOGDIR/rdp.err" ]; then
      error_msg=$(tail -20 "$LOGDIR/rdp.err" | grep -iE "(error|fail|denied|timeout)" | tail -1)
      [ -n "$error_msg" ] || error_msg="RDP connection failed (rc=$rc)"
      echo "$error_msg" > "$STATE_DIR/rdp-error"
    else
      echo "RDP connection failed (rc=$rc)" > "$STATE_DIR/rdp-error"
    fi
  else
    # Clear error on success
    rm -f "$STATE_DIR/rdp-error"
  fi
  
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