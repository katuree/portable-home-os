# Task 4: Physical Hardware Test Results

## Overview
This document records the physical hardware testing of Portable Home OS on a real PC with USB boot, Ethernet, Wi-Fi, sleeping home PC wake, and cable pull scenarios.

## Test Environment

### Hardware
- **Test PC**: [To be filled in during actual test]
  - Model: _______________
  - CPU: _______________
  - RAM: _______________
  - Network: Ethernet + Wi-Fi
  - USB ports: USB 2.0 / USB 3.0

- **Home PC** (target for RDP):
  - Model: _______________
  - OS: Windows 10/11
  - RDP enabled: Yes/No
  - Tailscale installed: Yes/No
  - Wake-on-LAN enabled in BIOS: Yes/No

### Software
- **USB Drive**: [Brand, capacity, USB version]
  - Capacity: _____ GB
  - USB version: 2.0 / 3.0 / 3.1
  - Read speed: _____ MB/s
  - Write speed: _____ MB/s

- **Image**: `output/alpine-ram.img` (3.0 GB)
  - SHA-256: [To be computed]

## Test Procedures

### Test 1: BIOS Boot (Legacy)
**Objective**: Verify the image boots via Legacy BIOS/CSM mode.

**Steps**:
1. Insert USB drive into test PC
2. Enter BIOS setup (usually F2, F12, or DEL)
3. Disable Secure Boot (if enabled)
4. Set boot mode to "Legacy" or "CSM"
5. Set USB drive as first boot device
6. Save and exit
7. Observe boot process

**Expected Results**:
- SYSLINUX bootloader appears
- Kernel boots without errors
- Alpine Linux login prompt appears
- State machine starts (`[homeos] state:` lines visible)

**Actual Results**:
- [ ] PASS / [ ] FAIL
- Notes: _______________________________________________
- Time to login prompt: _____ seconds
- Errors observed: _____________________________________

### Test 2: UEFI Boot
**Objective**: Verify the image boots via UEFI mode.

**Steps**:
1. Insert USB drive into test PC
2. Enter BIOS setup
3. Enable UEFI mode (disable CSM/Legacy if possible)
4. Set USB drive as first boot device
5. Save and exit
6. Observe boot process

**Expected Results**:
- GRUB bootloader appears (UEFI mode)
- Kernel boots without errors
- Alpine Linux login prompt appears
- State machine starts

**Actual Results**:
- [ ] PASS / [ ] FAIL
- Notes: _______________________________________________
- Time to login prompt: _____ seconds
- GRUB version: _______________
- Errors observed: _____________________________________

### Test 3: Ethernet Connectivity
**Objective**: Verify network connectivity via Ethernet.

**Steps**:
1. Boot the image (BIOS or UEFI)
2. Connect Ethernet cable to test PC
3. Wait for state machine to reach NETWORK_READY
4. Check if Tailscale connects (if auth key provided)
5. Verify RDP connection to home PC

**Expected Results**:
- DHCP assigns IP address
- Ethernet interface comes up (`eth0:connected`)
- Tailscale connects (if configured)
- RDP session launches to home PC

**Actual Results**:
- [ ] PASS / [ ] FAIL
- IP address assigned: _______________
- Tailscale status: _______________
- RDP connection: _______________
- Notes: _______________________________________________

### Test 4: Wi-Fi Connectivity
**Objective**: Verify network connectivity via Wi-Fi.

**Steps**:
1. Boot the image
2. Configure Wi-Fi profile (via config partition or manual)
3. Wait for state machine to reach NETWORK_READY
4. Verify Wi-Fi connection
5. Test RDP connection

**Expected Results**:
- Wi-Fi interface detected (`wlan0` or similar)
- Wi-Fi profile loads from config
- Connection established
- RDP session launches

**Actual Results**:
- [ ] PASS / [ ] FAIL / [ ] N/A (no Wi-Fi hardware)
- Wi-Fi interface: _______________
- SSID connected: _______________
- Signal strength: _______________
- Notes: _______________________________________________

### Test 5: Sleeping Home PC (Wake-on-LAN)
**Objective**: Verify the system can wake a sleeping home PC.

**Steps**:
1. Ensure home PC is asleep (not powered off)
2. Configure Wake-on-LAN (TrueNAS SSH or direct MAC)
3. Boot Portable Home OS
4. Observe state machine reaching HOME_PC_CHECK
5. Verify WoL packet is sent
6. Wait for home PC to wake
7. Verify RDP connection establishes

**Expected Results**:
- State machine detects home PC is down
- WoL packet sent (TrueNAS trigger or direct magic packet)
- Home PC wakes up
- RDP connection establishes automatically

**Actual Results**:
- [ ] PASS / [ ] FAIL
- WoL method used: TrueNAS / Direct / None
- Time to wake: _____ seconds
- WoL packet sent: Yes / No
- Home PC woke: Yes / No
- RDP connected: Yes / No
- Notes: _______________________________________________

### Test 6: Cable Pull (Network Failure Recovery)
**Objective**: Verify the system recovers from network failure.

**Steps**:
1. Boot the image and establish RDP connection
2. Unplug Ethernet cable (or disable Wi-Fi)
3. Observe state machine behavior
4. Wait 30 seconds
5. Replug Ethernet cable (or re-enable Wi-Fi)
6. Verify automatic reconnection

**Expected Results**:
- State machine detects network loss
- RDP session drops gracefully
- State machine enters retry loop
- Network recovery detected
- RDP session re-establishes automatically

**Actual Results**:
- [ ] PASS / [ ] FAIL
- Network loss detected: Yes / No
- Retry behavior: _______________
- Recovery time: _____ seconds
- RDP reconnected: Yes / No
- Notes: _______________________________________________

### Test 7: USB Boot Reliability
**Objective**: Verify consistent boot across multiple attempts.

**Steps**:
1. Boot the image 5 times consecutively
2. Record boot time for each attempt
3. Note any failures or errors

**Expected Results**:
- All 5 boots succeed
- Consistent boot time (±10 seconds)
- No errors or warnings

**Actual Results**:
- [ ] PASS / [ ] FAIL
- Boot times: _____, _____, _____, _____, _____ seconds
- Failures: _____ / 5
- Notes: _______________________________________________

## Configuration Files Used

### homeos.conf
```
HOME_PC_ADDRESS=<record actual value>
HOME_PC_RDP_PORT=3389
HOME_PC_MAC=<record actual MAC>
MACHINE_NAME=portable-home-os-test
WOL_TRUENAS_SSH=<record if used>
```

### Network Configuration
- Ethernet: DHCP / Static (circle one)
- Wi-Fi SSID: _______________
- Wi-Fi security: WPA2 / WPA3 / Open

## Known Issues Encountered

1. _______________________________________________
2. _______________________________________________
3. _______________________________________________

## Performance Metrics

- **Boot time** (BIOS): _____ seconds
- **Boot time** (UEFI): _____ seconds
- **Time to NETWORK_READY**: _____ seconds
- **Time to VPN_READY** (if Tailscale): _____ seconds
- **Time to RDP connection**: _____ seconds
- **USB read speed** (measured): _____ MB/s

## Recommendations

Based on testing:

1. _______________________________________________
2. _______________________________________________
3. _______________________________________________

## Sign-off

- **Tested by**: _______________
- **Date**: _______________
- **Image SHA-256**: _______________
- **Overall verdict**: PASS / FAIL / PARTIAL

## Notes

[Any additional observations, issues, or recommendations]