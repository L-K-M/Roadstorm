#!/usr/bin/env python3
"""Focused style configuration and training-split ownership tests."""
from __future__ import annotations

import json
import subprocess
import unittest
from pathlib import Path

from style_env import STYLE_PATH, training_scenarios

ROOT = Path(__file__).resolve().parents[2]


class StyleTests(unittest.TestCase):
    def test_style_inputs_and_reward_contract(self) -> None:
        config = json.loads(STYLE_PATH.read_text())
        self.assertEqual(config["feature_indices"], {"pressure_commitment": 60, "patience_cutback": 61})
        self.assertEqual(config["styles"]["surge"]["style_inputs"], [1.0, 0.0])
        self.assertEqual(config["styles"]["switch"]["style_inputs"], [0.0, 1.0])
        for style in config["styles"].values():
            self.assertEqual(style["feature_weights"]["all_bridge_features"], 1.0)
            self.assertEqual(set(style["reward_weights"]), {
                "progress", "clean_pass", "proximity_contact", "off_road_decision", "recovery", "valid_finish"})
            self.assertEqual(style["reward_weights"]["proximity_contact"], 0.0)

    def test_training_scenarios_exclude_evaluation_and_validation(self) -> None:
        scenarios = training_scenarios(ROOT)
        metadata = json.loads((ROOT / "tools/demonstration_lab/classic_demonstrations.jsonl.meta.json").read_text())
        self.assertEqual(len(scenarios), 9)
        self.assertEqual(len(set(scenarios)), len(scenarios))
        evaluation = {2202, 3303, 6606}
        self.assertFalse(evaluation.intersection(seed for seed, _ in scenarios))
        for seed, family in scenarios:
            group = metadata["manifest"]["groups"][f"{seed}/{family}"]
            self.assertEqual(group["split"], "train")

    def test_exported_style_artifacts_and_parity(self) -> None:
        for name in ("surge", "switch"):
            directory = Path(__file__).with_name("artifacts") / "styles" / name
            summary = json.loads((directory / "summary.json").read_text())
            card = json.loads((directory / "model_card.json").read_text())
            actor = json.loads((directory / "actor.json").read_text())
            self.assertEqual(summary["style"], name)
            self.assertEqual(summary["decision_steps_completed"], 4096)
            self.assertEqual(summary["optimized_decision_steps"], 4096)
            self.assertEqual(card["style"], name)
            self.assertEqual(card["model_sha256"], summary["export"]["model_sha256"])
            self.assertEqual(actor["checksum"], summary["export"]["tensor_checksum"])
            self.assertLessEqual(summary["export"]["numpy_max_abs_error_10000_observations"], 1e-4)
            self.assertFalse(any(seed in (2202, 3303, 6606) for seed, _ in summary["training_scenarios"]))

    def test_overlay_generator_refuses_tracked_output(self) -> None:
        result = subprocess.run(
            ["python3", str(Path(__file__).with_name("prepare_style_policy.py")),
             "--output", str(ROOT / "tools/learning_pilot/artifacts/style-eval/roadstormer_policy.gd")],
            cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("ignored work/ directory", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
