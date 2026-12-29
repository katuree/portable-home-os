#!/bin/sh
# Install the graphical Phase 8 dashboard into a running Alpine Home OS root.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
ROOT=${1:-/}
# Cog is optional in Alpine; Chromium is the supported fallback.
apk add --no-cache linux-lts weston mesa-dri-gallium mesa-egl libinput eudev eudev-openrc seatd dbus font-dejavu busybox-extras
if ! apk add --no-cache cog; then
  apk add --no-cache chromium
fi
install -d "$ROOT/usr/share/homeos-ui" "$ROOT/usr/libexec/homeos-ui" "$ROOT/etc/weston" "$ROOT/etc/init.d"
install -m 0755 "$HERE/services/homeos-ui.sh" "$ROOT/usr/bin/homeos-ui"
install -m 0755 "$HERE/services/homeos-autologin.sh" "$ROOT/sbin/homeos-autologin"
# Replace tty1 getty with a kiosk/recovery autologin; other VTs remain normal.
if [ -f "$ROOT/etc/inittab" ]; then
  sed -i 's#^tty1::respawn:/sbin/getty .*#tty1::respawn:/sbin/getty -L 38400 tty1 vt100 -n -l /sbin/homeos-autologin#' "$ROOT/etc/inittab"
fi
install -m 0755 "$HERE/services/homeos-statusd.sh" "$ROOT/usr/bin/homeos-statusd"
install -m 0755 "$HERE/services/homeos-control.cgi" "$ROOT/usr/libexec/homeos-ui/homeos-control.cgi"
install -m 0755 "$HERE/services/homeos-ui.openrc" "$ROOT/etc/init.d/homeos-ui"
install -m 0755 "$HERE/services/homeos-statusd.openrc" "$ROOT/etc/init.d/homeos-statusd"
install -m 0644 "$HERE/ui/homeos-dashboard.html" "$HERE/ui/background.svg" "$ROOT/usr/share/homeos-ui/"
install -m 0644 "$HERE/config/weston.ini" "$ROOT/etc/weston/weston.ini"
rc-update add homeos-ui default
rc-update add seatd default
rc-update add udev sysinit
rc-update add dbus default
printf '%s\n' 'Portable Home OS graphical dashboard installed.'
