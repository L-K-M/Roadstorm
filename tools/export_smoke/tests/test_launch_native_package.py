#!/usr/bin/env python3
"""Focused regressions for launch_native_package.py.

Covers the release-archive extraction (one top directory, no unsafe member
names, exactly one game binary beside its PCK, executable bits restored), the
macOS .app PCK location, the JOURNEY_RESULT parser, and the journey runner's
fail-closed rules against a fake game binary: a phase that exits nonzero,
reports an engine error, prints no result, fails a check or silently skips one
must fail the run, the read-back phase must receive the values the race
phase saved, and a phase that touches the planted player profile (writes it,
adds a lock or backup beside it) or a boot that leaves no user data directory
must fail the run. The fake binary is a POSIX script, so those cases are skipped on
Windows; the hosted Windows job still runs every other case.

Hermetic: no engine, no network, every fixture in a private temporary dir.

Run:  python3 tools/export_smoke/tests/test_launch_native_package.py
Exit: 0 = every assertion passed, 1 = at least one failed.
Original project code under the Unlicense.
"""

import contextlib
import io
import json
import os
import stat
import sys
import tempfile
import textwrap
import unittest
import zipfile
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
LAUNCHER = TESTS_DIR.parent / "launch_native_package.py"

_module = {"__name__": "launch_native_package_test_subject", "__file__": str(LAUNCHER)}
exec(compile(LAUNCHER.read_bytes(), str(LAUNCHER), "exec"), _module)
adjacent_pack = _module["adjacent_pack"]
extract_archive = _module["extract_archive"]
journey_result = _module["journey_result"]
launch = _module["launch"]
JOURNEY_PHASES = _module["JOURNEY_PHASES"]

# The fake game: boots to the menu for the plain launch and answers each
# journey phase from FAKE_JOURNEY_MODE. It records its user arguments so the
# test can check what the read-back phase was asked to expect.
FAKE_GAME = textwrap.dedent("""\
    #!/usr/bin/env python3
    import json, os, sys
    args = sys.argv[1:]
    mode = os.environ.get("FAKE_JOURNEY_MODE", "pass")
    user_dir = os.path.join(os.environ["XDG_DATA_HOME"], "godot", "app_userdata", "Fake Game")
    if "--" not in args:
        if mode != "nouserdir":
            os.makedirs(user_dir, exist_ok=True)
        print("[boot] Roadstorm Racer!")
        print("[menu] main menu ready")
        sys.exit(0)
    user = args[args.index("--") + 1:]
    phase = user[1]
    journey_dir = os.path.join(user_dir, "native-journey")
    os.makedirs(journey_dir, exist_ok=True)
    with open(os.path.join(journey_dir, "roadstorm-profile.json"), "a") as profile:
        profile.write(phase + "\\n")
    with open(os.environ["FAKE_JOURNEY_RECORD"], "a") as record:
        record.write(json.dumps(user) + "\\n")
    checks = {"race-save": 10, "readback": 5, "licenses": 4}[phase]
    checks += 1 if "--expect-stamped" in user else 0
    result = {"schema": "roadstorm.native_journey.v1", "phase": phase, "checks": checks, "failed": 0}
    if phase == "race-save":
        result["saved"] = {"races_completed": 1, "best_lap_ms": 95500}
    target = mode.split(":")[-1] if ":" in mode else phase
    if phase == target:
        if mode.startswith("exit"):
            sys.exit(3)
        if mode.startswith("error"):
            print("ERROR: something broke")
        if mode.startswith("silent"):
            sys.exit(0)
        if mode.startswith("failed"):
            result["failed"] = 1
        if mode.startswith("skipped"):
            result["checks"] -= 1
        if mode.startswith("twice"):
            print("JOURNEY_RESULT " + json.dumps(result))
        if mode.startswith("wrongphase"):
            result["phase"] = "licenses" if phase != "licenses" else "readback"
        if mode.startswith("touchreal"):
            with open(os.path.join(user_dir, "roadstorm-profile.json"), "a") as real:
                real.write("touched\\n")
        if mode.startswith("lockreal"):
            open(os.path.join(user_dir, "roadstorm-profile.json.lock"), "w").close()
    print("JOURNEY_RESULT " + json.dumps(result))
    sys.exit(0)
""")


def write_zip(path: Path, members: list[tuple[str, int, bytes]]) -> None:
    with zipfile.ZipFile(path, "w") as archive:
        for name, mode, data in members:
            info = zipfile.ZipInfo(name)
            info.external_attr = (stat.S_IFREG | mode) << 16
            archive.writestr(info, data)


class PureHelperTests(unittest.TestCase):
    def test_sidecar_and_app_pack_locations(self):
        self.assertEqual(adjacent_pack(Path("/x/Game")), Path("/x/Game.pck"))
        self.assertEqual(adjacent_pack(Path("/x/Game.exe")), Path("/x/Game.pck"))
        app = Path("/x/My Game.app/Contents/MacOS/My Game")
        self.assertEqual(adjacent_pack(app), Path("/x/My Game.app/Contents/Resources/My Game.pck"))

    def test_canary_is_a_sealed_profile_pair_with_a_newer_backup(self):
        # A newer valid backup is what ProfileSession.load() would promote, so
        # any load of the player's profile changes these bytes.
        canary = _module["CANARY_PROFILE"]
        self.assertEqual(sorted(canary), ["roadstorm-profile.json", "roadstorm-profile.json.bak"])
        primary = json.loads(canary["roadstorm-profile.json"])
        backup = json.loads(canary["roadstorm-profile.json.bak"])
        self.assertEqual((primary["generation"], backup["generation"]), (1, 2))
        self.assertEqual(primary["profile_id"], backup["profile_id"])
        self.assertTrue(primary["checksum"] and backup["checksum"] and primary["checksum"] != backup["checksum"])

    def test_journey_result_needs_exactly_one_json_object_line(self):
        self.assertEqual(journey_result('x\nJOURNEY_RESULT {"a": 1}\n'), {"a": 1})
        self.assertIsNone(journey_result("no result\n"))
        self.assertIsNone(journey_result('JOURNEY_RESULT {"a": 1}\nJOURNEY_RESULT {"a": 1}\n'))
        self.assertIsNone(journey_result("JOURNEY_RESULT {broken\n"))
        self.assertIsNone(journey_result("JOURNEY_RESULT [1]\n"))


class ExtractArchiveTests(unittest.TestCase):
    def setUp(self):
        self.work = Path(tempfile.mkdtemp(prefix="launch-native-test."))
        self.addCleanup(lambda: __import__("shutil").rmtree(self.work, ignore_errors=True))

    def extract(self, members):
        archive = self.work / "release.zip"
        if archive.exists():
            archive.unlink()
        write_zip(archive, members)
        target = self.work / ("out-%d" % len(list(self.work.iterdir())))
        return extract_archive(archive, target)

    def test_sidecar_archive_returns_the_binary_beside_the_pck(self):
        binary = self.extract([("Top/Game-Linux", 0o755, b"elf"), ("Top/Game-Linux.pck", 0o644, b"pck"),
                               ("Top/README.txt", 0o644, b"readme")])
        self.assertEqual(binary.name, "Game-Linux")
        if os.name != "nt":
            self.assertTrue(os.access(binary, os.X_OK))

    def test_windows_archive_returns_the_exe(self):
        binary = self.extract([("Top/Game.exe", 0o755, b"mz"), ("Top/Game.pck", 0o644, b"pck")])
        self.assertEqual(binary.name, "Game.exe")

    def test_app_archive_returns_the_bundle_executable(self):
        binary = self.extract([("Top/My Game.app/Contents/MacOS/My Game", 0o755, b"macho"),
                               ("Top/My Game.app/Contents/Resources/My Game.pck", 0o644, b"pck"),
                               ("Top/README.txt", 0o644, b"readme")])
        self.assertEqual(binary.parts[-3:], ("Contents", "MacOS", "My Game"))
        self.assertEqual(adjacent_pack(binary).name, "My Game.pck")

    def test_unsafe_or_ambiguous_archives_are_refused(self):
        cases = {
            "parent": [("Top/../evil", 0o644, b"x"), ("Top/Game.pck", 0o644, b"p"), ("Top/Game", 0o755, b"b")],
            "two tops": [("A/Game", 0o755, b"b"), ("A/Game.pck", 0o644, b"p"), ("B/x", 0o644, b"x")],
            "no pck": [("Top/Game", 0o755, b"b")],
            "two pcks": [("Top/Game", 0o755, b"b"), ("Top/Game.pck", 0o644, b"p"), ("Top/Other.pck", 0o644, b"p")],
            "no binary": [("Top/Game.pck", 0o644, b"p"), ("Top/README.txt", 0o644, b"r")],
        }
        for label, members in cases.items():
            with self.subTest(label), self.assertRaises(ValueError):
                self.extract(members)


@unittest.skipIf(os.name == "nt", "the fake game binary is a POSIX script")
class JourneyRunnerTests(unittest.TestCase):
    def setUp(self):
        self.work = Path(tempfile.mkdtemp(prefix="launch-native-journey."))
        self.addCleanup(lambda: __import__("shutil").rmtree(self.work, ignore_errors=True))
        package = self.work / "package"
        package.mkdir()
        self.binary = package / "Game"
        self.binary.write_text(FAKE_GAME, encoding="utf-8")
        self.binary.chmod(0o755)
        (package / "Game.pck").write_bytes(b"pck")
        self.record = self.work / "record.jsonl"
        self.runs = 0

    def run_launcher(self, mode="pass", journey=True, expect_stamped=False):
        self.runs += 1
        os.environ["FAKE_JOURNEY_MODE"] = mode
        os.environ["FAKE_JOURNEY_RECORD"] = str(self.record)
        self.addCleanup(os.environ.pop, "FAKE_JOURNEY_MODE", None)
        self.addCleanup(os.environ.pop, "FAKE_JOURNEY_RECORD", None)
        logs = self.work / ("logs-%d" % self.runs)
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()) as err:
            code = launch(self.binary, logs, journey, expect_stamped)
        return code, logs, err.getvalue()

    def recorded(self):
        return [json.loads(line) for line in self.record.read_text(encoding="utf-8").splitlines()]

    def test_plain_launch_does_not_run_the_journey(self):
        code, _logs, _err = self.run_launcher(journey=False)
        self.assertEqual(code, 0)
        self.assertFalse(self.record.exists())

    def test_every_phase_passes_and_readback_expects_the_saved_values(self):
        code, logs, err = self.run_launcher(expect_stamped=True)
        self.assertEqual(code, 0, err)
        user_dir = next((logs / "user-data").rglob("Fake Game"))
        self.assertEqual({p.name: p.read_bytes() for p in user_dir.glob("roadstorm-profile.json*")},
                         _module["CANARY_PROFILE"])
        self.assertTrue((user_dir / "native-journey" / "roadstorm-profile.json").is_file())
        calls = self.recorded()
        self.assertEqual([call[1] for call in calls], [phase for phase, _t, _c in JOURNEY_PHASES])
        self.assertEqual(calls[0][0], "--roadstorm-journey")
        self.assertEqual(calls[1][2:], ["--expect-races", "1", "--expect-best-lap-ms", "95500"])
        self.assertIn("--expect-stamped", calls[2])
        summary = json.loads((logs / "journey-summary.json").read_text(encoding="utf-8"))
        self.assertTrue(summary["passed"])
        self.assertEqual(len(summary["phases"]), 3)
        self.assertTrue(summary["player_profile_canary"]["untouched"])

    def test_each_failure_mode_fails_the_run(self):
        for mode in ("exit:race-save", "error:readback", "silent:licenses", "failed:readback",
                     "skipped:race-save", "twice:licenses", "wrongphase:readback",
                     "touchreal:race-save", "touchreal:licenses", "lockreal:readback", "nouserdir"):
            with self.subTest(mode):
                code, logs, err = self.run_launcher(mode)
                self.assertEqual(code, 1, err)
                summary = json.loads((logs / "journey-summary.json").read_text(encoding="utf-8"))
                self.assertFalse(summary["passed"])

    def test_a_stamp_expectation_counts_the_extra_check(self):
        # The fake adds the stamp check only when asked; without the flag the
        # licenses phase must not be held to the stamped count.
        code, _logs, err = self.run_launcher(expect_stamped=False)
        self.assertEqual(code, 0, err)
        self.assertNotIn("--expect-stamped", self.recorded()[2])


if __name__ == "__main__":
    unittest.main(verbosity=2)
