# Portable Home OS — TrueNAS add-ons (run on TrueNAS, one-time)
# Gives the portable stick (tailnet-only) a way to reach the home LAN:
#   1) tailscale  — TrueNAS joins the tailnet
#   2) subnet route advertisement for the home LAN (<HOME_LAN_SUBNET>)
#      -> stick can reach <HOME_PC_LAN_IP>:3389 and <TRUENAS_IP> (WoL trigger)
#      -> enable "Use my subnet routes" on the PC in the Tailscale admin console
#      (or subnet routes accept automatically if your tailnet allows)
# After this, set in the stick's homeos.conf:
#   HOME_PC_ADDRESS=<HOME_PC_LAN_IP>   (LAN IP — reachable via TrueNAS subnet route)
#   WOL_TRUENAS_SSH=root@<truenas-tailnet-ip>   (stable tailnet IP of TrueNAS)

# --- TrueNAS SCALE: install tailscale ---
apt update -y && apt install -y tailscale

# start tailscale (interactive login OR use an authkey like the stick does)
#   tailscale up --advertise-routes=<HOME_LAN_SUBNET> --hostname=truenas
# or non-interactive with an authkey:
#   tailscale up --authkey=tskey-auth-XXXX --advertise-routes=<HOME_LAN_SUBNET> --hostname=truenas

# enable subnet route (also approve in admin console: https://login.tailscale.com/admin/machines -> truenas -> Edit route settings -> Enable subnet routing)

# persistent across reboot (SCALE keeps tailscaled state in /var/lib/tailscale)
tailscale up --advertise-routes=<HOME_LAN_SUBNET> --hostname=truenas
