#!/usr/bin/env python3
"""Deterministic, bounded supervisor stand-in for the launch-window race test.

The runner owns this process as its direct child. The test releases it only
after checking whether the runner waited for completion, so the prior runner's
missing wait is observable without timing guesses or PID-file signalling.
"""
import os
from pathlib import Path
import select
import sys
import time


def main():
    try:
        control_fd = int(sys.argv[sys.argv.index("--control-fd") + 1])
    except (ValueError, IndexError):
        return 2

    root = Path(os.environ["JOLT_RANKING_TEST_RACE_ROOT"])
    (root / "supervisor-started").touch()

    readable, _, _ = select.select([control_fd], [], [], 4.0)
    if not readable:
        (root / "supervisor-timeout").touch()
        return 124
    message = os.read(control_fd, 16).decode("ascii", "ignore")
    (root / "supervisor-control").write_text(message, encoding="ascii")

    # This gate makes the wait assertion deterministic. It is always released
    # by the test and also self-expires if the test itself fails.
    deadline = time.monotonic() + 4.0
    while not (root / "supervisor-release").exists():
        if time.monotonic() >= deadline:
            (root / "supervisor-timeout").touch()
            return 124
        time.sleep(0.01)

    (root / "supervisor-done").write_text(message, encoding="ascii")
    signum = {"T": 15, "I": 2, "H": 1}.get(message[:1], 15)
    return 128 + signum


if __name__ == "__main__":
    sys.exit(main())
