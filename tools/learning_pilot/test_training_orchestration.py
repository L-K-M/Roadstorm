#!/usr/bin/env python3
"""No-optimization fixtures for M4B probe gates and training orchestration."""
from __future__ import annotations

from collections import Counter
import copy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import time
from types import SimpleNamespace
import unittest

import numpy as np
import torch
from gymnasium import spaces

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ppo_pilot
from bridge_env import BridgeError
from training_callbacks import CHECKPOINT_BOUNDARIES


ROOT = Path(__file__).resolve().parents[2]
BC_ACTOR = Path(__file__).with_name("artifacts") / "actor.json"


def policy() -> ppo_pilot.PilotPolicy:
    torch.manual_seed(1729)
    return ppo_pilot.PilotPolicy(spaces.Box(-1, 1, shape=(64,), dtype=np.float32),
                                 spaces.Box(-1, 1, shape=(4,), dtype=np.float32),
                                 lambda _: 3e-4)


class ProbePolicy:
    def __init__(self) -> None:
        self.optimizer = SimpleNamespace(state={})

    def forward(self, observation, deterministic=False):
        return torch.zeros(1, 4), None


class ProbeEnv:
    def __init__(self, *, decisions=64, recovery_schedule=None, error="", style_inputs=None) -> None:
        self.decisions = decisions
        self.recovery_schedule = recovery_schedule or {}
        self.error = error
        self.style_inputs = style_inputs
        self.resets = 0
        self.steps = 0
        self.episode_steps = 0
        self.events: list[dict] = []

    def reset(self):
        self.resets += 1
        self.episode_steps = 0
        self.events = []
        style = "surge" if (self.resets - 1) % 4 < 2 else "switch"
        inputs = [1, 0] if style == "surge" else [0, 1]
        if self.style_inputs is not None:
            inputs = self.style_inputs
        return np.zeros(64, dtype=np.float32), {"style": style, "style_inputs": inputs}

    def step(self, action):
        if self.error:
            raise BridgeError(self.error)
        self.steps += 1
        self.episode_steps += 1
        count = int(self.recovery_schedule.get(self.resets - 1, 0)) if self.episode_steps == 1 else 0
        for _ in range(count):
            self.events.append({"episode_id": f"probe:{self.resets}", "participant_id": "ego",
                                "recovery_count": len(self.events) + 1, "tick": self.episode_steps * 12,
                                "lap_index": 0, "station_m": 50.0, "route_bin": 0,
                                "course_revision": "course-v2", "difficulty": "racer"})
        style = "surge" if (self.resets - 1) % 4 < 2 else "switch"
        inputs = [1, 0] if style == "surge" else [0, 1]
        if self.style_inputs is not None:
            inputs = self.style_inputs
        done = self.episode_steps >= self.decisions
        return (np.zeros(64, dtype=np.float32), 0.0, done, False,
                {"ego_recovery_events": count, "recovery_events": list(self.events),
                 "style": style, "style_inputs": inputs,
                 "intent": {"decode_revision": "roadstorm.intent_action.v2"}})


class ProbeGateTests(unittest.TestCase):
    def test_passing_probe_has_exact_styles_and_no_optimization(self) -> None:
        env = ProbeEnv()
        result = ppo_pilot.run_initialization_probe(SimpleNamespace(policy=ProbePolicy()), env)
        self.assertTrue(result["pass"])
        self.assertEqual(result["decisions"], 512)
        self.assertEqual(result["style_counts"], {"surge": 4, "switch": 4})
        self.assertEqual(result["episodes_reaching_64"], 8)
        self.assertEqual(result["optimizer_state_entries_before_after"], 0)
        self.assertEqual(env.steps, 512)

    def test_failing_probes_refuse_with_metrics(self) -> None:
        cases = [
            (ProbeEnv(recovery_schedule={0: 6}), "episode_recoveries_over_5"),
            (ProbeEnv(recovery_schedule={index: 3 for index in range(8)}), "mean_recoveries_over_2"),
            (ProbeEnv(recovery_schedule={0: 3}), "route_bin_cluster"),
            (ProbeEnv(decisions=1), "fewer_than_6_episodes_reaching_64"),
            (ProbeEnv(error="nonfinite observation"), "probe_refusals"),
            (ProbeEnv(style_inputs=[0, 0]), "exact_one_hot_styles"),
        ]
        for env, expected in cases:
            with self.subTest(expected=expected):
                with self.assertRaises(ppo_pilot.InitializationProbeError) as caught:
                    ppo_pilot.run_initialization_probe(SimpleNamespace(policy=ProbePolicy()), env)
                self.assertFalse(caught.exception.result["pass"])
                self.assertIn(expected, caught.exception.result["failures"])

    def test_missing_decode_evidence_refuses(self) -> None:
        class MissingDecode(ProbeEnv):
            def step(self, action):
                observation, reward, terminated, truncated, info = super().step(action)
                info.pop("intent")
                return observation, reward, terminated, truncated, info
        with self.assertRaises(ppo_pilot.InitializationProbeError) as caught:
            ppo_pilot.run_initialization_probe(SimpleNamespace(policy=ProbePolicy()), MissingDecode())
        self.assertIn("probe_refusals", caught.exception.result["failures"])
        self.assertEqual(caught.exception.result["refusal_counts"], {"decode": 512})

    def test_missing_recovery_event_rows_refuse(self) -> None:
        class MissingEvents(ProbeEnv):
            def step(self, action):
                observation, reward, terminated, truncated, info = super().step(action)
                info.pop("recovery_events")
                return observation, reward, terminated, truncated, info
        with self.assertRaises(ppo_pilot.InitializationProbeError) as caught:
            ppo_pilot.run_initialization_probe(SimpleNamespace(policy=ProbePolicy()),
                                               MissingEvents(recovery_schedule={0: 1}))
        self.assertIn("episode_0_recovery_event_count", caught.exception.result["failures"])


class TransferPinTests(unittest.TestCase):
    def test_preregistered_actor_hash_passes_and_wrong_hash_refuses(self) -> None:
        self.assertEqual(hashlib.sha256(BC_ACTOR.read_bytes()).hexdigest(), ppo_pilot.TRANSFER_BC_ACTOR_SHA256)
        record = ppo_pilot.transfer_bc_actor(policy(), BC_ACTOR,
                                             expected_sha256=ppo_pilot.TRANSFER_BC_ACTOR_SHA256)
        self.assertEqual(record["source_sha256"], ppo_pilot.TRANSFER_BC_ACTOR_SHA256)
        with tempfile.TemporaryDirectory() as temporary:
            wrong = Path(temporary) / "actor.json"
            wrong.write_bytes(BC_ACTOR.read_bytes() + b"\n")
            with self.assertRaisesRegex(ppo_pilot.TransferError, "SHA-256 mismatch"):
                ppo_pilot.transfer_bc_actor(policy(), wrong, expected_sha256=ppo_pilot.TRANSFER_BC_ACTOR_SHA256)


class ManifestControlTests(unittest.TestCase):
    def test_exact_27_and_81_selection_and_personality_controls(self) -> None:
        result = ppo_pilot.validate_intent_matrix_manifest(root=ROOT)
        self.assertEqual(len(result["midpoint_ids"]), 27)
        self.assertEqual(len(set(result["midpoint_ids"])), 27)
        self.assertEqual(len(result["final_ids"]), 81)
        self.assertEqual(len(set(result["final_ids"])), 81)
        self.assertTrue(set(result["midpoint_ids"]) <= set(result["final_ids"]))
        personalities = Counter(row.split("/")[3] for row in result["midpoint_ids"])
        self.assertEqual(personalities, Counter({"cautious": 9, "balanced": 9, "assertive": 9}))
        self.assertEqual(result["manifest_sha256"],
                         "3834fec9790c7eaa8989367306c37c032309c9c6d76ccceaacc54ac11009f9f0")

    def test_wrong_count_duplicate_and_personality_refuse(self) -> None:
        original = json.loads(ppo_pilot.VALIDATION_MANIFEST.read_text())
        cases = []
        missing = copy.deepcopy(original)
        missing["scenarios"].pop()
        cases.append(missing)
        duplicate = copy.deepcopy(original)
        duplicate["expected_ids"][1] = duplicate["expected_ids"][0]
        cases.append(duplicate)
        personality = copy.deepcopy(original)
        personality["scenarios"][0]["personality"] = "assertive"
        cases.append(personality)
        with tempfile.TemporaryDirectory() as temporary:
            for index, document in enumerate(cases):
                path = Path(temporary) / f"manifest-{index}.json"
                path.write_text(json.dumps(document))
                with self.subTest(index=index), self.assertRaises(ppo_pilot.TrainingValidationError):
                    ppo_pilot.validate_intent_matrix_manifest(path, root=ROOT)


class CallbackSupplierTests(unittest.TestCase):
    def test_supplier_exports_actor_runs_matrix_and_binds_hashes(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary)
            checkpoint = output / "checkpoint-4096.pt"
            checkpoint.write_bytes(b"checkpoint")
            calls = []
            def exporter(policy, checkpoint_path, actor_path):
                calls.append(("export", policy, checkpoint_path, actor_path))
                actor_path.write_text(json.dumps({"schema": "roadstorm.learning_pilot.actor.intent.v2"}))
            def matrix_runner(actor_path, matrix, result_path, *, project, godot):
                calls.append(("matrix", actor_path, matrix, result_path))
                rows = [{}] * (27 if matrix == "midpoint" else 81)
                result = {"matrix": matrix, "decision_steps": 4096 if matrix == "midpoint" else 8192,
                          "actor_sha256": hashlib.sha256(actor_path.read_bytes()).hexdigest(), "pass": True,
                          "styles": [{"style": "surge", "rows": rows}, {"style": "switch", "rows": rows}]}
                result_path.write_text(json.dumps(result, sort_keys=True))
                return result
            marker = object()
            validate = ppo_pilot.make_checkpoint_validator(output, project=ROOT, godot="godot",
                                                           policy_getter=lambda: marker,
                                                           matrix_runner=matrix_runner, exporter=exporter)
            result = validate(4096, checkpoint)
            self.assertEqual([call[0] for call in calls], ["export", "matrix"])
            self.assertIs(calls[0][1], marker)
            self.assertEqual(result["checkpoint_sha256"], hashlib.sha256(checkpoint.read_bytes()).hexdigest())
            self.assertEqual(result["actor_sha256"], hashlib.sha256((output / "intent-v2-4096.json").read_bytes()).hexdigest())
            self.assertEqual(result["matrix_sha256"], hashlib.sha256((output / "intent-matrix-4096.json").read_bytes()).hexdigest())
            self.assertEqual(result["manifest_sha256"],
                             "3834fec9790c7eaa8989367306c37c032309c9c6d76ccceaacc54ac11009f9f0")

    def test_every_production_checkpoint_is_exported_as_intent_actor(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary)
            exports = []
            def exporter(policy, checkpoint_path, actor_path):
                exports.append((int(checkpoint_path.stem.split("-")[-1]), actor_path))
                actor_path.write_text(json.dumps({"schema": "roadstorm.learning_pilot.actor.intent.v2"}))
            callback = ppo_pilot.CurriculumCheckpointCallback(output, actor_exporter=exporter)
            callback.model = SimpleNamespace(policy=torch.nn.Linear(2, 1))
            for count in range(1, 8193):
                callback.num_timesteps = count
                self.assertTrue(callback._on_step())
            self.assertEqual([count for count, _ in exports], list(CHECKPOINT_BOUNDARIES))
            self.assertEqual([row["decision_steps"] for row in callback.checkpoints], list(CHECKPOINT_BOUNDARIES))
            self.assertTrue(all(len(row["actor_sha256"]) == 64 for row in callback.checkpoints))

    def test_failed_matrix_is_recorded_and_stops_curriculum(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            def validate(count, path):
                return {"pass": False, "styles": [{"style": "surge", "rows": [{}] * 27},
                                                   {"style": "switch", "rows": [{}] * 27}]}
            callback = ppo_pilot.CurriculumCheckpointCallback(Path(temporary), validate=validate,
                                                                  actor_exporter=None)
            callback.model = SimpleNamespace(policy=torch.nn.Linear(2, 1))
            for count in (2048, 4096):
                callback.num_timesteps = count
                allowed = callback._on_step()
            self.assertFalse(allowed)
            self.assertEqual(callback.validation_failure, "4096")
            self.assertEqual(len(callback.validations), 1)
            self.assertFalse(callback.validations[0]["result"]["pass"])


class StopIntegrationTests(unittest.TestCase):
    def callback(self, records) -> ppo_pilot.CurveCallback:
        callback = ppo_pilot.CurveCallback(time.perf_counter() + 60,
                                           env=SimpleNamespace(completed_episode_records=records))
        callback.model = SimpleNamespace(ep_info_buffer=[])
        callback.n_calls = 1
        callback.num_timesteps = 1
        return callback

    def test_early_late_and_immediate_stop_rules_fire_from_completed_records(self) -> None:
        early = [{"stage": "A", "decisions": 301, "valid_finish": True, "recoveries": 0,
                  "environment_error": False, "immediate_flags": {}} for _ in range(20)]
        callback = self.callback(early)
        self.assertFalse(callback._on_step())
        self.assertIn("early_over_300_fraction", callback.online_stop_reasons)
        late = [{"stage": "D", "decisions": 300, "valid_finish": False, "recoveries": 0,
                 "environment_error": False, "immediate_flags": {}} for _ in range(10)]
        callback = self.callback(late)
        self.assertFalse(callback._on_step())
        self.assertIn("late_valid_finish_fraction", callback.online_stop_reasons)
        immediate = [{"stage": "A", "decisions": 10, "valid_finish": False, "recoveries": 0,
                      "environment_error": False, "immediate_flags": {"worker_failure": True}}]
        callback = self.callback(immediate)
        self.assertFalse(callback._on_step())
        self.assertIn("worker_failure", callback.online_stop_reasons)

    def test_clean_completed_records_continue_and_mark_optimized_boundary(self) -> None:
        records = [{"stage": "A", "decisions": 300, "valid_finish": True, "recoveries": 0,
                    "environment_error": False, "immediate_flags": {}}]
        callback = self.callback(records)
        callback.n_calls = 128
        callback.num_timesteps = 128
        self.assertTrue(callback._on_step())
        self.assertEqual(callback.online_stop_reasons, [])
        self.assertEqual(callback.optimized_decision_steps, 128)


class SeedOutputTests(unittest.TestCase):
    def test_actor_and_checkpoint_hashes_are_per_seed(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary)
            actor = output / "actor.json"
            actor.write_text("actor")
            callback = SimpleNamespace(
                checkpoints=[{"decision_steps": 2048, "sha256": "a" * 64},
                             {"decision_steps": 4096, "sha256": "b" * 64}],
                validations=[{"decision_steps": 4096, "validation_sha256": "c" * 64}])
            record = ppo_pilot.seed_output_record(1811, actor, callback)
            self.assertEqual(record["seed"], 1811)
            self.assertEqual(record["actor_sha256"], hashlib.sha256(b"actor").hexdigest())
            self.assertEqual(record["checkpoint_sha256"], {"2048": "a" * 64, "4096": "b" * 64})
            self.assertEqual(record["checkpoint_actor_sha256"], {"2048": None, "4096": None})
            self.assertEqual(record["validation_sha256"], {"4096": "c" * 64})


if __name__ == "__main__":
    unittest.main(verbosity=2)
