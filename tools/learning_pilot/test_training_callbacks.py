#!/usr/bin/env python3
"""Focused T4 fixtures: no Godot process and no optimization."""
from __future__ import annotations

import copy
import hashlib
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import torch

import ppo_pilot
from training_callbacks import (
    CHECKPOINT_BOUNDARIES, IMMEDIATE_ABORT_CATEGORIES, CheckpointValidationCallback,
    VALIDATION_MANIFEST_PATH, VALIDATION_MANIFEST_SHA256,
    atomic_torch_save, atomic_write, early_stop, episode_stop, immediate_abort,
    late_stop, midpoint_stop, recovery_clusters, recovery_stop, select_checkpoint,
    validation_provenance, training_stop,
)


def episodes(count, **fields):
    return [{"decisions": 300, "valid_finish": True, "recoveries": 0, **fields}
            for _ in range(count)]


def event(episode, station=50, gate="A", difficulty="racer", revision="course-v2"):
    return {"episode_id": episode, "participant_id": "pilot", "recovery_count": 1,
            "tick": 100, "lap_index": 0, "station_m": station, "route_bin": station // 100,
            "course_revision": revision, "difficulty": difficulty, "gate": gate}


VALIDATION_MANIFEST = json.loads(VALIDATION_MANIFEST_PATH.read_text())
VALIDATION_SCENARIOS = VALIDATION_MANIFEST["scenarios"]


def matrix_row(scenario, recoveries=0, recovery_gates=None):
    row = {key: scenario[key] for key in ("seed", "family", "difficulty", "personality")}
    row.update({"scenario": scenario["id"], "scenario_id": scenario["scenario_id"],
                "valid_finish": True, "recoveries": recoveries, "recovery_events": [],
                "recovery_gates": list(recovery_gates or []), "safety_cap": False,
                "refusal": False, "environment_error": False, "over_300": False})
    return row


def validation(seed):
    midpoint_rows = []
    for index, scenario in enumerate(VALIDATION_SCENARIOS):
        recoveries = seed - 1811
        midpoint_rows.append(matrix_row(scenario, recoveries, [str(index)] * recoveries))
    final_rows = []
    for scenario in VALIDATION_SCENARIOS:
        for personality in VALIDATION_MANIFEST["selection_rule"]["personality_order"]:
            full = dict(scenario, personality=personality,
                        id=f"{scenario['seed']}/{scenario['family']}/{scenario['difficulty']}/{personality}")
            final_rows.append(matrix_row(full, seed - 1811))
    style = {"rows": final_rows, "emergency_replacements": 0, "material_proposals": 100,
             "material_corrections": 4, "clean_pass_success": 0.5,
             "matched_classic_finish_ratios": {
                 "slower_lead": 1.0, "faster_pursuer": 1.0, "off_line_recovery": 1.0, "aggregate": 1.0}}
    midpoint_style = {"style": "surge", "rows": midpoint_rows}
    return {"manifest_sha256": VALIDATION_MANIFEST_SHA256,
            "midpoint": {"decision_steps": 4096, "styles": [midpoint_style,
                                                              {**copy.deepcopy(midpoint_style), "style": "switch"}]},
            "final": {"decision_steps": 8192, "styles": [{**copy.deepcopy(style), "style": "surge"},
                                                         {**copy.deepcopy(style), "style": "switch"}]}}


def results():
    return [{"seed": seed, "validation": validation(seed), "training": {"mean_recoveries": 99}}
            for seed in (1812, 1811)]


class StopRuleTests(unittest.TestCase):
    def test_training_cap_edges(self) -> None:
        self.assertIsNone(training_stop(8191, 1199.999))
        self.assertEqual(training_stop(8192, 0), "decision_step_cap")
        self.assertEqual(training_stop(0, 1200), "wall_cap")
        self.assertIsNone(training_stop(0, 0))

    def test_every_immediate_abort_category_and_parity_edge(self) -> None:
        for category in IMMEDIATE_ABORT_CATEGORIES:
            self.assertEqual(immediate_abort({category: True}), [category])
        self.assertEqual(immediate_abort({}, export_parity_error=1e-4), [])
        self.assertEqual(immediate_abort({}, export_parity_error=1.0001e-4), ["export_parity_exceeded"])
        with self.assertRaises(ValueError):
            immediate_abort({}, export_parity_error=float("nan"))
        self.assertEqual(immediate_abort({}), [])

    def test_early_fraction_threshold_and_insufficient_samples(self) -> None:
        self.assertEqual(early_stop(episodes(19, decisions=301)), [])
        self.assertEqual(early_stop(episodes(20, decisions=301)[:10] + episodes(10)), [])
        self.assertTrue(early_stop(episodes(20, decisions=301)[:11] + episodes(9)))
        self.assertEqual(early_stop(episodes(20, decisions=300)), [])

    def test_late_fraction_threshold_and_insufficient_samples(self) -> None:
        self.assertEqual(late_stop(episodes(9, valid_finish=False)), [])
        self.assertEqual(late_stop(episodes(9, decisions=301)), [])
        self.assertEqual(late_stop(episodes(1, decisions=301) + episodes(9)), [])
        self.assertIn("late_over_300_fraction", late_stop(episodes(10, decisions=301)[:2] + episodes(8)))
        self.assertIn("late_valid_finish_fraction", late_stop(episodes(9, valid_finish=False) + episodes(1)))
        self.assertEqual(late_stop(episodes(10)), [])

    def test_recovery_thresholds_and_minimum_late_sample(self) -> None:
        self.assertEqual(recovery_stop(episodes(9, recoveries=4)), [])
        self.assertEqual(recovery_stop(episodes(10, recoveries=3)), [])
        self.assertIn("late_mean_recoveries_over_3", recovery_stop(episodes(9, recoveries=3) +
                                                                  episodes(1, recoveries=4), late=True))
        self.assertEqual(recovery_stop(episodes(1, recoveries=10)), [])
        self.assertEqual(recovery_stop(episodes(1, recoveries=11)), ["episode_recoveries_over_10"])
        with self.assertRaisesRegex(ValueError, "nonnegative"):
            recovery_stop(episodes(1, recoveries=-1))
        self.assertEqual(episode_stop({"recoveries": 0}, stage="A",
                                      immediate_flags={"worker_failure": True}), ["worker_failure"])
        with self.assertRaises(ValueError):
            episode_stop({"recoveries": 0}, stage="X")

    def test_midpoint_each_gate_cluster_and_exact_27_rows(self) -> None:
        document = validation(1811)
        self.assertEqual(midpoint_stop(document["midpoint"]["styles"]), [])
        cases = []
        mean = copy.deepcopy(document)
        for row in mean["midpoint"]["styles"][0]["rows"][:14]:
            row["recoveries"] = 2
            row["recovery_gates"] = ["A", "B"]
        cases.append(mean)
        maximum = copy.deepcopy(document)
        maximum["midpoint"]["styles"][1]["rows"][0]["recoveries"] = 4
        maximum["midpoint"]["styles"][1]["rows"][0]["recovery_gates"] = ["A"] * 4
        cases.append(maximum)
        cluster = copy.deepcopy(document)
        row = cluster["midpoint"]["styles"][0]["rows"][0]
        row["recoveries"] = 3
        row["recovery_events"] = [event(0, 50), event(0, 99), event(1, 90)]
        row["recovery_gates"] = ["A"] * 3
        cases.append(cluster)
        safety = copy.deepcopy(document)
        safety["midpoint"]["styles"][0]["rows"][0]["safety_cap"] = True
        cases.append(safety)
        repeated = copy.deepcopy(document)
        row = repeated["midpoint"]["styles"][0]["rows"][0]
        row["recoveries"] = 2
        row["recovery_events"] = [event(0, 0, "B"), event(1, 200, "B")]
        row["recovery_gates"] = ["B", "B"]
        cases.append(repeated)
        for index, case in enumerate(cases):
            self.assertTrue(midpoint_stop(case["midpoint"]["styles"]), index)
        same = copy.deepcopy(document)
        row = same["midpoint"]["styles"][0]["rows"][0]
        row["recoveries"] = 2
        row["recovery_events"] = [event(0, 0, "A"), event(1, 200, "B")]
        row["recovery_gates"] = ["A", "B"]
        self.assertEqual(midpoint_stop(same["midpoint"]["styles"]), [])
        same["midpoint"]["styles"][0]["rows"].pop()
        with self.assertRaisesRegex(ValueError, "27"):
            midpoint_stop(same["midpoint"]["styles"])

    def test_two_event_rows_with_ordinals_1_2_are_not_a_cluster(self) -> None:
        rows = [event(0, 50), event(1, 99)]
        rows[1]["recovery_count"] = 2
        self.assertEqual(recovery_clusters(rows)[("course-v2", "racer", 0)], 2)
        document = validation(1811)
        row = document["midpoint"]["styles"][0]["rows"][0]
        row["recoveries"] = 2
        row["recovery_events"] = rows
        row["recovery_gates"] = ["A", "B"]
        self.assertEqual(midpoint_stop(document["midpoint"]["styles"]), [])

    def test_clusters_group_by_revision_difficulty_and_bin(self) -> None:
        rows = [event(0, 99), event(1, 100), event(2, 199), event(3, 99, revision="other"),
                event(4, 99, difficulty="rookie")]
        clusters = recovery_clusters(rows)
        self.assertEqual(clusters[("course-v2", "racer", 0)], 1)
        self.assertEqual(clusters[("course-v2", "racer", 1)], 2)
        self.assertEqual(len(clusters), 4)


class CheckpointTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.output = Path(self.temporary.name)

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def callback(self, validate=None):
        callback = CheckpointValidationCallback(self.output, validate=validate)
        callback.model = SimpleNamespace(policy=torch.nn.Linear(2, 1))
        callback.num_timesteps = 0
        return callback

    def test_exact_boundaries_and_validation_supplier_seams(self) -> None:
        calls = []
        def validate(count, path):
            calls.append(count)
            self.assertTrue(path.is_file())
            return {"decision_steps": count, "styles": [{"style": style, "rows": [{}] * (27 if count == 4096 else 81)}
                                                       for style in ("surge", "switch")]}
        callback = self.callback(validate)
        for count in range(1, 8193):
            callback.num_timesteps = count
            self.assertTrue(callback._on_step())
        self.assertEqual([row["decision_steps"] for row in callback.checkpoints], list(CHECKPOINT_BOUNDARIES))
        self.assertEqual(calls, [4096, 8192])
        self.assertEqual([row["decision_steps"] for row in callback.validations], [4096, 8192])
        self.assertIs(ppo_pilot.CheckpointValidationCallback, CheckpointValidationCallback)
        self.assertTrue(all(len(row["validation_sha256"]) == 64 for row in callback.validations))
        for row in callback.checkpoints:
            data = Path(row["path"]).read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(), row["sha256"])
        # Revisiting an earlier step does not rewrite checkpoints.
        before = [row["sha256"] for row in callback.checkpoints]
        callback.num_timesteps = 2048
        callback._on_step()
        self.assertEqual(before, [row["sha256"] for row in callback.checkpoints])

    def test_crossed_boundary_refuses_without_mislabeled_checkpoint(self) -> None:
        callback = self.callback(lambda count, path: {"decision_steps": count,
                                                     "styles": [{"style": style, "rows": [{}] * 27}
                                                                for style in ("surge", "switch")]})
        callback.num_timesteps = 2050
        with self.assertRaisesRegex(RuntimeError, "boundary skipped"):
            callback._on_step()
        self.assertEqual(callback.checkpoints, [])
        missing = self.callback(lambda count, path: None)
        missing.num_timesteps = 2048
        missing._on_step()
        missing.num_timesteps = 4096
        with self.assertRaisesRegex(ValueError, "validation supplier"):
            missing._on_step()
        absent = self.callback()
        absent.num_timesteps = 2048
        absent._on_step()
        absent.num_timesteps = 4096
        absent._on_step()
        self.assertEqual(absent.validations, [])
        self.assertEqual(len(absent.checkpoints), 2)

    def test_refuses_incomplete_supplied_validation(self) -> None:
        callback = self.callback(lambda count, path: {"styles": [{"style": "surge", "rows": [{}]},
                                                                  {"style": "switch", "rows": [{}] * 27}]})
        callback.num_timesteps = 2048
        callback._on_step()
        callback.num_timesteps = 4095
        callback._on_step()
        callback.num_timesteps = 4096
        with self.assertRaisesRegex(ValueError, "27"):
            callback._on_step()
        # The checkpoint itself remains complete and hashed after validation refusal.
        self.assertEqual([row["decision_steps"] for row in callback.checkpoints], [2048, 4096])
        self.assertEqual(callback.validations, [])

    def test_atomic_failure_cleans_temporary_and_preserves_old_destination(self) -> None:
        path = self.output / "checkpoint.pt"
        atomic_write(path, b"old")
        with patch("training_callbacks.os.replace", side_effect=OSError("injected replace failure")):
            with self.assertRaisesRegex(OSError, "injected"):
                atomic_write(path, b"new")
        self.assertEqual(path.read_bytes(), b"old")
        self.assertEqual(list(self.output.iterdir()), [path])
        with patch("training_callbacks.os.fsync", side_effect=OSError("injected fsync failure")):
            with self.assertRaisesRegex(OSError, "injected"):
                atomic_torch_save({"x": 1}, path)
        self.assertEqual(path.read_bytes(), b"old")
        self.assertEqual(list(self.output.iterdir()), [path])
        with patch("torch.save", side_effect=RuntimeError("injected serialization failure")):
            with self.assertRaisesRegex(RuntimeError, "serialization"):
                atomic_torch_save({"x": 1}, path)
        self.assertEqual(path.read_bytes(), b"old")
        self.assertEqual(list(self.output.iterdir()), [path])


class SelectionTests(unittest.TestCase):
    def test_deterministic_validation_only_selection_preserves_all_results(self) -> None:
        supplied = results()
        first = select_checkpoint(supplied)
        second = select_checkpoint(list(reversed(supplied)))
        self.assertEqual(first, second)
        self.assertEqual(first["selected_seed"], 1811)
        self.assertEqual(first["selection_basis"], "validation_only")
        self.assertEqual([row["seed"] for row in first["preserved_results"]], [1811, 1812])
        changed = copy.deepcopy(supplied)
        for result in changed:
            result["training"] = {"recoveries": -100000 if result["seed"] == 1812 else 100000}
        self.assertEqual(select_checkpoint(changed)["validation_sha256"], first["validation_sha256"])
        changed[0]["validation"]["final"]["styles"][0]["rows"][0]["recoveries"] += 1
        self.assertNotEqual(select_checkpoint(changed)["validation_sha256"], first["validation_sha256"])

    def test_hard_gate_outranks_metrics_and_absent_gate_is_refused(self) -> None:
        supplied = results()
        # Per-style safety caps are row-level; insert a failing row.
        supplied[1]["validation"]["final"]["styles"][0]["rows"][0]["safety_cap"] = True
        self.assertEqual(select_checkpoint(supplied)["selected_seed"], 1812)
        supplied[0]["validation"]["final"]["styles"][0]["matched_classic_finish_ratios"]["aggregate"] = 1.11
        with self.assertRaisesRegex(ValueError, "no checkpoint"):
            select_checkpoint(supplied)

    def test_exact_manifest_identity_refusals(self) -> None:
        mutations = [
            lambda v: v["final"]["styles"][0]["rows"][0].update(scenario="duplicate", scenario_id="fabricated"),
            lambda v: v["final"]["styles"][0]["rows"][1].update(
                scenario=v["final"]["styles"][0]["rows"][0]["scenario"],
                scenario_id=v["final"]["styles"][0]["rows"][0]["scenario_id"],
                seed=v["final"]["styles"][0]["rows"][0]["seed"],
                family=v["final"]["styles"][0]["rows"][0]["family"],
                difficulty=v["final"]["styles"][0]["rows"][0]["difficulty"],
                personality=v["final"]["styles"][0]["rows"][0]["personality"]),
            lambda v: v["final"]["styles"][0]["rows"][0].update(seed=1809),
            lambda v: v["final"]["styles"][0]["rows"][0].update(personality="balanced"),
            lambda v: v["final"]["styles"][0]["rows"][0].update(scenario_id="wrong"),
            lambda v: v.update(manifest_sha256="0" * 64),
        ]
        for mutate in mutations:
            supplied = results()
            for result in supplied:
                mutate(result["validation"])
            with self.assertRaisesRegex(ValueError, "no checkpoint"):
                select_checkpoint(supplied)
        supplied = results()
        supplied[0]["validation"]["final"]["styles"][0]["rows"].pop()
        with self.assertRaisesRegex(ValueError, "81"):
            select_checkpoint(supplied)

    def test_clean_pass_success_is_the_second_key_and_hashes_are_preserved(self) -> None:
        supplied = results()
        supplied[1]["validation"]["final"]["styles"][0]["clean_pass_success"] = 0.95
        supplied[0]["validation"]["final"]["styles"][0]["clean_pass_success"] = 0.10
        # Seed 1812 has more zero-recovery rows but much lower supplied success.
        for result in supplied:
            for style in result["validation"]["final"]["styles"]:
                for row in style["rows"]:
                    row["recoveries"] = 1
        supplied[1]["validation"]["final"]["styles"][0]["rows"][0]["recoveries"] = 0
        supplied[1]["validation"]["final"]["styles"][0]["rows"][1]["recoveries"] = 2
        selected = select_checkpoint(supplied)
        self.assertEqual(selected["selected_seed"], 1811)
        supplied[1]["actor_sha256"] = "a" * 64
        supplied[1]["checkpoint_sha256"] = "b" * 64
        selected = select_checkpoint(supplied)
        self.assertEqual(selected["selected_actor_sha256"], "a" * 64)
        self.assertEqual(selected["selected_checkpoint_sha256"], "b" * 64)
        supplied[1]["checkpoint_sha256"] = {"8192": "c" * 64}
        self.assertEqual(select_checkpoint(supplied)["selected_checkpoint_sha256"], {"8192": "c" * 64})
        self.assertEqual(selected["validation_manifest_sha256"], VALIDATION_MANIFEST_SHA256)
        self.assertEqual(len(selected["preserved_results"]), 2)

    def test_selection_tie_breaks_then_uses_lower_seed(self) -> None:
        supplied = [{"seed": 1812, "validation": validation(1811)},
                    {"seed": 1811, "validation": validation(1811)}]
        self.assertEqual(select_checkpoint(supplied)["selected_seed"], 1811)
        clean = copy.deepcopy(supplied)
        clean[0]["validation"]["final"]["styles"][0]["clean_pass_success"] = 0.9
        # Equal total recoveries and supplied clean-pass success, but seed 1812 has more clean rows.
        for result in clean:
            for style in result["validation"]["final"]["styles"]:
                for row in style["rows"]:
                    row["recoveries"] = 1
        clean[0]["validation"]["final"]["styles"][0]["rows"][0]["recoveries"] = 0
        clean[0]["validation"]["final"]["styles"][0]["rows"][1]["recoveries"] = 2
        clean[0]["validation"]["final"]["styles"][1]["rows"][0]["recoveries"] = 0
        clean[0]["validation"]["final"]["styles"][1]["rows"][1]["recoveries"] = 2
        self.assertEqual(select_checkpoint(clean)["selected_seed"], 1812)
        material = copy.deepcopy(supplied)
        material[0]["validation"]["final"]["styles"][0]["material_corrections"] = 3
        self.assertEqual(select_checkpoint(material)["selected_seed"], 1812)
        with self.assertRaisesRegex(ValueError, "duplicate"):
            select_checkpoint([supplied[0], supplied[0]])
        with self.assertRaisesRegex(ValueError, "no validation"):
            select_checkpoint([])


if __name__ == "__main__":
    unittest.main(verbosity=2)
