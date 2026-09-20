"""vm_run.py - detached HOMEOS VM launcher with serial log + monitor socket.

Replaces the fragile `ssh -t ... exec qemu` trick (which drops the serial
stream on Windows). Usage:

    pythonw script...[truncated]