#!/bin/sh
# Local-only control endpoint for the Portable Home OS kiosk UI.
# BusyBox httpd executes this as CGI under /cgi-bin/homeos-control.
set -eu
printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n'

action=${QUERY_STRING#action=}
case "$action" in
  logout)
    mkdir -p /run/homeos
    touch /run/homeos/logout
    echo LOGGED_OUT > /run/homeos/state
    killall xfreerdp3 2>/dev/null || true
    killall xfreerdp 2>/dev/null || true
    printf '{"ok":true,"action":"logout","message":"Remote desktop disconnected."}\n'
    ;;
  reconnect)
    rm -f /run/homeos/logout
    printf '{"ok":true,"action":"reconnect","message":"Reconnecting to the home PC."}\n'
    ;;
  reboot)
    printf '{"ok":true,"action":"reboot","message":"Restarting Portable Home OS."}\n'
    (sleep 1; /sbin/reboot) >/run/homeos/reboot.log 2>&1 &
    ;;
  shutdown)
    printf '{"ok":true,"action":"shutdown","message":"Shutting down Portable Home OS."}\n'
    (sleep 1; /sbin/poweroff) >/run/homeos/shutdown.log 2>&1 &
    ;;
  *)
    printf 'Status: 400 Bad Request\r\n\r\n'
    printf '{"ok":false,"message":"Unknown action."}\n'
    exit 1
    ;;
esac