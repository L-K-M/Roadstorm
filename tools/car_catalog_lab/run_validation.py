#!/usr/bin/env python3
"""Run Python controls and the committed GDScript loader in a private stage."""
import argparse
import copy
import hashlib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import tempfile

import validate_catalog as checker

ROOT = Path(__file__).resolve().parents[2]
LAB = Path(__file__).resolve().parent


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def cases(catalog):
    def changed(name, mutate, code):
        document = copy.deepcopy(catalog)
        mutate(document)
        return {"name": name, "valid": False, "code": code,
                "text": json.dumps(document, allow_nan=True)}

    positive = {"name": "committed-catalog", "valid": True, "code": "none",
                "text": (ROOT / "content/cars/catalog.json").read_text(),
                "expected_ids": checker.EXPECTED_IDS}
    positive["source_root"] = str(ROOT)
    return [positive,
            changed("reordered-catalog", lambda d: d["entries"].reverse(), "catalog-order"),
            changed("duplicate-id", lambda d: d["entries"][1].update(car_id=d["entries"][0]["car_id"]), "duplicate-id"),
            changed("stale-hash", lambda d: d["entries"][0].update(file_sha256="0" * 64), "stale-hash"),
            changed("path-traversal", lambda d: d["entries"][0].update(source_path="content/cars/../PLAN.md"), "source-path"),
            changed("missing-entry", lambda d: d["entries"].pop(), "catalog-cohort"),
            changed("unknown-status", lambda d: d["entries"][0].update(status="approved"), "status"),
            changed("release-included-provisional", lambda d: d["entries"][0].update(release_included=True), "release-included"),
            changed("duplicate-path", lambda d: d["entries"][1].update(source_path=d["entries"][0]["source_path"]), "duplicate-path"),
            changed("extra-field", lambda d: d["entries"][0].update(art="final"), "entry-fields"),
            changed("missing-field", lambda d: d["entries"][0].pop("revision"), "entry-fields"),
            changed("nonfinite-NaN", lambda d: d["entries"][0].update(revision=float("nan")), "invalid-json"),
            {"name": "nonfinite-overflow", "valid": False, "code": "invalid-json",
             "text": json.dumps(catalog).replace('"revision": "0.1.0"', '"revision": 1e999', 1)},
            changed("unknown-role", lambda d: d["entries"][0].update(role="hero"), "role"),
            changed("wrong-launch-role", lambda d: d["entries"][3].update(role="balanced"), "role"),
            {"name": "duplicate-json-key", "valid": False, "code": "invalid-json",
             "text": json.dumps(catalog, indent=2).replace('"schema":', '"schema": "roadstorm.car_catalog.v1",\n  "schema":', 1)}]


def run(command, env, timeout):
    completed = subprocess.run(command, cwd=ROOT, env=env, text=True,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               timeout=timeout)
    if completed.returncode != 0:
        raise AssertionError(f"command failed rc={completed.returncode}: {' '.join(command)}\n{completed.stdout}")
    for marker in ("SCRIPT ERROR", "Parse Error", "ERROR:"):
        if marker in completed.stdout:
            raise AssertionError("engine error marker " + marker + "\n" + completed.stdout)
    return completed.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--summary-out", type=Path)
    parser.add_argument("--python-only", action="store_true",
                        help="run only the standard-library gate and its controls in a private "
                             "temporary stage, without the engine (run_tests.sh)")
    args = parser.parse_args()
    if not 1 <= args.timeout <= 120:
        parser.error("--timeout must be in 1..120 seconds")
    with tempfile.TemporaryDirectory(prefix="car-catalog-lab-") as temporary:
        run_dir = Path(temporary)
        stage = run_dir / "source"
        (stage / "src/data").mkdir(parents=True)
        (stage / "tools/car_catalog_lab").mkdir(parents=True)
        shutil.copy2(LAB / "lab_project.godot", stage / "project.godot")
        shutil.copy2(ROOT / "src/data/car_catalog.gd", stage / "src/data/car_catalog.gd")
        shutil.copy2(LAB / "validate_loader.gd", stage / "tools/car_catalog_lab/validate_loader.gd")
        for relative in checker.EXPECTED_PATHS:
            target = stage / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / relative, target)
        catalog, errors = checker.load()
        if errors:
            raise AssertionError("committed catalog rejected: " + json.dumps(errors))
        python_records = []
        for case in cases(catalog):
            found = checker.validate(case["text"], ROOT)
            passed = ((not found) if case["valid"] else any(code == case["code"] for code, _ in found))
            if case["valid"]:
                passed = passed and [entry["car_id"] for entry in checker.parse(case["text"])["entries"]] == case["expected_ids"]
            if not passed:
                raise AssertionError(f"python control {case['name']} failed: {found}")
            python_records.append({"name": case["name"], "pass": passed, "findings": found})

        # Nonfinite source control: the hash matches the altered bytes, so only
        # strict source parsing can reject it. Keep it altered through Godot.
        source_path = stage / checker.EXPECTED_PATHS[0]
        original = source_path.read_bytes()
        altered, count = re.subn(rb'"mass_kg": [0-9]+', b'"mass_kg": NaN', original, count=1)
        assert count == 1
        source_path.write_bytes(altered)
        source_catalog = copy.deepcopy(catalog)
        source_catalog["entries"][0]["file_sha256"] = hashlib.sha256(altered).hexdigest()
        source_errors = checker.validate(json.dumps(source_catalog), stage)
        assert source_errors and source_errors[0][0] == "source-invalid", source_errors
        source_case = {"name": "nonfinite-source-NaN", "valid": False, "code": "source-invalid",
                       "text": json.dumps(source_catalog), "source_root": str(stage)}
        python_records.append({"name": source_case["name"], "pass": True, "findings": source_errors})
        if args.python_only:
            print(f"CAR_CATALOG_LAB_PYTHON_PASS python={len(python_records)} entries=12")
            return 0

        all_cases = cases(catalog) + [source_case]
        for case in all_cases:
            case.setdefault("source_root", str(ROOT))
        manifest = {"catalog": catalog, "cases": all_cases}
        manifest_path = run_dir / "cases.json"
        result_path = run_dir / "loader-result.json"
        manifest_path.write_text(json.dumps(manifest, allow_nan=True, indent=2) + "\n")
        cache = run_dir / "cache"
        cache.mkdir()
        env = dict(os.environ, TMPDIR=str(cache), XDG_CACHE_HOME=str(cache),
                   XDG_CONFIG_HOME=str(cache), XDG_DATA_HOME=str(cache),
                   GODOT_SILENCE_ROOT_WARNING="1", LC_ALL="C")
        engine = str(Path(args.godot).resolve()) if Path(args.godot).exists() else args.godot
        pin = (ROOT / "tools/toolchain/pin/engine.txt").read_text()
        expected_version = next(line.split("=", 1)[1] for line in pin.splitlines()
                                if line.startswith("version_string="))
        version = run([engine, "--version"], env, 30).strip()
        if version != expected_version:
            raise AssertionError(f"pinned engine mismatch: {version!r} != {expected_version!r}")
        import_log = run([engine, "--headless", "--editor", "--path", str(stage), "--import"], env, args.timeout)
        loader_command = [engine, "--headless", "--fixed-fps", "60", "--path", str(stage),
                          "--script", "res://tools/car_catalog_lab/validate_loader.gd", "--",
                          "--manifest=" + str(manifest_path), "--result=" + str(result_path)]
        try:
            loader_log = run(loader_command, env, args.timeout)
        except AssertionError:
            if result_path.exists():
                print(result_path.read_text())
            raise
        source_path.write_bytes(original)
        loader = json.loads(result_path.read_text())
        if not loader["pass"]:
            raise AssertionError("GDScript loader checks failed: " + json.dumps(loader))
        output = {"pass": True, "scope": "source-catalog evidence only; not handling, visual, M7 or release acceptance",
                  "engine_version": version, "python_cases": python_records, "godot": loader,
                  "catalog_sha256": sha(ROOT / "content/cars/catalog.json"),
                  "loader_sha256": sha(ROOT / "src/data/car_catalog.gd"),
                  "source_files": [{"path": relative, "sha256": sha(ROOT / relative)}
                                   for relative in checker.EXPECTED_PATHS],
                  "commands": [[engine, "--version"],
                              [engine, "--headless", "--editor", "--path", str(stage), "--import"],
                              loader_command],
                  "logs": {"version": version, "import": import_log, "loader": loader_log},
                  "limitations": ["Committed sources copied to a disposable private stage; central manifest and starter visual manifest untouched.",
                                  "Catalog identity and hashes only; no handling, rendering, gameplay, M7, upgrade or release acceptance."]}
        print(f"CAR_CATALOG_LAB_PASS python={len(python_records)} godot={loader['checks']} entries=12")
    if args.summary_out:
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        args.summary_out.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
