#!/usr/bin/env python3
"""Bounded fake-engine tests; only owned, unreaped Popen handles are signalled.

Usage: python3 test_runner.py EXISTING_ABSOLUTE_PRIVATE_DIRECTORY
No real Godot, Git, HOME/CODEX_HOME changes, /tmp or process enumeration.
"""
import hashlib
import json
import os
from pathlib import Path
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time

LAB = Path(__file__).resolve().parent
SOURCE = LAB.parent.parent
HASHED = [
    "project.godot", "src/learning/jolt_training_host.gd",
    "src/learning/race_training_bridge.gd", "src/race/race_jolt_backend.gd",
    "src/race/race_simulation.gd", "src/race/race_route_motion.gd",
    "src/course/road_source.gd", "src/course/road_arc_sampler.gd",
    "src/course/road_transport_frame.gd", "src/course/course_progress.gd",
    "src/course/course_scene_baker.gd", "src/course/course_scene_instance.gd",
    "content/courses/riviera_run.json", "content/cars/starter/sparrow.json",
    "content/cars/starter/comet.json", "content/cars/starter/slidewinder.json",
    "tools/learning_eval_lab/learning_eval_lab.gd",
    "tools/learning_pilot/bridge_transport.gd",
    "tools/jolt_training_host_lab/validate_jolt_training_host.gd",
]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def lab_snapshot():
    """Capture the complete lab entry set, including additions/deletions."""
    result = {}
    for path in sorted(LAB.rglob("*")):
        rel = str(path.relative_to(LAB))
        if path.is_symlink():
            result[rel] = ("symlink", os.readlink(path))
        elif path.is_dir():
            result[rel] = ("directory",)
        elif path.is_file():
            result[rel] = ("file", digest(path))
        else:
            result[rel] = ("other",)
    return result


def snapshot_digest(snapshot):
    encoded = repr(sorted(snapshot.items())).encode("utf-8")
    return hashlib.sha256(encoded).hexdigest()


def wait_for(path, limit=4):
    end = time.monotonic() + limit
    while time.monotonic() < end:
        if path.exists():
            return True
        time.sleep(0.02)
    return False


def write_fifo(path, payload=b"go\n", limit=2):
    """Write through an owned nonblocking FIFO descriptor, with a deadline."""
    fd = os.open(path, os.O_RDWR | os.O_NONBLOCK)
    try:
        end = time.monotonic() + limit
        remaining_payload = payload
        while remaining_payload:
            remaining = end - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("timed out writing private race FIFO")
            _, writable, _ = select.select([], [fd], [], remaining)
            if not writable:
                raise TimeoutError("private race FIFO was not writable")
            try:
                written = os.write(fd, remaining_payload)
            except BlockingIOError:
                continue
            if written <= 0:
                raise OSError("private race FIFO write made no progress")
            remaining_payload = remaining_payload[written:]
    finally:
        os.close(fd)


def make_case(parent, name, mode="normal", race=None):
    root = parent / name
    project = root / "source"
    project.mkdir(parents=True)
    for rel in HASHED:
        dest = project / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(SOURCE / rel, dest)
    lab = project / "tools/jolt_host_preparation_lab"
    lab.mkdir(parents=True)
    for item in LAB.iterdir():
        if item.is_file():
            shutil.copy2(item, lab / item.name)
    runner = lab / "run_validation.sh"
    runner.chmod(0o755)
    if race:
        text = runner.read_text()
        launch = ('\tenv TMPDIR="$env_root/tmp" XDG_CACHE_HOME="$env_root/cache" \\\n'
                  '\tXDG_DATA_HOME="$env_root/data" XDG_CONFIG_HOME="$env_root/config" \\\n'
                  '\tpython3 "$SCRIPT_DIR/supervised_run.py" --timeout "$TIMEOUT_S" \\\n'
                  '\t--control-fd 3 "$@" >"$output" 2>&1 &\n')
        assignment = '\tsupervisor_pid=$!\n\tlaunch_critical=0\n'
        assert text.count(launch + assignment) == 1
        hook = ('\tif [ -n "${FAKE_RACE_FIFO:-}" ]; then\n'
                '\t\texec 4<>"$FAKE_RACE_FIFO"\n'
                '\t\t: >"$FAKE_RACE_READY"\n'
                '\t\tIFS= read -r -t 6 -u 4 _ || :\n'
                '\t\texec 4>&-\n\tfi\n')
        if race == "fixed":
            # Pause after async launch, then save $! and replay the signal.
            replacement = launch + hook + assignment
        else:
            assert race == "prior"
            # Legacy shape: the async child exists, but its handle is never
            # saved. The pause is still after launch and before critical clear.
            replacement = launch + hook + '\tlaunch_critical=0\n'
        text = text.replace(launch + assignment, replacement, 1)

        # Test-copy-only observations. They do not alter signal/wait behavior.
        waited = ('\t\twait "$supervisor_pid" 2>/dev/null || :\n'
                  '\t\tsupervisor_pid=\n')
        assert text.count(waited) == 1
        text = text.replace(
            waited,
            waited + '\t\tprintf \'supervisor-waited %s\\n\' "$1" >>"$FAKE_EVENTS"\n',
            1,
        )
        cleanup = 'cleanup() {\n\texec 3>&-\n'
        assert text.count(cleanup) == 1
        text = text.replace(
            cleanup,
            'cleanup() {\n\tprintf \'cleanup\\n\' >>"$FAKE_EVENTS"\n\texec 3>&-\n',
            1,
        )
        runner.write_text(text)
    fake = root / "fake_engine.py"
    shutil.copy2(LAB / "fake_engine.py", fake)
    fake.chmod(0o755)
    for directory in ("tmp", "cache", "data", "config"):
        (root / directory).mkdir()
    env = os.environ.copy()
    env.update(TMPDIR=str(root / "tmp"), XDG_CACHE_HOME=str(root / "cache"),
               XDG_DATA_HOME=str(root / "data"), XDG_CONFIG_HOME=str(root / "config"),
               FAKE_ROOT=str(root), FAKE_MODE=mode,
               ROADSTORM_PROJECT=str(project), ROADSTORM_GODOT=str(fake),
               ROADSTORM_PREPARATION_OUTPUT=str(root / "output"),
               ROADSTORM_STAGE_ROOT=str(root / "stage-root"))
    if race:
        os.mkfifo(root / "inject.fifo")
        env.update(FAKE_RACE_FIFO=str(root / "inject.fifo"),
                   FAKE_RACE_READY=str(root / "launch-ready"),
                   FAKE_RACE_GATE="1", FAKE_EVENTS=str(root / "events"))
    return root, runner, env


def invoke(runner, env, limit=15):
    # Python kills/reaps only this direct, owned runner on the outer bound.
    return subprocess.run([str(runner)], env=env, timeout=limit).returncode


def normal_case(parent):
    root, runner, env = make_case(parent, "normal")
    rc = invoke(runner, env)
    assert rc == 0, (rc, (root / "output/run.log").read_text())
    for name in ("positive", "pending-actual-body"):
        data = json.loads((root / "output" / (name + "-summary.json")).read_text())
        assert data["pass"] and data["failed"] == 0
    for name in ("changed-actual-body", "accept-off-line"):
        data = json.loads((root / "output" / (name + "-summary.json")).read_text())
        assert not data["pass"] and data["failed"] == 1
    assert not (root / "stage-root/jolt-host-preparation.tmp").exists()
    assert list((root / "stage-root").iterdir()) == []
    print("CASE normal result=pass")


def gate_cases(parent):
    for mode, expected in (("bad-version", "engine pin mismatch"),
                           ("version-error", "engine version failed/timed out"),
                           ("import-error", "import failed/timed out")):
        root, runner, env = make_case(parent, mode, mode)
        rc = invoke(runner, env)
        assert rc != 0 and expected in (root / "output/run.log").read_text(), mode
        print("CASE gate=%s result=pass" % mode)


def hang_case(parent, mode, sig=None, timeout=1):
    root, runner, env = make_case(parent, mode, mode)
    # The signal control gets a separately longer deadline so timeout cannot
    # masquerade as a successful forwarded signal.
    env["ROADSTORM_TEST_TIMEOUT"] = str(timeout)
    started = time.monotonic()
    proc = subprocess.Popen([str(runner)], env=env, start_new_session=True)
    try:
        assert wait_for(root / "ready"), mode + ": fake did not start"
        if sig is not None:
            proc.send_signal(sig)  # owned and unreaped direct child only
        rc = proc.wait(timeout=timeout + 4)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
    elapsed = time.monotonic() - started
    log = (root / "output/run.log").read_text()
    if sig is None:
        assert rc == 1 and "timed out" in log
        result = "timeout"
    else:
        assert rc == 128 + sig, (mode, rc)
        assert "timed out" not in log, (mode, "signal case hit timeout")
        assert elapsed < timeout, (mode, "signal case reached its longer timeout")
        result = "signal"
    assert wait_for(root / "term"), mode + ": no direct-child TERM/INT evidence"
    assert list((root / "stage-root").iterdir()) == []
    print("CASE hang result=%s signal=%s timeout=%s rc=%s elapsed=%.3f" %
          (result, sig.name if sig else "none", timeout, rc, elapsed))


def events(root):
    path = root / "events"
    return path.read_text().splitlines() if path.exists() else []


def launch_case(parent, sig, fixed=True):
    fixture = "fixed" if fixed else "prior"
    root, runner, env = make_case(parent, fixture + "-" + sig.name,
                                  "version-hang", fixture)
    proc = subprocess.Popen([str(runner)], env=env, start_new_session=True)
    released = False
    try:
        # Both fixtures pause after the supervisor's async launch. The fake is
        # already running, but its signal handler is gated by term-release.
        assert wait_for(root / "launch-ready"), fixture + ": launch hook not reached"
        assert wait_for(root / "ready"), fixture + ": fake engine did not start"
        proc.send_signal(sig)  # owned, unreaped runner only
        write_fifo(root / "inject.fifo")
        assert wait_for(root / "term-pending", 3), fixture + ": signal not forwarded"

        if fixed:
            # The owned runner must still be waiting for the supervisor while
            # the direct fake child is alive and deliberately unable to exit.
            time.sleep(0.05)
            assert proc.poll() is None, fixture + ": runner exited before supervisor wait"
            assert "cleanup" not in events(root), fixture + ": cleanup ran before wait"
            assert list((root / "stage-root").iterdir()), fixture + ": stage cleaned before wait"
            (root / "term-release").touch()
            released = True
            rc = proc.wait(timeout=10)
            assert rc == 128 + sig, (fixture, sig, rc)
            assert "supervisor-waited " + sig.name[3:] in events(root)
            assert wait_for(root / "term"), fixture + ": fake did not record signal"
            assert "cleanup" in events(root)
            assert list((root / "stage-root").iterdir()) == []
            print("LAUNCH fixture=%s signal=%s before={launch_ready=true,signal_sent=true,"
                  "term_pending=true,runner_waiting=true} after={rc=%s,supervisor_waited=true,"
                  "term=true,cleanup=true,stage_empty=true} result=safe-waited-and-cleaned" %
                  (fixture, sig.name, rc))
        else:
            # The legacy shape forwards the token but exits without waiting for
            # the still-live supervisor. Cleanup therefore removes the stage
            # before the gated fake child can record/exit from the signal.
            rc = proc.wait(timeout=10)
            assert rc == 128 + sig, (fixture, sig, rc)
            assert "supervisor-waited " + sig.name[3:] not in events(root)
            assert not (root / "term").exists(), fixture + ": fake exited before missing wait"
            assert "cleanup" in events(root)
            assert list((root / "stage-root").iterdir()) == []
            print("LAUNCH fixture=%s signal=%s before={launch_ready=true,signal_sent=true,"
                  "term_pending=true,runner_waiting=false} after={rc=%s,supervisor_waited=false,"
                  "term=false,cleanup=true,stage_empty=true} result=unsafe-missing-wait-early-cleanup" %
                  (fixture, sig.name, rc))
            # Release only the fake's private gate; no process is signalled.
            (root / "term-release").touch()
            released = True
            assert wait_for(root / "term", 3), fixture + ": bounded fake did not finish"
            assert wait_for(root / "engine-exit", 3), fixture + ": fake exit not observed"
    finally:
        if not released:
            (root / "term-release").touch()
        if proc.poll() is None:
            try:
                proc.wait(timeout=6)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    parent = Path(sys.argv[1])
    assert parent.is_absolute() and parent.is_dir() and not parent.is_symlink()
    assert str(parent) not in ("/", "/tmp", "/private/tmp")
    assert SOURCE != parent and SOURCE not in parent.parents
    before = lab_snapshot()
    before_digest = snapshot_digest(before)
    print("LAB_SNAPSHOT phase=before entries=%s sha256=%s" %
          (len(before), before_digest))
    with tempfile.TemporaryDirectory(prefix="host-runner-tests.", dir=parent) as tmp:
        root = Path(tmp)
        normal_case(root)
        gate_cases(root)
        hang_case(root, "version-hang", timeout=1)
        hang_case(root, "signal", signal.SIGTERM, timeout=8)
        for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
            launch_case(root, sig, fixed=True)
            launch_case(root, sig, fixed=False)
    after = lab_snapshot()
    after_digest = snapshot_digest(after)
    print("LAB_SNAPSHOT phase=after entries=%s sha256=%s" %
          (len(after), after_digest))
    assert before == after, (
        "lab entry set changed", sorted(set(before) - set(after)),
        sorted(set(after) - set(before)),
        sorted(key for key in set(before) & set(after) if before[key] != after[key]),
    )
    print("HOST_RUNNER_FAKE_TESTS pass=12 normal=true gates=3 timeout=true "
          "interrupt=true launch_window_fixed=3 launch_window_prior=3 "
          "lab_snapshot=unchanged")


if __name__ == "__main__":
    main()
