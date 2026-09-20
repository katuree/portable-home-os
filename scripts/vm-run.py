"""vm-run.py - start the HOMEOS VM detached (pythonw / DETACHED_PROCESS) and
stream its serial chardev to a log file.

The old scripts/vm-run.sh piped qemu through `ssh -t ... exec`, which dies
...[truncated]