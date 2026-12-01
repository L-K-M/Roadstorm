#!/usr/bin/env python3
"""Standard-library acceptance tests plus deterministic export parity checks."""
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

import pilot

ROOT = Path(__file__).resolve().parents[2]
CORPUS = ROOT / "tools/demonstration_lab/classic_demonstrations.jsonl"


class PilotTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.rows, cls.meta, cls.digest = pilot.load_corpus(CORPUS)
        cls.train, cls.validation = pilot.deterministic_split(cls.rows)

    def test_committed_corpus_and_shapes(self) -> None:
        self.assertEqual(len(self.rows), 24300)
        self.assertLess(CORPUS.stat().st_size, 100_000_000)
        self.assertEqual(self.meta["transitions"], len(self.rows))
        self.assertTrue(all(len(row["observation"]["feature_vector"]) == 64 for row in self.rows))
        self.assertTrue(all(len(row["action"]) == 4 for row in self.rows))

    def test_split_is_deterministic_grouped_and_complete(self) -> None:
        self.assertEqual((self.train, self.validation), pilot.deterministic_split(self.rows))
        self.assertEqual(set(self.train) | set(self.validation), set(range(len(self.rows))))
        self.assertFalse(set(self.train) & set(self.validation))
        key = lambda i: self.rows[i]["scenario_seed"]
        self.assertFalse({key(i) for i in self.train} & {key(i) for i in self.validation})
        self.assertEqual((len(self.train), len(self.validation)), (18900, 5400))
        self.assertEqual((len({key(i) for i in self.train}), len({key(i) for i in self.validation})), (7, 2))

    def test_omitted_scenario_identity_fields_are_refused(self) -> None:
        for field in ("scenario_id", "scenario_family"):
            row = copy.deepcopy(self.rows[0])
            row.pop(field)
            with self.assertRaisesRegex(pilot.CorpusError, "missing required fields"):
                pilot.validate_record(row)

    def test_export_uses_bridge_action_names(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            model = pilot.export_actor(pilot.Actor(), Path(temporary) / "actor.json")
        self.assertEqual(model["action"]["order"], ["steer", "throttle", "brake", "handbrake"])

    def test_schema_refuses_bad_shapes_values_and_constants(self) -> None:
        for field, value in (("schema", "wrong"), ("tick", -1), ("terminated", 1)):
            row = copy.deepcopy(self.rows[0])
            row[field] = value
            with self.assertRaises(pilot.CorpusError):
                pilot.validate_record(row)
        for bad_action in ([1.0] * 3, [1.0, 1.0, 1.0, float("nan")], [0, 0, 0, 2]):
            row = copy.deepcopy(self.rows[0])
            row["action"] = bad_action
            with self.assertRaises(pilot.CorpusError):
                pilot.validate_record(row)
        row = copy.deepcopy(self.rows[0])
        row["observation"]["feature_vector"] = [0.0] * 63
        with self.assertRaises(pilot.CorpusError):
            pilot.validate_record(row)

    def test_exported_actor_round_trip_and_checksum(self) -> None:
        artifacts = Path(__file__).with_name("artifacts")
        if not (artifacts / "actor.json").exists():
            self.skipTest("Run the pilot first")
        model = json.loads((artifacts / "actor.json").read_text())
        self.assertEqual(model["architecture"]["parameter_count"], 3268)
        rng = np.random.default_rng(99)
        observations = rng.uniform(-1, 1, (10000, 64)).astype(np.float32)
        exported = pilot.numpy_inference(model, observations)
        actor = pilot.Actor()
        actor.load_state_dict({item["name"]: torch.tensor(item["values"]).reshape(item["shape"]) for item in model["tensors"]})
        actor.eval()
        with torch.no_grad():
            reference = actor(torch.from_numpy(observations)).clamp(-1, 1).numpy()
        error = float(np.max(np.abs(reference - exported)))
        self.assertLessEqual(error, 1e-4)
        self.assertTrue(np.isfinite(exported).all())
        model["tensors"][0]["values"][0] += 1
        with self.assertRaisesRegex(ValueError, "checksum"):
            pilot.numpy_inference(model, observations)

    def test_summary_and_model_card_hashes(self) -> None:
        artifacts = Path(__file__).with_name("artifacts")
        if not (artifacts / "summary.json").exists():
            self.skipTest("Run the pilot first")
        summary = json.loads((artifacts / "summary.json").read_text())
        card = json.loads((artifacts / "model_card.json").read_text())
        for name, digest in summary["artifact_hashes"].items():
            self.assertEqual(pilot.sha256(artifacts / name), digest)
        self.assertEqual(card["model_sha256"], summary["artifact_hashes"]["actor.json"])
        self.assertEqual(summary["training"]["epochs_completed"], 300)
        self.assertEqual(summary["training"]["optimizer_steps"], 88800)
        self.assertEqual(summary["corpus"]["transitions"], len(self.rows))
        self.assertEqual(summary["corpus"]["sha256"], self.digest)
        self.assertFalse(summary["corpus"]["below_20000_requirement"])

    def test_deliberate_failure_probe(self) -> None:
        result = subprocess.run([sys.executable, str(Path(__file__).with_name("failure_probe.py"))],
                                text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("BC_CORPUS_REFUSED", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
