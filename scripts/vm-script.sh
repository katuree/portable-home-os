#!/bin/bash
# vm-script.sh — push a local shell script into the running VM (/tmp/) and run it.
# Usage: bash scripts/vm-script.sh <local-script> [timeout]
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
S="$1"; TMO="${2:-300}"
python "$ROOT/scripts/vm-push.py" "$S" "/tmp/$(basename "$S")" || exit 1
python - "$ROOT" "$S" "$TMO" <<'EOF'
import sys, importlib.util, time, re
root, script = sys.argv[1], sys.argv[2]
spec=importlib.util.spec_from_file_location("sr", root+"/scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
name="/tmp/"+script.replace("\\","/").split("/")[-1]
s=sr.connect(); sr.drain(s,0.5,0.3)
s.sendall(("sh -c '. %s' ; echo SCRIPT_EXIT=$?\r" % name).encode())
o=sr.drain(s, int(sys.argv[3]), 10); s.close()
print(re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", o)[-4000:])
EOF
