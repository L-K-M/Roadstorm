#!/usr/bin/env python3
"""Hermetic runner contract tests. No real engine runs; every sleep is bounded."""

import json
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import textwrap
import time
import unittest


LAB_DIR = Path(__file__).resolve().parent
PROJECT = LAB_DIR.parent.parent
RUNNER = LAB_DIR / "run_validation.sh"
PHASES = ("version", "import", "validator", "probe")


class RunnerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="seeded-race-runner-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.stage = self.root / "stage"
        self.lock = self.root / "godot-test.lock"
        self.lock.touch()
        self.record = self.root / "argv.jsonl"
        self.fake = self.root / "fake-godot"
        self.fake.write_text(textwrap.dedent("""\
            #!/usr/bin/env python3
            import json
            import os
            from pathlib import Path
            import subprocess
            import sys
            import time

            argv = sys.argv[1:]
            if argv == ["--version"]:
                phase = "version"
            elif "--import" in argv:
                phase = "import"
            elif any("validate_seeded_race_lab.gd" in item for item in argv):
                phase = "validator"
            elif any("failure_probe.gd" in item for item in argv):
                phase = "probe"
            else:
                raise SystemExit("unexpected fake Godot argv: %r" % argv)
            parent = subprocess.check_output(
                ["ps", "-o", "args=", "-p", str(os.getppid())], text=True
            ).strip()
            grandparent = subprocess.check_output(
                ["ps", "-o", "args=", "-p", str(os.getppid()) + "," +
                 subprocess.check_output(["ps", "-o", "ppid=", "-p", str(os.getppid())], text=True).strip()],
                text=True,
            ).splitlines()
            with open(os.environ["FAKE_ARGV"], "a", encoding="utf-8") as out:
                out.write(json.dumps({"phase": phase, "argv": argv, "parent": parent,
                                      "ancestors": grandparent}) + "\\n")
            if os.environ.get("FAKE_SLEEP_PHASE") == phase:
                # The runner's timeout must kill this; the test watchdog is a second bound.
                time.sleep(30)
            if phase == "version":
                print("Godot Engine v4.7.2.stable.official.ed1daf0bf")
            elif phase == "validator":
                print('SEEDED_RACE_LAB_SUMMARY {"pass":true,"batch":{"ok":true}}')
                print("CHECKS_TOTAL=1 CHECKS_FAILED=0")
            elif phase == "probe":
                print('SEEDED_RACE_FAILURE_PROBE {"pass":false,"failures":1}')
                print("CHECKS_TOTAL=1 CHECKS_FAILED=1")
                raise SystemExit(3)
            """))
        self.fake.chmod(0o755)

    def run_runner(self, *args, env_extra=None, watchdog=30):
        env = os.environ.copy()
        env["FAKE_ARGV"] = str(self.record)
        if env_extra:
            env.update(env_extra)
        process = subprocess.Popen(
            ["/bin/sh", str(RUNNER), "--godot", str(self.fake),
             "--stage-root", str(self.stage), "--lock", str(self.lock), *args],
            cwd=PROJECT, env=env, text=True, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, start_new_session=True,
        )
        try:
            stdout, stderr = process.communicate(timeout=watchdog)
        except subprocess.TimeoutExpired:
            # Never leave a waiting lockf/timeout or fake engine behind.
            os.killpg(process.pid, signal.SIGKILL)
            process.communicate()
            raise
        return subprocess.CompletedProcess(process.args, process.returncode, stdout, stderr)

    def records(self):
        if not self.record.exists():
            return []
        return [json.loads(line) for line in self.record.read_text().splitlines()]

    def test_requested_timeout_reaches_every_stage_and_default_ten_seeds(self):
        result = self.run_runner("--timeout", "37")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        records = self.records()
        self.assertEqual([row["phase"] for row in records], list(PHASES))
        for row in records:
            self.assertTrue(any(
                line == f"timeout -k 5 37 /usr/bin/lockf -k -w -t 37 {self.lock} {self.fake} {' '.join(row['argv'])}"
                for line in row["ancestors"]), row["ancestors"])
        validator = next(row for row in records if row["phase"] == "validator")
        self.assertIn("--seeds=10", validator["argv"])
        self.assertIn("failure_probe_rc=3 (expected 3)", result.stdout)
        self.assertIn("timeout=37", result.stdout)

    def test_full_route_delegates_without_staging(self):
        result = self.run_runner("--route", "full", "--help")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("--source-sha SHA --simulation FILE", result.stdout)
        self.assertFalse(self.stage.exists())
        self.assertEqual(self.records(), [])

    def test_invalid_route_fails_before_staging(self):
        result = self.run_runner("--route", "fabricated")
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("--route must be slice or full", result.stderr)
        self.assertFalse(self.stage.exists())

    def test_default_timeout_is_600(self):
        result = self.run_runner()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.records()), 4)
        for row in self.records():
            self.assertTrue(any(
                "timeout -k 5 600 /usr/bin/lockf -k -w -t 600" in line
                for line in row["ancestors"]), row["ancestors"])
        self.assertIn("timeout=600", result.stdout)

    def test_invalid_timeouts_fail_before_staging_or_engine(self):
        for value in ("0", "-1", "1.5", "abc", ""):
            with self.subTest(value=value):
                result = self.run_runner("--timeout", value)
                self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
                self.assertIn("--timeout must be a positive integer", result.stderr)
                self.assertFalse(self.stage.exists())
                self.assertEqual(self.records(), [])

    def test_bounded_timeout_kills_engine_and_fails_without_probe(self):
        started = time.monotonic()
        result = self.run_runner(
            "--timeout", "1", env_extra={"FAKE_SLEEP_PHASE": "validator"}, watchdog=15
        )
        self.assertLess(time.monotonic() - started, 15)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual([row["phase"] for row in self.records()], ["version", "import", "validator"])
        self.assertNotIn("probe", [row["phase"] for row in self.records()])
        self.assertIn("failure_probe_rc=1 (expected 3)", result.stdout)
        self.assertIn("seeded_race_lab_status=1", result.stdout)
        self.assertIn("timeout=1", result.stdout)


if __name__ == "__main__":
    unittest.main()
