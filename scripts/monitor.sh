#!/bin/bash
# Send monitor commands: echo "screendump path" | scripts/monitor.sh -
# or: scripts/monitor.sh "screendump C:/..."
PORT=8888
if [ "$1" = "-" ]; then
  while IFS= read -r line; do printf '%s\r\n' "$line"; done | timeout 15 python -c "
import socket,sys,time
s=socket.create_connection(('127.0.0.1',$PORT),timeout=10)
buf=b''
time.sleep(0.3)
data=sys.stdin.read().splitlines()
def drain(t=1.0):
    global buf
    import select
    end=time.time()+t
    out=b''
    while time.time()<end:
        r,_,_=select.select([s],[],[],0.2)
        if r:
            c=s.recv(65536)
            if not c: break
            out+=c
    return out.decode(errors='replace')
drain(0.2)
for ln in data:
    s.sendall((ln+'\r').encode())
    print(drain(1.0))
s.close()
"
else
  printf '%s\n' "$@" | timeout 15 python -c "
import socket,sys,time
s=socket.create_connection(('127.0.0.1',$PORT),timeout=10)
def drain(t=1.0):
    import select
    end=time.time()+t
    out=b''
    while time.time()<end:
        r,_,_=select.select([s],[],[],0.2)
        if r:
            c=s.recv(65536)
            if not c: break
            out+=c
    return out.decode(errors='replace')
drain(0.2)
for ln in sys.stdin.read().splitlines():
    s.sendall((ln+'\r').encode())
    print(drain(1.0))
s.close()
"
fi
