#!/bin/bash
# vm-run-detached.sh — launch QEMU fully detached from this shell (via
# `powershell Start-Process`) so it survives caller timeouts, and stream its
# serial chardev (TCP 5555) to a log file by a detached tailer.
#
# Usage: vm-run-detached.sh [pc|q35|uef