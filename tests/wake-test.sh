#!/bin/bash
# wake-test.sh — end-to-end WoL trigger test from this PC:
# SSH into the running VM (via serial) is awkward, so instead run the SAME
# trigger the stick will run: ssh TrueNAS → /root/wakepc.sh. This proves the
# TrueNAS wake path works for <HOME_PC_NAME> (<HOME_PC_MAC>).
set -e
echo "triggering /root/wakepc.sh on TrueNAS (<TRUENAS_IP>)..."
ssh -i ~/.ssh/hermes_truenas -o ConnectTimeout=6 root@<TRUENAS_IP> 'sh /root/wakepc.sh'
echo "sent. Watch your PC — it should power on within a few seconds."
