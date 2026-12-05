#!/usr/bin/env python3
"""Pinned direct-child driver for the deterministic launch-window race test."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import time


WAIT_SECONDS = 6.0
SHIM = """import os, signal, sys
for signum in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
    signal.signal(signum, signal.SIG_DFL)
os.execv(sys.argv[1], [sys.argv[1]])
"""


def wait_marker(path, proc=None):
    deadline = time.monotonic() + WAIT_SECONDS
    while time.monotonic() < deadline:
        if path.exists():
            return True
        if proc is not None and proc.poll() is not None:
            return False
        time.sleep(0.01)
    return False


def release_worker(proc, fifo_fd, root):
    try:
        os.write(fifo_fd, b"\n")
    except OSError:
        pass
    (root / "supervisor-release").touch()
    try:
        return proc.wait(timeout=WAIT_SECONDS), None
    except subprocess.TimeoutExpired:
        # Popen still owns and pins this direct child. Unlike a stored PID,
        # kill() polls that handle before sending SIGKILL.
        proc.kill()
        try:
            return proc.wait(timeout=2.0), "worker required pinned Popen.kill()"
        except subprocess.TimeoutExpired:
            return None, "worker did not exit after pinned Popen.kill()"


def main():
    if len(sys.argv) != 9:
        print("usage: launch_race_driver.py MODE SIGNAL TOKEN EXPECTED_RC ROOT RUNNER OUT FIFO",
              file=sys.stderr)
        return 2
    mode, signal_name, token, expected_text, root_text, runner, out, fifo = sys.argv[1:]
    root = Path(root_text)
    expected_rc = int(expected_text)
    ready = root / "launch-ready"
    trap_marker = root / "trap-ran"
    supervisor_started = root / "supervisor-started"
    supervisor_control = root / "supervisor-control"
    supervisor_release = root / "supervisor-release"
    supervisor_done = root / "supervisor-done"
    supervisor_timeout = root / "supervisor-timeout"
    signum = getattr(signal, "SIG" + signal_name)

    fifo_fd = os.open(fifo, os.O_RDWR)
    proc = None
    try:
        with open(out, "wb") as output:
            proc = subprocess.Popen(
                [sys.executable, "-c", SHIM, runner],
                stdin=subprocess.DEVNULL,
                stdout=output,
                stderr=subprocess.STDOUT,
            )

        if not wait_marker(ready, proc):
            raise RuntimeError("worker did not reach the launch window")
        # Popen.send_signal polls the owned child first, so a worker that exited
        # after writing the ready marker cannot turn this into a reused-PID kill.
        proc.send_signal(signum)
        if not wait_marker(trap_marker, proc):
            raise RuntimeError("trap did not run in the launch window")
        os.write(fifo_fd, b"\n")

        if not wait_marker(supervisor_started) or not wait_marker(supervisor_control):
            raise RuntimeError("FIFO shutdown was not observed")
        if supervisor_control.read_text(encoding="ascii") != token:
            raise RuntimeError("wrong FIFO shutdown token")

        done_at_exit = 0
        if mode == "prior":
            rc = proc.wait(timeout=WAIT_SECONDS)
            done_at_exit = int(supervisor_done.exists())
            supervisor_release.touch()
            if not wait_marker(supervisor_done):
                raise RuntimeError("bounded supervisor did not finish after release")
        elif mode == "fixed":
            supervisor_release.touch()
            rc = proc.wait(timeout=WAIT_SECONDS)
            done_at_exit = int(supervisor_done.exists())
        else:
            raise RuntimeError("unknown fixture mode: " + mode)

        print(
            "RACE_CONTROL mode=%s signal=%s exit=%s "
            "supervisor_done_at_runner_exit=%s cleanup_assertion=%s"
            % (mode, signal_name, rc, done_at_exit,
               "pass" if done_at_exit else "fail")
        )

        errors = []
        if rc != expected_rc:
            errors.append("runner exited %s instead of %s" % (rc, expected_rc))
        if supervisor_timeout.exists():
            errors.append("supervisor timed out")
        if mode == "prior" and done_at_exit != 0:
            errors.append("prior runner unexpectedly waited for supervisor")
        if mode == "fixed" and done_at_exit != 1:
            errors.append("fixed runner exited before supervisor completion")
        output = Path(out).read_text(encoding="utf-8", errors="replace")
        if "JOLT_RANKING_VALIDATION_PASS" in output:
            errors.append("runner reported success after signal")
        run_dirs = [line.split("=", 1)[1] for line in output.splitlines()
                    if line.startswith("JOLT_RANKING_RUN_DIR=")]
        if not run_dirs:
            errors.append("runner did not preserve a run directory")
        else:
            run_dir = Path(run_dirs[0])
            if not (run_dir / "version.stdout").is_file() or not (run_dir / "version.stderr").is_file():
                errors.append("runner did not preserve version evidence")
            if ((run_dir / "control").exists()
                    or (run_dir / "stage").is_dir()
                    or (run_dir / "instrumented").is_dir()
                    or (run_dir / "baseline").is_dir()):
                errors.append("runner left owned runtime state behind")
        if errors:
            raise RuntimeError("; ".join(errors))
        return 0
    except Exception as exc:
        if proc is not None:
            _rc, abort_error = release_worker(proc, fifo_fd, root)
            if abort_error:
                print("launch race abort: " + abort_error, file=sys.stderr)
        print("launch race %s %s: %s" % (mode, signal_name, exc), file=sys.stderr)
        return 1
    finally:
        os.close(fifo_fd)


if __name__ == "__main__":
    sys.exit(main())
