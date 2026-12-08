#!/usr/bin/env python3
"""Run strict source-catalog checks and the committed loader in a private stage."""
import argparse
import copy
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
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
                "text": json.dumps(catalog, indent=2) + "\n",
                "expected_ids": checker.EXPECTED_IDS}
    return [positive,
            dict(copy.deepcopy(positive), name="reordered-catalog",
                 text=json.dumps({**catalog, "entries": list(reversed(catalog["entries"]))}, indent=2) + "\n",
                 expected_ids=list(reversed(checker.EXPECTED_IDS))),
            changed("duplicate-id", lambda d: d["entries"].append(copy.deepcopy(d["entries"][0])), "duplicate-id"),
            changed("stale-hash", lambda d: d["entries"][0].update(file_sha256="0" * 64), "stale-hash"),
            changed("path-traversal", lambda d: d["entries"][0].update(source_path="content/courses/../PLAN.md"), "source-path"),
            changed("missing-entry", lambda d: d["entries"].pop(), "catalog-cohort"),
            changed("unknown-status", lambda d: d["entries"][0].update(status="approved"), "status"),
            changed("release-included-provisional", lambda d: d["entries"][0].update(release_included=True), "release-included"),
            changed("extra-field", lambda d: d["entries"][0].update(art="final"), "entry-fields"),
            changed("nonfinite", lambda d: d["entries"][0].update(revision=float("nan")), "invalid-json"),
            {"name": "duplicate-json-key", "valid": False, "code": "invalid-json",
             "text": json.dumps(catalog, indent=2).replace('"schema":', '"schema": "roadstorm.course_catalog.v1",\n  "schema":', 1)},
            changed("missing-field", lambda d: d["entries"][0].pop("revision"), "entry-fields")]


def run(command, env, timeout):
    completed = subprocess.run(command, cwd=ROOT, env=env, text=True,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               timeout=timeout)
    if completed.returncode != 0:
        raise AssertionError(f"command failed rc={completed.returncode}: {' '.join(command)}\n{completed.stdout}")
    output = completed.stdout
    for marker in ("SCRIPT ERROR", "Parse Error", "ERROR:"):
        if marker in output:
            raise AssertionError("engine error marker " + marker + "\n" + output)
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get(
        "ROADSTORM_GODOT", str(ROOT / "work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot")))
    parser.add_argument("--work-root", type=Path, default=ROOT / "work/course_catalog_lab")
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--summary-out", type=Path)
    parser.add_argument("--python-only", action="store_true",
                        help="run only the standard-library gate and its controls: no engine, "
                             "no stage and nothing written (run_tests.sh)")
    args = parser.parse_args()
    if args.timeout <= 0 or args.timeout > 120:
        parser.error("--timeout must be in 1..120 seconds")
    catalog, errors = checker.load(source_root=ROOT)
    if errors:
        raise AssertionError("committed catalog rejected: " + json.dumps(errors))
    all_cases = cases(catalog)
    python_records = []
    for case in all_cases:
        found = checker.validate(case["text"], ROOT)
        expected = [] if case["valid"] else [case["code"]]
        passed = ([code for code, _ in found] == expected if case["valid"]
                  else bool(found) and found[0][0] == case["code"])
        if case["valid"]:
            passed = passed and [entry["course_id"] for entry in checker.parse(case["text"])["entries"]] == case["expected_ids"]
        if not passed:
            raise AssertionError(f"python control {case['name']} failed: {found}")
        python_records.append({"name": case["name"], "pass": passed, "findings": found})
    if args.python_only:
        print("COURSE_CATALOG_LAB_PYTHON_PASS python_checks=%d negative_controls=%d" %
              (len(python_records), sum(not case["valid"] for case in all_cases)))
        return 0
    args.work_root.mkdir(parents=True, exist_ok=True)
    run_dir = Path(tempfile.mkdtemp(prefix="run-", dir=args.work_root))
    stage = run_dir / "source"
    (stage / "src/course").mkdir(parents=True)
    (stage / "tools/course_catalog_lab").mkdir(parents=True)
    (stage / "content/courses").mkdir(parents=True)
    shutil.copy2(LAB / "lab_project.godot", stage / "project.godot")
    shutil.copy2(ROOT / "src/course/course_catalog.gd", stage / "src/course/course_catalog.gd")
    shutil.copy2(LAB / "validate_loader.gd", stage / "tools/course_catalog_lab/validate_loader.gd")
    for source in (ROOT / "content/courses").glob("*.json"):
        if source.name != "catalog.json":
            shutil.copy2(source, stage / "content/courses" / source.name)
    for case in all_cases:
        case["source_root"] = str(stage)
    manifest = {"source_root": str(stage), "catalog": catalog, "cases": all_cases}
    manifest_path = run_dir / "cases.json"
    result_path = run_dir / "loader-result.json"
    manifest_path.write_text(json.dumps(manifest, allow_nan=True, indent=2) + "\n")
    cache = run_dir / "cache"
    cache.mkdir()
    env = dict(os.environ, TMPDIR=str(cache),
               XDG_CACHE_HOME=str(cache), XDG_CONFIG_HOME=str(cache),
               XDG_DATA_HOME=str(cache), GODOT_SILENCE_ROOT_WARNING="1", LC_ALL="C")
    engine = str(Path(args.godot).resolve()) if Path(args.godot).exists() else args.godot
    expected_version = next(line.split("=", 1)[1] for line in
                            (ROOT / "tools/toolchain/pin/engine.txt").read_text().splitlines()
                            if line.startswith("version_string="))
    version = run([engine, "--version"], env, 30).strip()
    if version != expected_version:
        raise AssertionError(f"pinned engine mismatch: {version!r} != {expected_version!r}")
    engine_log = run([engine, "--headless", "--editor", "--path", str(stage), "--import"], env, args.timeout)
    loader_log = run([engine, "--headless", "--fixed-fps", "60", "--path", str(stage),
                      "--script", "res://tools/course_catalog_lab/validate_loader.gd", "--",
                      "--manifest=" + str(manifest_path), "--result=" + str(result_path)], env, args.timeout)
    loader = json.loads(result_path.read_text())
    if not loader["pass"]:
        raise AssertionError("GDScript loader checks failed: " + json.dumps(loader))
    output = {"pass": True, "scope": "source-catalog evidence only; not M7 or release acceptance",
              "engine_version": version, "python_checks": len(python_records),
              "python_cases": python_records, "godot": loader,
              "catalog_sha256": sha(ROOT / "content/courses/catalog.json"),
              "loader_sha256": sha(ROOT / "src/course/course_catalog.gd"),
              "sources": [{"path": str(p.relative_to(ROOT)), "sha256": sha(p)}
                          for p in sorted((ROOT / "content/courses").glob("*.json")) if p.name != "catalog.json"],
              "run_dir": str(run_dir), "commands": [
                  [sys.executable, str(LAB / "run_validation.py"), "--godot", engine],
                  [engine, "--headless", "--editor", "--path", str(stage), "--import"],
                  [engine, "--headless", "--fixed-fps", "60", "--path", str(stage), "--script",
                   "res://tools/course_catalog_lab/validate_loader.gd", "--",
                   "--manifest=" + str(manifest_path), "--result=" + str(result_path)]]}
    for name, log in (("import.log", engine_log), ("loader.log", loader_log)):
        path = run_dir / name
        path.write_text(log)
        output[name] = {"path": str(path), "sha256": sha(path)}
    if args.summary_out:
        args.summary_out.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    print("COURSE_CATALOG_LAB_PASS python_checks=%d godot_checks=%d negative_controls=%d" %
          (len(python_records), loader["checks"], sum(not case["valid"] for case in all_cases)))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (AssertionError, subprocess.TimeoutExpired, OSError, ValueError) as error:
        print("COURSE_CATALOG_LAB_FAIL " + str(error), file=sys.stderr)
        sys.exit(1)
