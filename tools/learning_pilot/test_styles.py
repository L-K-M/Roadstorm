#!/usr/bin/env python3
"""Focused style configuration and training-split ownership tests."""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from style_env import STYLE_PATH, training_scenarios, validate_scenario_manifest
from bridge_env import BridgeError

ROOT = Path(__file__).resolve().parents[2]

PROBE = '''extends SceneTree
const Policy := preload("res://src/learning/roadstormer_policy.gd")

func _init() -> void:
	var failures: Array[String] = []
	var observation: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://observation.json"))
	var policy := Policy.new()
	var load_error := policy.load_from_file("res://tools/learning_pilot/artifacts/ppo/actor.json")
	var command := policy.predict(observation) if load_error.is_empty() else null
	if command == null:
		failures.append("positive_card_refused:" + policy.last_error)
	if policy.style_overlay_features.size() != 64 or float(policy.style_overlay_features[60]) != 1.0 or float(policy.style_overlay_features[61]) != 0.0:
		failures.append("positive_card_did_not_reach_inference_with_one_hot")
	var positive_features := [int(policy.style_overlay_features[60]), int(policy.style_overlay_features[61])] if policy.style_overlay_features.size() == 64 else []
	var refused: Array[String] = []
	for path in OS.get_cmdline_user_args():
		policy.style_card_path = path
		policy._style_card = null
		command = policy.predict(observation)
		if command != null or policy.style_overlay_features.size() != 0 or not policy.last_error.begins_with("invalid_style_overlay:"):
			failures.append("negative_control_not_refused_before_inference:%s:command=%s:features=%d:error=%s" % [path, str(command != null), policy.style_overlay_features.size(), policy.last_error])
		else:
			refused.append(path.get_file())
	var bc_error := policy.load_from_file("res://tools/learning_pilot/artifacts/actor.json")
	policy.style_card_path = "res://missing-style-card.json"
	policy._style_card = null
	var bc_command := policy.predict(observation) if bc_error.is_empty() else null
	var bc_passed := bc_command != null and policy.style_overlay_features.size() == 64 and float(policy.style_overlay_features[60]) == 0.0 and float(policy.style_overlay_features[61]) == 0.0
	if not bc_passed:
		failures.append("bc_control_did_not_run_without_style_card:" + policy.last_error)
	var passed := failures.is_empty()
	print("STYLE_OVERLAY_PROBE ", JSON.stringify({"pass": passed, "positive_features_60_61": positive_features, "bc_control_unconditioned": bc_passed, "refused_before_inference": refused, "failures": failures}))
	quit(0 if passed else 1)
'''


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
        self.assertEqual(len(scenarios), 27)
        self.assertEqual(len(set(scenarios)), len(scenarios))
        self.assertEqual({record[2] for record in scenarios}, {"rookie", "racer", "expert"})
        evaluation = {2202, 3303, 6606}
        validation = {1808, 1909, 4404}
        self.assertFalse((evaluation | validation).intersection(seed for seed, _, _ in scenarios))
        for seed, family, difficulty in scenarios:
            group = metadata["manifest"]["groups"][f"{seed}/{family}"]
            self.assertEqual(group["split"], "train")
            self.assertIn(difficulty, ("rookie", "racer", "expert"))

    def test_old_seed_keyed_dictionary_collapse_is_rejected(self) -> None:
        scenarios = training_scenarios(ROOT)
        old = dict((seed, family) for seed, family, _ in scenarios)
        collapsed = sorted((seed, family, "rookie") for seed, family in old.items())
        self.assertEqual(len(collapsed), 3)
        self.assertEqual(set(family for _, family, _ in collapsed), {"slower_lead"})
        with self.assertRaisesRegex(BridgeError, "ordered"):
            validate_scenario_manifest([(seed, family) for seed, family, _ in scenarios])
        self.assertEqual(len(scenarios), 27)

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
            self.assertFalse(any(record[0] in (2202, 3303, 6606) for record in summary["training_scenarios"]))

    def test_overlay_generator_requires_style_and_refuses_tracked_output(self) -> None:
        command = ["python3", str(Path(__file__).with_name("prepare_style_policy.py"))]
        result = subprocess.run(
            command + ["--output", str(ROOT / "tools/learning_pilot/artifacts/style-eval/roadstormer_policy.gd")],
            cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("--style", result.stdout)
        result = subprocess.run(
            command + ["--style", "surge", "--output",
                       str(ROOT / "tools/learning_pilot/artifacts/style-eval/roadstormer_policy.gd")],
            cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("ignored work/ directory", result.stdout)

    def test_runner_rejects_product_or_mismatched_overlay(self) -> None:
        with tempfile.TemporaryDirectory(dir=ROOT / "work") as directory:
            overlay = Path(directory) / "overlay.gd"
            source = (ROOT / "src/learning/roadstormer_policy.gd").read_text()
            marker = 'const STYLE_OVERLAY_GENERATED := true\n'
            style = 'const STYLE_OVERLAY_EXPECTED_STYLE := "surge"\n'
            cases = [
                (ROOT / "src/learning/roadstormer_policy.gd", "surge", "requires a generated policy overlay", None),
                (overlay, "surge", "does not match ROADSTORM_STYLE_NAME", source + "\n" + marker),
                (overlay, "switch", "does not match ROADSTORM_STYLE_NAME", source + "\n" + marker + style),
            ]
            for policy, requested, expected, contents in cases:
                if contents is not None:
                    policy.write_text(contents)
                result = subprocess.run(
                    [str(ROOT / "tools/learning_pilot/run_style_eval.sh")], cwd=ROOT,
                    env={**os.environ, "ROADSTORM_STYLE_NAME": requested,
                         "ROADSTORM_STYLE_POLICY": str(policy)},
                    text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
                self.assertEqual(result.returncode, 2, result.stdout)
                self.assertIn(expected, result.stdout)

    def test_generated_overlay_inference_controls(self) -> None:
        godot = os.environ.get("ROADSTORM_GODOT")
        if not godot:
            self.skipTest("set ROADSTORM_GODOT to run the pinned-engine overlay controls")
        with tempfile.TemporaryDirectory(dir=ROOT / "work") as directory:
            project = Path(directory)
            for relative in ("src/learning/roadstormer_inference.gd", "src/learning/roadstormer_policy.gd",
                             "src/simulation/driver_command.gd"):
                target = project / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / relative, target)
            (project / "project.godot").write_text('config_version=5\n[application]\nconfig/name="Style overlay controls"\n')
            artifacts = project / "tools/learning_pilot/artifacts/ppo"
            artifacts.mkdir(parents=True)
            source = ROOT / "tools/learning_pilot/artifacts/styles/surge"
            actor = json.loads((source / "actor.json").read_text())
            card = json.loads((source / "model_card.json").read_text())
            overlay = project / "src/learning/roadstormer_policy.gd"
            subprocess.run(["python3", str(ROOT / "tools/learning_pilot/prepare_style_policy.py"),
                            "--style", "surge", "--output", str(overlay)], cwd=ROOT,
                           check=True, stdout=subprocess.PIPE, text=True)
            actor_text = json.dumps(actor)
            card["model_sha256"] = hashlib.sha256(actor_text.encode()).hexdigest()
            (artifacts / "actor.json").write_text(actor_text)
            (artifacts / "model_card.json").write_text(json.dumps(card))
            shutil.copyfile(ROOT / "tools/learning_pilot/artifacts/actor.json",
                            artifacts.parent / "actor.json")
            with (ROOT / "tools/demonstration_lab/classic_demonstrations.jsonl.evaluation.jsonl").open() as handle:
                observation = json.loads(handle.readline())["observation"]
            (project / "observation.json").write_text(json.dumps(observation))
            variants = {}
            for name in ("none", "wrong-style", "wrong-one-hot", "nonfinite", "missing-inputs", "bad-schema", "actor-hash"):
                changed = json.loads(json.dumps(card))
                if name == "none":
                    changed["style"] = "none"
                    changed.pop("style_inputs")
                elif name == "wrong-style":
                    changed["style"] = "switch"
                elif name == "wrong-one-hot":
                    changed["style_inputs"] = [0.0, 0.0]
                elif name == "nonfinite":
                    changed["style_inputs"] = [1e400, 0.0]
                elif name == "missing-inputs":
                    changed.pop("style_inputs")
                elif name == "bad-schema":
                    changed["schema"] = "roadstorm.learning_pilot.model_card.v1"
                else:
                    changed["model_sha256"] = "0" * 64
                (project / (name + ".json")).write_text(json.dumps(changed))
                variants[name] = changed
            (project / "probe.gd").write_text(PROBE)
            imported = subprocess.run(
                [godot, "--headless", "--path", str(project), "--import"], cwd=project,
                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False, timeout=120)
            self.assertEqual(imported.returncode, 0, imported.stdout)
            try:
                result = subprocess.run(
                    [godot, "--headless", "--path", str(project), "--script", "res://probe.gd", "--"]
                    + [str(project / (name + ".json")) for name in variants], cwd=project,
                    text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False, timeout=20)
            except subprocess.TimeoutExpired as error:
                self.fail("overlay probe timed out: " + (error.stdout or b"").decode())
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertIn('"pass":true', result.stdout)
            self.assertIn('"positive_features_60_61":[1,0]', result.stdout)
            self.assertIn('"bc_control_unconditioned":true', result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
