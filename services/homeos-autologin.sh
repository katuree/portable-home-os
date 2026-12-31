#!/bin/sh
# Automatic console login for the kiosk/recovery VT.
# The graphical dashboard remains the primary interface; this is the fallback.
# 
# SECURITY: Automatic root login is disabled by default in release builds.
# To enable debug mode (automatic root shell), create /etc/homeos/debug:
#   touch /etc/homeos/debug
#
# Check for debug mode flag
if [ ! -f /etc/homeos/debug ]; then
    # Release build: no automatic root shell
    # Display a message and wait for manual login
    echo "HomeOS - Release Build"
    echo "Automatic root login is disabled."
    echo "Login as 'homeos' user or create /etc/homeos/debug for root shell."
    echo ""
    # Fall through to normal login prompt
    exec /bin/login
else
    # Debug build: allow automatic root login
    exec /bin/login -f root
fi
