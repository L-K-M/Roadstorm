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

HERE = Path(__file__).resolve().parent
BC_ACTOR = HERE / "artifacts" / "actor.json"


def policy() -> ppo_pilot.PilotPolicy:
    torch.manual_seed(1729)
    return ppo_pilot.PilotPolicy(spaces.Box(-1, 1, shape=(64,), dtype=np.float32),
                                 spaces.Box(-1, 1, shape=(4,), dtype=np.float32),
                                 lambda _: 3e-4)


class PpoTests(unittest.TestCase):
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
