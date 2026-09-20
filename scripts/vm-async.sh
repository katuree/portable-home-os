#!/bin/bash
# vm-async.sh — push a script to the VM and run it DETACHED, logging to /tmp/<name>.out.
# Usage: bash scripts/vm-async.sh <local-script> ; poll with vm-tail.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
S="$1"
B=$(basename "$S")
python "$ROOT/scripts/vm-push.py" "$S" "/tmp/$B" || exit 1
python - "$ROOT" "$B" <<'EOF'
import sys, importlib.util
root, b = sys.argv[1], sys.argv[2]
spec=importlib.util.spec_from_file_location("sr", root+"/scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
s=sr.connect(); sr.drain(s,0.5,0.3)
s.sendall(("setsid sh /tmp/%s >/tmp/%s.out 2>&1 < /dev/null & echo ASYNC_STARTED\r" % (b,b)).encode())
print(sr.drain(s, 5, 2)[-120:]); s.close()
EOF
