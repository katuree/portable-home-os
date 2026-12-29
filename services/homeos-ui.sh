#!/bin/sh
# Portable Home OS graphical status dashboard.
set -eu
ROOT=/usr/share/homeos-ui
STATE=/run/homeos/state
OUT=/run/homeos-ui
PORT=${HOMEOS_UI_PORT:-8765}
LOGDIR=/var/log/homeos
mkdir -p "$OUT/cgi-bin" "$ROOT" "$LOGDIR"
# Preserve kernel evidence across reboots; never include secret config contents.
dmesg > "$LOGDIR/dmesg.log" 2>/dev/null || true
[ -r /etc/homeos/homeos.conf ] && . /etc/homeos/homeos.conf || true
# Install local-only control endpoints for the kiosk dashboard.
# They are served only on 127.0.0.1 and never exposed to the network.
if [ -r /usr/libexec/homeos-ui/homeos-control.cgi ]; then
  cp /usr/libexec/homeos-ui/homeos-control.cgi "$OUT/cgi-bin/homeos-control"
  chmod 0755 "$OUT/cgi-bin/homeos-control"
fi
write_status() {
  st=$(cat "$STATE" 2>/dev/null || echo BOOT)
  net=$(cat /run/homeos/net 2>/dev/null || echo pending)
  vpn=$(command -v tailscale >/dev/null 2>&1 && tailscale ip -4 2>/dev/null | head -1 || true)
  [ -n "$vpn" ] || vpn=pending
  detail=$(cat /run/homeos/step 2>/dev/null || true)
  printf '{"state":"%s","network":"%s","vpn":"%s","home_pc":"%s","detail":"%s"}\n' \
    "$(printf %s "$st" | sed 's/["\\]/\\&/g')" \
    "$(printf %s "$net" | sed 's/["\\]/\\&/g')" \
    "$(printf %s "$vpn" | sed 's/["\\]/\\&/g')" \
    "$(printf %s "${HOME_PC_ADDRESS:-unset}" | sed 's/["\\]/\\&/g')" \
    "$(printf %s "$detail" | sed 's/["\\]/\\&/g')" > "$OUT/status.json"
}
serve() {
  if command -v httpd >/dev/null 2>&1; then
    httpd -f -p "127.0.0.1:$PORT" -h "$OUT" >$LOGDIR/httpd.log 2>&1 & echo $! > /run/homeos-ui/httpd.pid
  elif busybox httpd --help >/dev/null 2>&1; then
    busybox httpd -f -p "127.0.0.1:$PORT" -h "$OUT" >$LOGDIR/httpd.log 2>&1 & echo $! > /run/homeos-ui/httpd.pid
  else
    echo 'HTTP server unavailable: install busybox-extras' > /run/homeos-ui/httpd.log
    return 1
  fi
}
fallback_status() {
  if [ -x /usr/bin/homeos-statusd ]; then exec /usr/bin/homeos-statusd; fi
  while :; do
    st=$(cat "$STATE" 2>/dev/null || echo BOOT)
    printf '\033[2J\033[HPortable Home OS\nState: %s\nNetwork: %s\n' "$st" "$(cat /run/homeos/net 2>/dev/null || echo pending)" > /dev/console
    sleep 2
  done
}
case "${1:-start}" in
  start)
    # Ensure Weston can see real USB/virtio mouse and keyboard devices.
    # These are modules in the matching linux-virt package; failures are harmless
    # on hardware where the drivers are built in.
    modprobe evdev 2>/dev/null || true
    # Load physical and virtual graphics drivers when available. The LTS image
    # carries nouveau/i915 for real hardware and vmwgfx for VirtualBox.
    { modprobe nouveau; rc=$?; echo "nouveau modprobe rc=$rc"; } >> "$LOGDIR/gpu.log" 2>&1 || true
    { modprobe i915; rc=$?; echo "i915 modprobe rc=$rc"; } >> "$LOGDIR/gpu.log" 2>&1 || true
    { modprobe vmwgfx; rc=$?; echo "vmwgfx modprobe rc=$rc"; } >> "$LOGDIR/gpu.log" 2>&1 || true
    lsmod >> "$LOGDIR/gpu.log" 2>&1 || true
    cat "$LOGDIR/vmwgfx.log" > /dev/console 2>/dev/null || true
    modprobe virtio_input 2>/dev/null || true
    modprobe usbhid 2>/dev/null || true
    modprobe hid_generic 2>/dev/null || true
    # mdev may not create evdev nodes when the modules appear after boot.
    # Materialize the kernel input class devices explicitly for Weston/libinput.
    mkdir -p /dev/input
    for input_class in /sys/class/input/event* /sys/class/input/mouse*; do
      [ -f "$input_class/dev" ] || continue
      input_name="$(basename "$input_class")"
      input_num="$(cat "$input_class/dev")"
      input_major="${input_num%:*}"
      input_minor="${input_num#*:}"
      mknod -m 0660 "/dev/input/$input_name" c "$input_major" "$input_minor" 2>/dev/null || true
    done
    # Create standard evdev nodes even when mdev misses late-loaded modules.
    # Unused nodes are harmless; libinput ignores devices that do not exist.
    i=0
    while [ "$i" -lt 8 ]; do
      mknod -m 0660 "/dev/input/event$i" c 13 "$((64 + i))" 2>/dev/null || true
      i=$((i + 1))
    done
    i=0
    while [ "$i" -lt 4 ]; do
      mknod -m 0660 "/dev/input/mouse$i" c 13 "$((32 + i))" 2>/dev/null || true
      i=$((i + 1))
    done
    if command -v udevadm >/dev/null 2>&1; then
      udevadm trigger --subsystem-match=input 2>/dev/null || true
      udevadm settle 2>/dev/null || true
    fi
    cp "$ROOT/homeos-dashboard.html" "$OUT/index.html"
    while true; do write_status; sleep 1; done & echo $! > /run/homeos-ui/status.pid
    serve
    if command -v weston >/dev/null 2>&1 && { command -v cog >/dev/null 2>&1 || command -v chromium >/dev/null 2>&1; }; then
      export XDG_RUNTIME_DIR=/run/user/0; mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
      BACKEND=""
      CMDLINE=$(cat /proc/cmdline 2>/dev/null || true)
      # nomodeset disables reliable DRM/KMS on many physical GPUs. Prefer the
      # framebuffer backend in that mode; never select DRM merely because
      # /dev/dri/card0 exists, since Weston can then fail and leave a black VT.
      if printf '%s' "$CMDLINE" | grep -qw nomodeset; then
        if [ -e /dev/fb0 ] && [ -e /usr/lib/libweston-14/fbdev-backend.so ]; then
          BACKEND=fbdev
          weston --backend=fbdev-backend.so --device=/dev/fb0 --log=$LOGDIR/weston.log &
        fi
      elif [ -e /dev/dri/card0 ] && [ -e /usr/lib/libweston-14/drm-backend.so ]; then
        # simpledrm/efifb can expose card0 without a real KMS driver. Prefer
        # fbdev in that case; it keeps the dashboard visible while nouveau/i915
        # are unavailable or still initializing.
        DRM_DRIVER=$(basename "$(readlink /sys/class/drm/card0/device/driver 2>/dev/null || true)")
        if [ "$DRM_DRIVER" = "simple-framebuffer" ] || [ -z "$DRM_DRIVER" ]; then
          if [ -e /dev/fb0 ] && [ -e /usr/lib/libweston-14/fbdev-backend.so ]; then
            BACKEND=fbdev
            weston --backend=fbdev-backend.so --device=/dev/fb0 --log=$LOGDIR/weston.log &
          fi
        else
          BACKEND=drm
          weston --backend=drm-backend.so --shell=kiosk-shell.so --continue-without-input --log=$LOGDIR/weston.log &
        fi
      elif [ -e /dev/fb0 ] && [ -e /usr/lib/libweston-14/fbdev-backend.so ]; then
        BACKEND=fbdev
        weston --backend=fbdev-backend.so --device=/dev/fb0 --log=$LOGDIR/weston.log &
      fi
      if [ -n "$BACKEND" ]; then
        WESTON_PID=$!
        i=0
        while [ "$i" -lt 10 ]; do
          for sock in "$XDG_RUNTIME_DIR"/wayland-*; do
            if [ -S "$sock" ]; then WAYLAND_DISPLAY=${sock##*/}; export WAYLAND_DISPLAY; break; fi
          done
          [ -n "${WAYLAND_DISPLAY:-}" ] && break
          kill -0 "$WESTON_PID" 2>/dev/null || break
          sleep 1
          i=$((i + 1))
        done
        if [ -z "${WAYLAND_DISPLAY:-}" ]; then
          echo "Weston $BACKEND backend failed; falling back to text status UI." > /run/homeos-ui/gui-missing
          kill "$WESTON_PID" 2>/dev/null || true
          if [ -x /usr/bin/homeos-statusd ]; then
          fallback_status
          fi
          while :; do
            st=$(cat "$STATE" 2>/dev/null || echo BOOT)
            printf '\033[2J\033[HPortable Home OS\nState: %s\nNetwork: %s\n' "$st" "$(cat /run/homeos/net 2>/dev/null || echo pending)" > /dev/console
            sleep 2
          done
        fi
        while :; do
          if ! kill -0 "$WESTON_PID" 2>/dev/null; then
            echo "Weston exited; falling back to text status UI." > /run/homeos-ui/gui-missing
          fallback_status
          fi
          if command -v cog >/dev/null 2>&1; then
            cog --platform=wayland --fullscreen "http://127.0.0.1:$PORT/index.html" >$LOGDIR/browser.log 2>&1
          else
            chromium --no-sandbox --disable-gpu --no-first-run --no-default-browser-check --kiosk --ozone-platform=wayland --user-data-dir=/run/homeos-ui/chromium "http://127.0.0.1:$PORT/index.html" >$LOGDIR/browser.log 2>&1
          fi
          sleep 2
        done
      else
        echo 'Weston backend unavailable; falling back to text status UI.' > /run/homeos-ui/gui-missing
        fallback_status
      fi
    else
      echo 'GUI dependencies missing: install weston plus cog or chromium' > /run/homeos-ui/gui-missing
      fallback_status
    fi
    ;;
  stop) kill "$(cat /run/homeos-ui/status.pid 2>/dev/null)" 2>/dev/null || true; kill "$(cat /run/homeos-ui/httpd.pid 2>/dev/null)" 2>/dev/null || true ;;
  *) echo "usage: $0 {start|stop}" >&2; exit 2;;
esac
