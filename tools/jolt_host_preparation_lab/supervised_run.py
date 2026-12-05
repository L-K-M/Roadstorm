#!/usr/bin/env python3
"""Bounded direct-child supervisor, adapted from the private ranking lab.

Provenance: work/agents/resume-ranking-final/source/tools/jolt_ranking_reuse_lab/
supervised_run.py (MIT-licensed Roadstorm lab helper). Changes: removed the
engine lock, retained bounded timeout, optional FIFO control and five-second
kill grace. No process scans, enumeration or process-group signals.
The Popen handle pins the child PID until wait() reaps it. Descendants are NOT
supervised: they may outlive the child and must expire on their own.
"""
import argparse
import os
import select
import signal
import subprocess
import sys
import time


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout", type=float, required=True)
    parser.add_argument("--kill-grace", type=float, default=5.0)
    parser.add_argument("--control-fd", type=int)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if not args.command or args.timeout <= 0 or not 0 <= args.kill_grace <= 5:
        return 2
    if args.command[0] == "--":
        args.command = args.command[1:]

    requested = []

    def request(signum, _frame):
        if not requested:
            requested.append(signum)

    signal.signal(signal.SIGTERM, request)
    signal.signal(signal.SIGINT, request)
    signal.signal(signal.SIGHUP, request)
    control = args.control_fd
    started = time.monotonic()

    def drain_control():
        if control is None:
            return
        readable, _, _ = select.select([control], [], [], 0)
        if readable:
            message = os.read(control, 16).decode("ascii", "ignore")
            for token in message:
                signum = {"T": signal.SIGTERM, "I": signal.SIGINT,
                          "H": signal.SIGHUP}.get(token)
                if signum is not None:
                    request(signum, None)

    try:
        proc = subprocess.Popen(args.command, start_new_session=True)
    except OSError as exc:
        print("error: cannot launch engine: %s" % exc, file=sys.stderr)
        return 127
    deadline = started + args.timeout
    while proc.returncode is None:
        drain_control()
        now = time.monotonic()
        reason = requested[0] if requested else None
        if reason is None and now >= deadline:
            reason = "timeout"
            print("error: engine timed out after %ss" % args.timeout, file=sys.stderr)
        if reason is not None:
            sig = signal.SIGTERM if reason == "timeout" else reason
            # Only the still-unreaped direct child is eligible for signalling.
            try:
                proc.send_signal(sig)
            except ProcessLookupError:
                pass
            grace = min(args.kill_grace,
                        max(0.0, deadline + args.kill_grace - time.monotonic()))
            end = time.monotonic() + grace
            while proc.returncode is None and time.monotonic() < end:
                proc.poll()
                if proc.returncode is None:
                    time.sleep(0.02)
            if proc.returncode is None:
                # Still unreaped: the same owned child, never a recycled ID.
                try:
                    proc.kill()
                except ProcessLookupError:
                    pass
            proc.wait()
            return 128 + (signal.SIGTERM if reason == "timeout" else reason)
        proc.poll()
        if proc.returncode is None:
            time.sleep(min(0.05, max(0.0, deadline - now)))
    return proc.returncode


if __name__ == "__main__":
    sys.exit(main())
