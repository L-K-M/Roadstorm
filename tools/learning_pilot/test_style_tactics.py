#!/usr/bin/env python3
"""Focused tests for the real GDScript tactical telemetry helpers."""
from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
RUNNER = Path(__file__).with_name("run_style_tactics.sh")


class StyleTacticsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.scratch = tempfile.TemporaryDirectory(
            prefix="style-tactics-test-",
            dir=os.environ.get("ROADSTORM_TACTICS_TEST_WORK", ROOT / "work" / "tmp"),
        )
        cls.addClassCleanup(cls.scratch.cleanup)
        env = os.environ.copy()
        env["ROADSTORM_STAGE_DIR"] = cls.scratch.name
        cls.result = subprocess.run(
            [str(RUNNER), "--self-test", "--timeout", "600"],
            cwd=ROOT,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=900,
            check=False,
        )

    @classmethod
    def reports(cls) -> dict[str, dict]:
        reports = {}
        for line in cls.result.stdout.splitlines():
            if line.startswith("STYLE_TACTICS "):
                report = json.loads(line.removeprefix("STYLE_TACTICS "))
                reports[report["schema"]] = report
        return reports

    def test_runner_self_checks_and_failure_probe(self) -> None:
        self.assertEqual(self.result.returncode, 0, self.result.stdout)
        reports = self.reports()
        self_test = reports["roadstorm.style_tactics.self_test.v1"]
        self.assertTrue(self_test["pass"])
        self.assertEqual(self_test["passed"], self_test["total"])
        self.assertEqual(self_test["total"], 21)
        probe = reports["roadstorm.style_tactics.failure_probe.v1"]
        self.assertTrue(probe["pass"])
        self.assertEqual(probe["negative_counters_refused"], 9)
        self.assertEqual(probe["expected_exit_code"], 74)
        self.assertIn("failure_probe_rc=74", self.result.stdout)

    def test_per_tick_pass_and_discontinuity_exclusions(self) -> None:
        reports = self.reports()
        self.assertIn("roadstorm.style_tactics.self_test.v1", reports, self.result.stdout)
        checks = {
            check["name"]: check
            for check in reports["roadstorm.style_tactics.self_test.v1"]["checks"]
        }
        self.assertEqual(checks["genuine_per_tick_pass"]["actual"], 1)
        for name in (
            "recovery_teleport_not_pass",
            "lap_or_finish_wrap_not_pass",
            "discontinuous_teleport_not_pass",
            "nonfinite_state_not_pass",
        ):
            self.assertEqual(checks[name]["actual"], 0, name)
            self.assertTrue(checks[name]["pass"], name)

    def test_forward_and_defensive_pressure_are_separate(self) -> None:
        reports = self.reports()
        self.assertIn("roadstorm.style_tactics.self_test.v1", reports, self.result.stdout)
        checks = {
            check["name"]: check
            for check in reports["roadstorm.style_tactics.self_test.v1"]["checks"]
        }
        self.assertEqual(checks["forward_pressure"]["actual"], 1)
        self.assertEqual(checks["behind_pressure"]["actual"], 1)
        self.assertEqual(checks["recovery_teleport_not_pressure"]["actual"], 1)

    def test_style_cards_apply_one_hot_inputs_and_refuse_mismatches(self) -> None:
        reports = self.reports()
        self.assertIn("roadstorm.style_tactics.self_test.v1", reports, self.result.stdout)
        checks = {
            check["name"]: check
            for check in reports["roadstorm.style_tactics.self_test.v1"]["checks"]
        }
        for style in ("surge", "switch"):
            self.assertEqual(checks[f"{style}_card_and_actor_accepted"]["actual"], 1)
            self.assertEqual(checks[f"{style}_style_reaches_inference"]["actual"], 1)
            self.assertEqual(checks[f"{style}_one_hot_inputs"]["actual"], 1)
        self.assertEqual(checks["missing_style_card_refused"]["actual"], 1)
        self.assertEqual(checks["mismatched_style_card_refused"]["actual"], 1)

    def test_classic_emergency_command_is_an_intervention(self) -> None:
        reports = self.reports()
        self.assertIn("roadstorm.style_tactics.self_test.v1", reports, self.result.stdout)
        checks = {
            check["name"]: check
            for check in reports["roadstorm.style_tactics.self_test.v1"]["checks"]
        }
        self.assertEqual(checks["executable_emergency_stop_accepted"]["actual"], 1)
        self.assertEqual(checks["executable_emergency_stop_counted"]["actual"], 1)
        self.assertEqual(checks["null_classic_command_refused"]["actual"], 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
