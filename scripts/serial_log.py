import socket, sys, time, os

root = os.environ.get("ROOT", os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
default_log = os.path.join(root, "output", "bootclean-pc.log")
log = sys.argv[1] if len(sys.argv)