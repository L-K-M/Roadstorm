#!/usr/bin/env python3
"""Stop rules, strict I1 matrix validation, selection and the post-update seam.

No Godot process and no optimizer step. Matrix fixtures carry exactly the row
and style fields that validate_intent_matrix.gd emits, so a schema change in
the producer fails here instead of inside a launched seed. The seam tests use
the real PilotPolicy, the production exporter and the production parity check.
"""
from __future__ import annotations

import copy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import numpy as np
import torch
from gymnasium import spaces

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ppo_pilot  # noqa: E402
from training_callbacks import (  # noqa: E402
    CHECKPOINT_BOUNDARIES, IMMEDIATE_ABORT_CATEGORIES, SEED_PASSED_STATUS, VALIDATION_MANIFEST_PATH,
    VALIDATION_MANIFEST_SHA256, ExportParityError, PostUpdateCheckpoints, ValidationGateFailure,
    atomic_torch_save, atomic_write, early_stop, episode_stop, immediate_abort, late_stop,
    matrix_gate_failures, matrix_schema_failures, midpoint_stop, recovery_clusters, recovery_stop,
    select_checkpoint, training_stop, validation_hard_gates, validation_provenance,
)

COMMIT = "0123456789abcdef0123456789abcdef01234567"
MANIFEST = json.loads(VALIDATION_MANIFEST_PATH.read_text())
PERSONALITY_ORDER = MANIFEST["selection_rule"]["personality_order"]

# Captured from validate_intent_matrix.gd _matrix_row -> JSON.stringify under the
# pinned Godot 4.7.2 engine, not hand-written integer types.
GODOT_RECEIPT_ROW = json.loads(
    '{"bridge_truncated":false,"clean_pass_counters_valid":true,'
    '"clean_pass_detector":"roadstorm.reward.m4b3_conditioned.v1:clean_pass",'
    '"clean_pass_event_keys":["episode|ego|rival|0"],"clean_pass_opportunities":2.0,'
    '"clean_pass_reward_total":0.5,"clean_pass_success":true,"clean_pass_successes":1.0,'
    '"consumed_seconds":20.0,"decisions":100.0,"difficulty":"rookie",'
    '"emergency_replacements":0.0,"environment_error":false,"environment_errors":0.0,'
    '"family":"slower_lead","guard_exhausted":false,"id":"1808/slower_lead/rookie/cautious",'
    '"initial_lateral_m":1.2,"initial_station_m":180.0,"intervention_event_count":0.0,'
    '"intervention_events":[],"material_corrections":0.0,"material_proposals":100.0,"ok":true,'
    '"over_300":false,"participant_finished":true,"personality":"cautious",'
    '"personality_expected":0.0,"personality_realized":0.0,"personality_valid":true,'
    '"placement":{"initial_lateral_m":1.2,"initial_station_m":180.0,'
    '"method":"committed_validation_seed_parity","valid":true},"placement_valid":true,'
    '"policy":"loaded_intent_actor","recoveries":0.0,"recovery_count":0.0,'
    '"recovery_events":[],"recovery_gates":[],"refusal":false,"refusals":0.0,"safety_cap":false,'
    '"safety_interventions":0.0,"scenario":"1808/slower_lead/rookie/cautious","seed":1808.0,'
    '"style":"surge","style_inputs":[1.0,0.0],"style_inputs_consistent":true,'
    '"style_inputs_expected":[1.0,0.0],"style_inputs_realized":[1.0,0.0],'
    '"termination_reason":"participant_finished","test_decision_limit_reached":false,'
    '"valid_finish":true,"zero_recovery_finish":true}')


def episodes(count, **fields):
    return [{"decisions": 300, "valid_finish": True, "recoveries": 0, **fields}
            for _ in range(count)]


def event(episode, station=50, gate="A", difficulty="racer", revision="course-v2", ordinal=1):
    return {"episode_id": f"e{episode}", "participant_id": "pilot", "recovery_count": ordinal,
            "tick": 100, "lap_index": 0, "station_m": float(station), "route_bin": int(station // 100),
            "course_revision": revision, "difficulty": difficulty, "gate": gate}


def matrix_ids(matrix: str) -> list[str]:
    if matrix == "midpoint":
        return list(MANIFEST["expected_ids"])
    return [f"{row['seed']}/{row['family']}/{row['difficulty']}/{personality}"
            for row in MANIFEST["scenarios"] for personality in PERSONALITY_ORDER]


def producer_row(identity: str, style: str, *, recoveries: int = 0, passes: tuple[int, int] = (1, 2)) -> dict:
    """One row with the field set and JSON types of validate_intent_matrix.gd _matrix_row."""
    seed, family, difficulty, personality = identity.split("/")
    events = [{"episode_id": identity, "participant_id": "pilot", "recovery_count": index + 1, "tick": 100 + index,
               "lap_index": 0, "station_m": 150.0 + 200.0 * index, "route_bin": 1 + 2 * index,
               "course_revision": "course-v2", "difficulty": difficulty} for index in range(recoveries)]
    return {"ok": True, "id": identity, "scenario": identity, "policy": "loaded_intent_actor", "seed": int(seed),
            "family": family, "difficulty": difficulty, "personality": personality, "style": style,
            "style_inputs": [1, 0] if style == "surge" else [0, 1],
            "style_inputs_expected": [1, 0] if style == "surge" else [0, 1],
            "personality_realized": PERSONALITY_ORDER.index(personality),
            "personality_expected": PERSONALITY_ORDER.index(personality), "personality_valid": True,
            "placement": {"method": "committed_validation_seed_parity", "initial_station_m": 180.0,
                          "initial_lateral_m": 1.2, "valid": True},
            "placement_valid": True, "valid_finish": True, "participant_finished": True,
            "termination_reason": "participant_finished", "safety_cap": False, "refusal": False, "refusals": 0,
            "environment_error": False, "environment_errors": 0, "over_300": False, "decisions": 120,
            "consumed_seconds": 24.0, "recoveries": recoveries, "recovery_count": recoveries,
            "recovery_events": events, "recovery_gates": [f"course-v2/{difficulty}/{e['route_bin']}" for e in events],
            "zero_recovery_finish": recoveries == 0, "clean_pass_successes": passes[0],
            "clean_pass_opportunities": passes[1], "clean_pass_success": passes[0] > 0,
            "clean_pass_counters_valid": True, "material_proposals": 120, "material_corrections": 2,
            "emergency_replacements": 0, "intervention_event_count": 0, "intervention_events": []}


def style_result(style: str, rows: list[dict], matrix: str) -> dict:
    """Style aggregates exactly as _style_result reports them."""
    clusters: dict[str, int] = {}
    for row in rows:
        for item in row["recovery_events"]:
            key = f"{item['course_revision']}/{item['difficulty']}/{item['route_bin']}"
            clusters[key] = clusters.get(key, 0) + 1
    successes = sum(row["clean_pass_successes"] for row in rows)
    opportunities = sum(row["clean_pass_opportunities"] for row in rows)
    proposals = sum(row["material_proposals"] for row in rows)
    corrections = sum(row["material_corrections"] for row in rows)
    return {"style": style, "rows": rows, "episodes": len(rows), "matrix": matrix,
            "participant_finishes": sum(row["valid_finish"] for row in rows),
            "valid_finishes": sum(row["valid_finish"] for row in rows),
            "safety_caps": sum(row["safety_cap"] for row in rows), "refusals": sum(row["refusals"] for row in rows),
            "environment_errors": sum(row["environment_errors"] for row in rows),
            "over_300": sum(row["over_300"] for row in rows), "recoveries": sum(row["recoveries"] for row in rows),
            "mean_recoveries": sum(row["recoveries"] for row in rows) / len(rows),
            "max_recoveries": max(row["recoveries"] for row in rows), "recovery_clusters": clusters,
            "recovery_gate_counts": {}, "clean_pass_detector": "bridge_clean_pass_events",
            "clean_pass_successes": successes, "clean_pass_opportunities": opportunities,
            "clean_pass_rate": successes / opportunities if opportunities else 0.0,
            "clean_pass_success": successes / opportunities if opportunities else 0.0,
            "emergency_replacements": sum(row["emergency_replacements"] for row in rows),
            "material_proposals": proposals, "material_corrections": corrections,
            "material_correction_rate": corrections / proposals,
            "matched_classic_finish_ratios": ({"slower_lead": 1.0, "faster_pursuer": 1.0, "off_line_recovery": 1.0,
                                               "aggregate": 1.0} if matrix == "final" else {})}


def matrix_document(matrix: str, *, actor: str = "a" * 64, recoveries: int = 0, passes=(1, 2),
                    classic_rows: int = 81) -> dict:
    ids = matrix_ids(matrix)
    styles = [style_result(style, [producer_row(identity, style, recoveries=recoveries, passes=passes)
                                   for identity in ids], matrix) for style in ("surge", "switch")]
    classic = 0 if matrix == "midpoint" else classic_rows
    return {"schema": "roadstorm.learning_intent_matrix.v1", "pass": True, "matrix": matrix,
            "decision_steps": 4096 if matrix == "midpoint" else 8192, "actor_sha256": actor,
            "manifest_sha256": VALIDATION_MANIFEST_SHA256, "source_commit": COMMIT,
            "source_tree_clean": True, "source_overlay_dirty": [], "wall_seconds": 61.5,
            "rows_executed": 2 * len(ids) + classic, "classic_rows_executed": classic,
            "expected_ids": ids, "styles": styles, "failures": [], "m4b_acceptance_claim": False}


def bound(document: dict, label: str) -> dict:
    return {**document, "checkpoint_sha256": hashlib.sha256(f"ckpt-{label}".encode()).hexdigest(),
            "matrix_sha256": hashlib.sha256(f"matrix-{label}".encode()).hexdigest()}


def validation(seed: int, **final_options) -> dict:
    return {"manifest_sha256": VALIDATION_MANIFEST_SHA256, "source_commit": COMMIT,
            "midpoint": bound(matrix_document("midpoint", actor="b" * 64), f"{seed}-mid"),
            "final": bound(matrix_document("final", actor=hashlib.sha256(str(seed).encode()).hexdigest(),
                                           **final_options), f"{seed}-final")}


def seed_result(seed: int, **final_options) -> dict:
    document = validation(seed, **final_options)
    return {"seed": seed, "status": SEED_PASSED_STATUS, "source_commit": COMMIT,
            "actor_sha256": document["final"]["actor_sha256"],
            "checkpoint_sha256": document["final"]["checkpoint_sha256"],
            "final_matrix_sha256": document["final"]["matrix_sha256"], "validation": document}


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

    def test_early_fraction_threshold_and_insufficient_samples(self) -> None:
        self.assertEqual(early_stop(episodes(19, decisions=301)), [])
        self.assertEqual(early_stop(episodes(20, decisions=301)[:10] + episodes(10)), [])
        self.assertTrue(early_stop(episodes(20, decisions=301)[:11] + episodes(9)))

    def test_late_fraction_threshold_and_insufficient_samples(self) -> None:
        self.assertEqual(late_stop(episodes(9, valid_finish=False)), [])
        self.assertIn("late_over_300_fraction", late_stop(episodes(10, decisions=301)[:2] + episodes(8)))
        self.assertIn("late_valid_finish_fraction", late_stop(episodes(9, valid_finish=False) + episodes(1)))
        self.assertEqual(late_stop(episodes(10)), [])

    def test_recovery_thresholds_and_minimum_late_sample(self) -> None:
        self.assertEqual(recovery_stop(episodes(9, recoveries=4)), [])
        self.assertIn("late_mean_recoveries_over_3", recovery_stop(episodes(9, recoveries=3) +
                                                                  episodes(1, recoveries=4), late=True))
        self.assertEqual(recovery_stop(episodes(1, recoveries=10)), [])
        self.assertEqual(recovery_stop(episodes(1, recoveries=11)), ["episode_recoveries_over_10"])
        with self.assertRaisesRegex(ValueError, "nonnegative"):
            recovery_stop(episodes(1, recoveries=-1))
        self.assertEqual(episode_stop({"recoveries": 0}, stage="A", immediate_flags={"worker_failure": True}),
                         ["worker_failure"])

    def test_midpoint_gates_and_clusters(self) -> None:
        document = matrix_document("midpoint")
        self.assertEqual(midpoint_stop(document["styles"]), [])
        cluster = copy.deepcopy(document)
        row = cluster["styles"][0]["rows"][0]
        row["recoveries"] = 3
        row["recovery_events"] = [event(0, 50), event(0, 99, ordinal=2), event(1, 90, ordinal=3)]
        row["recovery_gates"] = ["A", "B", "C"]
        self.assertIn("surge:reset_cluster", midpoint_stop(cluster["styles"]))
        self.assertEqual(recovery_clusters([event(0, 50), event(1, 99, ordinal=2)])[("course-v2", "racer", 0)], 2)


class MatrixSchemaTests(unittest.TestCase):
    """I1 evidence integrity: strict types, recomputed counters, I2 Classic rows."""

    def test_producer_shaped_documents_are_valid_evidence(self) -> None:
        for matrix in ("midpoint", "final"):
            document = matrix_document(matrix)
            self.assertEqual(matrix_schema_failures(document, matrix, source_commit=COMMIT, actor_sha256="a" * 64), [])
            self.assertEqual(matrix_gate_failures(document, matrix), [])

    def test_godot_json_number_transport_is_accepted_without_weakening_binding(self) -> None:
        """Godot 4.7.2 emits every JSON number as a float, including integers."""
        def godot_numbers(value):
            if type(value) is int:
                return float(value)
            if isinstance(value, list):
                return [godot_numbers(item) for item in value]
            if isinstance(value, dict):
                return {key: godot_numbers(item) for key, item in value.items()}
            return value

        document = json.loads(json.dumps(godot_numbers(matrix_document("final"))))
        document["styles"][0]["rows"][0] = copy.deepcopy(GODOT_RECEIPT_ROW)
        document["styles"][0]["material_corrections"] = sum(
            row["material_corrections"] for row in document["styles"][0]["rows"])
        document["styles"][0]["material_proposals"] = sum(
            row["material_proposals"] for row in document["styles"][0]["rows"])
        document["styles"][0]["material_correction_rate"] = (
            document["styles"][0]["material_corrections"] / document["styles"][0]["material_proposals"])
        self.assertTrue(all(type(row["valid_finish"]) is bool for style in document["styles"] for row in style["rows"]))
        self.assertEqual(matrix_schema_failures(document, "final", source_commit=COMMIT, actor_sha256="a" * 64), [])
        self.assertEqual(matrix_gate_failures(document, "final"), [])
        changed = copy.deepcopy(document)
        changed["styles"][0]["rows"][0]["scenario"] = "9907/slower_lead/rookie/cautious"
        self.assertIn("surge:validation_matrix_identity", matrix_schema_failures(changed, "final"))
        self.assertIn("matrix_schema:actor_sha256_mismatch",
                      matrix_schema_failures(document, "final", source_commit=COMMIT, actor_sha256="f" * 64))

    def test_integral_float_counters_reject_ambiguous_or_invalid_values(self) -> None:
        for counter in ("decisions", "refusals", "environment_errors", "recoveries", "material_proposals",
                        "material_corrections", "emergency_replacements", "clean_pass_successes",
                        "clean_pass_opportunities"):
            for value in (True, False, 1.5, float("inf"), float("nan"), -1.0, float(2 ** 53), "1", None):
                document = matrix_document("midpoint")
                document["styles"][0]["rows"][0][counter] = value
                with self.subTest(counter=counter, value=value):
                    self.assertTrue(matrix_schema_failures(document, "midpoint"))

    def test_sol_string_booleans_tick_limit_and_missing_events_are_refused(self) -> None:
        """Sol's repro: valid_finish "false", truncation, one recovery and no event rows."""
        document = matrix_document("final")
        for style in document["styles"]:
            for row in style["rows"]:
                row.update(valid_finish="false", termination_reason="tick_limit", truncated=True,
                           recoveries=1, recovery_count=1, recovery_events=[])
        failures = matrix_schema_failures(document, "final")
        self.assertTrue(any(failure.endswith(":type:valid_finish") for failure in failures))
        self.assertTrue(validation_hard_gates({**validation(1811), "final": bound(document, "x")}))

    def test_opus_m2_repro_is_refused(self) -> None:
        """pass:false, invalid personality/placement, [0,0], -1 proposals and 999 corrections."""
        document = matrix_document("final")
        document["pass"] = False
        for style in document["styles"]:
            for row in style["rows"]:
                row.update(personality_valid=False, placement_valid=False, style_inputs=[0, 0],
                           material_proposals=-1, material_corrections=999)
        self.assertTrue(matrix_schema_failures(document, "final"))
        passing_types = matrix_document("final")
        passing_types["pass"] = False
        for row in passing_types["styles"][0]["rows"]:
            row["personality_valid"] = False
        self.assertEqual(matrix_schema_failures(passing_types, "final"), [])
        self.assertIn("final_pass_false", matrix_gate_failures(passing_types, "final"))
        self.assertIn("surge:personality", matrix_gate_failures(passing_types, "final"))

    def test_each_corrupted_counter_is_a_distinct_refusal(self) -> None:
        for counter, value in (("valid_finishes", 80), ("safety_caps", 1), ("refusals", 1),
                               ("environment_errors", 1), ("over_300", 1), ("recoveries", 3),
                               ("max_recoveries", 2), ("emergency_replacements", 1),
                               ("material_proposals", 1), ("material_corrections", 0),
                               ("recovery_clusters", {"course-v2/racer/1": 3})):
            document = matrix_document("final")
            document["styles"][1][counter] = value
            with self.subTest(counter=counter):
                self.assertIn(f"switch:counter_mismatch:{counter}", matrix_schema_failures(document, "final"))

    def test_row_flag_counter_contradictions_are_refused(self) -> None:
        mutations = {"refusal_flag_counter": {"refusals": 1},
                     "environment_error_flag_counter": {"environment_errors": 2},
                     "over_300_flag_counter": {"decisions": 301},
                     "recovery_count_counter": {"recovery_count": 1},
                     "valid_finish_contradiction": {"safety_cap": True},
                     "material_corrections_exceed_proposals": {"material_corrections": 121},
                     "recovery_events_count": {"recoveries": 1, "recovery_count": 1, "recovery_gates": ["g"]},
                     "style_inputs": {"style_inputs": [1.0, 1.0]},
                     "type:recoveries": {"recoveries": 0.5}}
        for name, change in mutations.items():
            document = matrix_document("midpoint")
            document["styles"][0]["rows"][4].update(change)
            with self.subTest(name=name):
                failures = matrix_schema_failures(document, "midpoint")
                self.assertTrue(any(failure.endswith(name) for failure in failures), failures)

    def test_clean_pass_counts_are_actual_passes_and_consistent(self) -> None:
        document = matrix_document("final", passes=(0, 0))
        self.assertEqual(matrix_schema_failures(document, "final"), [])
        self.assertEqual(document["styles"][0]["clean_pass_rate"], 0.0)
        for change in ({"clean_pass_rate": 0.4}, {"clean_pass_successes": 3, "clean_pass_opportunities": 2},
                       {"clean_pass_successes": 1}, {"clean_pass_opportunities": "2"}):
            document = matrix_document("final")
            document["styles"][0].update(change)
            with self.subTest(change=change):
                self.assertTrue(any(":clean_pass:" in failure for failure in matrix_schema_failures(document, "final")))

    def test_classic_rows_source_and_binding_rules(self) -> None:
        midpoint = matrix_document("midpoint")
        midpoint.update(classic_rows_executed=81, rows_executed=135)
        self.assertIn("matrix_schema:classic_rows_executed", matrix_schema_failures(midpoint, "midpoint"))
        reused = matrix_document("final", classic_rows=0)
        self.assertEqual(matrix_schema_failures(reused, "final"), [])
        wrong_total = matrix_document("final")
        wrong_total["rows_executed"] = 162
        self.assertIn("matrix_schema:rows_executed", matrix_schema_failures(wrong_total, "final"))
        dirty = matrix_document("final")
        dirty["source_tree_clean"] = False
        self.assertIn("matrix_schema:source_tree_not_clean", matrix_schema_failures(dirty, "final"))
        self.assertEqual(matrix_schema_failures(dirty, "final", require_clean_source=False), [])
        for field, value in (("wall_seconds", float("nan")), ("wall_seconds", None), ("source_commit", "HEAD"),
                             ("decision_steps", 8064), ("manifest_sha256", "0" * 64), ("schema", "other")):
            document = matrix_document("final")
            document[field] = value
            with self.subTest(field=field, value=value):
                self.assertTrue(matrix_schema_failures(document, "final"))
        self.assertIn("matrix_schema:actor_sha256_mismatch",
                      matrix_schema_failures(matrix_document("final"), "final", actor_sha256="f" * 64))
        self.assertIn("matrix_schema:source_commit_mismatch",
                      matrix_schema_failures(matrix_document("final"), "final", source_commit="1" * 40))

    def test_identity_binding_refuses_duplicates_and_foreign_rows(self) -> None:
        for mutate in (lambda rows: rows[1].update(id=rows[0]["id"], scenario=rows[0]["scenario"], seed=rows[0]["seed"],
                                                    family=rows[0]["family"], difficulty=rows[0]["difficulty"],
                                                    personality=rows[0]["personality"]),
                       lambda rows: rows[0].update(scenario="9907/slower_lead/rookie/cautious", seed=9907),
                       lambda rows: rows.pop()):
            document = matrix_document("final")
            mutate(document["styles"][0]["rows"])
            with self.subTest():
                self.assertTrue(matrix_schema_failures(document, "final"))


class SelectionTests(unittest.TestCase):
    def test_hard_gates_pass_and_selection_is_deterministic_and_validation_only(self) -> None:
        supplied = [seed_result(1812), seed_result(1811)]
        first = select_checkpoint(supplied)
        self.assertEqual(first, select_checkpoint(list(reversed(supplied))))
        self.assertEqual(first["selected_seed"], 1811)
        self.assertEqual(first["hard_gates"], {"1811": [], "1812": []})
        self.assertEqual(first["selected_actor_sha256"], supplied[1]["actor_sha256"])
        self.assertEqual(first["validation_sha256"], validation_provenance(sorted(supplied, key=lambda r: r["seed"])))
        self.assertEqual([row["seed"] for row in first["preserved_results"]], [1811, 1812])

    def test_sol_and_opus_selection_repros_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "preregistered"):
            select_checkpoint([{**seed_result(1811), "seed": 9999}])
        with self.assertRaisesRegex(ValueError, "preregistered"):
            select_checkpoint([{**seed_result(1811), "seed": 4242}])
        failed = seed_result(1811)
        failed["validation"]["final"]["pass"] = False
        mismatched = seed_result(1812)
        mismatched["actor_sha256"] = "a" * 64
        with self.assertRaisesRegex(ValueError, "no checkpoint passes hard gates") as caught:
            select_checkpoint([failed, mismatched])
        self.assertIn("final_pass_false", str(caught.exception))
        self.assertIn("binding:actor_sha256_mismatch", str(caught.exception))

    def test_each_binding_and_status_failure_makes_a_seed_ineligible(self) -> None:
        mutations = {"status:curriculum_seed_deadline_partial": lambda r: r.update(status="curriculum_seed_deadline_partial"),
                     "binding:checkpoint_sha256_mismatch": lambda r: r.update(checkpoint_sha256="c" * 64),
                     "binding:final_matrix_sha256_mismatch": lambda r: r.update(final_matrix_sha256="d" * 64),
                     "binding:actor_sha256_absent": lambda r: r.pop("actor_sha256"),
                     "binding:source_commit_mismatch": lambda r: r.update(source_commit="1" * 40),
                     "midpoint:matrix_schema:source_commit_mismatch":
                         lambda r: r["validation"]["midpoint"].update(source_commit="1" * 40),
                     "final:binding:checkpoint_sha256": lambda r: r["validation"]["final"].pop("checkpoint_sha256"),
                     "validation_manifest_sha256": lambda r: r["validation"].update(manifest_sha256="0" * 64)}
        for expected, mutate in mutations.items():
            broken = seed_result(1812)
            mutate(broken)
            with self.subTest(expected=expected):
                selected = select_checkpoint([seed_result(1811), broken])
                self.assertEqual(selected["selected_seed"], 1811)
                self.assertIn(expected, selected["hard_gates"]["1812"])

    def test_ranking_uses_recoveries_then_i1_clean_pass_rate_then_material_then_seed(self) -> None:
        more = seed_result(1811, recoveries=1)
        self.assertEqual(select_checkpoint([more, seed_result(1812)])["selected_seed"], 1812)
        better_passes = seed_result(1812, passes=(2, 2))
        self.assertEqual(select_checkpoint([seed_result(1811), better_passes])["selected_seed"], 1812)
        metrics = select_checkpoint([seed_result(1811), better_passes])["ranking_metrics"]
        self.assertEqual(metrics["1812"]["clean_pass_rate"], 1.0)
        self.assertEqual(metrics["1811"]["clean_pass_rate"], 0.5)
        less_material = seed_result(1812)
        for style in less_material["validation"]["final"]["styles"]:
            for row in style["rows"]:
                row["material_corrections"] = 1
            style["material_corrections"] = sum(row["material_corrections"] for row in style["rows"])
        self.assertEqual(select_checkpoint([seed_result(1811), less_material])["selected_seed"], 1812)
        self.assertEqual(select_checkpoint([seed_result(1812), seed_result(1811)])["selected_seed"], 1811)
        with self.assertRaisesRegex(ValueError, "duplicate"):
            select_checkpoint([seed_result(1811), seed_result(1811)])
        with self.assertRaisesRegex(ValueError, "no validation"):
            select_checkpoint([])

    def test_zero_recovery_finishes_without_passes_do_not_win_key_two(self) -> None:
        no_passes = seed_result(1811, passes=(0, 3))
        with_passes = seed_result(1812, passes=(1, 3))
        self.assertEqual(select_checkpoint([no_passes, with_passes])["selected_seed"], 1812)


def real_policy() -> ppo_pilot.PilotPolicy:
    torch.manual_seed(1811)
    return ppo_pilot.PilotPolicy(spaces.Box(-1, 1, shape=(64,), dtype=np.float32),
                                 spaces.Box(-1, 1, shape=(4,), dtype=np.float32), lambda _: 3e-4)


class PostUpdateSeamTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.output = Path(self.temporary.name)
        self.model = SimpleNamespace(policy=real_policy(), num_timesteps=0, updates_completed=0)

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def validator(self, *, passed=True):
        def validate(count, checkpoint_path, actor_path):
            path = self.output / f"matrix-{count}.json"
            path.write_text("{}")
            return {"pass": passed, "actor_sha256": hashlib.sha256(actor_path.read_bytes()).hexdigest(),
                    "checkpoint_sha256": hashlib.sha256(checkpoint_path.read_bytes()).hexdigest(),
                    "matrix_path": str(path), "matrix_sha256": hashlib.sha256(b"{}").hexdigest(),
                    "failures": [] if passed else ["surge:recoveries"]}
        return validate

    def seam(self, **kwargs) -> PostUpdateCheckpoints:
        return PostUpdateCheckpoints(self.output, exporter=ppo_pilot.export_checkpoint_intent_actor,
                                     parity=ppo_pilot.export_parity_error, **kwargs)

    def advance(self, seam, counts):
        for count in counts:
            self.model.num_timesteps = count
            self.model.updates_completed = count // 128
            with torch.no_grad():
                self.model.policy.actor.layers[0].bias.add_(1e-3)  # stand-in for one optimizer update
            seam(self.model)

    def test_production_boundaries_export_parity_and_bind_the_final_actor(self) -> None:
        seam = self.seam(validate=self.validator())
        self.advance(seam, range(128, 8193, 128))
        self.assertEqual([row["decision_steps"] for row in seam.checkpoints], list(CHECKPOINT_BOUNDARIES))
        self.assertEqual([row["matrix"] for row in seam.validations], ["midpoint", "final"])
        self.assertTrue(all(row["parity_max_abs_error"] <= 1e-4 for row in seam.checkpoints))
        actor = seam.validated_actor
        self.assertEqual(actor["optimized_decision_steps"], 8192)
        self.assertEqual(actor["updates_completed"], 64)
        exported = json.loads(Path(actor["path"]).read_text())
        final_bias = self.model.policy.actor.layers[4].bias.detach().tolist()
        self.assertEqual(exported["tensors"][5]["values"], final_bias)
        self.assertEqual(hashlib.sha256(Path(actor["path"]).read_bytes()).hexdigest(), actor["sha256"])
        state = torch.load(actor["checkpoint_path"], map_location="cpu", weights_only=True)
        self.assertTrue(torch.equal(state["policy"]["actor.layers.0.bias"], self.model.policy.actor.layers[0].bias))

    def test_failed_matrix_stops_with_gate_failure_and_parity_failure_aborts(self) -> None:
        seam = self.seam(validate=self.validator(passed=False))
        with self.assertRaises(ValidationGateFailure) as caught:
            self.advance(seam, range(128, 4097, 128))
        self.assertEqual((caught.exception.matrix, caught.exception.failures), ("midpoint", ["surge:recoveries"]))
        self.assertIsNone(seam.validated_actor)
        broken = PostUpdateCheckpoints(self.output / "parity", exporter=ppo_pilot.export_checkpoint_intent_actor,
                                       parity=lambda *_: 2e-4)
        with self.assertRaises(ExportParityError):
            self.advance(broken, range(128, 2049, 128))

    def test_unbound_validation_and_skipped_boundary_are_refused(self) -> None:
        def unbound(count, checkpoint_path, actor_path):
            return {"pass": True, "actor_sha256": "e" * 64, "checkpoint_sha256": "f" * 64}
        seam = self.seam(validate=unbound)
        with self.assertRaisesRegex(ValueError, "not bound"):
            self.advance(seam, range(128, 4097, 128))
        skipping = self.seam()
        self.model.num_timesteps = 2176
        with self.assertRaisesRegex(RuntimeError, "boundary skipped"):
            skipping(self.model)

    def test_deadline_hook_runs_before_any_checkpoint_file(self) -> None:
        def deadline(count):
            raise ppo_pilot.DeadlineReached("seed deadline")
        seam = self.seam(before_checkpoint=deadline)
        self.model.num_timesteps = 2048
        with self.assertRaises(ppo_pilot.DeadlineReached):
            seam(self.model)
        self.assertEqual(list(self.output.iterdir()), [])


class AtomicWriteTests(unittest.TestCase):
    def test_atomic_failure_cleans_temporary_and_preserves_old_destination(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary)
            path = output / "checkpoint.pt"
            atomic_write(path, b"old")
            with patch("training_callbacks.os.replace", side_effect=OSError("injected replace failure")):
                with self.assertRaisesRegex(OSError, "injected"):
                    atomic_write(path, b"new")
            self.assertEqual(path.read_bytes(), b"old")
            with patch("torch.save", side_effect=RuntimeError("injected serialization failure")):
                with self.assertRaisesRegex(RuntimeError, "serialization"):
                    atomic_torch_save({"x": 1}, path)
            self.assertEqual(path.read_bytes(), b"old")
            self.assertEqual(list(output.iterdir()), [path])


if __name__ == "__main__":
    unittest.main(verbosity=2)
