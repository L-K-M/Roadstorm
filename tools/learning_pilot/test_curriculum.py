#!/usr/bin/env python3
"""M4B v2 curriculum and curriculum-wrapper regressions.

The wire-protocol tests run the production RaceBridgeEnv and
CurriculumTrainingEnv unchanged; only the Godot subprocess is replaced by
``ProtocolBridge``, which answers with the bridge_transport.gd response shapes.
``RealBridgeCurriculumTests`` drives the real pinned-Godot transport. No
training, probe or holdout scenario runs here.
"""
from __future__ import annotations

from collections import Counter
import copy
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from bridge_env import BridgeError, PreparedProject, RaceBridgeEnv  # noqa: E402
from curriculum import (HOLDOUT_SCENARIO_SEEDS, LATERALS, OFF_LINE_EDGE_M, PERSONALITIES, STAGE_A,  # noqa: E402
                        STAGE_B, STAGE_D, STATIONS, TRAINING_DECISIONS, TRAINING_SEEDS,
                        VALIDATION_SCENARIO_SEEDS, Curriculum, CurriculumError, assert_realized, digest_field,
                        histogram, scenario_seed_for)
from style_env import V2_REWARD_REVISION, CurriculumTrainingEnv  # noqa: E402

GODOT = os.environ.get("ROADSTORM_GODOT", "godot")
PINNED_ENGINE = "4.7.2.stable.official.ed1daf0bf"
COMPONENTS = ("progress", "clean_pass", "recovery", "off_road_decision", "no_progress", "valid_finish",
              "contact", "heavy_contact", "lane_reversal", "surge_bonus", "switch_bonus")
HALF_WIDTH = 4.0


class ProtocolBridge:
    """Stand-in for the Godot subprocess that answers with transport response shapes.

    ``episode_length`` decisions end each episode with a participant finish;
    ``recoveries_at(episode, decision)`` adds ego recovery events; ``fault``
    corrupts one step response field to exercise the production refusals.
    """

    episode_length = 64
    recoveries_at = staticmethod(lambda episode, decision: 0)
    fault = ""

    def __init__(self, project, godot, timeout=20.0) -> None:
        del project, godot, timeout
        self.requests = 0
        self.log: list[tuple[str, dict]] = []
        self.hello = {"ok": True, "protocol": "fake", "reward_revision": "roadstorm.reward.m4b2_spike.v1",
                      "observation_layout": "ai_shared_v1", "intent_reward_revision": V2_REWARD_REVISION}
        self.episode = -1
        self.decision = 0
        self.events: list[dict] = []
        self.style = "surge"
        self.difficulty = "rookie"

    def _observation(self) -> dict:
        inputs = [1, 0] if self.style == "surge" else [0, 1]
        vector = [0.0] * 64
        vector[60:62] = inputs
        return {"schema_version": "1.0.0", "observation_layout_revision": "ai_shared_v2", "feature_count": 64,
                "feature_vector": vector, "sampled_tick": self.decision * 12, "difficulty": self.difficulty,
                "participant_id": "ego", "style": self.style, "style_inputs": inputs,
                "action_decode_revision": "roadstorm.intent_action.v2", "raw_inputs": {"4": 0.0},
                "normalization": {"coefficients_revision": "ai_shared_v2_norm", "legal_corridor_valid": True,
                                  "legal_corridor_half_width_m": HALF_WIDTH}}

    def _details(self, components: dict) -> dict:
        return {"revision": V2_REWARD_REVISION, "components": components, "total": math.fsum(components.values()),
                "unavailable": ["contact", "heavy_contact", "lane_reversal"], "episode_id": self.episode_id}

    @property
    def episode_id(self) -> str:
        return f"fake-run/episode-{self.episode}"

    def request(self, kind: str, **fields) -> dict:
        self.requests += 1
        self.log.append((kind, fields))
        if kind == "reset":
            return self._reset(fields)
        if kind == "step_intent":
            return self._step(fields)
        raise AssertionError(kind)

    def _reset(self, fields: dict) -> dict:
        self.episode += 1
        self.decision = 0
        self.events = []
        self.style = fields["style"]
        self.difficulty = fields["scenario_difficulty"]
        recipe = fields["recipe"]
        off_line = recipe["family"] == "off_line_recovery"
        edge = recipe.get("off_corridor_edge_m", OFF_LINE_EDGE_M) if off_line else None
        lateral = (math.copysign(HALF_WIDTH + OFF_LINE_EDGE_M, edge) if off_line
                   else recipe["lateral_fraction"] * HALF_WIDTH)
        realized = {"seed": fields["seed"], "scenario_seed": fields["seed"], "family": recipe["family"],
                    "difficulty": recipe["difficulty"], "personality": recipe["personality_id"],
                    "style": fields["style"], "style_inputs": fields["style_inputs"],
                    "gap_m": float(recipe["gap_m"]), "lateral_fraction": lateral / HALF_WIDTH,
                    "station_m": float(recipe["station_m"]),
                    "placement": "off_corridor_edge" if off_line else "corridor_fraction",
                    "off_corridor_edge_m": edge, "legal_half_width_m": HALF_WIDTH, "ego_lateral_m": lateral}
        return {"ok": True, "observation": self._observation(), "elapsed_ticks": 0, "terminated": False,
                "truncated": False, "state_digest": f"reset-{self.episode}", "scenario_family": recipe["family"],
                "scenario_difficulty": recipe["difficulty"], "action_mode": "intent", "style": fields["style"],
                "style_inputs": fields["style_inputs"], "reward_revision": V2_REWARD_REVISION,
                "realized_recipe": realized, "episode_id": self.episode_id, "reward": 0.0,
                "reward_details": self._details({name: 0.0 for name in COMPONENTS}), "recovery_events": []}

    def _step(self, fields: dict) -> dict:
        del fields
        self.decision += 1
        new = int(self.recoveries_at(self.episode, self.decision))
        for _ in range(new):
            self.events.append({"episode_id": self.episode_id, "participant_id": "ego",
                                "recovery_count": len(self.events) + 1, "tick": self.decision * 12, "lap_index": 0,
                                "station_m": 150.0 + 100.0 * len(self.events), "route_bin": 1 + len(self.events),
                                "course_revision": "course-v2", "difficulty": self.difficulty})
        components = {name: 0.0 for name in COMPONENTS}
        components["progress"] = 0.1
        components["recovery"] = -5.0 * new
        finished = self.decision >= self.episode_length
        if finished:
            components["valid_finish"] = 2.0
        details = self._details(components)
        reward = details["total"]
        if self.fault == "revision":
            details["revision"] = "roadstorm.reward.m4b2_spike.v1"
        elif self.fault == "unknown":
            details["components"]["mystery_bonus"] = 0.0
        elif self.fault == "missing":
            del details["components"]["lane_reversal"]
        elif self.fault == "nonfinite":
            details["components"]["progress"] = float("nan")
        elif self.fault == "sum":
            details["components"]["progress"] += 0.25
        command = {"steer": 0.0, "throttle": 0.5, "brake": 0.0, "handbrake": 0.0}
        telemetry = {"decode_revision": "roadstorm.intent_action.v2", "proposed": {}, "ordinary_decode": {},
                     "safety_corrected": {}, "final_command": dict(command), "executed": {"label": "follow"},
                     "categories": [], "category": "none", "magnitude": 0.0, "material": False, "intervened": False}
        return {"ok": True, "observation": self._observation(), "reward": reward, "reward_revision": V2_REWARD_REVISION,
                "reward_details": details, "consumed_ticks": 12, "elapsed_ticks": self.decision * 12,
                "terminated": finished, "truncated": False,
                "termination_reason": "participant_finished" if finished else "",
                "participant_finished": finished, "state_digest": f"{self.episode}-{self.decision}",
                "action_decode_revision": "roadstorm.intent_action.v2", "executed_command": command,
                "intent_telemetry": telemetry, "recovery_events": list(self.events)}

    def close(self) -> None:
        pass


def protocol_env(seed: int = 1811, **settings) -> CurriculumTrainingEnv:
    """Production RaceBridgeEnv + CurriculumTrainingEnv over ProtocolBridge."""
    ProtocolBridge.episode_length = settings.get("episode_length", 64)
    ProtocolBridge.recoveries_at = staticmethod(settings.get("recoveries_at", lambda episode, decision: 0))
    ProtocolBridge.fault = settings.get("fault", "")
    with patch("bridge_env.BridgeProcess", ProtocolBridge):
        raw = RaceBridgeEnv(Path("unused"), "godot", seed=seed, action_mode="intent", style="surge", style_inputs=[1, 0])
    return CurriculumTrainingEnv(raw, seed)


def bridge_realized(recipe) -> dict:
    """The realized-recipe shape bridge_transport.gd returns for a recipe."""
    off_line = recipe.family == "off_line_recovery"
    lateral = HALF_WIDTH + OFF_LINE_EDGE_M if off_line else recipe.lateral_fraction * HALF_WIDTH
    return {"seed": recipe.scenario_seed, "scenario_seed": recipe.scenario_seed, "family": recipe.family,
            "difficulty": recipe.difficulty, "personality": recipe.personality_id, "style": recipe.style,
            "style_inputs": list(recipe.style_inputs), "gap_m": float(recipe.gap_m),
            "lateral_fraction": lateral / HALF_WIDTH, "station_m": float(recipe.station_m),
            "placement": "off_corridor_edge" if off_line else "corridor_fraction",
            "off_corridor_edge_m": OFF_LINE_EDGE_M if off_line else None,
            "legal_half_width_m": HALF_WIDTH, "ego_lateral_m": lateral}


class CurriculumTests(unittest.TestCase):
    def test_digest_and_field_domains(self):
        self.assertEqual(len(digest_field(1811, 7, "gap")), 64)
        for index in range(100):
            curriculum = Curriculum(1811)
            for _ in range(index):
                curriculum.advance_decisions(1)
            curriculum.reset()
            row = curriculum.recipe()
            self.assertIn(row.gap_m, range(12, 41))
            self.assertIn(row.lateral_fraction, LATERALS)
            self.assertIn(row.station_m, STATIONS)
            self.assertIn(row.personality, PERSONALITIES)

    def test_scenario_seed_is_a_committed_training_seed_never_the_ppo_seed(self):
        """I5: the reset seed comes from 1101/1707/5505 by the section 8 digest."""
        for run_seed in (1811, 1812):
            curriculum = Curriculum(run_seed)
            recipes = [curriculum.reset() for _ in range(300)]
            self.assertEqual(set(Counter(recipe.scenario_seed for recipe in recipes)), set(TRAINING_SEEDS))
            self.assertTrue(all(recipe.seed == run_seed for recipe in recipes))
            for recipe in recipes:
                expected = TRAINING_SEEDS[int(digest_field(run_seed, recipe.episode_index, "scenario_seed")[:8], 16) % 3]
                self.assertEqual(recipe.scenario_seed, expected)
                self.assertEqual(recipe.as_dict()["scenario_seed"], expected)
        with self.assertRaisesRegex(CurriculumError, "unknown training seed"):
            scenario_seed_for(1101, 0)

    def test_seed_leakage_is_refused(self):
        recipe = Curriculum(1811).reset()
        for leaked in (1808, 1909, 4404, 9907, 10869):
            self.assertIn(leaked, VALIDATION_SCENARIO_SEEDS | HOLDOUT_SCENARIO_SEEDS)
            changed = copy.deepcopy(bridge_realized(recipe))
            changed["seed"] = changed["scenario_seed"] = leaked
            forged = type(recipe)(**{**recipe.__dict__, "scenario_seed": leaked})
            with self.assertRaisesRegex(CurriculumError, "leak"):
                assert_realized(forged, changed)
        ppo_seed = bridge_realized(recipe)
        ppo_seed["seed"] = 1811
        with self.assertRaisesRegex(CurriculumError, "reset seed"):
            assert_realized(recipe, ppo_seed)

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

    def test_off_line_recipes_request_the_edge_placement_only_for_that_family(self):
        curriculum = Curriculum(1811)
        curriculum.advance_decisions(4096)
        for recipe in (curriculum.reset() for _ in range(8)):
            data = recipe.as_dict()
            if recipe.family == "off_line_recovery":
                self.assertEqual((data["placement"], data["off_corridor_edge_m"]), ("off_corridor_edge", OFF_LINE_EDGE_M))
            else:
                self.assertEqual(data["placement"], "corridor_fraction")
                self.assertNotIn("off_corridor_edge_m", data)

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

    def test_realized_recipe_in_bridge_shape_and_each_mismatch(self):
        curriculum = Curriculum(1811)
        curriculum.advance_decisions(2048)
        recipes = [curriculum.reset() for _ in range(4)]
        for recipe in recipes:
            assert_realized(recipe, bridge_realized(recipe))
        in_corridor, off_line = recipes[0], recipes[3]
        self.assertEqual(off_line.family, "off_line_recovery")
        jitter = bridge_realized(in_corridor)
        jitter["lateral_fraction"] += 4e-7
        assert_realized(in_corridor, jitter)
        mutations = [("style", "switch"), ("gap_m", 99.0), ("station_m", 1.0), ("style_inputs", [0, 0]),
                     ("personality", (in_corridor.personality_id + 1) % 3), ("family", "faster_pursuer"),
                     ("difficulty", "expert"), ("lateral_fraction", 1.25), ("placement", "off_corridor_edge"),
                     ("seed", 1707 if in_corridor.scenario_seed != 1707 else 1101)]
        for field, value in mutations:
            changed = bridge_realized(in_corridor)
            changed[field] = value
            with self.subTest(field=field), self.assertRaises(CurriculumError):
                assert_realized(in_corridor, changed)
        for field, value in (("placement", "corridor_fraction"), ("off_corridor_edge_m", 0.4),
                             ("off_corridor_edge_m", None)):
            changed = bridge_realized(off_line)
            changed[field] = value
            with self.subTest(off_line=field), self.assertRaises(CurriculumError):
                assert_realized(off_line, changed)

    def test_histograms(self):
        curriculum = Curriculum(1811)
        for _ in range(4):
            curriculum.reset()
        self.assertEqual(histogram(curriculum.realized, "style"), {"surge": 2, "switch": 2})


class ProtocolWrapperTests(unittest.TestCase):
    """Production RaceBridgeEnv/CurriculumTrainingEnv over the transport response shapes."""

    def test_reset_forwards_the_scenario_seed_and_recipe(self):
        env = protocol_env(1812)
        _, info = env.reset()
        kind, fields = env.unwrapped.bridge.log[-1]
        recipe = info["curriculum"]
        self.assertEqual(kind, "reset")
        self.assertIn(fields["seed"], TRAINING_SEEDS)
        self.assertEqual(fields["seed"], recipe["scenario_seed"])
        self.assertEqual(fields["recipe"]["scenario_seed"], fields["seed"])
        self.assertEqual(fields["recipe"]["seed"], 1812)
        self.assertEqual(info["realized_recipe"]["seed"], fields["seed"])
        self.assertEqual(env.episode_records[-1]["recipe"]["scenario_seed"], fields["seed"])

    def test_exact_budget_terminal_episode_yields_inert_placeholder(self):
        env = protocol_env(1811, episode_length=64)
        observation, _ = env.reset()
        terminal = None
        for _ in range(TRAINING_DECISIONS):
            observation, _, terminated, truncated, _ = env.step(np.zeros(4, dtype=np.float32))
            if terminated or truncated:
                terminal = observation
                if env.curriculum.cumulative_decisions < TRAINING_DECISIONS:
                    observation, _ = env.reset()
        self.assertEqual(env.curriculum.cumulative_decisions, TRAINING_DECISIONS)
        requests = env.unwrapped.bridge.requests
        placeholder, info = env.reset()
        self.assertTrue(info["placeholder_observation"])
        np.testing.assert_array_equal(placeholder, terminal)
        self.assertEqual(env.unwrapped.bridge.requests, requests)
        self.assertEqual(len(env.realized_recipes), TRAINING_DECISIONS // 64)
        with self.assertRaisesRegex(CurriculumError, "placeholder"):
            env.step(np.zeros(4, dtype=np.float32))

    def test_reset_at_cap_mid_episode_still_refuses(self):
        env = protocol_env(1811, episode_length=10000)
        env.reset()
        env.curriculum.cumulative_decisions = TRAINING_DECISIONS
        with self.assertRaisesRegex(CurriculumError, "cap reached"):
            env.reset()

    def test_active_record_carries_live_recoveries(self):
        env = protocol_env(1811, episode_length=100, recoveries_at=lambda episode, decision: 1)
        env.reset()
        for _ in range(11):
            env.step(np.zeros(4, dtype=np.float32))
        self.assertEqual(env.completed_episode_records, [])
        self.assertEqual(env.active_episode_record["recoveries"], 11)
        self.assertEqual(len(env.active_episode_record["recovery_events"]), 11)

    def test_reward_contract_refusals_through_the_transport_boundary(self):
        for fault, pattern in (("revision", "revision"), ("unknown", "unknown reward components"),
                               ("missing", "missing reward components"), ("nonfinite", "nonfinite"),
                               ("sum", "sum")):
            env = protocol_env(1811, fault=fault)
            env.reset()
            with self.subTest(fault=fault), self.assertRaisesRegex(BridgeError, pattern):
                env.step(np.zeros(4, dtype=np.float32))
            self.assertTrue(env.episode_records[-1]["immediate_flags"]["worker_failure"])

    def test_wrapper_requires_the_v2_reward_revision_itself(self):
        env = protocol_env(1811)
        env.reset()
        original = RaceBridgeEnv.step

        def downgraded(self, action):
            result = original(self, action)
            result[4]["reward_details"] = dict(result[4]["reward_details"], revision="roadstorm.reward.m4b2_spike.v1")
            return result
        with patch.object(RaceBridgeEnv, "step", downgraded), \
                self.assertRaisesRegex(BridgeError, "reward revision mismatch"):
            env.step(np.zeros(4, dtype=np.float32))

    def test_failed_reset_does_not_log_an_unrealized_recipe(self):
        env = protocol_env(1811)
        with patch.object(env.unwrapped, "reset", side_effect=BridgeError("reset refused")):
            with self.assertRaisesRegex(BridgeError, "reset refused"):
                env.reset()
        self.assertEqual(env.realized_recipes, [])
        self.assertEqual(env.curriculum.episode_index, 0)


def pinned_godot() -> bool:
    executable = shutil.which(GODOT) or (GODOT if os.access(GODOT, os.X_OK) else None)
    if not executable:
        return False
    completed = subprocess.run([executable, "--version"], text=True, capture_output=True)
    return completed.stdout.strip() == PINNED_ENGINE


@unittest.skipUnless(pinned_godot(), f"pinned Godot {PINNED_ENGINE} unavailable (set ROADSTORM_GODOT)")
class RealBridgeCurriculumTests(unittest.TestCase):
    """Real pinned-Godot transport: both one-hots, scenario seeds and the off-line placement."""

    def test_real_resets_both_styles_scenario_seed_and_off_line_placement(self):
        import ppo_pilot
        import torch
        work = HERE.parents[1] / "work"
        work.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="curriculum-real-bridge-", dir=work) as temporary:
            prepared = PreparedProject(Path(temporary), GODOT)
            env = None
            try:
                raw = RaceBridgeEnv(prepared.project, GODOT, seed=1811, action_mode="intent",
                                    style="surge", style_inputs=[1, 0])
                env = CurriculumTrainingEnv(raw, 1811)
                torch.manual_seed(1811)
                model = ppo_pilot.make_ppo(env, seed=1811, learning_rate=3e-4)
                ppo_pilot.transfer_bc_actor(model.policy, HERE / "artifacts" / "actor.json",
                                            expected_sha256=ppo_pilot.TRANSFER_BC_ACTOR_SHA256)
                seen = []
                # Stage B's fourth recipe is off_line_recovery; four resets give both one-hots.
                env.curriculum.advance_decisions(2048)
                for _ in range(4):
                    observation, info = env.reset()
                    recipe = info["curriculum"]
                    realized = info["realized_recipe"]
                    expected = [1, 0] if recipe["style"] == "surge" else [0, 1]
                    self.assertEqual(np.asarray(observation)[60:62].tolist(), expected)
                    self.assertEqual(realized["seed"], recipe["scenario_seed"])
                    self.assertIn(realized["seed"], TRAINING_SEEDS)
                    if recipe["family"] == "off_line_recovery":
                        self.assertEqual(realized["placement"], "off_corridor_edge")
                        self.assertAlmostEqual(abs(realized["off_corridor_edge_m"]), OFF_LINE_EDGE_M, delta=1e-6)
                    action = ppo_pilot.policy_action(model.policy, observation)
                    _, reward, _, _, step_info = env.step(action)
                    self.assertEqual(step_info["reward_details"]["revision"], V2_REWARD_REVISION)
                    self.assertTrue(math.isfinite(reward))
                    seen.append((recipe["style"], recipe["family"]))
                self.assertEqual({style for style, _ in seen}, {"surge", "switch"})
                self.assertIn("off_line_recovery", {family for _, family in seen})
                self.assertEqual(len(model.policy.optimizer.state), 0)
            finally:
                if env is not None:
                    env.close()
                prepared.close()


if __name__ == "__main__":
    unittest.main(verbosity=2)
