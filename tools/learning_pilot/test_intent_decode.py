#!/usr/bin/env python3
"""Focused Python/GDScript parity and negative controls for v2 intent safety."""
from __future__ import annotations

import copy
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from intent_decode import ACTION_REVISION, decode_intent, validate_actor_document

ROOT = Path(__file__).resolve().parents[2]


class IntentDecodeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.scratch = tempfile.TemporaryDirectory(prefix="intent-decode-", dir=ROOT / "work" / "tmp")
        cls.addClassCleanup(cls.scratch.cleanup)
        stage = Path(cls.scratch.name) / "src"
        stage.mkdir()
        archive = subprocess.run(["git", "archive", "HEAD", "project.godot", "src", "scenes", "tools/learning_inference_lab"], cwd=ROOT, check=True, stdout=subprocess.PIPE).stdout
        subprocess.run(["tar", "-xf", "-", "-C", str(stage)], input=archive, check=True)
        for relative in ("src/learning/roadstormer_intent.gd", "src/learning/roadstormer_policy.gd",
                         "src/learning/roadstormer_inference.gd",
                         "src/learning/race_training_bridge.gd", "src/race/classic_planner.gd",
                         "tools/learning_inference_lab/validate_intent_decode.gd"):
            destination = stage / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes((ROOT / relative).read_bytes())
        corpus = ROOT / "tools/demonstration_lab/classic_demonstrations.jsonl.evaluation.jsonl"
        with corpus.open() as handle:
            record = json.loads(next(handle))
        cls.base = record["observation"]
        cls.base["style"] = "surge"
        cls.base["feature_vector"][60] = 1.0
        cls.base["feature_vector"][27:52] = [0.0] * 25
        cls.base["neighbor_ids"] = []
        cls.base["masks"]["neighbor_slots"] = [0, 0, 0, 0]
        cls.context = {"road_width_m": cls.base["raw_inputs"]["14"], "car_width_m": 1.8, "top_speed_m_s": 50.0}
        cls.cases = []
        cls.expected = {}

        def add(name, action, observation=None, context=None, tick=None, sequence="default"):
            observation = copy.deepcopy(observation or cls.base)
            if tick is not None:
                observation["sampled_tick"] = tick
                observation["traffic_snapshot_tick"] = max(0, tick - observation["traffic_age_ticks"])
            row = {"id": name, "action": action, "observation": observation,
                   "context": cls.context if context is None else context, "sequence": sequence}
            cls.cases.append(row)
            return row

        cls.rows = {}
        cls.rows["follow"] = add("follow", [0, 0, -0.5, 0])
        cls.rows["bounded_edge"] = add("bounded_edge", [-1, 0, 0, 0])
        cls.rows["unsafe_lane"] = add("unsafe_lane", [-1, 0, 0.5, 0], observation=cls.neighbor_observation(gap=8, lateral=-5.5, relative=0))
        cls.rows["unsafe_speed"] = add("unsafe_speed", [0, 1, 1, 0], observation=cls.neighbor_observation(gap=8, lateral=0, relative=-3))
        cls.rows["unsafe_ram"] = add("unsafe_ram", [0, 1, 1, 0], observation=cls.neighbor_observation(gap=2, lateral=0, relative=-3))
        cls.rows["airborne"] = add("airborne", [0, 0, 0, 0], observation=cls.feature_observation(6, 0))
        for index, value in enumerate((-1 / 3, 1 / 3)):
            cls.rows[f"commit_boundary_{index}"] = add(f"commit_boundary_{index}", [0, 0, value, 0])
        for index, value in enumerate((-0.25, 0.25, 0.2501, -0.2501)):
            cls.rows[f"drift_{index}"] = add(f"drift_{index}", [0, 0, 0, value])
        cls.rows["hold_start"] = add("hold_start", [0, 0, 1, 0], tick=0, sequence="commitment")
        cls.rows["hold_12"] = add("hold_12", [0, 0, 0, 0], tick=12, sequence="commitment")
        cls.rows["hold_23"] = add("hold_23", [0, 0, -1, 0], tick=23, sequence="commitment")
        cls.rows["hold_24"] = add("hold_24", [0, 0, -1, 0], tick=24, sequence="commitment")
        cls.rows["hazard_interrupt"] = add("hazard_interrupt", [0, 0, 1, 0], tick=36, sequence="commitment",
            observation=cls.neighbor_observation(gap=2, lateral=0, relative=-3))
        cls.rows["narrow_right"] = add("narrow_right", [1, 0, 0, 0], context={"road_width_m": 3.6, "car_width_m": 1.8, "top_speed_m_s": 50})
        cls.rows["narrow_left"] = add("narrow_left", [-1, 0, 0, 0], context={"road_width_m": 3.6, "car_width_m": 1.8, "top_speed_m_s": 50})
        cls.rows["bad_action"] = add("bad_action", [0, 2, 0, 0])
        cls.rows["bad_style"] = add("bad_style", [0, 0, 0, 0], observation=cls.feature_observation(60, 0, **{"61": 0}))
        cls.rows["style_mismatch"] = add("style_mismatch", [0, 0, 0, 0], observation=cls.feature_observation(60, 0, **{"61": 1}))
        fallback_observation = copy.deepcopy(cls.base)
        fallback_observation["fallback"] = {"active": True}
        cls.rows["fallback"] = add("fallback", [0, 0, 0, 0], observation=fallback_observation)
        cls.rows["zero_corridor"] = add("zero_corridor", [0, 0, 0, 0], context={"road_width_m": 1.8, "car_width_m": 1.8, "top_speed_m_s": 50})
        cls.rows["bad_context"] = add("bad_context", [0, 0, 0, 0], context=[])
        states = {}
        for row in cls.cases:
            sequence = row["sequence"]
            state = states.setdefault(sequence, {"reset_generation": 0, "history_valid": True,
                "post_reset_defaults_applied": False, "executed_drift_preference": "grip",
                "executed_label": "wait", "commit_started_tick": -1})
            expected = decode_intent(row["observation"], row["action"], row["context"], state)
            cls.expected[row["id"]] = expected
            states[sequence] = state
        input_path = Path(cls.scratch.name) / "cases.json"
        output_path = Path(cls.scratch.name) / "gdscript.json"
        input_path.write_text(json.dumps({"cases": cls.cases}))
        env = os.environ.copy()
        env.update(HOME=str(Path(cls.scratch.name) / "home"), XDG_CACHE_HOME=str(Path(cls.scratch.name) / "cache"))
        commands = [
            [os.environ.get("ROADSTORM_GODOT", "godot"), "--headless", "--path", str(stage), "--import"],
            [os.environ.get("ROADSTORM_GODOT", "godot"), "--headless", "--path", str(stage), "--script",
             "res://tools/learning_inference_lab/validate_intent_decode.gd", "--", f"--input={input_path}", f"--output={output_path}"],
        ]
        logs = []
        for index, command in enumerate(commands):
            try:
                result = subprocess.run(command, cwd=ROOT, env=env, text=True, stdout=subprocess.PIPE,
                                        stderr=subprocess.STDOUT, timeout=60 if index == 0 else 30, check=False)
            except subprocess.TimeoutExpired as error:
                output = error.stdout or b""
                if isinstance(output, bytes):
                    output = output.decode(errors="replace")
                raise AssertionError(f"validator timed out ({'import' if index == 0 else 'decode'}):\n{''.join(logs)}\n{output}") from error
            logs.append(result.stdout)
            if result.returncode != 0:
                raise AssertionError("\n".join(logs))
        if not output_path.exists():
            raise AssertionError("\n".join(logs))
        cls.gdscript = json.loads(output_path.read_text())
        cls.actual = {row["id"]: row for row in cls.gdscript["results"]}

    @classmethod
    def feature_observation(cls, index, value, **kwargs):
        observation = copy.deepcopy(cls.base)
        observation["feature_vector"][index] = value
        for key, item in kwargs.items():
            observation["feature_vector"][int(key)] = item
        observation["style"] = "surge"
        return observation

    @classmethod
    def neighbor_observation(cls, gap, lateral, relative):
        observation = cls.feature_observation(27, gap / 70, **{"28": lateral / 10, "29": relative / 40, "31": 1.8 / 3, "32": 1})
        observation["neighbor_ids"] = ["leader"]
        observation["masks"]["neighbor_slots"] = [1, 0, 0, 0]
        return observation

    def assert_float(self, actual, expected):
        self.assertTrue(math.isfinite(actual))
        # Planner arithmetic is float32 while the reference uses Python doubles.
        self.assertAlmostEqual(actual, expected, delta=1e-5)

    def test_deterministic_decode_and_corrected_parity(self):
        self.assertTrue(self.gdscript["pass"], self.gdscript["failures"])
        for name, expected in self.expected.items():
            actual = self.actual[name]
            self.assertEqual(actual["ok"], expected["ok"], name)
            if not expected["ok"]:
                continue
            self.assert_float(actual["actual"]["proposed"]["decoded_offset_m"], expected["proposed"]["decoded_offset_m"])
            self.assert_float(actual["actual"]["proposed"]["target_speed_m_s"], expected["proposed"]["target_speed_m_s"])
            self.assertEqual(actual["actual"]["proposed"]["commitment_label"], expected["proposed"]["commitment_label"])
            self.assertEqual(actual["actual"]["proposed"]["drift_label"], expected["proposed"]["drift_label"])
            for key in ("decoded_offset_m", "target_speed_m_s", "executed_label", "commit_started_tick",
                        "drift_preference", "interrupted", "interruption_reason", "emergency"):
                if key in ("decoded_offset_m", "target_speed_m_s"):
                    self.assert_float(actual["actual"]["corrected"][key], expected["corrected"][key])
                else:
                    self.assertEqual(actual["actual"]["corrected"][key], expected["corrected"][key], f"{name}:{key}")
            self.assertEqual(actual["actual"]["intervened"], expected["intervened"], name)
            self.assertEqual([c["category"] for c in actual["actual"]["corrections"]],
                             [c["category"] for c in expected["corrections"]], name)

    def test_distinctive_unsafe_negative_controls(self):
        lane = self.expected["unsafe_lane"]
        edge = self.expected["bounded_edge"]
        speed = self.expected["unsafe_speed"]
        self.assertTrue(lane["intervened"] and speed["intervened"])
        self.assert_float(edge["proposed"]["decoded_offset_m"], -(self.context["road_width_m"] - 1.8) / 2 + 0.5)
        self.assertFalse(edge["intervened"])
        self.assertLess(speed["corrected"]["target_speed_m_s"], speed["proposed"]["target_speed_m_s"])
        self.assertFalse(self.expected["follow"]["intervened"])
        self.assertEqual(self.expected["unsafe_ram"]["emergency"], "contact_rule_intent_unsafe")
        self.assertEqual(self.expected["airborne"]["emergency"], "airborne_state_not_supported")

    def test_commitment_hold_interruption_and_thresholds(self):
        self.assertEqual(self.expected["commit_boundary_0"]["proposed"]["commitment_label"], "wait")
        self.assertEqual(self.expected["commit_boundary_1"]["proposed"]["commitment_label"], "wait")
        for name in ("hold_start", "hold_12", "hold_23"):
            self.assertEqual(self.expected[name]["corrected"]["executed_label"], "commit_pass")
        self.assertEqual(self.expected["hold_24"]["corrected"]["executed_label"], "follow")
        interrupted = self.expected["hazard_interrupt"]
        self.assertEqual(interrupted["corrected"]["executed_label"], "wait")
        self.assertTrue(interrupted["corrected"]["interrupted"])
        self.assertEqual(interrupted["corrected"]["commit_started_tick"], None)

    def test_measured_safety_telemetry(self):
        for name in ("unsafe_lane", "unsafe_speed", "airborne", "unsafe_ram"):
            actual = self.actual[name]["actual"]
            self.assertTrue(actual["intervened"], name)
            self.assertGreater(actual["magnitude"], 0.0, name)
            self.assertNotEqual(actual["category"], "none", name)
        self.assertFalse(self.actual["follow"]["actual"]["material"])
        self.assertFalse(self.actual["follow"]["actual"]["intervened"])
        self.assertEqual(self.actual["airborne"]["actual"]["category"], "emergency")

    def test_bounds_drift_and_style_preservation(self):
        self.assert_float(self.expected["narrow_right"]["proposed"]["decoded_offset_m"], 0.4)
        self.assert_float(self.expected["narrow_left"]["proposed"]["decoded_offset_m"], -0.4)
        self.assertEqual(self.expected["drift_0"]["corrected"]["drift_preference"], "grip")
        self.assertEqual(self.expected["drift_1"]["corrected"]["drift_preference"], "grip")
        self.assertEqual(self.expected["drift_2"]["proposed"]["drift_label"], "drift")
        self.assertEqual(self.expected["drift_3"]["proposed"]["drift_label"], "grip")
        for name in ("follow", "unsafe_lane", "unsafe_speed"):
            self.assertEqual(self.cases[[r["id"] for r in self.cases].index(name)]["observation"]["style"], "surge")

    def test_refusals_and_actor_version_gate(self):
        for name in ("bad_action", "bad_style", "style_mismatch", "fallback", "zero_corridor", "bad_context"):
            self.assertFalse(self.expected[name]["ok"], name)
            self.assertFalse(self.actual[name]["ok"], name)
        self.assertEqual(validate_actor_document({"decode_revision": "roadstorm.raw_controls.v1"}), "")
        self.assertEqual(validate_actor_document({"decode_revision": "future.v3"}), "unknown_decode_revision")
        self.assertEqual(validate_actor_document({"decode_revision": ACTION_REVISION, "action": {"decode_revision": ACTION_REVISION,
            "order": "lateral_target,desired_speed_fraction,commitment,drift_preference", "count": 4}}), "")
        self.assertEqual(validate_actor_document({"decode_revision": ACTION_REVISION}), "action_contract_required")
        for malformed in (None, [], {"decode_revision": 2}, {"decode_revision": ACTION_REVISION, "action": []},
                {"decode_revision": ACTION_REVISION, "action": {"decode_revision": ACTION_REVISION,
                    "order": "lateral_target,desired_speed_fraction,commitment,drift_preference", "count": True}},
                {"decode_revision": ACTION_REVISION, "action": {"decode_revision": ACTION_REVISION,
                    "order": "lateral_target,desired_speed_fraction,commitment,drift_preference", "count": 4.0}}):
            self.assertNotEqual(validate_actor_document(malformed), "")
        self.assertEqual(len(self.actual), len(self.cases))


if __name__ == "__main__":
    unittest.main(verbosity=2)
