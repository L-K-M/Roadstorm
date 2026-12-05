#!/usr/bin/env python3
"""Signal a test runner only through its owned Popen child handle."""

from pathlib import Path
import signal
import subprocess
import sys
import time


def main() -> int:
    if len(sys.argv) != 4:
        raise SystemExit("usage: signal_case_driver.py RUNNER READY OUTPUT")
    runner, ready, output = sys.argv[1:]
    with open(output, "wb") as log:
        child = subprocess.Popen([runner], stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)
        deadline = time.monotonic() + 5.0
        while not Path(ready).exists() and time.monotonic() < deadline:
            if child.poll() is not None:
                print("test runner exited before its ready marker", file=sys.stderr)
                return 1
            time.sleep(0.01)
        if not Path(ready).exists():
            child.terminate()
            try:
                child.wait(timeout=6)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
            print("test runner did not produce its ready marker", file=sys.stderr)
            return 1
        # Popen.send_signal checks the owned child's status before signalling.
        child.send_signal(signal.SIGTERM)
        try:
            status = child.wait(timeout=6)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()
            print("test runner did not exit after TERM", file=sys.stderr)
            return 1
    if status != 143:
        print("test runner exited %s instead of 143" % status, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
