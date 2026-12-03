#!/usr/bin/env python3
"""Validate the three starters plus nine new source-only car recipes.

Standard library only. The canonical schema checker remains the document
validator; this lab adds cross-file identity, explicit garage metadata,
finite-envelope, deterministic regeneration and negative-control checks.
Godot's committed mappers are run in a disposable project with private caches.
"""

from __future__ import annotations

import argparse
import copy
import hashlib
import importlib.util
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
LAB = ROOT / "tools" / "car_content_lab"
CHECKER = ROOT / "tools" / "car_recipe_schema" / "validate_car_recipe.py"
NEW_IDS = (
    "sunvale_balanced", "kitsune_drift", "aerion_gt", "bramble_rally",
    "ironbellow_v8", "vexar_exotic", "solace_touring", "nightjar_rally",
    "solstice_exotic",
)
STARTER_IDS = ("comet", "slidewinder", "sparrow")
ROLES = {"balanced", "drift", "high-speed", "rally", "muscle", "exotic"}


class Lab:
    def __init__(self) -> None:
        self.checks = 0
        self.negatives: list[dict[str, object]] = []

    def check(self, condition: bool, label: str) -> None:
        self.checks += 1
        if not condition:
            raise AssertionError(label)

    def negative(self, name: str, findings: list[object], expected_path: str) -> None:
        text = "\n".join(str(finding) for finding in findings)
        self.check(bool(findings), name + " produces findings")
        self.check(expected_path in text, name + " names " + expected_path)
        self.negatives.append({"name": name, "expected_path": expected_path,
                               "diagnostics": text})


def load_checker():
    spec = importlib.util.spec_from_file_location("car_recipe_checker", CHECKER)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


def canonical_bytes(document: dict) -> bytes:
    return (json.dumps(document, indent=2, ensure_ascii=False, allow_nan=False) + "\n").encode()


def finite_tree(value, path: str = "") -> None:
    if isinstance(value, dict):
        for key, child in value.items():
            finite_tree(child, f"{path}.{key}" if path else key)
    elif isinstance(value, list):
        for index, child in enumerate(value):
            finite_tree(child, f"{path}[{index}]")
    elif isinstance(value, float) and not math.isfinite(value):
        raise AssertionError(f"nonfinite authored number at {path}")


def validate_document(checker, lab: Lab, path: Path, name: str):
    document, findings = checker.load_json_document(path)
    lab.check(document is not None and not findings, name + " strict parse")
    lab.check(checker.validate_recipe_document(document, mode="motor-ready") == [],
              name + " canonical schema/motor-ready validation")
    finite_tree(document, name)
    return checker.to_binary64(document)


def negative_document(checker, lab: Lab, document: dict, name: str,
                      expected_path: str, raw: str | None = None) -> None:
    with tempfile.TemporaryDirectory(prefix="car-content-negative-") as temporary:
        path = Path(temporary) / "recipe.json"
        path.write_text(raw if raw is not None else json.dumps(document, allow_nan=True))
        candidate, parse_findings = checker.load_json_document(path)
        findings = list(parse_findings)
        if candidate is not None:
            findings.extend(checker.validate_recipe_document(candidate, mode="motor-ready"))
        lab.negative(name, findings, expected_path)


def garage_metadata_findings(document: dict) -> list[str]:
    garage = document.get("presentation", {}).get("garage")
    if not isinstance(garage, dict):
        return ["presentation.garage: missing-metadata: required object"]
    findings = []
    if garage.get("role") not in ROLES:
        findings.append("presentation.garage.role: missing-metadata: required role")
    if garage.get("stock_levels") != {"engine": 0, "tires": 0, "chassis": 0}:
        findings.append("presentation.garage.stock_levels: missing-metadata: required stock 0/0/0")
    if garage.get("stock_loaner") is not True:
        findings.append("presentation.garage.stock_loaner: missing-metadata: required true")
    return findings


def source_checks(lab: Lab, checker, output: dict) -> list[tuple[Path, dict]]:
    paths = ([ROOT / "content/cars/starter" / f"{name}.json" for name in STARTER_IDS]
             + [ROOT / "content/cars" / f"{name}.json" for name in NEW_IDS])
    recipes: list[tuple[Path, dict]] = []
    ids: set[str] = set()
    fingerprints: set[str] = set()
    roles: set[str] = set()
    hashes = []
    for path in paths:
        document = validate_document(checker, lab, path, path.name)
        recipes.append((path, document))
        lab.check(document["car_id"] not in ids, path.name + " unique car_id")
        ids.add(document["car_id"])
        canonical = json.dumps(document, sort_keys=True, separators=(",", ":"))
        lab.check(canonical not in fingerprints, path.name + " distinct recipe content")
        fingerprints.add(canonical)
        actual_hash = checker.content_hash_of(document)
        lab.check(document["content_hash"] == actual_hash, path.name + " content hash")
        hashes.append({"car_id": document["car_id"], "path": str(path.relative_to(ROOT)),
                       "content_hash": actual_hash,
                       "file_sha256": "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()})
        dimensions = document["dimensions"]
        lab.check(3.6 <= dimensions["length_m"] <= 4.8, path.name + " length envelope")
        lab.check(1.7 <= dimensions["width_m"] <= 2.2, path.name + " width envelope")
        lab.check(1.0 <= dimensions["height_m"] <= 1.8, path.name + " height envelope")
        lab.check(0 < dimensions["wheelbase_m"] <= dimensions["length_m"], path.name + " wheelbase envelope")
        lab.check(0 <= dimensions["ground_clearance_m"] <= dimensions["height_m"], path.name + " clearance envelope")
        lab.check(document["mass_kg"] > 0, path.name + " positive mass")
        handling = document["handling"]
        curve = handling["acceleration_curve"]
        lab.check(len(curve) >= 2, path.name + " curve has multiple points")
        for index, point in enumerate(curve):
            lab.check(math.isfinite(point["speed_m_s"]) and math.isfinite(point["acceleration_m_s2"]),
                      path.name + f" finite curve point {index}")
            lab.check(point["speed_m_s"] >= 0 and point["acceleration_m_s2"] >= 0,
                      path.name + f" nonnegative curve point {index}")
            if index:
                lab.check(point["speed_m_s"] > curve[index - 1]["speed_m_s"],
                          path.name + f" strictly ordered curve point {index}")
        end_speed = curve[-1]["speed_m_s"]
        end_acceleration = curve[-1]["acceleration_m_s2"]
        top_speed = document["engine"]["top_speed_kmh"] / 3.6
        lab.check(205 <= document["engine"]["top_speed_kmh"] <= 235, path.name + " stock top-speed design range")
        lab.check(end_speed <= top_speed, path.name + " curve within declared top-speed cap")
        lab.check(all(curve[i]["acceleration_m_s2"] >= curve[i + 1]["acceleration_m_s2"]
                      for i in range(len(curve) - 1)), path.name + " nonincreasing acceleration curve")
        # The committed starters derive drag from the declared top-speed cap,
        # not the final authored curve point. Preserve that convention.
        drag = handling["drag"]
        expected_aero = ((end_acceleration - drag["rolling"]) / (top_speed * top_speed))
        # Starter coefficients are rounded to nine decimal places.
        lab.check(abs(drag["aerodynamic"] - expected_aero) < 2e-6,
                  path.name + " drag reconciliation")
        for key in ("braking_acceleration_m_s2", "max_yaw_rate_rad_s",
                    "reverse_trigger_speed_m_s", "reverse_hold_time_s",
                    "reverse_acceleration_m_s2", "reverse_top_speed_m_s"):
            lab.check(math.isfinite(handling[key]) and handling[key] >= 0,
                      path.name + " finite nonnegative " + key)
        lab.check(handling["max_yaw_rate_rad_s"] > 0, path.name + " positive yaw cap")
        lab.check(0 <= handling["reverse_trigger_speed_m_s"] <= 1, path.name + " reverse trigger design bound")
        lab.check(handling["reverse_hold_time_s"] >= 0.3, path.name + " reverse hold design bound")
        lab.check(12 <= handling["drift"]["target_slip_deg_min"] < handling["drift"]["target_slip_deg_max"] <= 40,
                  path.name + " authored slip within design range")
        if path in paths[3:]:
            garage = document.get("presentation", {}).get("garage", {})
            lab.check(garage_metadata_findings(document) == [], path.name + " explicit garage metadata")
            lab.check(garage.get("role") in ROLES, path.name + " explicit garage role")
            lab.check(garage.get("stock_loaner") is True, path.name + " stock loaner metadata")
            lab.check(garage.get("stock_levels") == {"engine": 0, "tires": 0, "chassis": 0},
                      path.name + " explicit stock garage levels")
            lab.check(document["upgrades"]["levels"] == [0, 1, 2], path.name + " explicit upgrade levels")
            lab.check(garage.get("art_status") == "no final art authored", path.name + " honest art status")
            roles.add(garage["role"])
            regenerated = copy.deepcopy(document)
            regenerated["content_hash"] = checker.content_hash_of(regenerated)
            lab.check(canonical_bytes(regenerated) == path.read_bytes(), path.name + " deterministic byte regeneration")
    lab.check(len(ids) == 12, "exactly twelve unique IDs")
    lab.check(roles == ROLES, "all six requested roles represented")
    output["recipes"] = hashes
    output["roles"] = sorted(roles)
    return recipes


def negative_checks(lab: Lab, checker, recipes: list[tuple[Path, dict]]) -> None:
    duplicate_ids = [document["car_id"] for _, document in recipes]
    duplicate_ids.append(duplicate_ids[0])
    seen: set[str] = set()
    collisions = []
    for car_id in duplicate_ids:
        if car_id in seen:
            collisions.append(car_id)
        seen.add(car_id)
    lab.check(collisions == [recipes[0][1]["car_id"]], "duplicate-ID negative control is detected")
    lab.negative("duplicate-car-id", ["car_id: duplicate-id: " + collisions[0]], "duplicate-id")

    base = recipes[0][1]
    for name, index, speed in (("duplicate-speed", 1, 0.0), ("descending-speed", 1, -1.0)):
        candidate = copy.deepcopy(base)
        candidate["handling"]["acceleration_curve"][index]["speed_m_s"] = speed
        negative_document(checker, lab, candidate, name, "acceleration_curve")
    candidate = copy.deepcopy(base)
    candidate["handling"]["acceleration_curve"][0]["acceleration_m_s2"] = -1.0
    negative_document(checker, lab, candidate, "negative-acceleration", "acceleration_curve")
    raw = json.dumps(base).replace('"braking_acceleration_m_s2": 9.0',
                                   '"braking_acceleration_m_s2": NaN', 1)
    negative_document(checker, lab, base, "nonfinite-NaN", "invalid-json", raw)
    raw = json.dumps(base).replace('"braking_acceleration_m_s2": 9.0',
                                   '"braking_acceleration_m_s2": 1e999', 1)
    negative_document(checker, lab, base, "nonfinite-overflow", "non-finite-number", raw)
    candidate = copy.deepcopy(base)
    candidate["handling"].pop("reverse_trigger_speed_m_s")
    negative_document(checker, lab, candidate, "missing-handling-metadata", "reverse_trigger_speed_m_s")
    candidate = copy.deepcopy(recipes[3][1])
    candidate["presentation"]["garage"].pop("role")
    lab.negative("missing-garage-role", garage_metadata_findings(candidate),
                 "presentation.garage.role")
    candidate = copy.deepcopy(base)
    candidate["content_hash"] = "sha256:" + "0" * 64
    negative_document(checker, lab, candidate, "stale-content-hash", "content_hash")


def run_bounded(command: list[str], timeout: int, cwd: Path, env: dict[str, str]) -> str:
    result = subprocess.run(command, cwd=cwd, env=env, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
    if result.returncode != 0:
        raise AssertionError(f"command failed rc={result.returncode}: {' '.join(command)}\n{result.stdout}")
    return result.stdout


def mapper_checks(lab: Lab, godot: str, timeout: int, output: dict) -> None:
    expected_version = (ROOT / "tools/toolchain/pin/engine.txt").read_text().split("version_string=", 1)[1].splitlines()[0]
    with tempfile.TemporaryDirectory(prefix="car-content-lab-") as temporary:
        stage = Path(temporary) / "project"
        (stage / "src").mkdir(parents=True)
        (stage / "tools").mkdir()
        (stage / "content/cars").mkdir(parents=True)
        shutil.copytree(ROOT / "src/data", stage / "src/data")
        shutil.copytree(LAB, stage / "tools/car_content_lab")
        shutil.copytree(ROOT / "content/cars/starter", stage / "content/cars/starter")
        for car_id in NEW_IDS:
            shutil.copy2(ROOT / "content/cars" / f"{car_id}.json", stage / "content/cars" / f"{car_id}.json")
        shutil.copy2(LAB / "lab_project.godot", stage / "project.godot")
        cache = Path(temporary) / "cache"
        cache.mkdir()
        env = dict(os.environ)
        env.update(XDG_CACHE_HOME=str(cache), XDG_CONFIG_HOME=str(cache),
                   XDG_DATA_HOME=str(cache), TMPDIR=str(cache),
                   GODOT_SILENCE_ROOT_WARNING="1")
        version = run_bounded([godot, "--version"], 30, ROOT, env).strip()
        lab.check(version == expected_version, "pinned Godot version")
        log = run_bounded([godot, "--headless", "--editor", "--path", str(stage), "--import"],
                          timeout, ROOT, env)
        lab.check("ERROR:" not in log and "SCRIPT ERROR:" not in log, "clean Godot import")
        log = run_bounded([godot, "--headless", "--path", str(stage), "--script",
                           "res://tools/car_content_lab/validate_mapping.gd"], timeout, ROOT, env)
        summary = json.loads((stage / "mapping-summary.json").read_text())
        lab.check(summary["pass"] is True, "Godot mapping summary passes")
        lab.check(summary["failed"] == 0 and len(summary["mapped"]) == 12, "Godot maps all twelve")
        output["godot"] = {"version": version, "checks": summary["checks"],
                           "failed": summary["failed"], "mapped": summary["mapped"],
                           "log": log.strip()}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--summary-out", type=Path)
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    lab = Lab()
    output: dict[str, object] = {"pass": False, "scope": "source-content evidence only"}
    try:
        checker = load_checker()
        recipes = source_checks(lab, checker, output)
        negative_checks(lab, checker, recipes)
        output["negative_controls"] = lab.negatives
        mapper_checks(lab, args.godot, args.timeout, output)
        output.update({"pass": True, "checks": lab.checks, "failed": 0})
        print(f"CAR_CONTENT_LAB_PASS recipes=12 checks={lab.checks} negatives={len(lab.negatives)}")
        returncode = 0
    except (AssertionError, subprocess.TimeoutExpired) as error:
        output.update({"pass": False, "checks": lab.checks, "failed": 1, "error": str(error)})
        print(f"CAR_CONTENT_LAB_FAIL {error}", file=sys.stderr)
        returncode = 1
    if args.summary_out:
        args.summary_out.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    return returncode


if __name__ == "__main__":
    sys.exit(main())
