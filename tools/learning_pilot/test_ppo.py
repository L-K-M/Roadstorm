#!/usr/bin/env python3
"""Focused PPO transfer, distribution and export tests; no Godot process required."""
from __future__ import annotations

import copy
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np
import torch
from gymnasium import spaces

import pilot
import ppo_pilot
from bridge_env import REWARD_REVISION, BridgeError, RaceBridgeEnv

HERE = Path(__file__).resolve().parent
BC_ACTOR = HERE / "artifacts" / "actor.json"


def policy() -> ppo_pilot.PilotPolicy:
    torch.manual_seed(1729)
    return ppo_pilot.PilotPolicy(spaces.Box(-1, 1, shape=(64,), dtype=np.float32),
                                 spaces.Box(-1, 1, shape=(4,), dtype=np.float32),
                                 lambda _: 3e-4)


class FakeBridge:
    def __init__(self, finish_at=130):
        self.finish_at = finish_at
        self.steps = 0

    def request(self, kind, **fields):
        if kind == "reset":
            self.steps = 0
        elif kind == "step":
            self.steps += 1
        else:
            raise AssertionError(kind)
        finished = self.steps >= self.finish_at
        return {"consumed_ticks": 12, "reward": 0.0, "reward_revision": REWARD_REVISION,
                "terminated": finished, "truncated": False, "elapsed_ticks": self.steps * 12,
                "termination_reason": "participant_finished" if finished else "",
                "participant_finished": finished, "state_digest": str(self.steps),
                "scenario_family": "faster_pursuer", "scenario_difficulty": "expert",
                "observation": {"schema_version": "1.0.0", "observation_layout_revision": "ai_shared_v1",
                                "feature_count": 64, "feature_vector": [self.steps / 130.0] * 64,
                                "sampled_tick": self.steps * 12, "participant_id": "fixture",
                                "normalization": {"coefficients_revision": "ai_shared_v1_norm"},
                                "difficulty": "expert"},
                "reward_details": {"components": {}}}

    def close(self):
        pass


def fixture_env(finish_at=130, guard=None):
    env = RaceBridgeEnv.__new__(RaceBridgeEnv)
    import gymnasium as gym
    gym.Env.__init__(env)
    env.observation_space = spaces.Box(-1.0, 1.0, shape=(64,), dtype=np.float32)
    env.action_space = spaces.Box(-1.0, 1.0, shape=(4,), dtype=np.float32)
    env.bridge = FakeBridge(finish_at)
    env.episode_seed = 7
    env.max_episode_steps = guard
    env.episode_count = 0
    env.style = "none"
    env.style_inputs = None
    env.scenario_family = "faster_pursuer"
    env.scenario_difficulty = "expert"
    env.step_count = 0
    env.elapsed_seconds = 0.0
    env.last_observation = {}
    return env


class PpoTests(unittest.TestCase):
    def test_short_deliberate_guard_truncates_with_actual_terminal_observation(self) -> None:
        env = fixture_env(guard=3)
        env.reset(seed=7)
        for index in range(3):
            observation, _, terminated, truncated, _ = env.step([0, 1, -1, -1])
            self.assertFalse(terminated)
            self.assertEqual(truncated, index == 2)
            self.assertAlmostEqual(float(observation[0]), (index + 1) / 130.0)
        with self.assertRaisesRegex(BridgeError, "time limit"):
            env.step([0, 1, -1, -1])

    def test_default_full_finish_exceeds_old_hundred_decision_horizon(self) -> None:
        env = fixture_env()
        env.reset(seed=7)
        for _index in range(130):
            observation, _, terminated, truncated, info = env.step([0, 1, -1, -1])
            self.assertFalse(truncated)
        self.assertTrue(terminated)
        self.assertTrue(info["participant_finished"])
        self.assertEqual(float(observation[0]), 1.0)
        self.assertIsNone(env.max_episode_steps)

    def test_transfer_preserves_actor_and_fresh_critic_optimizer(self) -> None:
        actor = policy()
        critic = {name: value.clone() for name, value in actor.critic.state_dict().items()}
        record = ppo_pilot.transfer_bc_actor(actor, BC_ACTOR)
        self.assertEqual(record["parameter_count"], 3268)
        self.assertTrue(record["critic_newly_initialized"])
        self.assertEqual(len(actor.optimizer.state), 0)
        for name, value in actor.critic.state_dict().items():
            self.assertTrue(torch.equal(value, critic[name]))
        with torch.no_grad():
            actions, values, log_prob = actor(torch.zeros(3, 64))
        self.assertEqual(actions.shape, (3, 4))
        self.assertEqual(values.shape, (3, 1))
        self.assertEqual(log_prob.shape, (3,))
        self.assertTrue(torch.all(torch.abs(actions) <= 1))

    def test_transfer_rejects_shape_and_checksum_corruption(self) -> None:
        original = json.loads(BC_ACTOR.read_text())
        bad = copy.deepcopy(original)
        bad["tensors"][0]["shape"][1] -= 1
        bad["tensors"][0]["values"].pop()
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "actor.json"
            path.write_text(json.dumps(bad))
            with self.assertRaisesRegex(ppo_pilot.TransferError, "shape mismatch"):
                ppo_pilot.transfer_bc_actor(policy(), path)
            bad = copy.deepcopy(original)
            bad["tensors"][0]["values"][0] += 1
            path.write_text(json.dumps(bad))
            with self.assertRaisesRegex(ppo_pilot.TransferError, "checksum"):
                ppo_pilot.transfer_bc_actor(policy(), path)

    def test_export_deterministic_mean_matches_numpy(self) -> None:
        actor = policy()
        ppo_pilot.transfer_bc_actor(actor, BC_ACTOR)
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "actor.json"
            model = ppo_pilot.export_ppo_actor(actor, path)
            observations = np.random.default_rng(7).uniform(-1, 1, (10000, 64)).astype(np.float32)
            with torch.no_grad():
                reference = actor._distribution(torch.from_numpy(observations)).mode().numpy()
            error = float(np.max(np.abs(reference - pilot.numpy_inference(model, observations))))
        self.assertLessEqual(error, 1e-4)
        self.assertEqual(model["schema"], ppo_pilot.PPO_MODEL_SCHEMA)
        self.assertEqual(model["action"]["postprocessing"], "tanh(linear_output)")
        self.assertFalse(model["distribution"]["exported_log_std"])

    def test_deliberate_ppo_probe(self) -> None:
        result = subprocess.run([sys.executable, str(HERE / "failure_probe_ppo.py")],
                                text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("PPO_TRANSFER_REFUSED", result.stdout)
        self.assertIn("rc=75", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
