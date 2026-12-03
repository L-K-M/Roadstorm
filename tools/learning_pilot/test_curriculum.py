#!/usr/bin/env python3
"""No-engine regression fixtures for M4B v2 transport and curriculum."""
from __future__ import annotations

from collections import Counter
import copy
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

import numpy as np
import torch

sys.path.insert(0, str(Path(__file__).resolve().parent))
from bridge_env import ActionMode, BridgeError, RaceBridgeEnv
from curriculum import (Curriculum, CurriculumError, LATERALS, PERSONALITIES, STAGE_A, STAGE_B,
                        STAGE_D, STATIONS, TRAINING_DECISIONS, assert_realized, digest_field, histogram)
from style_env import CurriculumTrainingEnv


def observation() -> dict:
    vector = [0.0] * 64
    vector[60:62] = [1, 0]
    return {"schema_version": "1.0.0", "observation_layout_revision": "ai_shared_v2",
            "feature_count": 64, "feature_vector": vector,
            "normalization": {"coefficients_revision": "ai_shared_v2_norm", "legal_corridor_valid": True,
                              "legal_corridor_half_width_m": 6.0},
            "raw_inputs": {"4": 0.0},
            "sampled_tick": 0, "difficulty": "rookie", "participant_id": "ego", "style": "surge",
            "style_inputs": [1, 0], "action_decode_revision": "roadstorm.intent_action.v2"}


def intent_response(recipe) -> dict:
    telemetry = {"decode_revision": "roadstorm.intent_action.v2", "proposed": {"a": 1},
                 "ordinary_decode": {}, "safety_corrected": {}, "final_command": {},
                 "executed": {"label": "wait"}, "categories": [], "category": "none",
                 "magnitude": 0.0, "material": False, "intervened": False}
    command = {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}
    telemetry["final_command"] = dict(command)
    return {"ok": True, "observation": observation(), "reward": 0.0, "consumed_ticks": 12,
            "elapsed_ticks": 12, "reward_revision": "roadstorm.reward.m4b3_conditioned.v1",
            "terminated": False, "truncated": False, "state_digest": "x",
            "action_decode_revision": "roadstorm.intent_action.v2",
            "executed_command": command, "intent_telemetry": telemetry,
            "realized_recipe": recipe.as_dict()}


class FakeBridge:
    def __init__(self, recipe):
        self.recipe = recipe
        self.requests = []
        self.done = False

    def request(self, kind, **fields):
        self.requests.append((kind, fields))
        if kind == "reset":
            self.done = False
            return {"ok": True, "elapsed_ticks": 0, "terminated": False, "truncated": False,
                    "action_mode": "intent", "style": self.recipe.style,
                    "reward_revision": "roadstorm.reward.m4b3_conditioned.v1",
                    "realized_recipe": self.recipe.as_dict(), "observation": observation(),
                    "scenario_family": self.recipe.family, "scenario_difficulty": self.recipe.difficulty}
        response = intent_response(self.recipe)
        response["terminated"] = self.done
        return response


class FakeEnv(RaceBridgeEnv):
    def __init__(self, seed=1811):
        self.action_mode = ActionMode.INTENT
        self.episode_seed = seed
        self.style = "surge"
        self.style_inputs = [1, 0]
        self.scenario_family = ""
        self.scenario_difficulty = ""
        self.recipe = None
        self.opponent_personality = None
        self.max_episode_steps = None
        self.episode_count = 0
        self.step_count = 0
        self.last_observation = {}
        self._terminal = False
        self.bridge = FakeBridge(Curriculum(seed).recipe())

    def reset(self, *, seed=None, options=None):
        self.step_count = 0
        self._terminal = False
        self.episode_seed = seed or self.episode_seed
        response = self.bridge.request("reset", seed=self.episode_seed)
        self._realized_recipe = response["realized_recipe"]
        return self._observation(response), {"realized_recipe": self._realized_recipe,
                                             "scenario_family": self.scenario_family,
                                             "scenario_difficulty": self.scenario_difficulty}

    def step(self, action):
        self.bridge.done = True  # Fixture only: wrapper must retain actual terminal semantics.
        return super().step(action)


class CurriculumTests(unittest.TestCase):
    def test_digest_and_field_domains(self):
        self.assertEqual(len(digest_field(1811, 7, "gap")), 64)
        for index in range(100):
            row = Curriculum(1811).recipe()
            curriculum = Curriculum(1811)
            for _ in range(index):
                curriculum.advance_decisions(1)
            curriculum.reset()
            row = curriculum.recipe()
            self.assertIn(row.gap_m, range(12, 41))
            self.assertIn(row.lateral_fraction, LATERALS)
            self.assertIn(row.station_m, STATIONS)
            self.assertIn(row.personality, PERSONALITIES)

    def test_reset_replay_and_exact_stage_recipes(self):
        for stage, expected in (("A", Counter({("slower_lead", "rookie"): 2,
                                               ("faster_pursuer", "rookie"): 1,
                                               ("slower_lead", "racer"): 1})),
                                ("B", Counter({("slower_lead", "racer"): 2,
                                               ("faster_pursuer", "racer"): 1,
                                               ("off_line_recovery", "racer"): 1})),
                                ("C", Counter({("off_line_recovery", "racer"): 2,
                                               ("slower_lead", "expert"): 1,
                                               ("faster_pursuer", "racer"): 1}))):
            curriculum = Curriculum(1811)
            curriculum.advance_decisions("ABCD".index(stage) * 2048)
            rows = [curriculum.reset() for _ in range(4)]
            self.assertEqual(Counter((row.family, row.difficulty) for row in rows), expected)
            self.assertEqual([row.style for row in rows], ["surge", "surge", "switch", "switch"])
            replay = Curriculum(1811)
            replay.advance_decisions("ABCD".index(stage) * 2048)
            self.assertEqual([replay.reset() for _ in range(4)], rows)
        curriculum = Curriculum(1812)
        curriculum.advance_decisions(6144)
        rows = [curriculum.reset() for _ in range(9)]
        self.assertEqual([(row.family, row.difficulty) for row in rows], list(STAGE_D))
        self.assertEqual(Counter(row.difficulty for row in rows), Counter(expert=5, racer=3, rookie=1))
        self.assertEqual(Counter(row.family for row in rows), Counter({family: 3 for family in
                         ("slower_lead", "faster_pursuer", "off_line_recovery")}))

    def test_stage_recipes_restart_after_six_full_episodes(self):
        for seed in (1811, 1812):
            curriculum = Curriculum(seed)
            for _ in range(6):
                curriculum.reset()
                curriculum.advance_decisions(410)
            self.assertEqual(curriculum.cumulative_decisions, 2460)
            boundary = curriculum.reset()
            self.assertEqual((boundary.stage, boundary.stage_episode_index), ("B", 1))
            self.assertEqual((boundary.family, boundary.difficulty), STAGE_B[1])
            self.assertEqual(boundary.episode_index, 6)
            exact = Curriculum(seed)
            exact.advance_decisions(2050)
            first_b = exact.reset()
            self.assertEqual((first_b.stage, first_b.stage_episode_index), ("B", 0))
            self.assertEqual((first_b.family, first_b.difficulty), STAGE_B[0])

    def test_mid_episode_boundary_retains_starting_stage(self):
        for seed in (1811, 1812):
            curriculum = Curriculum(seed)
            curriculum.reset()
            for _ in range(4):
                curriculum.reset()
                curriculum.advance_decisions(410)
            curriculum.advance_decisions(403)
            crossing = curriculum.reset()
            self.assertEqual(crossing.stage, "A")
            self.assertEqual(crossing.stage_episode_index, 5)
            self.assertEqual(crossing.family, STAGE_A[1][0])
            curriculum.advance_decisions(5)
            planned = curriculum.recipe()
            self.assertEqual((planned.stage, planned.stage_episode_index), ("A", 6))
            next_recipe = curriculum.reset()
            self.assertEqual((next_recipe.stage, next_recipe.stage_episode_index), ("B", 0))
            self.assertEqual((next_recipe.family, next_recipe.difficulty), STAGE_B[0])
            self.assertEqual(next_recipe.episode_index, 6)

    def test_boundary_crossing_retains_starting_stage_and_no_decision_cut(self):
        curriculum = Curriculum(1811)
        row = curriculum.reset()
        curriculum.advance_decisions(350)
        self.assertEqual(curriculum.stage(), "A")
        self.assertEqual(curriculum.recipe().stage, "A")
        curriculum.advance_decisions(2048 - 350)
        self.assertEqual(curriculum.stage(), "B")
        self.assertEqual(curriculum.recipe().stage, "A")
        next_recipe = curriculum.reset()
        self.assertEqual((next_recipe.stage, next_recipe.stage_episode_index), ("B", 0))
        curriculum.cumulative_decisions = TRAINING_DECISIONS
        self.assertEqual(curriculum.stage(), "D")
        with self.assertRaises(CurriculumError):
            curriculum.advance_decisions(-1)

    def test_realized_histograms_and_mismatch(self):
        curriculum = Curriculum(1811)
        for _ in range(4):
            curriculum.reset()
        self.assertEqual(histogram(curriculum.realized, "style"), {"surge": 2, "switch": 2})
        row = curriculum.recipe()
        assert_realized(row, row.as_dict())
        for field, value in (("style", "switch"), ("gap_m", 99), ("station_m", 180),
                             ("style_inputs", [0, 0]), ("personality", "assertive")):
            changed = copy.deepcopy(row.as_dict())
            changed[field] = value
            if changed[field] == row.as_dict()[field]:
                changed[field] = "cautious"
            with self.assertRaises(CurriculumError, msg=field):
                assert_realized(row, changed)

    def test_malformed_nonfinite_and_raw_mode_refusal(self):
        with patch("bridge_env.BridgeProcess") as process:
            for style, values in (("surge", [0, 0]), ("surge", [1, float("nan")]),
                                  ("switch", [0.5, 0.5]), ("none", [1, 0])):
                with self.assertRaises(BridgeError):
                    RaceBridgeEnv(Path("."), "godot", action_mode="intent", style=style, style_inputs=values)
            with self.assertRaises(BridgeError):
                RaceBridgeEnv(Path("."), "godot", action_mode="other")
            with self.assertRaises(BridgeError):
                RaceBridgeEnv(Path("."), "godot", max_episode_steps=0)
            process.assert_not_called()

    def test_transport_one_intent_request_validation_and_terminal_atomicity(self):
        env = FakeEnv()
        wrapper = CurriculumTrainingEnv(env, 1811)
        _, info = wrapper.reset()
        self.assertEqual(info["realized_histograms"]["style"], {"surge": 1})
        result = wrapper.step([0, 0, 0, 0])
        calls = [kind for kind, _ in env.bridge.requests]
        self.assertEqual(calls, ["reset", "step_intent"])
        self.assertIn("proposal", result[4]["intent"])
        self.assertEqual(wrapper.episode_decisions, 1)
        with self.assertRaises(BridgeError):
            wrapper.step([0, 0, 0, 0])
        self.assertEqual([kind for kind, _ in env.bridge.requests], calls)
        response = intent_response(wrapper.current_recipe or Curriculum(1811).recipe())
        response["executed_command"]["steer"] = 0.5
        with self.assertRaises(BridgeError):
            env._validate_intent(response)
        for invalid in ([0, 0], [0, 0, 0, float("nan")], [0, 0, 0, 2]):
            fresh = FakeEnv()
            fresh.step_count = 0
            with self.assertRaises(BridgeError):
                fresh.step(invalid)
            self.assertEqual(len(fresh.bridge.requests), 0)

    def test_full_episode_wrapper_refuses_guards_and_exposes_diagnostic(self):
        with self.assertRaises(BridgeError):
            CurriculumTrainingEnv(FakeEnv(), 1811, max_episode_steps=300)
        env = FakeEnv()
        wrapper = CurriculumTrainingEnv(env, 1811)
        _, info = wrapper.reset()
        self.assertTrue(info["curriculum"]["full_episode"])
        result = wrapper.step([0, 0, 0, 0])
        self.assertTrue(result[2])
        self.assertEqual(result[4]["decision_diagnostic_threshold"], 300)
        self.assertEqual(result[4]["episode_decisions"], 1)

    def test_failed_reset_does_not_log_an_unrealized_recipe(self):
        env = FakeEnv()
        wrapper = CurriculumTrainingEnv(env, 1811)
        with patch.object(env, "reset", side_effect=BridgeError("reset refused")):
            with self.assertRaisesRegex(BridgeError, "reset refused"):
                wrapper.reset()
        self.assertEqual(wrapper.realized_recipes, [])
        self.assertEqual(wrapper.curriculum.episode_index, 0)


class CallbackTests(unittest.TestCase):
    def test_initialization_probe_never_optimizes(self):
        from ppo_pilot import run_initialization_probe
        class Optimizer:
            state = {}
        class Policy:
            optimizer = Optimizer()
            def forward(self, observation, deterministic=False):
                return torch.zeros(1, 4), None
        class Model:
            policy = Policy()
        class ProbeEnv:
            def __init__(self):
                self.resets = 0
                self.steps = 0
            def reset(self):
                self.resets += 1
                style = "surge" if (self.resets - 1) % 4 < 2 else "switch"
                inputs = [1, 0] if style == "surge" else [0, 1]
                return np.zeros(64, dtype=np.float32), {"style": style, "style_inputs": inputs}
            def step(self, action):
                self.steps += 1
                style = "surge" if (self.resets - 1) % 4 < 2 else "switch"
                inputs = [1, 0] if style == "surge" else [0, 1]
                return np.zeros(64, dtype=np.float32), 0.0, False, False, {
                    "ego_recovery_events": 0, "recovery_events": [],
                    "style": style, "style_inputs": inputs,
                    "intent": {"decode_revision": "roadstorm.intent_action.v2"}}
        env = ProbeEnv()
        result = run_initialization_probe(Model(), env)
        self.assertEqual(env.resets, 8)
        self.assertEqual(env.steps, 512)
        self.assertEqual(result["decisions"], 512)
        self.assertEqual(result["episodes_reaching_64"], 8)
        self.assertEqual(result["optimizer_state_entries_before_after"], 0)
        with self.assertRaises(ValueError):
            run_initialization_probe(Model(), env, decisions=300)

    def test_atomic_checkpoint_and_validation_seam(self):
        from ppo_pilot import CheckpointValidationCallback
        from stable_baselines3.common.callbacks import BaseCallback
        class Model:
            class Policy:
                def state_dict(self):
                    return {"weight": torch.tensor([1.0])}
            policy = Policy()
        callback = CheckpointValidationCallback(Path(tempfile.mkdtemp()),
                                                validate=lambda count, path: {"count": count}, boundaries=(1, 2, 4096))
        # Bind without running a model or optimization.
        BaseCallback._on_training_start.__get__(callback, type(callback)) if False else None
        callback.model = Model()
        callback.n_calls = 1
        callback.num_timesteps = 1
        self.assertTrue(callback._on_step())
        self.assertTrue(callback._on_step())
        self.assertEqual(len(callback.checkpoints), 1)
        callback.n_calls = 2
        callback.num_timesteps = 2
        callback._on_step()
        self.assertEqual([row["decision_steps"] for row in callback.checkpoints], [1, 2])
        self.assertTrue(all(Path(row["path"]).is_file() for row in callback.checkpoints))
        self.assertEqual(callback.validations, [])
        callback.num_timesteps = 4096
        callback._on_step()
        self.assertEqual(callback.validations, [{"decision_steps": 4096, "result": {"count": 4096}}])


if __name__ == "__main__":
    unittest.main()
