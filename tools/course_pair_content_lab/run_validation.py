#!/usr/bin/env python3
"""Run the Emerald/Metro lab in a disposable source tree and private caches.

No Git command, live .godot cache, final art, export or release manifest is used.
The copy allowlist excludes unrelated concurrent checkout work. Two independent
Godot validations per course must agree on all derived canonical hashes.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
LAB = Path(__file__).resolve().parent
COURSES = json.loads((LAB / "courses.json").read_text())["courses"]
SUMMARY_MARKER = "COURSE_PAIR_CONTENT_LAB_SUMMARY "
CONTROL_NAMES = {"nonclosed_geometry", "duplicate_stations", "invalid_surface_id", "missing_start_grid"}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run_command(command, cwd, env, timeout, log_path, timeout_limit=None):
    """Run one bounded command, retain its exact invocation and combined output."""
    record = {"command": command, "argv": [shlex.quote(part) for part in command],
              "cwd": str(cwd), "timeout_s": timeout_limit or timeout}
    try:
        completed = subprocess.run(command, cwd=cwd, env=env, text=True,
                                   capture_output=True, timeout=timeout)
        output, code = completed.stdout + completed.stderr, completed.returncode
    except subprocess.TimeoutExpired as error:
        chunks = []
        for value in (error.stdout, error.stderr):
            chunks.append(value.decode() if isinstance(value, bytes) else (value or ""))
        output = "".join(chunks) + "\nRUNNER_TIMEOUT\n"
        code = 1
    log_path.write_text(output)
    record.update({"rc": code, "log": log_path.name, "log_sha256": sha(log_path)})
    return record, output


def parse_summary(output, name):
    for line in output.splitlines():
        if line.startswith(SUMMARY_MARKER):
            try:
                value = json.loads(line[len(SUMMARY_MARKER):])
            except json.JSONDecodeError:
                return None, f"{name}: malformed Godot summary JSON"
            if value.get("schema") != "roadstorm.course_pair_content_lab.godot.v1":
                return None, f"{name}: wrong Godot summary schema"
            return value, ""
    return None, f"{name}: Godot summary marker missing"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get(
        "ROADSTORM_GODOT", str(ROOT / "work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot")))
    parser.add_argument("--work-root", type=Path, default=ROOT / "work/course_pair_content_lab")
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args()
    if args.timeout <= 0 or args.timeout > 120:
        parser.error("--timeout must be in 1..120 seconds")
    args.work_root.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix="run-", dir=args.work_root))
    stage = run / "source"
    stage.mkdir()
    shutil.copy2(ROOT / "project.godot", stage / "project.godot")
    shutil.copytree(ROOT / "src", stage / "src")
    shutil.copytree(ROOT / "scenes", stage / "scenes")
    shutil.copytree(ROOT / "tools/course_pair_content_lab", stage / "tools/course_pair_content_lab",
                    ignore=shutil.ignore_patterns("__pycache__"))
    for course_id in COURSES:
        target = stage / "content/courses" / f"{course_id}.json"
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "content/courses" / target.name, target)
    shutil.copytree(ROOT / "content/cars/starter", stage / "content/cars/starter")
    env = dict(os.environ, TMPDIR=str(run / "tmp"),
               XDG_CACHE_HOME=str(run / "cache"), XDG_CONFIG_HOME=str(run / "config"),
               XDG_DATA_HOME=str(run / "data"), LC_ALL="C")
    for name in ("tmp", "cache", "config", "data"):
        (run / name).mkdir()
    # HOME is deliberately inherited unchanged; all writable paths above are private.
    result = {"schema": "roadstorm.course_pair_content_lab.run.v1",
              "run_dir": str(run), "stage": str(stage), "source_gate_rc": None,
              "godot_version": None, "godot_rc": None, "commands": [],
              "source_summary": None, "godot_summaries": {}, "determinism": {},
              "artifacts": {}, "errors": [], "limitations": [
                  "source-content evidence only; no M7, handling, visual or release acceptance",
                  "no final art, visual review, physics drive or export package"]}
    source_command = [sys.executable, str(LAB / "validate_source.py")]
    source_record, source_output = run_command(source_command, ROOT, env, 30, run / "source_gate.log")
    result["commands"].append(source_record)
    result["source_gate_rc"] = source_record["rc"]
    try:
        result["source_summary"] = json.loads(source_output)
    except json.JSONDecodeError:
        result["errors"].append("Python source gate did not emit one JSON summary")
    rc = 1
    if source_record["rc"] == 0:
        engine = str(Path(args.godot).resolve()) if Path(args.godot).exists() else args.godot
        version_record, version_output = run_command(
            [engine, "--version"], ROOT, env, 30, run / "engine_version.log")
        result["commands"].append(version_record)
        result["godot_version"] = version_output.strip()
        pinned = (ROOT / "tools/toolchain/pin/engine.txt").read_text()
        expected = next((line.split("=", 1)[1] for line in pinned.splitlines()
                         if line.startswith("version_string=")), "")
        result["engine_pin"] = {"path": "tools/toolchain/pin/engine.txt",
                                "version_string": expected,
                                "file_sha256": sha(ROOT / "tools/toolchain/pin/engine.txt")}
        if version_record["rc"] or expected not in version_output:
            result["errors"].append("pinned engine version mismatch")
        else:
            import_record, import_output = run_command(
                [engine, "--headless", "--path", str(stage), "--import"],
                ROOT, env, args.timeout, run / "godot_import.log")
            result["commands"].append(import_record)
            import_errors = [marker for marker in ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:")
                             if marker in import_output]
            result["private_import_rc"] = import_record["rc"]
            if import_record["rc"] or import_errors:
                result["errors"].append("private Godot import failed: " + ", ".join(import_errors))
            else:
                for pass_index in range(2):
                    for course_id in COURSES:
                        name = f"godot_pass{pass_index + 1}_{course_id}"
                        command = [engine, "--headless", "--fixed-fps", "60", "--path", str(stage),
                                   "--script", "res://tools/course_pair_content_lab/validate_course_pair_content_lab.gd",
                                   "--", "--course=" + course_id]
                        record, output = run_command(command, ROOT, env, args.timeout, run / f"{name}.log")
                        record["course_id"] = course_id
                        record["pass_index"] = pass_index + 1
                        result["commands"].append(record)
                        summary, error = parse_summary(output, name)
                        if error:
                            result["errors"].append(error)
                        result["godot_summaries"][name] = summary
                        engine_error = any(marker in output for marker in
                                           ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:"))
                        if record["rc"] or engine_error or summary is None or not summary.get("pass"):
                            result["errors"].append(f"{name}: validator failed")
                first_controls = result["godot_summaries"].get("godot_pass1_emerald_rally") or {}
                controls = first_controls.get("negative_controls", [])
                detected = {item.get("name") for item in controls if item.get("detected")}
                result["control_detection"] = {"expected": sorted(CONTROL_NAMES), "detected": sorted(detected)}
                if detected != CONTROL_NAMES:
                    result["errors"].append("four negative controls were not all detected")
                for course_id in COURSES:
                    first = (result["godot_summaries"].get(f"godot_pass1_{course_id}") or {}).get("courses", [])
                    second = (result["godot_summaries"].get(f"godot_pass2_{course_id}") or {}).get("courses", [])
                    matches = []
                    for record in first:
                        other = next((item for item in second if item.get("course_id") == record.get("course_id")), None)
                        matches.append({"course_id": record.get("course_id"),
                                        "pass": other is not None and record.get("hashes") == other.get("hashes")})
                    result["determinism"][course_id] = matches
                    if len(matches) != 1 or not matches[0]["pass"]:
                        result["errors"].append(f"{course_id}: repeated-process hashes differ or record missing")
                result["godot_rc"] = 0 if not result["errors"] else 1
                if result["godot_rc"] == 0:
                    rc = 0
    inputs = [ROOT / "tools/course_pair_content_lab" / name for name in
              ("courses.json", "generate_sources.py", "validate_source.py", "run_validation.py",
               "validate_course_pair_content_lab.gd", "README.md")]
    inputs += [ROOT / "content/courses" / f"{course_id}.json" for course_id in COURSES]
    for path in inputs:
        if path.exists():
            result["artifacts"][str(path.relative_to(ROOT))] = {"sha256": sha(path)}
    for path in sorted(run.glob("*.log")):
        result["artifacts"][path.name] = {"sha256": sha(path), "path": str(path)}
    result["pass"] = rc == 0
    (run / "summary.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
    print(json.dumps(result, indent=2, sort_keys=True))
    return rc


if __name__ == "__main__":
    sys.exit(main())
