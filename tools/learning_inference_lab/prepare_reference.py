#!/usr/bin/env python3
"""Build the held-out NumPy reference used by the GDScript parity laboratory."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/learning_pilot"))

import pilot  # noqa: E402


TOLERANCE = 1.0e-4
EXPECTED_CASES = 10_800


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--actor", type=Path, required=True)
    parser.add_argument("--corpus", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--metadata", type=Path, required=True)
    args = parser.parse_args()

    model = json.loads(args.actor.read_text())
    rows, corpus_meta, corpus_digest = pilot.load_corpus(args.corpus)
    _, validation = pilot.deterministic_split(rows)
    observations = np.asarray(
        [
            value
            for index in validation
            for value in (
                rows[index]["observation"]["feature_vector"],
                rows[index]["next_observation"]["feature_vector"],
            )
        ],
        dtype=np.float32,
    )
    if observations.shape != (EXPECTED_CASES, pilot.FEATURES):
        raise ValueError(f"unexpected held-out observation shape: {observations.shape}")
    expected = pilot.numpy_inference(model, observations)
    if expected.shape != (EXPECTED_CASES, pilot.ACTIONS) or not np.isfinite(expected).all():
        raise ValueError("NumPy reference must contain 10,800 finite four-action rows")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w") as stream:
        for observation, action in zip(observations, expected, strict=True):
            stream.write(
                json.dumps(
                    {"observation": observation.tolist(), "expected": action.tolist()},
                    separators=(",", ":"),
                    allow_nan=False,
                )
                + "\n"
            )
    metadata = {
        "schema": "roadstorm.learning_inference_lab.reference.v1",
        "actor_sha256": sha256(args.actor),
        "corpus_sha256": corpus_digest,
        "corpus_transitions": corpus_meta["transitions"],
        "corpus_split": "deterministic_validation_seeds",
        "validation_transitions": len(validation),
        "cases": EXPECTED_CASES,
        "features": pilot.FEATURES,
        "actions": pilot.ACTIONS,
        "action_order": pilot.ACTION_NAMES,
        "tolerance": TOLERANCE,
        "reference_sha256": sha256(args.output),
        "reference_implementation": "tools/learning_pilot/pilot.py:numpy_inference",
    }
    args.metadata.write_text(json.dumps(metadata, indent=2, sort_keys=True, allow_nan=False) + "\n")
    print(
        "REFERENCE_READY "
        + json.dumps(
            {
                "cases": metadata["cases"],
                "validation_transitions": metadata["validation_transitions"],
                "tolerance": metadata["tolerance"],
                "actor_sha256": metadata["actor_sha256"],
                "corpus_sha256": metadata["corpus_sha256"],
                "reference_sha256": metadata["reference_sha256"],
            },
            sort_keys=True,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
