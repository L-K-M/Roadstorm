#!/usr/bin/env python3
"""Test-only self-expiring engine. Never reads PID files as signal handles."""
import atexit
import json
import os
from pathlib import Path
import signal
import sys
import time

PIN = "4.7.2.stable.official.ed1daf0bf"
root = Path(os.environ.get("FAKE_ROOT", "."))
mode = os.environ.get("FAKE_MODE", "normal")


def mark(name):
    (root / name).write_text(str(os.getpid()) + "\n")


def record(sig, _frame):
    if os.environ.get("FAKE_RACE_GATE") == "1":
        # Keep the direct child observably alive until the test releases it.
        # This makes "runner waited" versus "runner exited early" deterministic.
        mark("term-pending")
        release = root / "term-release"
        end = time.monotonic() + 3
        while not release.exists() and time.monotonic() < end:
            time.sleep(0.01)
        if not release.exists():
            mark("expired")
            raise SystemExit(128 + signal.SIGTERM)
    mark("term")
    raise SystemExit(128 + sig)


def expire(_sig, _frame):
    # Last-resort bound even if the supervisor, FIFO, or private gate fails.
    mark("expired")
    raise SystemExit(128 + signal.SIGTERM)


atexit.register(lambda: mark("engine-exit"))
signal.signal(signal.SIGTERM, record)
signal.signal(signal.SIGINT, record)
signal.signal(signal.SIGHUP, record)
signal.signal(signal.SIGALRM, expire)
signal.alarm(4)
if "--version" in sys.argv:
    mark("ready")
    if mode == "version-error":
        sys.exit(7)
    if mode == "bad-version":
        print(PIN + " extra")
        sys.exit(0)
    if mode in ("version-hang", "signal"):
        while True:
            time.sleep(0.05)
    print(PIN)
    sys.exit(0)

if "--import" in sys.argv:
    if mode == "import-error":
        print("ERROR: fake import failure")
        sys.exit(1)
    sys.exit(0)

mark("ready")
if mode in ("lab-hang", "signal"):
    while True:
        time.sleep(0.05)
for arg in sys.argv:
    if "validate_jolt_host_preparation.gd" not in arg:
        continue
    tail = sys.argv[sys.argv.index("--") + 1:]
    control = tail[0].split("=", 1)[1] if tail and "=" in tail[0] else ""
    if not control or control == "pending-actual-body":
        result = {"control": control, "deliberate_violation": bool(control),
                  "pass": True, "failed": 0, "failures": []}
        rc = 0
    else:
        failure = ("all eight actual planar anchors match requested logical poses within 0.01 m planar tolerance"
                   if control == "changed-actual-body" else
                   "negative control: off-line preparation was not refused")
        result = {"control": control, "deliberate_violation": True,
                  "pass": False, "failed": 1, "failures": [failure]}
        rc = 1
    print("JOLT_PREPARATION_SUMMARY " + json.dumps(result, sort_keys=True))
    sys.exit(rc)
sys.exit(2)
