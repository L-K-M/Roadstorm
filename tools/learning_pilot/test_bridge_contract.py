#!/usr/bin/env python3
"""Real pinned-Godot contract tests for the M4B v2 training transport.

Every test drives the production RaceBridgeEnv and BridgeProcess against the
real bridge_transport.gd and RaceTrainingBridge in an isolated staged copy
(R1 reset/step schema, R8 placement/seed/episode identity, R10 interface I4).

Reward-contract refusals use a staged-only overlay: the staged transport is
renamed and a subclass runs the production handler unchanged, then edits one
reward field selected by ROADSTORM_TEST_REWARD_FAULT. The checkout is never
modified. No training, probe or holdout scenario runs here.

Run from the repository root:
    PYTHONPATH=tools/learning_pilot work/learning-venv/bin/python -m unittest test_bridge_contract -v
"""
from __future__ import annotations

import math
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))

import numpy as np  # noqa: E402

from bridge_env import BridgeError, PreparedProject, RaceBridgeEnv  # noqa: E402
from curriculum import TRAINING_SEEDS, Curriculum  # noqa: E402
from style_env import CurriculumTrainingEnv  # noqa: E402

# Stated independently of bridge_env: the preregistered plan section 7 contract.
INTENT_REWARD_REVISION = "roadstorm.reward.m4b3_conditioned.v1"
INTENT_REWARD_COMPONENTS = frozenset({
    "progress", "clean_pass", "recovery", "off_road_decision", "no_progress", "valid_finish",
    "contact", "heavy_contact", "lane_reversal", "surge_bonus", "switch_bonus"})
GODOT = os.environ.get("ROADSTORM_GODOT", "godot")
FAULT_VARIABLE = "ROADSTORM_TEST_REWARD_FAULT"
TRANSPORT = "tools/learning_pilot/bridge_transport.gd"
PRODUCTION_COPY = "tools/learning_pilot/bridge_transport_production.gd"
ONE_HOT = {"surge": [1, 0], "switch": [0, 1]}
ZERO_INTENT = [0.0, 0.0, 0.0, 0.0]

FAULT_OVERLAY = '''extends "res://tools/learning_pilot/bridge_transport_production.gd"
## Staged test overlay only. The production handler runs unchanged; one reward
## contract field is then corrupted as selected by ROADSTORM_TEST_REWARD_FAULT
## ("reset:<mode>" or "step:<mode>").


func _handle(request: Variant) -> Dictionary:
	var result: Dictionary = super._handle(request)
	var fault := OS.get_environment("ROADSTORM_TEST_REWARD_FAULT")
	if fault.is_empty() or not (request is Dictionary) or not bool(result.get("ok", false)) \\
			or not result.has("reward_details"):
		return result
	var kind := str(request.get("type", ""))
	var target := fault.get_slice(":", 0)
	if (target == "step" and kind != "step_intent") or (target == "reset" and kind != "reset"):
		return result
	var details: Dictionary = result["reward_details"]
	var components: Dictionary = details["components"]
	match fault.get_slice(":", 1):
		"unexpected":
			components["mystery_bonus"] = 0.0
		"missing":
			components.erase("lane_reversal")
		"inf":
			components["progress"] = INF
		"nan":
			components["progress"] = NAN
		"sum":
			components["progress"] = float(components["progress"]) + 0.25
		"revision":
			details["revision"] = "roadstorm.reward.m4b2_spike.v1"
		"unavailable":
			components["contact"] = -0.5
			details["total"] = float(details["total"]) - 0.5
			result["reward"] = float(result["reward"]) - 0.5
		"foreign_episode":
			details["episode_id"] = "foreign-episode"
		"fixed_episode":
			details["episode_id"] = "fixed-episode"
			result["episode_id"] = "fixed-episode"
	return result
'''

_prepared: PreparedProject | None = None
_work: Path | None = None


def setUpModule() -> None:
    global _prepared, _work
    (ROOT / "work").mkdir(exist_ok=True)
    _work = Path(tempfile.mkdtemp(prefix="bridge-contract-", dir=ROOT / "work"))
    _prepared = PreparedProject(_work, GODOT)


def tearDownModule() -> None:
    if _prepared is not None:
        _prepared.close()
    if _work is not None and os.environ.get("KEEP_SCRATCH") != "1":
        shutil.rmtree(_work, ignore_errors=True)


def project() -> Path:
    assert _prepared is not None
    return _prepared.project


def recipe(family: str, *, scenario_seed: int = 1707, difficulty: str = "racer", style: str = "surge",
           lateral_fraction: float = 0.6, station_m: int = 360, gap_m: int = 25, **extra: object) -> dict:
    """A curriculum-shaped recipe; the transport reads only these fields."""
    return {"seed": 1811, "scenario_seed": scenario_seed, "episode_index": 0, "stage": "B",
            "stage_episode_index": 0, "stage_decision_offset": 2048, "family": family, "difficulty": difficulty, "personality": "balanced", "style": style,
            "style_inputs": ONE_HOT[style], "gap_m": gap_m, "lateral_fraction": lateral_fraction,
            "station_m": station_m, "personality_id": 1, **extra}


class BridgeContractCase(unittest.TestCase):
    def make_env(self, style: str = "surge", *, family: str = "slower_lead", difficulty: str = "racer",
                 recipe_data: dict | None = None, fault: str = "") -> RaceBridgeEnv:
        if fault:
            os.environ[FAULT_VARIABLE] = fault
        try:
            env = RaceBridgeEnv(project(), GODOT, seed=1101, action_mode="intent", style=style,
                                style_inputs=ONE_HOT[style], scenario_family=family,
                                scenario_difficulty=difficulty, recipe=recipe_data,
                                opponent_personality="balanced" if recipe_data is not None else None)
        finally:
            os.environ.pop(FAULT_VARIABLE, None)
        self.addCleanup(env.close)
        return env

    def assert_reward_contract(self, reward: float, info: dict) -> None:
        details = info["reward_details"]
        self.assertEqual(details["revision"], INTENT_REWARD_REVISION)
        self.assertEqual(set(details["components"]), INTENT_REWARD_COMPONENTS)
        self.assertLessEqual(abs(math.fsum(details["components"].values()) - reward), 1e-6)
        self.assertEqual(details["episode_id"], info["episode_id"])


class ResetAndStepSchemaTests(BridgeContractCase):
    """R1: the real v2 reset and step observations validate for both one-hots."""

    def test_raw_bridge_env_resets_and_steps_both_styles(self) -> None:
        for style, one_hot in ONE_HOT.items():
            with self.subTest(style=style):
                env = self.make_env(style)
                observation, info = env.reset(seed=1101)
                self.assertEqual(observation[60:62].tolist(), one_hot)
                self.assertEqual(env.last_observation["style_inputs"], one_hot)
                self.assertTrue(info["episode_id"])
                for _ in range(3):
                    observation, reward, terminated, truncated, info = env.step(ZERO_INTENT)
                    self.assertEqual(observation[60:62].tolist(), one_hot)
                    self.assertEqual(env.last_observation["style_inputs"], one_hot)
                    self.assertEqual(info["intent"]["decode_revision"], "roadstorm.intent_action.v2")
                    self.assert_reward_contract(reward, info)
                    self.assertFalse(terminated or truncated)

    def test_curriculum_resets_and_steps_on_both_run_seeds(self) -> None:
        for run_seed in (1811, 1812):
            with self.subTest(run_seed=run_seed):
                env = self.make_env("surge")
                curriculum_env = CurriculumTrainingEnv(env, run_seed)
                expected = Curriculum(run_seed)
                seen_ids = set()
                for episode in range(4):  # Stage A: surge, surge, switch, switch.
                    planned = expected.reset()
                    observation, info = curriculum_env.reset()
                    one_hot = ONE_HOT[planned.style]
                    self.assertEqual(observation[60:62].tolist(), one_hot)
                    self.assertEqual(info["style_inputs"], one_hot)
                    realized = info["realized_recipe"]
                    self.assertIn(realized["seed"], TRAINING_SEEDS)
                    self.assertEqual(realized["seed"], planned.scenario_seed)
                    self.assertNotIn(realized["seed"], (1811, 1812))
                    self.assertNotIn(info["episode_id"], seen_ids)
                    seen_ids.add(info["episode_id"])
                    for _ in range(2):
                        observation, reward, _, _, step_info = curriculum_env.step(ZERO_INTENT)
                        self.assertEqual(observation[60:62].tolist(), one_hot)
                        self.assert_reward_contract(reward, step_info)
                self.assertEqual([row["style"] for row in curriculum_env.realized_recipes],
                                 ["surge", "surge", "switch", "switch"])


class PlacementSeedAndIdentityTests(BridgeContractCase):
    """R8 transport parts: off-line placement, scenario seed forwarding, episode ids."""

    def test_off_line_recovery_realizes_off_corridor_placement(self) -> None:
        for side, extra in ((1.0, {}), (1.0, {"off_corridor_edge_m": 0.8}), (-1.0, {"off_corridor_edge_m": -0.8})):
            with self.subTest(side=side, extra=extra):
                data = recipe("off_line_recovery", lateral_fraction=0.6, **extra)
                env = self.make_env(family="off_line_recovery", recipe_data=data)
                observation, info = env.reset()
                realized = info["realized_recipe"]
                half_width = realized["legal_half_width_m"]
                self.assertEqual(realized["placement"], "off_corridor_edge")
                self.assertAlmostEqual(realized["off_corridor_edge_m"], side * 0.8, delta=1e-6)
                self.assertAlmostEqual(realized["ego_lateral_m"], side * (half_width + 0.8), delta=1e-6)
                # The superseded transport realized the in-corridor fraction 0.6 here.
                self.assertGreater(abs(realized["lateral_fraction"]), 1.0)
                self.assertAlmostEqual(env.last_observation["raw_inputs"]["4"], realized["ego_lateral_m"], delta=1e-6)
                self.assertEqual(float(observation[4]), side)
                _, reward, _, _, step_info = env.step(ZERO_INTENT)
                self.assert_reward_contract(reward, step_info)

    def test_off_line_recovery_refuses_wrong_edge_magnitude(self) -> None:
        env = self.make_env(family="off_line_recovery",
                            recipe_data=recipe("off_line_recovery", off_corridor_edge_m=0.5))
        with self.assertRaisesRegex(BridgeError, "recipe_off_corridor_edge_invalid"):
            env.reset()
        with self.assertRaisesRegex(BridgeError, "terminal episode requires reset"):
            env.step(ZERO_INTENT)

    def test_in_corridor_family_realizes_requested_fraction(self) -> None:
        for family in ("slower_lead", "faster_pursuer"):
            with self.subTest(family=family):
                env = self.make_env(family=family, recipe_data=recipe(family, lateral_fraction=-0.6))
                _, info = env.reset()
                realized = info["realized_recipe"]
                self.assertEqual(realized["placement"], "corridor_fraction")
                self.assertIsNone(realized["off_corridor_edge_m"])
                self.assertAlmostEqual(realized["lateral_fraction"], -0.6, delta=1e-6)

    def test_scenario_seed_is_the_reset_seed_and_run_seed_is_refused(self) -> None:
        env = self.make_env(recipe_data=recipe("slower_lead", scenario_seed=5505))
        _, info = env.reset(seed=1811)  # A caller's PPO seed must not reach the simulation.
        self.assertEqual(info["realized_recipe"]["seed"], 5505)
        self.assertEqual(info["realized_recipe"]["scenario_seed"], 5505)
        self.assertEqual(info["episode_seed"], 5505)
        for bad in (1811, 1812, 1808, 9907, None):
            with self.subTest(scenario_seed=bad):
                env.recipe = recipe("slower_lead", scenario_seed=bad) if bad is not None else \
                    {key: value for key, value in recipe("slower_lead").items() if key != "scenario_seed"}
                requests_before = env.bridge.requests
                with self.assertRaisesRegex(BridgeError, "scenario_seed must be one of"):
                    env.reset()
                self.assertEqual(env.bridge.requests, requests_before)

    def test_episode_ids_are_unique_per_run_and_bind_steps(self) -> None:
        env = self.make_env(recipe_data=recipe("slower_lead"))
        ids = []
        for _ in range(3):
            _, info = env.reset()
            ids.append(info["episode_id"])
            _, reward, _, _, step_info = env.step(ZERO_INTENT)
            self.assertEqual(step_info["reward_details"]["episode_id"], info["episode_id"])
            self.assert_reward_contract(reward, step_info)
        self.assertEqual(len(set(ids)), 3, ids)


class RewardContractTests(BridgeContractCase):
    """R10 transport part (interface I4) through the real process boundary."""

    @classmethod
    def setUpClass(cls) -> None:
        staged = project() / TRANSPORT
        shutil.copyfile(staged, project() / PRODUCTION_COPY)
        staged.write_text(FAULT_OVERLAY, encoding="utf-8")

    @classmethod
    def tearDownClass(cls) -> None:
        shutil.copyfile(project() / PRODUCTION_COPY, project() / TRANSPORT)
        (project() / PRODUCTION_COPY).unlink()

    def test_overlay_without_fault_is_transparent(self) -> None:
        env = self.make_env()
        env.reset()
        _, reward, _, _, info = env.step(ZERO_INTENT)
        self.assert_reward_contract(reward, info)

    def test_step_contract_violations_refuse(self) -> None:
        cases = {
            "unexpected": r"unknown reward components: \['mystery_bonus'\]",
            "missing": r"missing reward components: \['lane_reversal'\]",
            "inf": r"nonfinite or non-numeric reward component progress: inf",
            "nan": r"nonfinite or non-numeric reward component progress: None",
            "sum": r"reward components sum .* differs from reward",
            "revision": r"step reward details revision mismatch",
            "unavailable": r"unavailable reward component contact is nonzero",
            "foreign_episode": r"step reward details belong to another episode",
        }
        for mode, message in cases.items():
            with self.subTest(mode=mode):
                env = self.make_env(fault=f"step:{mode}")
                env.reset()
                with self.assertRaisesRegex(BridgeError, message):
                    env.step(ZERO_INTENT)

    def test_reset_contract_violations_refuse(self) -> None:
        cases = {
            "unexpected": r"unknown reward components: \['mystery_bonus'\]",
            "missing": r"missing reward components: \['lane_reversal'\]",
            "inf": r"nonfinite or non-numeric reward component progress: inf",
            "revision": r"reset reward details revision mismatch",
        }
        for mode, message in cases.items():
            with self.subTest(mode=mode):
                env = self.make_env(fault=f"reset:{mode}")
                with self.assertRaisesRegex(BridgeError, message):
                    env.reset()
                with self.assertRaisesRegex(BridgeError, "terminal episode requires reset"):
                    env.step(ZERO_INTENT)

    def test_repeated_episode_id_refuses(self) -> None:
        env = self.make_env(fault="reset:fixed_episode")
        env.reset()
        with self.assertRaisesRegex(BridgeError, "episode_id is not unique within this run"):
            env.reset()


if __name__ == "__main__":
    unittest.main()
