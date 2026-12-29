#!/bin/sh
# Automatic console login for the kiosk/recovery VT.
# The graphical dashboard remains the primary interface; this is the fallback.
exec /bin/login -f root
