#!/usr/bin/env python3
"""Run the course rhythm lab in a disposable source tree with private caches.

The runner copies only what the lab needs (project.godot, src/course/,
content/courses/*.json and this lab) from --source-root into a fresh run
directory, so concurrent work elsewhere in a shared checkout cannot leak in.
The staged project.godot drops its `run/main_scene` line, because no scene is
staged and the editor import would otherwise fail to open it; the original
and staged project hashes are both recorded.
It verifies the pinned engine version, imports privately, runs the validator
in two separate bounded Godot processes and requires byte-identical summaries,
then runs the deliberate-failure probe and requires exit code 3. No Git
command, shared .godot cache, export or network access is used.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

LAB_REL = Path("tools/course_rhythm_lab")
ENGINE_PIN_REL = Path("tools/toolchain/pin/engine.txt")
SUMMARY_MARKER = "COURSE_RHYTHM_LAB_SUMMARY "
PROBE_MARKER = "COURSE_RHYTHM_FAILURE_PROBE "
SUMMARY_SCHEMA = "roadstorm.course_rhythm_lab.summary.v1"
PROBE_EXIT_CODE = 3
ENGINE_ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:")
MAX_TIMEOUT_S = 600
MAIN_SCENE_KEY = "run/main_scene="


def sha256_file(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run_command(command, env, timeout, log_path):
    """Run one bounded command and keep its exact argv and combined output."""
    record = {"argv": command, "timeout_s": timeout, "log": log_path.name}
    try:
        completed = subprocess.run(command, env=env, text=True, capture_output=True, timeout=timeout)
        output, code = completed.stdout + completed.stderr, completed.returncode
    except subprocess.TimeoutExpired as error:
        chunks = [value.decode() if isinstance(value, bytes) else (value or "")
                  for value in (error.stdout, error.stderr)]
        output, code = "".join(chunks) + "\nRUNNER_TIMEOUT\n", None
    log_path.write_text(output)
    record.update({"rc": code, "log_sha256": sha256_file(log_path)})
    return record, output


def engine_errors(output):
    return [marker for marker in ENGINE_ERROR_MARKERS if marker in output]


def parse_marker(output, marker):
    for line in output.splitlines():
        if line.startswith(marker):
            try:
                return json.loads(line[len(marker):])
            except json.JSONDecodeError:
                return None
    return None


def stage_project(source_root, stage):
    original = (source_root / "project.godot").read_text()
    kept = [line for line in original.splitlines(keepends=True)
            if not line.startswith(MAIN_SCENE_KEY)]
    (stage / "project.godot").write_text("".join(kept))
    return {"original_sha256": hashlib.sha256(original.encode()).hexdigest(),
            "removed_lines": len(original.splitlines()) - len(kept)}


def stage_sources(source_root, stage):
    shutil.copytree(source_root / "src/course", stage / "src/course",
                    ignore=shutil.ignore_patterns("*.uid", "__pycache__"))
    (stage / "content/courses").mkdir(parents=True)
    for path in sorted((source_root / "content/courses").glob("*.json")):
        shutil.copy2(path, stage / "content/courses" / path.name)
    shutil.copytree(source_root / LAB_REL, stage / LAB_REL,
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
    return {str(path.relative_to(stage)): sha256_file(path)
            for path in sorted(stage.rglob("*")) if path.is_file()}


def pinned_version(source_root):
    for line in (source_root / ENGINE_PIN_REL).read_text().splitlines():
        if line.startswith("version_string="):
            return line.split("=", 1)[1].strip()
    return ""


def main():
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("ROADSTORM_GODOT", "godot"),
                        help="pinned Godot editor binary (default: $ROADSTORM_GODOT, then godot on PATH)")
    parser.add_argument("--source-root", type=Path, default=default_root,
                        help="tree to stage sources from (default: this checkout)")
    parser.add_argument("--work-root", type=Path, default=default_root / "work/course_rhythm_lab",
                        help="parent of the disposable run directory (default: work/course_rhythm_lab)")
    parser.add_argument("--timeout", type=int, default=240, help="seconds per engine invocation")
    args = parser.parse_args()
    if not 1 <= args.timeout <= MAX_TIMEOUT_S:
        parser.error(f"--timeout must be in 1..{MAX_TIMEOUT_S} seconds")
    source_root = args.source_root.resolve()

    args.work_root.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix="run-", dir=args.work_root))
    stage = run / "source"
    stage.mkdir()
    private = {name: run / name for name in ("home", "tmp", "cache", "config", "data")}
    for path in private.values():
        path.mkdir()
    env = dict(os.environ, HOME=str(private["home"]), TMPDIR=str(private["tmp"]) + "/",
               XDG_CACHE_HOME=str(private["cache"]), XDG_CONFIG_HOME=str(private["config"]),
               XDG_DATA_HOME=str(private["data"]), LC_ALL="C")

    result = {
        "schema": "roadstorm.course_rhythm_lab.run.v1",
        "run_dir": str(run),
        "source_root": str(source_root),
        "commands": [],
        "errors": [],
        "limitations": [
            "laboratory evidence for provisional rhythm thresholds; not M2.7, T09 or milestone acceptance",
            "geometry only: no car is driven, no pace or handling suitability is measured",
        ],
    }
    result["staged_project"] = stage_project(source_root, stage)
    result["staged_inputs_sha256"] = stage_sources(source_root, stage)
    if result["staged_project"]["removed_lines"] != 1:
        result["errors"].append("expected exactly one run/main_scene line in project.godot")
    engine = args.godot
    expected_version = pinned_version(source_root)
    result["engine_pin"] = {"path": str(ENGINE_PIN_REL), "version_string": expected_version}

    version_record, version_output = run_command([engine, "--version"], env, 30, run / "engine_version.log")
    result["commands"].append(version_record)
    result["engine_version"] = version_output.strip()
    if version_record["rc"] != 0 or not expected_version or expected_version not in version_output:
        result["errors"].append("engine version does not match the pin")
    else:
        import_record, import_output = run_command(
            [engine, "--headless", "--path", str(stage), "--import"], env, args.timeout, run / "import.log")
        result["commands"].append(import_record)
        if import_record["rc"] != 0 or engine_errors(import_output):
            result["errors"].append("private import failed: %s" % ", ".join(engine_errors(import_output)))
        else:
            summaries = []
            for pass_index in (1, 2):
                summary_path = run / f"lab_summary_pass{pass_index}.json"
                report_path = run / f"course_rhythm_report_pass{pass_index}.txt"
                command = [engine, "--headless", "--path", str(stage), "--script",
                           f"res://{LAB_REL}/validate_course_rhythm_lab.gd", "--",
                           f"--summary-out={summary_path}", f"--report-out={report_path}"]
                record, output = run_command(command, env, args.timeout, run / f"lab_pass{pass_index}.log")
                result["commands"].append(record)
                compact = parse_marker(output, SUMMARY_MARKER)
                summaries.append((compact, summary_path, report_path))
                if record["rc"] != 0 or engine_errors(output) or compact is None:
                    result["errors"].append(f"lab pass {pass_index} failed (rc={record['rc']}, "
                                            f"markers={engine_errors(output)})")
                elif compact.get("schema") != SUMMARY_SCHEMA or not compact.get("pass"):
                    result["errors"].append(f"lab pass {pass_index} reported failing checks")
            result["lab"] = summaries[0][0]
            files = [(path, report) for _, path, report in summaries]
            if all(path.exists() and report.exists() for path, report in files):
                hashes = [{"summary_sha256": sha256_file(path), "report_sha256": sha256_file(report)}
                          for path, report in files]
                result["determinism"] = {"pass1": hashes[0], "pass2": hashes[1],
                                         "identical": hashes[0] == hashes[1]}
                if hashes[0] != hashes[1]:
                    result["errors"].append("the two validator processes wrote different outputs")
            else:
                result["errors"].append("a validator pass did not write its summary and report")

            probe_record, probe_output = run_command(
                [engine, "--headless", "--path", str(stage), "--script",
                 f"res://{LAB_REL}/failure_probe.gd"], env, args.timeout, run / "failure_probe.log")
            result["commands"].append(probe_record)
            probe = parse_marker(probe_output, PROBE_MARKER)
            result["failure_probe"] = {"rc": probe_record["rc"], "expected_rc": PROBE_EXIT_CODE, "report": probe}
            if probe_record["rc"] != PROBE_EXIT_CODE or probe is None:
                result["errors"].append("the deliberate-failure probe did not exit %d" % PROBE_EXIT_CODE)

    result["pass"] = not result["errors"]
    (run / "summary.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    sys.exit(main())
