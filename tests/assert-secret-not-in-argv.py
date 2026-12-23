#!/usr/bin/env python3
"""Fails if a secret shows up in the command line of any process while a watched process runs.

usage: assert-secret-not-in-argv.py <pid>      the secret is read from standard input (never an argument)

Polls /proc until <pid> has exited (a zombie counts as exited) and reports, then exits 1, when the secret was found in
any other process's command line. Used by image-test.sh around smoke-test.sh, and against a deliberately leaking
command to prove that the check can see a leak.
"""
import os
import sys
import time

secret = sys.stdin.buffer.read().strip()
watched = sys.argv[1]
if not secret:
    sys.exit("no secret on standard input")


def running(pid):
    try:
        with open(f"/proc/{pid}/stat", "rb") as f:
            return f.read().rsplit(b")", 1)[1].split()[0] != b"Z"
    except OSError:
        return False


leaked = set()
while True:
    alive = running(watched)
    for entry in os.listdir("/proc"):
        if entry.isdigit() and int(entry) != os.getpid():
            try:
                with open(f"/proc/{entry}/cmdline", "rb") as f:
                    if secret in f.read():
                        leaked.add(entry)
            except OSError:
                pass
    if not alive:
        break
    time.sleep(0.005)

if leaked:
    sys.exit("the secret is in the command line of process(es) " + ", ".join(sorted(leaked)))
