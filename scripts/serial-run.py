import socket, time, select, sys

def connect():
    s = socket.create_connection(("127.0.0.1",5555), timeout=15)
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    return s

def drain(s, t=1.0, quiet=0.5):
    out=b""; end=time.time()+t; last=time.time()
    while time.time()<end:
        r,_,_=select.select([s],[],[],0.2)
        if r:
            c=s.recv(65536)
            if c: out+=c; last=time.time()
            else: break
        elif time.time()-last>quiet: break
    return out.decode(errors="replace")

def run(lines, settle=1.0, wait=2.0):
    s=connect()
    drain(s,0.5,0.3)
    for ln in lines:
        s.sendall((ln+"\r").encode())
        out=drain(s, wait, settle)
        print(">>>", ln)
        print(out)
    s.close()

if __name__=="__main__":
    lines=[a for a in sys.argv[1:]]
    run(lines)
