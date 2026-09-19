#!/bin/bash
# verify-image.sh — cold boot the image and assert the state machine
# self-starts and reaches at least HOME_PC_CHECK within 3 minutes.
# Exit 0 = pass, 1 = fail. Prints evidence.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
cd "$ROOT"

python - <<'EOF'
import importlib.util, time, sys
spec=importlib.util.spec_from_file_location("sr","scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)

def send(cmd, wait=12, settle=5):
    s=sr.connect(); sr.drain(s,0.5,0.3)
    s.sendall((cmd+"\r").encode())
    o=sr.drain(s, wait, settle); s.close(); return o

# wait for login prompt, then log in
ok=False
for i in range(60):
    time.sleep(3)
    s=sr.connect(); o=sr.drain(s,2,1); s.close()
    if "login:" in o:
        break
send("root", wait=5); send("homeos", wait=6)
send("echo VERIFY_SHELL_OK", wait=6)

# state must exist and be >= HOME_PC_CHECK (i.e. network+vpn stages done)
for attempt in range(20):
    out=send("cat /run/homeos/state 2>/dev/null", wait=8, settle=4)
    state=[w for w in out.split() if "_" in w and w.isupper()]
    s=state[0] if state else ""
    print(f"attempt {attempt}: state={s!r}")
    if s and s not in ("BOOT","NETWORK_CONNECTING","NETWORK_READY","VPN_CONNECTING"):
        print("VERIFY_PASS reached", s)
        sys.exit(0)
    time.sleep(8)
print("VERIFY_FAIL state machine did not reach HOME_PC_CHECK")
sys.exit(1)
EOF
