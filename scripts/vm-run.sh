#!/bin/bash
# vm-run.sh — run a raw command string in the VM (no file transfer) and print output.
# Usage: bash scripts/vm-run.sh "<command>" [timeout]
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
CMD="$1"; T="${2:-30}"
python - "$ROOT" "$CMD" "$T" <<'EOF'
import sys, importlib.util, re
root, cmd, t = sys.argv[1], sys.argv[2], int(sys.argv[3])
spec=importlib.util.spec_from_file_location("sr", root+"/scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
s=sr.connect(); sr.drain(s,0.5,0.3)
s.sendall((cmd+"\r").encode())
print(sr.drain(s, t, 5)[-4000:]); s.close()
EOF
