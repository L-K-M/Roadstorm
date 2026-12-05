#!/usr/bin/env python3
"""Direct-child-only supervisor checks; no process scans or PID-file signals."""
import fcntl
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time

LAB = Path(__file__).resolve().parent
SUPERVISOR = LAB / "supervised_run.py"


def wait_file(path):
    end = time.monotonic() + 4
    while time.monotonic() < end:
        if path.exists():
            return True
        time.sleep(0.02)
    return False


def run_case(root, name, fake_source, timeout, sig=None):
    case = root / name
    case.mkdir()
    fake = case / "fake"
    fake.write_text(fake_source)
    fake.chmod(0o700)
    lock = case / "lock"
    args = [sys.executable, str(SUPERVISOR), "--timeout", str(timeout),
            "--lock", str(lock), str(fake)]
    proc = subprocess.Popen(args, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, start_new_session=True)
    assert wait_file(case / "ready"), name + ": child did not start"
    if sig is not None:
        proc.send_signal(sig)  # direct, unreaped child of this test
    rc = proc.wait(timeout=8)
    return rc


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: test_supervisor.py TASK_DIRECTORY")
    task = Path(sys.argv[1]).resolve()
    (task / "tmp").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="supervisor-tests.", dir=task / "tmp") as tmp:
        root = Path(tmp)
        common = """#!/usr/bin/env python3
import os, signal, time
from pathlib import Path
p = Path(__file__).parent
(p / 'pid').write_text(str(os.getpid()))
def term(sig, frame):
    (p / 'term').write_text(str(sig))
    raise SystemExit(143)
signal.signal(signal.SIGTERM, term)
signal.signal(signal.SIGINT, term)
(p / 'ready').touch()
try:
    time.sleep(float(os.environ.get('LIFETIME', '0.8')))
    (p / 'expired').touch()
except KeyboardInterrupt:
    pass
"""
        # Normal exit and exact exit propagation.
        case = root / "normal"
        case.mkdir()
        fake = case / "fake"
        fake.write_text(common)
        fake.chmod(0o700)
        rc = subprocess.run([sys.executable, str(SUPERVISOR), "--timeout", "2",
                             "--lock", str(case / "lock"), str(fake)]).returncode
        assert rc == 0 and (case / "expired").exists(), rc

        # TERM timeout and SIGINT both reach only the direct fake child.
        for name, timeout, sig, expected_signal, expected_rc in (
            ("term-timeout", 0.15, None, signal.SIGTERM, 143),
            ("int", 2, signal.SIGINT, signal.SIGINT, 130),
        ):
            rc = run_case(root, name, common, timeout, sig)
            assert rc == expected_rc, (name, rc)
            assert (root / name / "term").read_text() == str(expected_signal)
            assert (root / name / "pid").exists()
            time.sleep(0.9)  # prove the self-expiry deadline is bounded
            assert not (root / name / "expired").exists()

        # A TERM-ignoring direct child is reaped after KILL. If broken, its
        # own 0.8s expiry still bounds the test; no unrelated PID is touched.
        stubborn = common.replace("signal.signal(signal.SIGTERM, term)",
                                  "signal.signal(signal.SIGTERM, signal.SIG_IGN)")
        case = root / "kill"
        case.mkdir()
        fake = case / "fake"
        fake.write_text(stubborn)
        fake.chmod(0o700)
        start = time.monotonic()
        rc = subprocess.run([sys.executable, str(SUPERVISOR), "--timeout", "0.15",
                             "--kill-grace", "0.1", "--lock", str(case / "lock"),
                             str(fake)]).returncode
        assert rc == 143 and not (case / "expired").exists(), rc
        assert time.monotonic() - start < 8
        # Contended lock is bounded and never launches an engine.
        case = root / "lock-timeout"
        case.mkdir()
        fake = case / "fake"
        fake.write_text(common)
        fake.chmod(0o700)
        with (case / "lock").open("a+b") as held:
            fcntl.flock(held.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            start = time.monotonic()
            rc = subprocess.run([sys.executable, str(SUPERVISOR), "--timeout", "0.15",
                                 "--lock", str(case / "lock"), str(fake)],
                                stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL).returncode
            assert rc == 143 and time.monotonic() - start < 2
            assert not (case / "ready").exists()
        print("SUPERVISOR_CHECKS pass=5 normal_exit=true term=true int=true kill=true lock_timeout=true")


if __name__ == "__main__":
    main()
