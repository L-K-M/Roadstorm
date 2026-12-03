"""Recompute every recorded re-baseline actor output with pilot.numpy_inference.

The Godot re-baseline writes one JSON line per actor decision: the exact styled
64-feature input and the GDScript RoadstormerInference output. This script loads
the same committed actor files, recomputes the outputs in NumPy and reports the
maximum absolute error per style against the 1e-4 export-parity tolerance.
Exit 0 only when every style has samples and stays within tolerance.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

import numpy as np

import pilot

TOLERANCE = 1e-4
STYLES = ("surge", "switch")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=Path, required=True)
    parser.add_argument("--summary", type=Path, required=True, help="re-baseline summary with actor hashes")
    parser.add_argument("--actor-root", type=Path, required=True, help="directory containing styles/<style>/actor.json")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    summary = json.loads(args.summary.read_text())
    features: dict[str, list[list[float]]] = {style: [] for style in STYLES}
    actions: dict[str, list[list[float]]] = {style: [] for style in STYLES}
    with args.samples.open() as handle:
        for line in handle:
            record = json.loads(line)
            style = record["style"]
            if style not in features or len(record["features"]) != 64 or len(record["action"]) != 4:
                raise SystemExit(f"malformed parity sample for style {style!r}")
            features[style].append(record["features"])
            actions[style].append(record["action"])

    report = {"schema": "roadstorm.learning_rebaseline.parity.v1", "tolerance": TOLERANCE, "styles": {}}
    passed = True
    for style in STYLES:
        actor_path = args.actor_root / "styles" / style / "actor.json"
        actor_sha = hashlib.sha256(actor_path.read_bytes()).hexdigest()
        if actor_sha != summary["actors"][style]["actor_sha256"]:
            raise SystemExit(f"{style}: actor file differs from the evaluated actor")
        model = json.loads(actor_path.read_text())
        observations = np.asarray(features[style], dtype=np.float32)
        gdscript = np.asarray(actions[style], dtype=np.float64)
        expected_samples = int(summary["styles"][style]["parity_samples"])
        count = int(observations.shape[0]) if observations.size else 0
        if count == 0 or count != expected_samples:
            passed = False
            report["styles"][style] = {"samples": count, "expected_samples": expected_samples, "pass": False}
            continue
        reference = pilot.numpy_inference(model, observations).astype(np.float64)
        error = np.abs(reference - gdscript)
        style_pass = bool(np.isfinite(error).all() and float(error.max()) <= TOLERANCE)
        passed = passed and style_pass
        report["styles"][style] = {"samples": count, "expected_samples": expected_samples,
                                   "actor_sha256": actor_sha, "max_abs_error": float(error.max()),
                                   "mean_abs_error": float(error.mean()),
                                   "max_abs_error_per_action": [float(value) for value in error.max(axis=0)],
                                   "pass": style_pass}
    report["pass"] = passed
    args.output.write_text(json.dumps(report, indent=2, sort_keys=True, allow_nan=False) + "\n")
    print("REBASELINE_PARITY " + json.dumps(report, sort_keys=True))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
