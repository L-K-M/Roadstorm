#!/usr/bin/env python3
"""Frozen-source integration checks for the bounded RaceReplay CLI.

Run by run_validation.sh. Uses only the standard library and never mutates the
source checkout. Every capture/restore is a separate pinned-Godot process.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

MAX_BYTES = 1048576
RESULT_PREFIX = "RACE_REPLAY_CLI_RESULT "


def canonical_value(value):
    # RaceReplay.content_digest normalizes integral floats to integers and uses
    # Godot's sorted compact JSON representation as the canonical boundary.
    if isinstance(value, float) and value.is_integer():
        return int(value)
    if isinstance(value, list):
        return [canonical_value(item) for item in value]
    if isinstance(value, dict):
        return {key: canonical_value(item) for key, item in value.items()}
    return value


def canonical_digest(value):
    body = canonical_value(value)
    if isinstance(body, dict):
        body = dict(body)
        body.pop("sha256", None)
    encoded = json.dumps(body, sort_keys=True, ensure_ascii=False,
                         separators=(",", ":"), allow_nan=False).encode()
    return hashlib.sha256(encoded).hexdigest()


def reseal(record):
    record["sha256"] = canonical_digest(record)
    return record


def write_json(path, value):
    path.write_text(json.dumps(value, sort_keys=True, indent=2,
                               ensure_ascii=False, allow_nan=False) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", required=True)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--output", required=True)
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args()
    project = Path(args.project)
    output = Path(args.output)
    output.mkdir(parents=True, exist_ok=True)
    checks = []
    commands = []
    negative_cases = 0

    def check(name, condition, detail=""):
        checks.append({"name": name, "pass": bool(condition), "detail": detail})
        print(("PASS " if condition else "FAIL ") + name + (" " + detail if detail else ""))

    def run(label, arguments, expected, timeout=None, environment=None):
        command = ["timeout", "-k", "5", str(timeout or args.timeout), args.godot,
                   "--headless", "--fixed-fps", "60", "--path", str(project),
                   "--script", "res://tools/race_replay_cli/race_replay_cli.gd", "--"] + arguments
        commands.append(" ".join(command))
        started = time.monotonic()
        completed = subprocess.run(command, stdin=subprocess.DEVNULL,
                                   capture_output=True, text=True, timeout=(timeout or args.timeout) + 10,
                                   env=environment or os.environ.copy())
        elapsed = time.monotonic() - started
        (output / (label + ".log")).write_text(completed.stdout + completed.stderr)
        payloads = []
        for line in completed.stdout.splitlines():
            if line.startswith(RESULT_PREFIX):
                payloads.append(json.loads(line[len(RESULT_PREFIX):]))
        check(label + "_exit", completed.returncode == expected,
              "expected=%s actual=%s" % (expected, completed.returncode))
        check(label + "_engine_clean", "SCRIPT ERROR" not in completed.stderr and
              "Parse Error" not in completed.stderr and "ERROR:" not in completed.stdout)
        if payloads:
            check(label + "_code", payloads[-1].get("code") == expected,
                  "code=%s" % payloads[-1].get("code"))
            return completed, payloads[-1]
        if expected == 124:
            # GNU timeout deliberately kills the process before a JSON result.
            check(label + "_code", True, "terminated by timeout before result")
        else:
            check(label + "_code", False, "missing machine-readable result")
        return completed, {}

    capture_a = output / "capture-a.replay.json"
    capture_b = output / "capture-b.replay.json"
    _, capture_result = run("capture-a", ["capture", "--replay-output", str(capture_a)], 0)
    run("capture-b", ["capture", "--replay-output=" + str(capture_b)], 0)
    if capture_a.exists() and capture_b.exists():
        first = capture_a.read_bytes()
        check("repeated_capture_byte_identical", first == capture_b.read_bytes(),
              "sha256=" + hashlib.sha256(first).hexdigest())
        check("capture_size_bound", len(first) <= MAX_BYTES, "bytes=%d" % len(first))
    else:
        check("repeated_capture_byte_identical", False, "capture output missing")
    verify_result_path = output / "verification.json"
    _, verification = run("verify", ["verify", "--replay-input", str(capture_a),
                                      "--replay-output", str(verify_result_path)], 0)
    check("fresh_restore_digest", verification.get("ok") is True and
          verification.get("expected_final_digest") == verification.get("actual_final_digest"),
          str(verification.get("actual_final_digest", "missing")))
    check("verification_file_matches", verify_result_path.exists() and
          json.loads(verify_result_path.read_text()) == verification)
    if capture_a.exists():
        record = json.loads(capture_a.read_text())
        record_sha = capture_a.read_bytes()
        base_inputs = record["initial"]
        inputs_path = project / "content/courses/riviera_run.json"
        recipes = {}
        for car in ("sparrow", "comet", "slidewinder"):
            recipes["car." + car] = json.loads(
                (project / ("content/cars/starter/%s.json" % car)).read_text())
        recipe_identities = {}
        for participant in record["initial"]["participants"]:
            pid = participant["participant_id"]
            car = "car." + pid.split(".", 1)[0]
            recipe = recipes[car]
            recipe_identities[pid] = {
                "car_id": recipe["car_id"], "revision": recipe["revision"],
                "schema_version": recipe["schema_version"],
                "content_sha256": canonical_digest(recipe),
            }
        source = json.loads(inputs_path.read_text())
        identity = {
            "source": record["source"]["identity"], "recipes": recipe_identities,
        }
        check("source_file_metadata", all(source.get(key) == value for key, value in
              record["source"]["identity"].items() if key in
              ("schema", "course_id", "revision")))
        check("source_identity_digest", canonical_digest(record["source"]["identity"]) ==
              record["source"]["sha256"])

        def negative(label, content, expected, identity_file=None):
            nonlocal negative_cases
            negative_cases += 1
            path = output / (label + ".json")
            if isinstance(content, str):
                path.write_text(content)
            else:
                write_json(path, content)
            before = path.read_bytes()
            rejected_output = output / (label + ".result.json")
            if rejected_output.exists():
                rejected_output.unlink()
            arguments = ["verify", "--replay-input", str(path), "--replay-output", str(rejected_output)]
            if identity_file is not None:
                arguments += ["--identity-file", str(identity_file)]
            run(label, arguments, expected)
            check(label + "_atomic_refusal", not rejected_output.exists())
            check(label + "_input_unchanged", path.read_bytes() == before)

        corrupt = dict(record)
        corrupt["expected_final_digest"] = "0" * 64
        negative("bad-hash", corrupt, 3)
        schema = dict(record, schema="roadstorm.race_replay.v999")
        negative("bad-schema", reseal(schema), 2)
        wrong_final = dict(record, expected_final_digest="0" * 64)
        negative("wrong-final", reseal(wrong_final), 9)
        bad_shape = json.loads(json.dumps(record))
        bad_shape["initial"]["unexpected"] = True
        negative("bad-shape", reseal(bad_shape), 4)
        bad_override = json.loads(json.dumps(record))
        bad_override["overrides"][0]["commands"][0]["command"]["unexpected"] = True
        negative("bad-override", reseal(bad_override), 6)
        unknown = json.loads(json.dumps(record))
        unknown["overrides"][0]["commands"][0]["participant_id"] = "car.unknown"
        negative("unknown-participant", reseal(unknown), 6)
        wrong_identity = json.loads(json.dumps(identity))
        wrong_identity["source"]["revision"] = "different"
        identity_path = output / "wrong-identity.json"
        write_json(identity_path, wrong_identity)
        negative("identity-mismatch", record, 7, identity_path)
        wrong_recipes = json.loads(json.dumps(identity))
        wrong_recipes["recipes"]["comet.0"]["revision"] = "different"
        recipes_path = output / "wrong-recipes.json"
        write_json(recipes_path, wrong_recipes)
        negative("recipe-mismatch", record, 7, recipes_path)
        oversized = output / "oversized.json"
        oversized.write_text(" " * (MAX_BYTES + 1))
        negative("oversized", oversized.read_text(), 10)
        negative("malformed-json", "{not json", 1)
        malformed_identity = output / "malformed-identity.json"
        malformed_identity.write_text("[]\n")
        negative("identity-shape", record, 4, malformed_identity)
        empty_identity = output / "empty-identity.json"
        write_json(empty_identity, {"source": record["source"]["identity"], "recipes": {}})
        negative("empty-recipe-identity", record, 4, empty_identity)
        check("oversized_atomic_refusal", not (output / "oversized.result.json").exists())
        check("canonical_seal_matches", reseal(json.loads(json.dumps(record)))["sha256"] == record["sha256"])
        check("record_unchanged", capture_a.read_bytes() == record_sha)
        check("participants_bound", len(base_inputs["participants"]) == 8)

    _, timeout_result = run("timeout", ["capture", "--replay-output", str(output / "timeout.json")],
                            124, timeout=1)
    check("timeout_no_output", timeout_result.get("ok") is not True and
          not (output / "timeout.json").exists())
    # Parser matrix covers both spellings, all three option names, positional
    # ordering, and refusal paths. Refusals must not touch an existing output.
    parser_output = output / "parser.replay.json"
    parser_identity = output / "parser-identity.json"
    parser_identity.write_text(json.dumps({"source": {}, "recipes": {}}) + "\n")
    parser_cases = [
        ("parser-equals-all", ["capture", "--replay-output=" + str(parser_output),
                               "--identity-file=" + str(parser_identity)], 0),
        ("parser-split-all", ["capture", "--replay-input=" + str(parser_output),
                              "--replay-output", str(parser_output),
                              "--identity-file", str(parser_identity)], 0),
        ("parser-missing-value", ["capture", "--replay-output"], 65),
        ("parser-empty-value", ["capture", "--replay-output="], 65),
        ("parser-repeated-value", ["capture", "--replay-output", str(parser_output),
                                   "--replay-output=" + str(parser_output)], 65),
        ("parser-unknown", ["capture", "--unknown=value"], 65),
        ("parser-extra-positional", ["capture", "extra"], 65),
        ("parser-verify-input", ["verify", "--identity-file", str(parser_identity),
                                 "--replay-output", str(output / "usage-verify.json")], 65),
    ]
    for label, arguments, expected in parser_cases:
        target = parser_output if label.startswith("parser-equals") or label.startswith("parser-split") else output / (label + ".json")
        if target.exists():
            target.unlink()
        run(label, arguments, expected)
        if expected != 0:
            check(label + "_no_output", not target.exists())
    preserved = output / "preserved-output.json"
    preserved.write_text("sentinel\n")
    run("refusal-preserves-output", ["verify", "--replay-input", str(output / "missing.json"),
                                     "--replay-output", str(preserved)], 1)
    check("refusal_output_unchanged", preserved.read_text() == "sentinel\n")
    run("output-io", ["capture", "--replay-output", str(output / "absent" / "output.json")], 64)
    check("output_io_atomic_refusal", not (output / "absent" / "output.json").exists())
    check("no_temporary_outputs", not list(output.glob("*.tmp.*")))
    summary = {
        "schema": "roadstorm.race_replay_cli.validation.v1",
        "pass": all(row["pass"] for row in checks) and len(checks) > 0,
        "cases": len(checks), "cases_passed": sum(row["pass"] for row in checks),
        "negative_cases": negative_cases,
        "source_sha": (project / "frozen_source_sha.txt").read_text().strip()
        if (project / "frozen_source_sha.txt").exists() else None,
        "commands": commands, "checks": checks,
        "scope": "route_local_kinematic_initial_state",
        "limitations": ["No Jolt contact replay", "No mid-race physics restore",
                        "No cross-engine determinism claim", "No M4.5 or M4B acceptance claim"],
    }
    write_json(output / "summary.json", summary)
    print("RACE_REPLAY_CLI_SUMMARY " + json.dumps(summary, sort_keys=True))
    return 0 if summary["pass"] else 1


if __name__ == "__main__":
    sys.exit(main())
