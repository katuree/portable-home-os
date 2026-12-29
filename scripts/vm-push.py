#!/usr/bin/env python3
"""Push a local file to the VM guest via the serial console (base64, safe chunks)."""
import importlib.util, sys, base64, time, os
SR_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "serial-run.py")
spec=importlib.util.spec_from_file_location("sr", SR_PATH)
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)

def send(cmd, wait=8, settle=3):
    s=sr.connect(); sr.drain(s,0.5,0.3)
    s.sendall((cmd+"\r").encode())
    o=sr.drain(s, wait, settle)
    s.close()
    return o

local, remote = sys.argv[1], sys.argv[2]
data = open(local,"rb").read()
b64 = base64.b64encode(data).decode()
# send in chunks of 600 chars (serial-friendly), append to a b64 file, then decode
tmp_b64 = remote + ".b64"
send("rm -f %s %s" % (tmp_b64, remote))
CH=600
for i in range(0, len(b64), CH):
    chunk=b64[i:i+CH]
    out=send("printf '%s' >> %s" % (chunk, tmp_b64), wait=5, settle=2)
print(send("base64 -d %s > %s && rm -f %s && wc -c %s && echo PUSH_OK" % (tmp_b64, remote, tmp_b64, remote), wait=10, settle=4))
