#!/usr/bin/env python3
"""Standard-library technical checks and deliberate failure proof for the score."""
from __future__ import annotations

import argparse
import copy
import json
import sys
import tempfile
from pathlib import Path

import render_music as renderer


def intentional_failure(score_path: Path, wav_path: Path, manifest_path: Path) -> int:
    failures = []
    # Each probe must be rejected for a specific reason, not merely crash.
    try:
        bad_score = renderer.load_json(score_path)
        bad_score["duration_seconds"] = 61
        renderer.validate_score(bad_score)
    except ValueError as error:
        failures.append(f"invalid duration rejected: {error}")
    measured = renderer.metrics(wav_path)
    bad_step = copy.deepcopy(measured)
    bad_step["max_boundary_step"] = renderer.BOUNDARY_STEP_LIMIT + 0.01
    if "loop sample step" in renderer.check_metrics(bad_step):
        failures.append("boundary step defect detected")
    bad_derivative = copy.deepcopy(measured)
    bad_derivative["max_boundary_derivative"] = renderer.BOUNDARY_DERIVATIVE_LIMIT + 0.01
    if "loop derivative discontinuity" in renderer.check_metrics(bad_derivative):
        failures.append("boundary derivative defect detected")
    bad_peak = copy.deepcopy(measured)
    bad_peak["peak_dbfs"] = -0.5
    if "peak exceeds -1 dBFS" in renderer.check_metrics(bad_peak):
        failures.append("peak defect detected")
    with tempfile.TemporaryDirectory(prefix="music-failure-") as temporary:
        bad_manifest_path = Path(temporary) / "manifest.json"
        bad_manifest = renderer.load_json(manifest_path)
        bad_manifest["outputs"][0]["sha256"] = "0" * 64
        bad_manifest_path.write_bytes(renderer.canonical(bad_manifest))
        try:
            renderer.verify(score_path, wav_path, bad_manifest_path)
        except ValueError as error:
            if "manifest content hash mismatch" in str(error):
                failures.append(f"manifest tampering rejected: {error}")
    passed = len(failures) == 5
    print("INTENTIONAL_FAILURE_PROOF " + json.dumps({"checks": 5, "detected": len(failures),
                                                       "failures": failures, "pass": passed}, sort_keys=True))
    print("CHECKS_TOTAL=5 CHECKS_FAILED=" + str(5 - len(failures)))
    return 0 if passed else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=("all", "intentional_failure"), default="all")
    parser.add_argument("--score", type=Path, default=Path("tools/music_lab/race_theme_score.json"))
    parser.add_argument("--wav", type=Path, default=Path("assets/audio/race_theme_candidate.wav"))
    parser.add_argument("--manifest", type=Path, default=Path("assets/audio/race_theme_manifest.json"))
    args = parser.parse_args()
    try:
        if args.case == "intentional_failure":
            return intentional_failure(args.score, args.wav, args.manifest)
        result = renderer.verify(args.score, args.wav, args.manifest)
        print(json.dumps(result, indent=2, sort_keys=True))
        print("CHECKS_TOTAL=1 CHECKS_FAILED=" + str(len(result["failures"])))
        return 0 if result["status"] == "pass" else 1
    except Exception as error:
        print(f"check_music: {error}", file=sys.stderr)
        print("CHECKS_TOTAL=1 CHECKS_FAILED=1")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
